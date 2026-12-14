function dengeleme_benzetimi(sonucKlasoru, sekilKlasoru)
% DENGELEME_BENZETIMI  13 seri bloklu (13S22P, 55 Ah) referans AGV paketinde dengelemesiz, pasif ve aday
% aktif dengeleme yapılarının ortalama akım modeliyle karşılaştırılması (Rapor 3, Bölüm 3).
%
% Yöntem: Caspar ve ark. (2018) ortalama akım yaklaşımı. Anahtarlama olayları modellenmez; her dengeleme
% yapısı bloklar arasında ortalama akım aktaran bir "topoloji kuralı" ve sabit bir aktarım verimi (eta) ile
% temsil edilir. Blok modeli: OCV(SoC) + R0 + tek RC (Thevenin 1RC), 22 paralel hücrenin eşdeğeri.
% Hücre verisi: MATLAB Simscape Battery hazır parametrelemesi, Molicel INR-18650-P26A (OCV–SoC ve 23 °C R0
% tabloları; p26a_ocv_r0.csv). RC kolu: R1 = 0,6·R0 ve tau = 40 s (Tran ve ark., 2021, NMC hücre değerleri).
%
% Senaryolar:
%   S1  dinlenmede tek zayıf blok (ΔSoC = %5)       -> dengelenme süresi ve kayıp enerji (analitik denklemle doğrulama)
%   S2  tam şarjdan sabit 20 A deşarj, tek bloğun kapasitesi %3 / %5 düşük -> kullanılabilir kapasite (analitik denklemle doğrulama)
%   S3  5 şarj–deşarj çevrimi (deşarj 300 s'lik görev çevrimiyle), ölçülen başlangıç dengesizliği + rastgele kapasite saçılımı -> çevrim başına kapasite
%   MC  100 rastgele paket (yeni σ=%1, yaşlı σ=%3), sabit 20 A ile tek deşarj -> kapasite kazancının dağılımı
%   DY  duyarlılık: aktarım verimi ve dengeleme akımı
%
% Kullanım: matlab -batch "dengeleme_benzetimi('sonuclar','sekiller')"

if nargin < 1, sonucKlasoru = 'sonuclar'; end
if nargin < 2, sekilKlasoru = 'sekiller'; end
if ~exist(sonucKlasoru, 'dir'), mkdir(sonucKlasoru); end
if ~exist(sekilKlasoru, 'dir'), mkdir(sekilKlasoru); end
set(groot, 'DefaultAxesFontName', 'Times New Roman', 'DefaultTextFontName', 'Times New Roman', ...
    'DefaultAxesFontSize', 10, 'DefaultLineLineWidth', 1.2);
tBas = tic;

%% ---------------------------------------------------------------- paket parametreleri
P = paketParametreleri(fullfile(fileparts(mfilename('fullpath')), 'p26a_ocv_r0.csv'));
prof = gorevCevrimi();
Iort = 20;   % S2, MC ve DY: Tablo 3.5 kurgusuyla aynı sabit ortalama deşarj akımı (A)
fprintf('Görev çevrimi: periyot %d s, ortalama %.1f A, tepe %.0f A\n', numel(prof), mean(prof), max(prof));

% Dengeleme yöntemleri: (1) eşit akım kümesi (yapı etkisini ayırmak için tüm kanallar 1 A, eta = 0,90)
E = struct('ad', {}, 'tip', {}, 'I', {}, 'eta', {}, 'G', {});
E(end+1) = yontem('Dengelemesiz', 'yok', 0, 1);
E(end+1) = yontem('Pasif (0,1 A)', 'pasifSoC', 0.1, 0);
E(end+1) = yontem('Komşu bloklar arası', 'komsu', 1, 0.90);
E(end+1) = yontem('Blok ↔ yığın', 'yigin', 1, 0.90);
E(end+1) = yontem('Doğrudan blok–blok', 'dogrudan', 1, 0.90);
E(end+1) = yontem('Anahtarlamalı kapasitör', 'sc', NaN, 0.90, 23);
% (2) literatür/üretici verisine dayalı pratik parametre kümesi
F = struct('ad', {}, 'tip', {}, 'I', {}, 'eta', {}, 'G', {});
F(end+1) = yontem('Dengelemesiz', 'yok', 0, 1);
F(end+1) = yontem('Pasif, şarj sonu (0,1 A)', 'pasifUst', 0.1, 0);
F(end+1) = yontem('Mevcut BMS varsayımı (0,6 A)', 'dogrudan', 0.6, 0.90);
F(end+1) = yontem('Endüktör merdiveni (1 A, %94)', 'komsu', 1, 0.94);
F(end+1) = yontem('Cuk, sert anahtarlama (1 A, %55)', 'komsu', 1, 0.55);
F(end+1) = yontem('Çift yönlü flyback (2 A, %92)', 'yigin', 2, 0.92);
F(end+1) = yontem('LC rezonans (0,52 A, %79)', 'dogrudan', 0.52, 0.789);
F(end+1) = yontem('Anahtarlamalı kapasitör (ΔV ile)', 'sc', NaN, 0.90, 23);

%% ---------------------------------------------------------------- S1: dinlenmede tek zayıf blok
s1 = struct();
soc0 = 0.60 * ones(P.N, 1); soc0(7) = 0.55;
S1 = cell(numel(E), 1);
for k = 1:numel(E)
    pk = P; pk.soc0 = soc0;
    S1{k} = calistir(pk, E(k), {{'dinlenme', 40 * 3600}}, prof, 10);
end
% analitik doğrulama: Denklem (3.4)–(3.7), Tablo 3.4 kurgusu (Ipas = 0,1 A; aktif blok↔yığın 2 A, eta = 0,85)
dogr = struct();
pk = P; pk.soc0 = soc0;
r = calistir(pk, yontem('doğrulama pasif', 'pasifSoC', 0.1, 0), {{'dinlenme', 40 * 3600}}, prof, 10);
dogr.pas_t = r.tDenge / 3600; dogr.pas_E = r.Ekayip;
r = calistir(pk, yontem('doğrulama aktif', 'yigin', 2, 0.85), {{'dinlenme', 10 * 3600}}, prof, 10);
dogr.akt_t = r.tDenge / 3600; dogr.akt_E = r.Ekayip;
% Analitik ifadeler benzetimle aynı bitiş ölçütüne (ΔSoC = %0,5) göre yazılır: giderilen yük ΔQ' = (0,05 − 0,005)·Q.
% Pasif: 12 güçlü blok R_bal üzerinden I = V/R_bal ile eşzamanlı boşalır -> t = ΔQ'/I, E = (N−1)·ΔQ'·V   (Denk. 3.4–3.5)
% Aktif blok↔yığın: zayıf blok I ile dolarken yığından I·V/(η·V_y) çekilir; fark I/Q hızıyla kapanır -> t = ΔQ'/I,
% kayıp = (1/η − 1)·V·I·t   (Denk. 3.6–3.7'nin bu yapıya karşılığı)
dQ = (0.05 - 0.005) * 55; N = P.N;
Vg = mean(P.fOCV(linspace(0.555, 0.60, 50)));      % güçlü blokların ortalama OCV'si
Vz = mean(P.fOCV(linspace(0.55, 0.595, 50)));      % zayıf bloğun ortalama OCV'si
dogr.pas_t_an = dQ / (Vg / P.Rbal);
dogr.pas_E_an = (N - 1) * dQ * Vg;
dogr.akt_t_an = dQ / 2;
dogr.akt_E_an = (1 / 0.85 - 1) * Vz * 2 * dogr.akt_t_an;
fprintf('S1 doğrulama: pasif %.2f h (analitik %.2f), %.1f Wh (%.1f); aktif %.2f h (%.2f), %.2f Wh (%.2f)\n', ...
    dogr.pas_t, dogr.pas_t_an, dogr.pas_E, dogr.pas_E_an, dogr.akt_t, dogr.akt_t_an, dogr.akt_E, dogr.akt_E_an);
yaz(fullfile(sonucKlasoru, 'S1_dogrulama.csv'), struct2table(dogr));
T = table(string({E.ad})', zeros(numel(E), 1), zeros(numel(E), 1), zeros(numel(E), 1), zeros(numel(E), 1), ...
    'VariableNames', {'Yontem', 'DengelenmeSuresi_h', 'KayipEnerji_Wh', 'TepeIsi_W', 'SonDSoC_yuzde'});
for k = 1:numel(E)
    T.DengelenmeSuresi_h(k) = S1{k}.tDenge / 3600;
    T.KayipEnerji_Wh(k) = S1{k}.Ekayip;
    T.TepeIsi_W(k) = S1{k}.Pmaks;
    T.SonDSoC_yuzde(k) = 100 * S1{k}.dSoCson;
end
yaz(fullfile(sonucKlasoru, 'S1_ozet.csv'), T); disp(T);
s1.E = E; s1.S = S1; s1.T = T;

%% ---------------------------------------------------------------- S2: deşarjda kapasite farkı
S2T = table();
for dusus = [0.03 0.05]
    for kume = 1:2
        Y = E; if kume == 2, Y = F; end
        for k = 1:numel(Y)
            pk = P; pk.Q(7) = 55 * (1 - dusus); pk.soc0 = ones(P.N, 1);
            r = calistir(pk, Y(k), {{'desarj', Inf}}, Iort, 1);
            S2T = [S2T; table(string(sprintf('%%%d', round(100 * dusus))), kume, string(Y(k).ad), r.Ah, r.Wh, r.Ekayip, ...
                r.Pmaks, 100 * r.dSoCson, 'VariableNames', {'Durum', 'Kume', 'Yontem', 'KullanilabilirKapasite_Ah', ...
                'Enerji_Wh', 'DengelemeKaybi_Wh', 'TepeIsi_W', 'SonDSoC_yuzde'})]; %#ok<AGROW>
            if dusus == 0.05 && kume == 1, s2iz{k} = r; end %#ok<AGROW>
        end
    end
end
% analitik: Denklem (3.8) — tüm aktif kanalların yeterli akımı varsa kullanılabilir kapasite
an = table();
for dusus = [0.03 0.05]
    Cmin = 55 * (1 - dusus); q = (55 - Cmin) / (1 + 1 / ((P.N - 1) * 0.90));
    an = [an; table(dusus * 100, Cmin, Cmin + q, 'VariableNames', {'Dusus_yuzde', 'Pasif_Ah', 'Aktif_eta090_Ah'})]; %#ok<AGROW>
end
yaz(fullfile(sonucKlasoru, 'S2_analitik.csv'), an);
yaz(fullfile(sonucKlasoru, 'S2_ozet.csv'), S2T); disp(S2T);

%% ---------------------------------------------------------------- S3: çok çevrim, ölçülen başlangıç dengesizliği
rng(2026);
v0 = [3857 3859 3859 3859 3859 3859 3859 3859 3859 3859 3859 3859 3867]' / 1000;   % 23.10.2026 09:54 telemetri (≈3 A rölanti)
p3 = P;
p3.soc0 = interp1(P.ocv, P.socTab, v0 + 3.0 / P.Np * P.R0hucre, 'linear');       % IR düzeltmesi (≈0,14 A/hücre)
p3.Q = 55 * (1 + 0.01 * randn(P.N, 1));
p3.R0 = P.R0 .* (1 + 0.05 * randn(P.N, 1));
adimlar = {};
for c = 1:5
    adimlar = [adimlar, {{'sarj', Inf}, {'dinlenme', 1800}, {'desarj', Inf}, {'dinlenme', 1800}}]; %#ok<AGROW>
end
S3 = cell(numel(F), 1);
S3T = table();
for k = 1:numel(F)
    S3{k} = calistir(p3, F(k), adimlar, prof, 1);
    ah = S3{k}.cevrimAh; ds = S3{k}.cevrimDSoC;
    S3T = [S3T; table(string(F(k).ad), ah(1), ah(end), mean(ah(2:end)), 100 * ds(1), 100 * ds(end), ...
        S3{k}.Ekayip / 5, S3{k}.Pmaks, sum(S3{k}.ovp), 'VariableNames', {'Yontem', 'Cevrim1_Ah', 'Cevrim5_Ah', ...
        'Ort2_5_Ah', 'SarjSonuDSoC1_yuzde', 'SarjSonuDSoC5_yuzde', 'CevrimBasinaKayip_Wh', 'TepeIsi_W', 'OVPsayisi'})]; %#ok<AGROW>
end
yaz(fullfile(sonucKlasoru, 'S3_ozet.csv'), S3T); disp(S3T);
yaz(fullfile(sonucKlasoru, 'S3_paket.csv'), table((1:P.N)', v0 * 1000, 100 * p3.soc0, p3.Q, p3.R0 * 1e3, ...
    'VariableNames', {'Blok', 'Olculen_mV', 'BaslangicSoC_yuzde', 'Kapasite_Ah', 'R0_mOhm'}));

%% ---------------------------------------------------------------- MC: rastgele paketler
mcY = F([1 3 4 6 7]);
sigmalar = [0.01 0.03]; nMC = 100;
MC = zeros(nMC, numel(mcY), numel(sigmalar));
rng(7);
for s = 1:numel(sigmalar)
    for m = 1:nMC
        pk = P; pk.Q = 55 * (1 + sigmalar(s) * randn(P.N, 1)); pk.soc0 = ones(P.N, 1);
        for k = 1:numel(mcY)
            r = calistir(pk, mcY(k), {{'desarj', Inf}}, Iort, 2);
            MC(m, k, s) = r.Ah;
        end
    end
end
MCT = table();
for s = 1:numel(sigmalar)
    for k = 1:numel(mcY)
        kaz = 100 * (MC(:, k, s) ./ MC(:, 1, s) - 1);
        MCT = [MCT; table(sigmalar(s) * 100, string(mcY(k).ad), mean(MC(:, k, s)), mean(kaz), prctile(kaz, 5), ...
            prctile(kaz, 95), 'VariableNames', {'Sigma_yuzde', 'Yontem', 'OrtKapasite_Ah', 'OrtKazanc_yuzde', ...
            'Kazanc_P5', 'Kazanc_P95'})]; %#ok<AGROW>
    end
end
yaz(fullfile(sonucKlasoru, 'MC_ozet.csv'), MCT); disp(MCT);

%% ---------------------------------------------------------------- DY: duyarlılık (S2, %5 zayıf blok)
etalar = [0.55 0.70 0.80 0.85 0.90 0.95]; akimlar = [0.5 1 2];
DY = table();
for tip = ["yigin", "komsu"]
    for I = akimlar
        for eta = etalar
            pk = P; pk.Q(7) = 55 * 0.95; pk.soc0 = ones(P.N, 1);
            r = calistir(pk, yontem('dy', char(tip), I, eta), {{'desarj', Inf}}, Iort, 2);
            DY = [DY; table(tip, I, eta, r.Ah, r.Ekayip, 'VariableNames', {'Yapi', 'I_A', 'eta', 'Kapasite_Ah', 'Kayip_Wh'})]; %#ok<AGROW>
        end
    end
end
yaz(fullfile(sonucKlasoru, 'DY_ozet.csv'), DY);

%% ---------------------------------------------------------------- AY: ticari entegre düzeni (blok ↔ alt yığın)
% Blok ↔ yığın modelinin (Denklem 3.6) LTC3300-1 ile gerçeklenebilen ara katmanlı alt yığın düzeniyle karşılaştırılması.
% S2 (%5 zayıf blok) zayıf bloğun iki konumu için; MC ise yukarıdakiyle aynı 100'er paketle (aynı tohum ve çekiliş sırası).
ayY = [F(1), F(6), yontem('Çift yönlü flyback, alt yığın (2 A, %92)', 'altyigin', 2, 0.92)];
AYS2 = table();
for konum = [7 12]
    for k = 1:numel(ayY)
        pk = P; pk.Q(konum) = 55 * 0.95; pk.soc0 = ones(P.N, 1);
        r = calistir(pk, ayY(k), {{'desarj', Inf}}, Iort, 1);
        AYS2 = [AYS2; table(konum, string(ayY(k).ad), r.Ah, r.Ekayip, r.Pmaks, 'VariableNames', ...
            {'ZayifBlok', 'Yontem', 'KullanilabilirKapasite_Ah', 'DengelemeKaybi_Wh', 'TepeIsi_W'})]; %#ok<AGROW>
    end
end
yaz(fullfile(sonucKlasoru, 'AY_S2.csv'), AYS2); disp(AYS2);
rng(7);
MCay = zeros(nMC, numel(sigmalar));
for s = 1:numel(sigmalar)
    for m = 1:nMC
        pk = P; pk.Q = 55 * (1 + sigmalar(s) * randn(P.N, 1)); pk.soc0 = ones(P.N, 1);
        r = calistir(pk, ayY(3), {{'desarj', Inf}}, Iort, 2);
        MCay(m, s) = r.Ah;
    end
end
AYMC = table();
for s = 1:numel(sigmalar)
    kaz = 100 * (MCay(:, s) ./ MC(:, 1, s) - 1);
    AYMC = [AYMC; table(sigmalar(s) * 100, string(ayY(3).ad), mean(MCay(:, s)), mean(kaz), prctile(kaz, 5), ...
        prctile(kaz, 95), 'VariableNames', {'Sigma_yuzde', 'Yontem', 'OrtKapasite_Ah', 'OrtKazanc_yuzde', ...
        'Kazanc_P5', 'Kazanc_P95'})]; %#ok<AGROW>
end
yaz(fullfile(sonucKlasoru, 'AY_MC.csv'), AYMC); disp(AYMC);

save(fullfile(sonucKlasoru, 'benzetim_sonuclari.mat'), 'P', 'prof', 'E', 'F', 's1', 'S2T', 'an', 'S3', 'S3T', ...
    'MC', 'MCT', 'DY', 'dogr', 'p3', 'mcY', 'sigmalar', 'AYS2', 'AYMC', 'MCay');

%% ---------------------------------------------------------------- şekiller
sekilGirdiler(P, prof, sekilKlasoru);
sekilS1(s1, sekilKlasoru);
sekilS2(S2T, s2iz, E, sekilKlasoru);
sekilS3(S3, F, sekilKlasoru);
sekilMCDY(MC, mcY, sigmalar, DY, etalar, akimlar, sekilKlasoru, ...
    S2T.KullanilabilirKapasite_Ah(S2T.Durum == "%5" & S2T.Kume == 1 & S2T.Yontem == "Dengelemesiz"));
fprintf('Toplam süre: %.1f s\n', toc(tBas));
end

%% ======================================================================== model
function P = paketParametreleri(csvYolu)
d = readtable(csvYolu);
P.N = 13; P.Np = 22;
P.socTab = d.soc; P.ocv = d.ocv_V;
% Tablonun üst ucu 4,162 V'ta bitmektedir (0,2C deşarj eğrisinden türetilmiş). Tam şarj, 4,20 V'ta C/20 kesmeli CV
% şarjın sonu olarak tanımlandığından %90–100 aralığına 0'dan 38 mV'a doğrusal bir düzeltme eklenir.
P.ocvHam = P.ocv;
P.ocv = P.ocv + max(0, (P.socTab - 0.9) / 0.1) * (4.20 - P.ocv(end));
P.fOCV = griddedInterpolant(P.socTab, P.ocv, 'linear', 'nearest');
orta = d.soc >= 0.3 & d.soc <= 0.9;
P.R0hucre = mean(d.r0_ohm_23C(orta));           % P26A, %30–90 SoC ortalaması (düşük SoC tablosu yaklaşık)
P.R0 = P.R0hucre / P.Np * ones(P.N, 1);          % blok R0
P.Rp = 0.6 * P.R0;                                % Tran ve ark. (2021) NMC: R1/R0 ≈ 0,6
P.tau = 40;                                       % s
P.Q = 55 * ones(P.N, 1);                          % Ah
P.soc0 = ones(P.N, 1);
P.Vuvp = 2.95; P.Vovp = 4.22; P.Vcv = 54.6; P.Icc = 27.5; P.Icut = 2.75; P.uvpGecikme = 2;
P.Rbal = 39;                                      % Rapor 1 pasif tasarımı (≈0,1 A)
P.esikAc = 0.005; P.esikKapa = 0.002; P.olu = 0.001;   % paket ΔSoC açma/kapama, kanal ölü bandı
end

function prof = gorevCevrimi()
% 300 s'lik sentetik görev çevrimi (tasarım varsayımı): 120 s seyir 20 A, 10 s tepe 80 A, 60 s yük işlemi 40 A,
% 110 s bekleme 3,4 A (bekleme seviyesi referans paketin ölçülen rölanti akımı). Ortalama ≈ 20 A.
prof = [20 * ones(120, 1); 80 * ones(10, 1); 40 * ones(60, 1); 3.4 * ones(110, 1)];
end

function y = yontem(ad, tip, I, eta, G)
if nargin < 5, G = NaN; end
y = struct('ad', ad, 'tip', tip, 'I', I, 'eta', eta, 'G', G);
end

function R = calistir(P, Y, adimlar, prof, dt)
% Adım adım benzetim. Akım işareti: pozitif = bloktan çekilen (deşarj).
N = P.N; soc = P.soc0(:); Vp = zeros(N, 1); a = exp(-dt / P.tau);
durum = struct('aktif', false, 'kanal', zeros(N, 1));
Ekayip = 0; Pmaks = 0; tDenge = NaN; t = 0;
cevrimAh = []; cevrimDSoC = []; ovp = [];
Ah = 0; Wh = 0;
% iz kaydı (seyrek)
izAralik = max(1, round(60 / dt)); iz.t = []; iz.soc = []; iz.Ib = []; iz.V = [];
for s = 1:numel(adimlar)
    kip = adimlar{s}{1}; sure = adimlar{s}{2};
    tAdim = 0; uvpSay = 0; AhAdim = 0; WhAdim = 0; bitti = false; ovpOldu = false;
    while ~bitti
        ocv = P.fOCV(min(max(soc, 0), 1));
        Vt0 = ocv - Vp;                                       % akımsız uç gerilimi
        % --- dengeleme akımları (ölçülen uç gerilimi bir önceki adımdan yaklaşık)
        IL = 0;
        switch kip
            case 'desarj', IL = prof(mod1(floor(tAdim / 1) + 1, numel(prof)));
            case 'sarj', IL = 0;  % aşağıda belirlenir
        end
        [Ib, Pk, durum] = dengele(Y, soc, Vt0 - P.R0 * IL, P, durum, kip, IL);
        if strcmp(kip, 'sarj')
            Eemk = sum(Vt0 - P.R0 .* Ib);
            Icv = (Eemk - P.Vcv) / sum(P.R0);                  % CV için gereken (negatif) akım
            IL = max(-P.Icc, min(0, Icv));
        end
        I = IL + Ib;
        Vt = Vt0 - P.R0 .* I;
        % --- durum güncelle
        soc = soc - I * dt ./ (3600 * P.Q);
        Vp = a * Vp + P.Rp .* (1 - a) .* I;
        Ekayip = Ekayip + Pk * dt / 3600; Pmaks = max(Pmaks, Pk);
        if strcmp(kip, 'desarj'), AhAdim = AhAdim + IL * dt / 3600; WhAdim = WhAdim + IL * sum(Vt) * dt / 3600; end
        t = t + dt; tAdim = tAdim + dt;
        dS = max(soc) - min(soc);
        if isnan(tDenge) && strcmp(kip, 'dinlenme') && dS <= P.esikAc, tDenge = t; end
        if mod(round(t / dt), izAralik) == 0 || t <= dt
            iz.t(end+1, 1) = t; iz.soc(:, end+1) = soc; iz.Ib(:, end+1) = Ib; iz.V(:, end+1) = Vt;
        end
        % --- bitiş koşulları
        switch kip
            case 'dinlenme'
                bitti = tAdim >= sure;
            case 'desarj'
                if min(Vt) < P.Vuvp, uvpSay = uvpSay + dt; else, uvpSay = 0; end
                bitti = uvpSay >= P.uvpGecikme || tAdim >= min(sure, 8 * 3600);
            case 'sarj'
                if max(Vt) > P.Vovp, ovpOldu = true; end
                bitti = ovpOldu || (abs(IL) < P.Icut && tAdim > 60) || tAdim >= 6 * 3600;
        end
    end
    if strcmp(kip, 'desarj')
        cevrimAh(end+1) = AhAdim; Ah = AhAdim; Wh = WhAdim; %#ok<AGROW>
    elseif strcmp(kip, 'sarj')
        cevrimDSoC(end+1) = max(soc) - min(soc); ovp(end+1) = ovpOldu; %#ok<AGROW>
    end
end
R = struct('Ah', Ah, 'Wh', Wh, 'Ekayip', Ekayip, 'Pmaks', Pmaks, 'tDenge', tDenge, 'dSoCson', max(soc) - min(soc), ...
    'cevrimAh', cevrimAh, 'cevrimDSoC', cevrimDSoC, 'ovp', ovp, 'iz', iz, 'socSon', soc);
end

function k = mod1(a, n)
k = mod(a - 1, n) + 1;
end

function [Ib, Pk, d] = dengele(Y, soc, Vt, P, d, kip, IL)
% Ortalama akım dengeleme kuralları. Ib(i) > 0: blok i'den çekilen dengeleme akımı. Pk: anlık kayıp (W).
N = P.N; Ib = zeros(N, 1); Pk = 0;
if strcmp(Y.tip, 'yok'), return; end
if strcmp(Y.tip, 'sc')        % anahtarlamalı kapasitör: kontrolsüz, komşu uç gerilim farkıyla sürülür
    for k = 1:N - 1
        Ik = Y.G * (Vt(k) - Vt(k + 1)); Ik = max(min(Ik, 5), -5);
        if Ik >= 0, [Ib, p] = aktar(Ib, k, k + 1, Ik, Y.eta, Vt); else, [Ib, p] = aktar(Ib, k + 1, k, -Ik, Y.eta, Vt); end
        Pk = Pk + p;
    end
    return;
end
if strcmp(Y.tip, 'pasifUst')  % pasif, gerilim tabanlı, yalnız şarjda ve şarj sonrası dinlenmede, V > 4,0 V
    if (strcmp(kip, 'sarj') || strcmp(kip, 'dinlenme')) && max(Vt) > 4.0
        sec = Vt > 4.0 & (Vt - min(Vt)) > 0.010;
        Ib(sec) = Vt(sec) / P.Rbal; Pk = sum(Vt(sec).^2 / P.Rbal);
    end
    return;
end
% SoC tabanlı yöntemler: paket ΔSoC histerezisi
dS = max(soc) - min(soc);
if d.aktif && dS < P.esikKapa, d.aktif = false; elseif ~d.aktif && dS > P.esikAc, d.aktif = true; end
if ~d.aktif, return; end
w = P.Q / sum(P.Q); m = sum(w .* soc); e = soc - m;     % kapasite ağırlıklı ortalamadan sapma
switch Y.tip
    case 'pasifSoC'           % en düşük SoC'li bloğun üzerindeki tüm bloklar şönt dirençten boşaltılır
        sec = (soc - min(soc)) > P.olu; Ib(sec) = Vt(sec) / P.Rbal; Pk = sum(Vt(sec).^2 / P.Rbal);
    case 'komsu'              % yol çizgesinde birikimli fazlalığa göre akış yönü (merkezi BMS tüm SoC'leri bilir)
        fazla = cumsum(e .* P.Q);
        for k = 1:N - 1
            if fazla(k) > P.olu * mean(P.Q)
                [Ib, p] = aktar(Ib, k, k + 1, Y.I, Y.eta, Vt); Pk = Pk + p;
            elseif fazla(k) < -P.olu * mean(P.Q)
                [Ib, p] = aktar(Ib, k + 1, k, Y.I, Y.eta, Vt); Pk = Pk + p;
            end
        end
    case 'yigin'              % her blok için çift yönlü blok ↔ yığın dönüştürücü (eşzamanlı)
        % Yığın üzerinden dolaşan enerjiyi (iki kez kayıp) azaltmak için yalnız sapması en büyük sapmanın en az
        % yarısı olan bloklar sürülür (tek zayıf blokta yalnız o blok yığından doldurulur).
        Vy = sum(Vt); esik = max(P.olu, 0.5 * max(abs(e)));
        for i = 1:N
            if e(i) >= esik                                   % blok -> yığın
                Pin = Vt(i) * Y.I; Ib(i) = Ib(i) + Y.I; Ib = Ib - Y.eta * Pin / Vy; Pk = Pk + (1 - Y.eta) * Pin;
            elseif e(i) <= -esik                              % yığın -> blok
                Pout = Vt(i) * Y.I; Ib(i) = Ib(i) - Y.I; Ib = Ib + Pout / (Y.eta * Vy); Pk = Pk + (1 / Y.eta - 1) * Pout;
            end
        end
    case 'altyigin'           % LTC3300-1 düzeni: 13S = 5+4+4 bloklu üç entegre (entegre başına en az 3 hücre).
        % Her kanalın ikincil sargısı kendi entegresinin alt ucundan başlayıp yukarı doğru en çok 12 bloğu kapsar
        % (1:2 dönüştürme oranı, ara katmanlı bağlantı): 1–5 -> 1–12, 6–9 -> 6–13, 10–13 -> 10–13.
        bas = [ones(5, 1); 6 * ones(4, 1); 10 * ones(4, 1)];
        esik = max(P.olu, 0.5 * max(abs(e)));
        for i = 1:N
            Y_ = bas(i):min(bas(i) + 11, N); Vy = sum(Vt(Y_));
            if e(i) >= esik                                   % blok -> alt yığın
                Pin = Vt(i) * Y.I; Ib(i) = Ib(i) + Y.I; Ib(Y_) = Ib(Y_) - Y.eta * Pin / Vy; Pk = Pk + (1 - Y.eta) * Pin;
            elseif e(i) <= -esik                              % alt yığın -> blok
                Pout = Vt(i) * Y.I; Ib(i) = Ib(i) - Y.I; Ib(Y_) = Ib(Y_) + Pout / (Y.eta * Vy); Pk = Pk + (1 / Y.eta - 1) * Pout;
            end
        end
    case 'dogrudan'           % tek kanal: en yüksek SoC'li bloktan en düşüğe
        [~, iMax] = max(e); [~, iMin] = min(e);
        if e(iMax) - e(iMin) > 2 * P.olu
            [Ib, p] = aktar(Ib, iMax, iMin, Y.I, Y.eta, Vt); Pk = Pk + p;
        end
end
end

function [Ib, p] = aktar(Ib, kaynak, hedef, I, eta, Vt)
% kaynak bloktan I çekilir; hedef bloğa eta·P aktarılır
Pin = Vt(kaynak) * I;
Ib(kaynak) = Ib(kaynak) + I;
Ib(hedef) = Ib(hedef) - eta * Pin / Vt(hedef);
p = (1 - eta) * Pin;
end

function yaz(yol, T)
writetable(T, yol, 'Encoding', 'UTF-8');
end

%% ======================================================================== şekiller
function kaydet(fig, klasor, ad)
% Türkçe ondalık ayırıcı: eksen etiketlerindeki nokta virgüle çevrilir (etiketler o anki konumlarında sabitlenir)
drawnow;
for ax = findall(fig, 'Type', 'axes')'
    for E_ = [ax.XAxis(:); ax.YAxis(:)]'
        E_.TickLabels = strrep(E_.TickLabels, '.', ',');
    end
end
exportgraphics(fig, fullfile(klasor, [ad '.png']), 'Resolution', 300);
close(fig);
end

function sekilGirdiler(P, prof, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 6.2], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
subplot(1, 2, 1);
plot(100 * P.socTab, P.ocv, 'k-', 'DisplayName', 'benzetimde kullanılan'); grid on; hold on;
plot(100 * P.socTab, P.ocvHam, 'k:', 'DisplayName', 'P26A tablosu');
legend('Location', 'southeast', 'FontSize', 7.5, 'AutoUpdate', 'off');
yline(P.Vuvp, 'k--', 'UVP 2,95 V', 'FontName', 'Times New Roman', 'LabelHorizontalAlignment', 'left');
yline(4.2, 'k:', '4,20 V', 'FontName', 'Times New Roman', 'LabelHorizontalAlignment', 'left');
xlabel('Şarj durumu, SoC (%)'); ylabel('Açık devre gerilimi (V)'); title('(a) Blok OCV–SoC eğrisi', 'FontWeight', 'normal');
ylim([2.3 4.3]);
subplot(1, 2, 2);
t = (0:numel(prof) - 1)';
stairs([t; numel(prof)], [prof; prof(end)], 'k-'); grid on;
yline(mean(prof), 'k--', ['ortalama ' strrep(sprintf('%.1f', mean(prof)), '.', ',') ' A'], 'FontName', 'Times New Roman', 'LabelHorizontalAlignment', 'right');
xlabel('Süre (s)'); ylabel('Paket akımı (A)'); title('(b) 300 s''lik görev çevrimi', 'FontWeight', 'normal');
ylim([0 90]); xlim([0 300]);
kaydet(fig, klasor, 'sekil_3_2_model_girdileri');
end

function sekilS1(s1, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 6.5], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
stiller = {'-', '--', '-.', ':', '-', '--'}; renk = lines(numel(s1.S));
subplot(1, 2, 1); hold on; grid on;
for k = 1:numel(s1.S)
    iz = s1.S{k}.iz;
    lw = 1.2 + 1.0 * strcmp(s1.E(k).tip, 'yigin');
    plot(max(iz.t, 1) / 3600, 100 * (max(iz.soc) - min(iz.soc)), stiller{k}, 'Color', renk(k, :), 'LineWidth', lw, 'DisplayName', s1.E(k).ad);
end
set(gca, 'XScale', 'log'); xlim([0.02 40]); ylim([0 5.4]); xticks([0.02 0.1 0.5 1 2 5 10 40]);
xlabel('Süre (h, logaritmik)'); ylabel('Bloklar arası ΔSoC (%)'); title('(a) Tek zayıf blok, dinlenme', 'FontWeight', 'normal');
legend('Location', 'southwest', 'FontSize', 7);
subplot(1, 2, 2); hold on; grid on;
iz = s1.S{3}.iz;   % komşu: SoC dağılımının yayılması
plot(iz.t / 3600, 100 * iz.soc, 'Color', [0.6 0.6 0.6]);
plot(iz.t / 3600, 100 * iz.soc(7, :), 'k-', 'LineWidth', 1.6);
xlabel('Süre (h)'); ylabel('Blok SoC (%)'); title('(b) Komşu yapı: blok SoC''leri (7. blok koyu)', 'FontWeight', 'normal');
xlim([0 2]);
kaydet(fig, klasor, 'sekil_3_3_S1_dinlenme');
end

function sekilS2(S2T, s2iz, E, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 6.8], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
axes('Position', [0.07 0.16 0.34 0.74]); hold on; grid on;
renk = lines(numel(s2iz)); st = {'-', '--', '-.', ':', '-', '--'};
for k = 1:numel(s2iz)
    iz = s2iz{k}.iz;
    plot(iz.t / 3600, 100 * (max(iz.soc) - min(iz.soc)), st{k}, 'Color', renk(k, :), 'DisplayName', E(k).ad);
end
xlabel('Süre (h)'); ylabel('Bloklar arası ΔSoC (%)'); title('(a) %5 düşük kapasiteli blok, 20 A deşarj', 'FontWeight', 'normal');
legend('Location', 'northwest', 'FontSize', 7); ylim([0 5]);
axes('Position', [0.63 0.16 0.35 0.74]);
T = S2T(S2T.Kume == 2, :);
ad = unique(T.Yontem, 'stable');
v3 = arrayfun(@(a) T.KullanilabilirKapasite_Ah(T.Yontem == a & T.Durum == "%3"), ad);
v5 = arrayfun(@(a) T.KullanilabilirKapasite_Ah(T.Yontem == a & T.Durum == "%5"), ad);
kisaAd = {'Dengelemesiz', 'Pasif, şarj sonu', 'Mevcut BMS (0,6 A)', 'Endüktör (1 A, %94)', 'Cuk (1 A, %55)', ...
    'Flyback (2 A, %92)', 'LC rezonans (0,52 A)', 'Anaht. kapasitör'};
b = barh([v3 v5]); b(1).FaceColor = [0.75 0.75 0.75]; b(2).FaceColor = [0.3 0.3 0.3];
set(gca, 'YTick', 1:numel(ad), 'YTickLabel', kisaAd(1:numel(ad)), 'YDir', 'reverse', 'FontSize', 7.5); grid on;
xlabel('Kullanılabilir kapasite (Ah)'); xlim([48 51.5]);
legend({'%3 düşük', '%5 düşük'}, 'Location', 'southeast', 'FontSize', 7);
title('(b) Pratik parametrelerle kapasite', 'FontWeight', 'normal');
kaydet(fig, klasor, 'sekil_3_4_S2_desarj');
end

function sekilS3(S3, F, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 7.2], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
sec = [1 2 3 4 6]; renk = lines(numel(sec)); st = {'-', '--', '-.', ':', '-'};
axes('Position', [0.07 0.15 0.40 0.76]); hold on; grid on;
for j = 1:numel(sec)
    iz = S3{sec(j)}.iz;
    plot(iz.t / 3600, 100 * (max(iz.soc) - min(iz.soc)), st{j}, 'Color', renk(j, :), 'DisplayName', kisaF(F(sec(j)).ad));
end
xlabel('Süre (h)'); ylabel('Bloklar arası ΔSoC (%)'); title('(a) Beş şarj–deşarj çevrimi', 'FontWeight', 'normal');
legend('Location', 'northeast', 'FontSize', 6.5); ylim([0 4]);
axes('Position', [0.55 0.15 0.20 0.76]); hold on; grid on;
mk = {'o', 's', 'd', '^', 'v', '>', '<', 'p'}; renk2 = lines(numel(S3));
for k = 1:numel(S3)
    plot(1:numel(S3{k}.cevrimDSoC), 100 * S3{k}.cevrimDSoC, ['-' mk{k}], 'Color', renk2(k, :), 'MarkerSize', 4, ...
        'DisplayName', kisaF(F(k).ad));
end
xlabel('Çevrim'); ylabel('Şarj sonu ΔSoC (%)'); title('(b) Şarj sonunda bloklar arası fark', 'FontWeight', 'normal');
xticks(1:5); xlim([0.8 5.2]); ylim([0 2]);
lg = legend('FontSize', 6.5); lg.Position = [0.765 0.30 0.23 0.45];
kaydet(fig, klasor, 'sekil_3_5_S3_cevrim');
end

function s = kisaF(ad)
s = strrep(ad, 'Mevcut BMS varsayımı', 'Mevcut BMS');
s = strrep(s, 'Endüktör merdiveni', 'Endüktör');
s = strrep(s, ', sert anahtarlama', '');
s = strrep(s, 'Çift yönlü flyback', 'Flyback');
s = strrep(s, 'Anahtarlamalı kapasitör (ΔV ile)', 'Anaht. kapasitör');
s = strrep(s, 'Pasif, şarj sonu (0,1 A)', 'Pasif (0,1 A)');
end

function sekilMCDY(MC, mcY, sigmalar, DY, etalar, akimlar, klasor, DY0)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 6.5], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
subplot(1, 2, 1); hold on; grid on;
veri = []; grup = []; et = {};
g = 0;
for s = 1:numel(sigmalar)
    for k = 2:numel(mcY)
        g = g + 1;
        kaz = 100 * (MC(:, k, s) ./ MC(:, 1, s) - 1);
        veri = [veri; kaz]; grup = [grup; g * ones(numel(kaz), 1)]; %#ok<AGROW>
        et{g} = sprintf('%s, σ=%%%d', kisa(mcY(k).ad), round(100 * sigmalar(s))); %#ok<AGROW>
    end
end
boxchart(grup, veri, 'BoxFaceColor', [0.4 0.4 0.4], 'MarkerColor', 'k');
set(gca, 'XTick', 1:g, 'XTickLabel', et, 'FontSize', 7); xtickangle(35);
ylabel('Dengelemesize göre kapasite kazancı (%)'); title('(a) 100 rastgele paket', 'FontWeight', 'normal');
subplot(1, 2, 2); hold on; grid on;
st = {'-', '--', ':'};
for tip = ["yigin", "komsu"]
    for j = 1:numel(akimlar)
        D = DY(DY.Yapi == tip & DY.I_A == akimlar(j), :);
        if tip == "yigin", r = 'k'; else, r = [0.5 0.5 0.5]; end
        plot(D.eta * 100, D.Kapasite_Ah, st{j}, 'Color', r, 'Marker', 'o', 'MarkerSize', 3, ...
            'DisplayName', strrep(sprintf('%s, %.1f A', kisa2(tip), akimlar(j)), '.', ','));
    end
end
yline(DY0, 'k-.', 'dengelemesiz', 'FontName', 'Times New Roman', 'LabelHorizontalAlignment', 'left', 'HandleVisibility', 'off');
xlabel('Aktarım verimi η (%)'); ylabel('Kullanılabilir kapasite (Ah)'); title('(b) Duyarlılık, %5 zayıf blok', 'FontWeight', 'normal');
legend('Location', 'southeast', 'FontSize', 7); xlim([50 100]); ylim([48 51.2]);
kaydet(fig, klasor, 'sekil_3_6_MC_duyarlilik');
end

function s = kisa(ad)
s = regexprep(ad, '\s*\(.*\)', '');
s = strrep(s, 'Mevcut BMS varsayımı', 'Mevcut');
s = strrep(s, 'Endüktör merdiveni', 'Endüktör');
s = strrep(s, 'Çift yönlü flyback', 'Flyback');
end

function s = kisa2(tip)
if tip == "yigin", s = 'Blok↔yığın'; else, s = 'Komşu'; end
end
