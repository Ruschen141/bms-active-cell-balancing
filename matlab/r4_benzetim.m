function r4_benzetim(sonucKlasoru, sekilKlasoru, telemetriCsv, secim)
% R4_BENZETIM  Rapor 4 benzetimleri (referans 13S22P, 55 Ah paket).
%   A  SoC kestirimi: 2RC blok modeli; Coulomb sayımı, OCV düzeltmeli Coulomb sayımı, EKF ve kapasite
%      güncellemeli EKF'nin sentetik görev/rölanti profillerinde karşılaştırılması; EKF'nin 26.10.2026
%      telemetri kaydına uygulanması.
%   B  SoH: iki dinlenmiş OCV noktası arasındaki Ah ile kapasite kestiriminin belirsizliği (AFE ±5 mV).
%   C  SoC kestirim hatasının dengeleme kazancına etkisi (100 rastgele paket, σ = %3).
%   D  LTC3300-1 alt yığın düzeni: entegre başına blok dağılımı ve uyarlanmış denetim kuralı.
%
% Blok modeli ve dengeleme modeli Rapor 3'teki dengeleme_benzetimi.m ile aynıdır (ortalama akım yaklaşımı);
% polarizasyon kolu 2RC'ye çıkarılmıştır: Tran ve ark. (2021) NMC hücresi 2RC parametrelerinin R0'a oranları
% ve zaman sabitleri (tran2021_nmc_2rc.csv), P26A R0'ına ölçeklenmiştir.
%
% Kullanım: matlab -batch "r4_benzetim('sonuclar','sekiller','surus_testi.csv')"

if nargin < 1, sonucKlasoru = 'sonuclar'; end
if nargin < 2, sekilKlasoru = 'sekiller'; end
if nargin < 3, telemetriCsv = ''; end
if nargin < 4, secim = []; end          % ör. [4 4 5]: C bölümünde kullanılacak entegre dağılımı
if ~exist(sonucKlasoru, 'dir'), mkdir(sonucKlasoru); end
if ~exist(sekilKlasoru, 'dir'), mkdir(sekilKlasoru); end
set(groot, 'DefaultAxesFontName', 'Times New Roman', 'DefaultTextFontName', 'Times New Roman', ...
    'DefaultAxesFontSize', 10, 'DefaultLineLineWidth', 1.2);
tBas = tic;
kok = fileparts(mfilename('fullpath'));
P = paketParametreleri(fullfile(kok, 'p26a_ocv_r0.csv'), fullfile(kok, 'tran2021_nmc_2rc.csv'));
prof = gorevCevrimi();
fprintf('EKF modeli: R0 = %.3f mΩ, R1 = %.3f mΩ (τ1 = %.0f s), R2 = %.3f mΩ (τ2 = %.1f s)\n', ...
    1e3 * P.M.R0, 1e3 * P.M.R1, P.M.tau1, 1e3 * P.M.R2, P.M.tau2);

%% ---------------------------------------------------------------- A: SoC kestirimi (sentetik)
sens = struct('kazanc', 0.005, 'ofset', 0.10, 'vOfset', 0.003, 'vGurultu', 0.002);   % varsayım: akım +%0,5 ve +0,1 A; gerilim +3 mV ± 2 mV
opt = struct('qs', 2e-6, 'qv', 2e-4, 'rv', 5e-3);
senaryolar = { ...
    'K1 Nominal',              55, 55, 'ocv'; ...
    'K2 Başlangıç hatası',     55, 55, 0.80; ...
    'K3 Kapasite hatası',      29, 55, 'ocv'};
profiller = {'gorev', 'rolanti'};
AT = table(); iz = struct();
rng(2026);
for p = 1:numel(profiller)
    for s = 1:size(senaryolar, 1)
        ad = senaryolar{s, 1}; Qg = senaryolar{s, 2}; Qm = senaryolar{s, 3}; bas = senaryolar{s, 4};
        I = profilUret(profiller{p}, Qg, prof);
        [Vt, socG, I] = blokGercek(P, Qg, 1.0, I, 1);
        [Im, Vm] = sensor(I, Vt, sens);
        dt = ones(size(I));
        if ischar(bas), s0 = ocvdenSoC(P, Vm(1)); else, s0 = bas; end
        y = struct();
        y.cc = coulomb(Im, dt, Qm, s0);
        y.ccocv = coulombOCV(Im, Vm, dt, Qm, ocvdenSoC(P, Vm(1)), P);
        y.ekf = ekf(Vm, Im, dt, Qm, P.M, P, s0, [0.04 1e-6 1e-6], opt, false);
        y.ekfq = ekf(Vm, Im, dt, Qm, P.M, P, s0, [0.04 1e-6 1e-6], opt, true);
        ynt = {'cc', 'Coulomb sayımı'; 'ccocv', 'Coulomb + OCV düzeltmesi'; 'ekf', 'EKF'; 'ekfq', 'EKF + kapasite güncellemesi'};
        gec = 1200;   % ilk 20 dakika (yakınsama) hariç
        son = round(0.6 * numel(I));   % kaydın son %40'ı (ilk dinlenmiş OCV noktasından sonrası)
        for k = 1:size(ynt, 1)
            e = 100 * (y.(ynt{k, 1})(:) - socG(:));
            AT = [AT; table(string(profiller{p}), string(ad), string(ynt{k, 2}), sqrt(mean(e(gec:end).^2)), ...
                max(abs(e(gec:end))), sqrt(mean(e(son:end).^2)), e(end), 'VariableNames', {'Profil', 'Senaryo', 'Yontem', ...
                'RMSE_yuzde', 'MaksHata_yuzde', 'RMSE_son40_yuzde', 'SonHata_yuzde'})]; %#ok<AGROW>
        end
        iz.(profiller{p}){s} = struct('socG', socG, 'y', y, 'I', I, 'Vt', Vt, 'Vm', Vm, 'ad', ad);
    end
end
yaz(fullfile(sonucKlasoru, 'A_sentetik_ozet.csv'), AT); disp(AT);

%% ---------------------------------------------------------------- A2: EKF'nin 26.10.2026 kaydına uygulanması
GT = table(); gercek = struct();
if ~isempty(telemetriCsv) && exist(telemetriCsv, 'file')
    d = readtable(telemetriCsv, 'VariableNamingRule', 'preserve');
    hucre = d{:, compose('cell_%d_mV', 1:13)} / 1000;
    Vm = mean(hucre, 2); Im = -d.current_A;              % deşarj pozitif
    t = (d.ts_ms - d.ts_ms(1)) / 1000; dt = [diff(t); median(diff(t))];
    Ah = [0; cumsum(Im(1:end-1) .* diff(t)) / 3600];
    s0 = ocvdenSoC(P, Vm(1) + P.M.R0 * Im(1));
    for Qm = [55 29]
        [sE, Vh, inov] = ekf(Vm, Im, dt, Qm, P.M, P, s0, [0.04 1e-6 1e-6], opt, false);
        sC = coulomb(Im, dt, Qm, s0);
        dS = sE(1) - sE(end);
        GT = [GT; table(Qm, Ah(end), 100 * sE(1), 100 * sE(end), 100 * sC(end), Ah(end) / dS, 1e3 * sqrt(mean(inov(60:end).^2)), ...
            'VariableNames', {'Q_model_Ah', 'DesarjYuku_Ah', 'EKF_bas_yuzde', 'EKF_son_yuzde', 'Coulomb_son_yuzde', ...
            'EKF_ima_kapasite_Ah', 'Inovasyon_RMS_mV'})]; %#ok<AGROW>
        gercek.(sprintf('Q%d', Qm)) = struct('s', sE, 'Vh', Vh, 'sC', sC);
    end
    gercek.t = t; gercek.Vm = Vm; gercek.Im = Im; gercek.Ah = Ah; gercek.bms = d.soc_pct;
    yaz(fullfile(sonucKlasoru, 'A_gercek_ozet.csv'), GT); disp(GT);
end

%% ---------------------------------------------------------------- B: kapasite kestiriminin belirsizliği
% Q = ΔAh / (SoC1 − SoC2); SoC'ler dinlenmiş OCV'den: σ_SoC = σ_V / (dOCV/dSoC). σ_V = 5 mV/√3 (±5 mV düzgün dağılım,
% iki ölçüm bağımsız varsayılır, kötümser). Ah sayımı: akım ofseti 0,10 A (mevcut BMS düzeyi) ya da 0,02 A
% (kalibre edilmiş BQ76952 kulon sayacı varsayımı), 3,2 A'lik rölanti deşarjında (ofsetin bağıl etkisi en büyük).
sg = linspace(0.05, 1, 96)'; egim = gradient(P.fOCV(sg), sg);
sigV = 0.005 / sqrt(3);
BT = table();
for ofs = [0.10 0.02]
    for ust = [1.0 0.9]
        for dSoC = [0.2 0.4 0.6 0.8]
            alt = ust - dSoC;
            if alt < 0.05, continue; end
            s1 = sigV / interp1(sg, egim, ust - 0.02); s2 = sigV / interp1(sg, egim, alt);
            sigSoC = hypot(s1, s2);
            Qn = 55; dAh = dSoC * Qn; sigAh = ofs * (dAh / 3.2);
            rel = hypot(sigSoC / dSoC, sigAh / dAh);
            BT = [BT; table(ofs, 100 * ust, 100 * alt, 100 * dSoC, 100 * sigSoC, 100 * sigAh / dAh, 100 * rel, ...
                'VariableNames', {'AkimOfseti_A', 'UstSoC', 'AltSoC', 'DeltaSoC', 'sigmaSoC_yuzde', 'sigmaAh_bagil_yuzde', ...
                'sigmaQ_bagil_yuzde'})]; %#ok<AGROW>
        end
    end
end
yaz(fullfile(sonucKlasoru, 'B_kapasite_belirsizlik.csv'), BT); disp(BT);

%% ---------------------------------------------------------------- D: alt yığın dağılımı ve uyarlanmış kural
Iort = 20;
dagilimlar = {[5 4 4], [4 4 5], [3 4 6], [3 5 5], [6 4 3]};
kurallar = {'temel', 'uyarlanmis'};
yFly = yontem('Blok ↔ yığın (ideal), 2 A, %92', 'yigin', 2, 0.92);
yYok = yontem('Dengelemesiz', 'yok', 0, 1);
DS2 = table();
for konum = 1:P.N
    pk = P; pk.Q(konum) = 55 * 0.95; pk.soc0 = ones(P.N, 1);
    r0 = calistir(pk, yYok, {{'desarj', Inf}}, Iort, 1);
    r1 = calistir(pk, yFly, {{'desarj', Inf}}, Iort, 1);
    DS2 = [DS2; table(konum, "Dengelemesiz", "-", r0.Ah, r0.Ekayip); table(konum, "İdeal yığın", "-", r1.Ah, r1.Ekayip)]; %#ok<AGROW>
    for g = 1:numel(dagilimlar)
        for kk = 1:numel(kurallar)
            Y = yontem('alt yığın', 'altyigin', 2, 0.92); Y.dagilim = dagilimlar{g}; Y.kural = kurallar{kk};
            r = calistir(pk, Y, {{'desarj', Inf}}, Iort, 1);
            DS2 = [DS2; table(konum, string(strjoin(string(dagilimlar{g}), '+')), string(kurallar{kk}), r.Ah, r.Ekayip)]; %#ok<AGROW>
        end
    end
end
DS2.Properties.VariableNames = {'ZayifBlok', 'Dagilim', 'Kural', 'Kapasite_Ah', 'Kayip_Wh'};
yaz(fullfile(sonucKlasoru, 'D_dagilim_S2.csv'), DS2);

nMC = 100; rng(7); Qmat = 55 * (1 + 0.03 * randn(P.N, nMC));
rng(8); Hmat = randn(P.N, nMC);                         % C için birim SoC hatası çekilişleri
MCd = struct('yok', zeros(nMC, 1), 'ideal', zeros(nMC, 1), 'alt', zeros(nMC, numel(dagilimlar), numel(kurallar)));
for m = 1:nMC
    pk = P; pk.Q = Qmat(:, m); pk.soc0 = ones(P.N, 1);
    MCd.yok(m) = calistir(pk, yYok, {{'desarj', Inf}}, Iort, 2).Ah;
    MCd.ideal(m) = calistir(pk, yFly, {{'desarj', Inf}}, Iort, 2).Ah;
    for g = 1:numel(dagilimlar)
        for kk = 1:numel(kurallar)
            Y = yontem('alt yığın', 'altyigin', 2, 0.92); Y.dagilim = dagilimlar{g}; Y.kural = kurallar{kk};
            MCd.alt(m, g, kk) = calistir(pk, Y, {{'desarj', Inf}}, Iort, 2).Ah;
        end
    end
end
DMC = table();
kaz = @(x) 100 * (x ./ MCd.yok - 1);
DMC = [DMC; table("İdeal yığın", "-", mean(MCd.ideal), mean(kaz(MCd.ideal)), prctile(kaz(MCd.ideal), 5), prctile(kaz(MCd.ideal), 95))];
for g = 1:numel(dagilimlar)
    for kk = 1:numel(kurallar)
        x = MCd.alt(:, g, kk);
        DMC = [DMC; table(string(strjoin(string(dagilimlar{g}), '+')), string(kurallar{kk}), mean(x), mean(kaz(x)), ...
            prctile(kaz(x), 5), prctile(kaz(x), 95))]; %#ok<AGROW>
    end
end
DMC.Properties.VariableNames = {'Dagilim', 'Kural', 'OrtKapasite_Ah', 'OrtKazanc_yuzde', 'Kazanc_P5', 'Kazanc_P95'};
yaz(fullfile(sonucKlasoru, 'D_dagilim_MC.csv'), DMC); disp(DMC);
% seçilen düzen: argümanla verilmediyse MC ortalama kazancı en yüksek olan
if isempty(secim)
    [~, iEn] = max(DMC.OrtKazanc_yuzde(2:end)); iEn = iEn + 1;
    dagAd = cellfun(@(v) char(strjoin(string(v), '+')), dagilimlar, 'UniformOutput', false);
    enDag = dagilimlar{find(strcmp(dagAd, char(DMC.Dagilim(iEn))), 1)};
    enKural = char(DMC.Kural(iEn));
else
    enDag = secim; enKural = 'uyarlanmis';
end
fprintf('Seçilen düzen: %s, kural %s\n', strjoin(string(enDag), '+'), enKural);

%% ---------------------------------------------------------------- E: anahtar matrisi alternatifi (EMB1428Q + EMB1499Q)
yM = {yontem('Anahtar matrisi, 2 A, %90', 'matris', 2, 0.90), yontem('Anahtar matrisi, 4 A, %90', 'matris', 4, 0.90)};
ET = table();
for j = 1:numel(yM)
    s2 = zeros(P.N, 1); k2 = s2;
    for konum = 1:P.N
        pk = P; pk.Q(konum) = 55 * 0.95; pk.soc0 = ones(P.N, 1);
        r = calistir(pk, yM{j}, {{'desarj', Inf}}, Iort, 1); s2(konum) = r.Ah; k2(konum) = r.Ekayip;
    end
    x = zeros(nMC, 1); kx = x;
    for m = 1:nMC
        pk = P; pk.Q = Qmat(:, m); pk.soc0 = ones(P.N, 1);
        r = calistir(pk, yM{j}, {{'desarj', Inf}}, Iort, 2); x(m) = r.Ah; kx(m) = r.Ekayip;
    end
    ET = [ET; table(string(yM{j}.ad), min(s2), mean(s2), mean(k2), mean(kaz(x)), prctile(kaz(x), 5), mean(kx), ...
        'VariableNames', {'Yapi', 'S2_min_Ah', 'S2_ort_Ah', 'S2_kayip_Wh', 'MC_OrtKazanc_yuzde', 'MC_Kazanc_P5', 'MC_kayip_Wh'})]; %#ok<AGROW>
end
yaz(fullfile(sonucKlasoru, 'E_matris.csv'), ET); disp(ET);

%% ---------------------------------------------------------------- C: SoC kestirim hatasının dengelemeye etkisi
% socHata: blok başına kalıcı (sistematik) kestirim sapması, σ·N(0,1). Üçüncü yapı: denetleyicinin ölü bandı ve
% açma eşiği kestirim belirsizliğine göre genişletilir (olu = 2σ, açma = 2σ, kapama = 1,5σ).
sigE = [0 0.01 0.02 0.03 0.05];
yAlt = yontem('alt yığın', 'altyigin', 2, 0.92); yAlt.dagilim = enDag; yAlt.kural = enKural;
yC = {yFly, yAlt, yAlt};
dzAd = "(" + strjoin(string(enDag), '+') + ", uyarlanmış kural)";
yCad = ["İdeal yığın", "Seçilen düzen " + dzAd, "Seçilen düzen, ölü bant 2σ"];
CT = table(); Cmat = zeros(nMC, numel(sigE), numel(yC)); Ckay = Cmat;
for m = 1:nMC
    for a = 1:numel(sigE)
        pk = P; pk.Q = Qmat(:, m); pk.soc0 = ones(P.N, 1); pk.socHata = sigE(a) * Hmat(:, m);
        for j = 1:numel(yC)
            pj = pk;
            if j == 3
                pj.olu = max(P.olu, 2 * sigE(a)); pj.esikAc = max(P.esikAc, 2 * sigE(a)); pj.esikKapa = max(P.esikKapa, 1.5 * sigE(a));
            end
            r = calistir(pj, yC{j}, {{'desarj', Inf}}, Iort, 2);
            Cmat(m, a, j) = r.Ah; Ckay(m, a, j) = r.Ekayip;
        end
    end
end
for j = 1:numel(yC)
    for a = 1:numel(sigE)
        x = Cmat(:, a, j);
        CT = [CT; table(yCad(j), 100 * sigE(a), mean(x), mean(kaz(x)), prctile(kaz(x), 5), mean(Ckay(:, a, j)), ...
            'VariableNames', {'Yapi', 'SoCHatasi_sigma_yuzde', 'OrtKapasite_Ah', 'OrtKazanc_yuzde', 'Kazanc_P5', 'OrtKayip_Wh'})]; %#ok<AGROW>
    end
end
yaz(fullfile(sonucKlasoru, 'C_soc_hatasi.csv'), CT); disp(CT);

save(fullfile(sonucKlasoru, 'benzetim_r4.mat'), 'P', 'AT', 'GT', 'BT', 'DS2', 'DMC', 'CT', 'ET', 'MCd', 'Cmat', 'sigE', ...
    'dagilimlar', 'kurallar', 'enDag', 'enKural', 'iz', 'gercek', 'sens', 'opt');

%% ---------------------------------------------------------------- şekiller
sekilSentetik(iz, sekilKlasoru);
if ~isempty(fieldnames(gercek)), sekilGercek(gercek, GT, sekilKlasoru); end
sekilSoH(sg, egim, BT, sekilKlasoru);
sekilDagilim(DS2, DMC, dagilimlar, sekilKlasoru);
sekilSoCHatasi(CT, yCad, sekilKlasoru);
fprintf('Toplam süre: %.1f s\n', toc(tBas));
end

%% ======================================================================== model ve parametreler
function P = paketParametreleri(csvYolu, tranYolu)
d = readtable(csvYolu);
P.N = 13; P.Np = 22;
P.socTab = d.soc; P.ocv = d.ocv_V;
P.ocvHam = P.ocv;
P.ocv = P.ocv + max(0, (P.socTab - 0.9) / 0.1) * (4.20 - P.ocv(end));      % Rapor 3 ile aynı üst uç düzeltmesi
P.fOCV = griddedInterpolant(P.socTab, P.ocv, 'linear', 'nearest');
P.fSoC = griddedInterpolant(P.ocv, P.socTab, 'linear', 'nearest');
orta = d.soc >= 0.3 & d.soc <= 0.9;
P.R0hucre = mean(d.r0_ohm_23C(orta));
P.R0 = P.R0hucre / P.Np * ones(P.N, 1);
P.Rp = 0.6 * P.R0; P.tau = 40;                     % dengeleme benzetimi (Rapor 3 ile aynı 1RC)
t = readtable(tranYolu);
oranR0 = griddedInterpolant(t.soc, t.R0 / interp1(t.soc, t.R0, 0.5), 'linear', 'nearest');
P.fR0b = @(s) P.R0(1) * oranR0(s);                 % gerçek blok: R0'ın SoC'ye bağlılığı Tran (2021) biçiminde
P.fr1 = griddedInterpolant(t.soc, t.R1 ./ t.R0, 'linear', 'nearest');
P.ftau1 = griddedInterpolant(t.soc, t.R1 .* t.C1, 'linear', 'nearest');
P.fr2 = griddedInterpolant(t.soc, t.R2 ./ t.R0, 'linear', 'nearest');
P.ftau2 = griddedInterpolant(t.soc, t.R2 .* t.C2, 'linear', 'nearest');
o = t.soc >= 0.3 & t.soc <= 0.8;                   % EKF modeli: %30–80 ortalaması, sabit parametreler
P.M = struct('R0', P.R0(1), 'R1', mean(t.R1(o) ./ t.R0(o)) * P.R0(1), 'tau1', mean(t.R1(o) .* t.C1(o)), ...
    'R2', mean(t.R2(o) ./ t.R0(o)) * P.R0(1), 'tau2', mean(t.R2(o) .* t.C2(o)));
P.Q = 55 * ones(P.N, 1);
P.soc0 = ones(P.N, 1);
P.socHata = zeros(P.N, 1);
P.Vuvp = 2.95; P.Vovp = 4.22; P.Vcv = 54.6; P.Icc = 27.5; P.Icut = 2.75; P.uvpGecikme = 2;
P.Rbal = 39;
P.esikAc = 0.005; P.esikKapa = 0.002; P.olu = 0.001;
end

function prof = gorevCevrimi()
prof = [20 * ones(120, 1); 80 * ones(10, 1); 40 * ones(60, 1); 3.4 * ones(110, 1)];
end

function I = profilUret(tip, Q, prof)
% Akım profili (deşarj pozitif). Başta 10 dk dinlenme (blok dinlenmiş kabul edilir).
switch tip
    case 'gorev'      % %35 görev, 15 dk mola, %20 görev, 2 h dinlenme, kesime kadar görev
        Iort = mean(prof);
        g = @(ah) repmat(prof, ceil(ah / Iort * 3600 / numel(prof)), 1);
        I = [zeros(600, 1); g(0.35 * Q); zeros(900, 1); g(0.20 * Q); zeros(7200, 1); g(0.7 * Q)];
    case 'rolanti'    % ölçülen rölantiye benzer: 3,2 A ± 0,25 A, %40'ta 2 h dinlenme
        n1 = ceil(0.40 * Q / 3.2 * 3600); n2 = ceil(0.7 * Q / 3.2 * 3600);
        I = [zeros(600, 1); 3.2 + 0.25 * randn(n1, 1); zeros(7200, 1); 3.2 + 0.25 * randn(n2, 1)];
end
end

function [Vt, soc, I] = blokGercek(P, Q, soc0, I, dt)
% "Gerçek" blok: SoC'ye bağlı 2RC (Tran 2021 oranları). Blok 3,00 V'un altına inince ya da SoC < %3'te kesilir.
n = numel(I); Vt = zeros(n, 1); soc = zeros(n, 1); V1 = 0; V2 = 0; s = soc0; son = n;
for k = 1:n
    s_ = min(max(s, 0), 1);
    R0 = P.fR0b(s_); R1 = P.fr1(s_) * R0; t1 = P.ftau1(s_); R2 = P.fr2(s_) * R0; t2 = P.ftau2(s_);
    Vt(k) = P.fOCV(s_) - V1 - V2 - R0 * I(k);
    soc(k) = s;
    if (Vt(k) < 3.0 && I(k) > 0) || s < 0.03, son = k; break; end
    a1 = exp(-dt / t1); a2 = exp(-dt / t2);
    V1 = a1 * V1 + R1 * (1 - a1) * I(k); V2 = a2 * V2 + R2 * (1 - a2) * I(k);
    s = s - I(k) * dt / (3600 * Q);
end
Vt = Vt(1:son); soc = soc(1:son); I = I(1:son);
end

function [Im, Vm] = sensor(I, V, a)
Im = I * (1 + a.kazanc) + a.ofset;
Vm = round((V + a.vOfset + a.vGurultu * randn(size(V))) * 1000) / 1000;      % 1 mV çözünürlük
end

function s = ocvdenSoC(P, V)
s = min(max(P.fSoC(V), 0), 1);
end

function s = coulomb(Im, dt, Q, s0)
s = s0 - [0; cumsum(Im(1:end-1) .* dt(1:end-1))] / (3600 * Q);
end

function s = coulombOCV(Im, Vm, dt, Q, s0, P)
% Coulomb sayımı; akım 2 h boyunca 0,3 A'in altında kalırsa SoC dinlenmiş OCV'den yeniden kurulur [Lin 2017].
n = numel(Im); s = zeros(n, 1); x = s0; dinl = 0; kuruldu = false;
for k = 1:n
    if abs(Im(k)) < 0.3, dinl = dinl + dt(k); else, dinl = 0; kuruldu = false; end
    if dinl >= 7200 && ~kuruldu, x = ocvdenSoC(P, Vm(k)); kuruldu = true; end
    s(k) = x;
    x = x - Im(k) * dt(k) / (3600 * Q);
end
end

function [s, Vh, inov] = ekf(Vm, Im, dt, Q, M, P, s0, P0, opt, qGuncelle)
% Durum x = [SoC; V1; V2], ölçüm Vt = OCV(SoC) − V1 − V2 − R0·I. qGuncelle: 2 h dinlenmenin sonunda,
% bir önceki dinlenmiş OCV noktasına göre Q = ΔAh/ΔSoC_OCV (ΔSoC > %20 ise) ve SoC yeniden kurulur.
n = numel(Vm); s = zeros(n, 1); Vh = zeros(n, 1); inov = zeros(n, 1);
x = [s0; 0; 0]; Pc = diag(P0); Rn = opt.rv^2;
Qh = Q; dinl = 0; kuruldu = false; ah = 0;
nokta = [ocvdenSoC(P, Vm(1)), 0];               % [SoC_OCV, birikimli Ah] (başlangıç dinlenmiş)
for k = 1:n
    sk = min(max(x(1), 0.001), 0.999);
    ocv = P.fOCV(sk); h = 0.005;
    docv = (P.fOCV(min(sk + h, 1)) - P.fOCV(max(sk - h, 0))) / (min(sk + h, 1) - max(sk - h, 0));
    yhat = ocv - x(2) - x(3) - M.R0 * Im(k);
    H = [docv, -1, -1];
    S = H * Pc * H' + Rn; K = Pc * H' / S;
    inov(k) = Vm(k) - yhat;
    x = x + K * inov(k); Pc = (eye(3) - K * H) * Pc;
    x(1) = min(max(x(1), 0), 1);                 % SoC fiziksel aralıkta tutulur (OCV eğrisi uçlarda düzleşir)
    if qGuncelle
        if abs(Im(k)) < 0.3, dinl = dinl + dt(k); else, dinl = 0; kuruldu = false; end
        if dinl >= 7200 && ~kuruldu
            sOCV = ocvdenSoC(P, Vm(k));
            if nokta(1) - sOCV > 0.20, Qh = (ah - nokta(2)) / (nokta(1) - sOCV); end
            x(1) = sOCV; Pc(1, 1) = 1e-4; nokta = [sOCV, ah]; kuruldu = true;
        end
    end
    s(k) = x(1); Vh(k) = yhat;
    a1 = exp(-dt(k) / M.tau1); a2 = exp(-dt(k) / M.tau2);
    x = [x(1) - Im(k) * dt(k) / (3600 * Qh); a1 * x(2) + M.R1 * (1 - a1) * Im(k); a2 * x(3) + M.R2 * (1 - a2) * Im(k)];
    A = diag([1 a1 a2]);
    Pc = A * Pc * A' + diag([opt.qs^2 * dt(k), opt.qv^2, opt.qv^2]);
    ah = ah + Im(k) * dt(k) / 3600;
end
end

%% ======================================================================== dengeleme modeli (Rapor 3 ile aynı; SoC hatası ve alt yığın seçenekleri eklendi)
function y = yontem(ad, tip, I, eta, G)
if nargin < 5, G = NaN; end
y = struct('ad', ad, 'tip', tip, 'I', I, 'eta', eta, 'G', G, 'dagilim', [5 4 4], 'kural', 'temel');
end

function R = calistir(P, Y, adimlar, prof, dt)
N = P.N; soc = P.soc0(:); Vp = zeros(N, 1); a = exp(-dt / P.tau);
durum = struct('aktif', false, 'kanal', zeros(N, 1));
Ekayip = 0; Pmaks = 0; t = 0; Ah = 0; Wh = 0;
for s = 1:numel(adimlar)
    kip = adimlar{s}{1}; sure = adimlar{s}{2};
    tAdim = 0; uvpSay = 0; AhAdim = 0; WhAdim = 0; bitti = false;
    while ~bitti
        ocv = P.fOCV(min(max(soc, 0), 1));
        Vt0 = ocv - Vp;
        IL = prof(mod(floor(tAdim) , numel(prof)) + 1);
        [Ib, Pk, durum] = dengele(Y, soc + P.socHata, Vt0 - P.R0 * IL, P, durum, kip, IL);
        I = IL + Ib;
        Vt = Vt0 - P.R0 .* I;
        soc = soc - I * dt ./ (3600 * P.Q);
        Vp = a * Vp + P.Rp .* (1 - a) .* I;
        Ekayip = Ekayip + Pk * dt / 3600; Pmaks = max(Pmaks, Pk);
        AhAdim = AhAdim + IL * dt / 3600; WhAdim = WhAdim + IL * sum(Vt) * dt / 3600;
        t = t + dt; tAdim = tAdim + dt;
        if min(Vt) < P.Vuvp, uvpSay = uvpSay + dt; else, uvpSay = 0; end
        bitti = uvpSay >= P.uvpGecikme || tAdim >= min(sure, 8 * 3600);
    end
    Ah = AhAdim; Wh = WhAdim;
end
R = struct('Ah', Ah, 'Wh', Wh, 'Ekayip', Ekayip, 'Pmaks', Pmaks, 'socSon', soc);
end

function [Ib, Pk, d] = dengele(Y, soc, Vt, P, d, kip, IL) %#ok<INUSD>
N = P.N; Ib = zeros(N, 1); Pk = 0;
if strcmp(Y.tip, 'yok'), return; end
dS = max(soc) - min(soc);
if d.aktif && dS < P.esikKapa, d.aktif = false; elseif ~d.aktif && dS > P.esikAc, d.aktif = true; end
if ~d.aktif, return; end
w = P.Q / sum(P.Q); m = sum(w .* soc); e = soc - m;
switch Y.tip
    case 'yigin'
        Vy = sum(Vt); esik = max(P.olu, 0.5 * max(abs(e)));
        for i = 1:N
            if e(i) >= esik
                Pin = Vt(i) * Y.I; Ib(i) = Ib(i) + Y.I; Ib = Ib - Y.eta * Pin / Vy; Pk = Pk + (1 - Y.eta) * Pin;
            elseif e(i) <= -esik
                Pout = Vt(i) * Y.I; Ib(i) = Ib(i) - Y.I; Ib = Ib + Pout / (Y.eta * Vy); Pk = Pk + (1 / Y.eta - 1) * Pout;
            end
        end
    case 'altyigin'
        % LTC3300-1 düzeni: Y.dagilim entegre başına blok sayıları (her biri 3–6). Her kanalın ikincil sargısı kendi
        % entegresinin alt ucundan yukarı en çok 12 bloğu kapsar. Y.kural:
        %   'temel'      : Rapor 3 kuralı (yalnız sapması en büyük sapmanın en az yarısı olan bloklar sürülür)
        %   'uyarlanmis' : ek olarak, alt yığınında açığı olan bir blok bulunan ve ortalamanın üzerindeki bloklar da
        %                  alt yığınlarına boşaltılır; böylece alt entegrelerdeki fazla enerji yukarıya taşınır.
        dg = Y.dagilim; bas = zeros(N, 1); b = 1;
        for g = 1:numel(dg), bas(b:b + dg(g) - 1) = b; b = b + dg(g); end
        esik = max(P.olu, 0.5 * max(abs(e)));
        for i = 1:N
            Y_ = bas(i):min(bas(i) + 11, N); Vy = sum(Vt(Y_));
            surBos = e(i) >= esik;
            if strcmp(Y.kural, 'uyarlanmis') && ~surBos && e(i) > P.olu
                surBos = min(e(Y_)) <= -esik && mean(e(Y_)) < e(i);
            end
            if surBos
                Pin = Vt(i) * Y.I; Ib(i) = Ib(i) + Y.I; Ib(Y_) = Ib(Y_) - Y.eta * Pin / Vy; Pk = Pk + (1 - Y.eta) * Pin;
            elseif e(i) <= -esik
                Pout = Vt(i) * Y.I; Ib(i) = Ib(i) - Y.I; Ib(Y_) = Ib(Y_) + Pout / (Y.eta * Vy); Pk = Pk + (1 / Y.eta - 1) * Pout;
            end
        end
    case 'matris'
        % TI EMB1428Q + EMB1499Q düzeni: her yarım yığında (1–7, 8–13) tek çift yönlü forward dönüştürücü; anahtar matrisi
        % o anda yalnız sapması en büyük bloğu seçer, enerji seçilen blok ile tüm yığın arasında aktarılır.
        Vy = sum(Vt);
        gruplar = {1:min(7, N), 8:N};
        for g = 1:numel(gruplar)
            G = gruplar{g};
            if isempty(G), continue; end
            [emax, k] = max(abs(e(G))); i = G(k);
            if emax < P.olu, continue; end
            if e(i) > 0
                Pin = Vt(i) * Y.I; Ib(i) = Ib(i) + Y.I; Ib = Ib - Y.eta * Pin / Vy; Pk = Pk + (1 - Y.eta) * Pin;
            else
                Pout = Vt(i) * Y.I; Ib(i) = Ib(i) - Y.I; Ib = Ib + Pout / (Y.eta * Vy); Pk = Pk + (1 / Y.eta - 1) * Pout;
            end
        end
end
end

function yaz(yol, T)
writetable(T, yol, 'Encoding', 'UTF-8');
end

%% ======================================================================== şekiller
function kaydet(fig, klasor, ad)
drawnow;
for ax = findall(fig, 'Type', 'axes')'
    for E_ = [ax.XAxis(:); ax.YAxis(:)]'
        E_.TickLabels = strrep(E_.TickLabels, '.', ',');
    end
end
exportgraphics(fig, fullfile(klasor, [ad '.png']), 'Resolution', 300);
close(fig);
end

function sekilSentetik(iz, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 11], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
stil = {'cc', 'Coulomb sayımı', '--', [0.85 0.33 0.10]; 'ccocv', 'Coulomb + OCV düzeltmesi', '-.', [0.47 0.67 0.19]; ...
        'ekf', 'EKF', '-', [0 0.45 0.74]; 'ekfq', 'EKF + kapasite güncellemesi', '-', [0.49 0.18 0.56]};
duzen = {'gorev', 3, '(a) Kapasite hatası: gerçek 29 Ah, model 55 Ah', [-10 45]; ...
         'gorev', 2, '(b) Başlangıç hatası: kestirim %80, gerçek %100', [-25 15]};
for p = 1:2
    z = iz.(duzen{p, 1}){duzen{p, 2}}; t = (0:numel(z.socG) - 1) / 3600;
    subplot(2, 2, p); hold on; grid on;
    plot(t, 100 * z.socG, 'k-', 'LineWidth', 2.2, 'DisplayName', 'Gerçek SoC');
    for k = 1:size(stil, 1)
        plot(t, 100 * z.y.(stil{k, 1}), stil{k, 3}, 'Color', stil{k, 4}, 'DisplayName', stil{k, 2});
    end
    xlabel('Süre (h)'); ylabel('SoC (%)'); title(duzen{p, 3}, 'FontWeight', 'normal', 'FontSize', 8.5);
    ylim([0 105]); if p == 2, legend('Location', 'northeast', 'FontSize', 7); end
    subplot(2, 2, p + 2); hold on; grid on;
    for k = 1:size(stil, 1)
        plot(t, 100 * (z.y.(stil{k, 1}) - z.socG), stil{k, 3}, 'Color', stil{k, 4});
    end
    yline(3, 'k:'); yline(-3, 'k:');
    xlabel('Süre (h)'); ylabel('Kestirim hatası (%)');
    title(sprintf('(%s) Kestirim hatası, kesikli çizgiler ±%%3', char('a' + p + 1)), 'FontWeight', 'normal', 'FontSize', 8.5);
    ylim(duzen{p, 4});
end
kaydet(fig, klasor, 'sekil_r4_soc_sentetik');
end

function sekilGercek(g, GT, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 6.5], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
th = g.t / 3600;
subplot(1, 2, 1); hold on; grid on;
plot(g.Ah, g.bms, 'k:', 'LineWidth', 1.6, 'DisplayName', 'Mevcut BMS (55 Ah ayarı)');
plot(g.Ah, 100 * g.Q55.sC, '--', 'Color', [0.85 0.33 0.10], 'DisplayName', 'Coulomb, Q = 55 Ah');
plot(g.Ah, 100 * g.Q55.s, '-', 'Color', [0 0.45 0.74], 'DisplayName', 'EKF, Q = 55 Ah');
plot(g.Ah, 100 * g.Q29.s, '-', 'Color', [0.49 0.18 0.56], 'DisplayName', 'EKF, Q = 29 Ah');
xlabel('Deşarj edilen yük (Ah)'); ylabel('SoC (%)'); title('(a) SoC kestirimleri', 'FontWeight', 'normal');
legend('Location', 'southwest', 'FontSize', 7);
subplot(1, 2, 2); hold on; grid on;
plot(th, g.Vm, 'k-', 'DisplayName', 'Ölçülen (blok ortalaması)');
plot(th, g.Q29.Vh, '--', 'Color', [0.49 0.18 0.56], 'DisplayName', 'EKF modeli, Q = 29 Ah');
xlabel('Süre (h)'); ylabel('Blok gerilimi (V)'); title('(b) Ölçülen ve kestirilen gerilim', 'FontWeight', 'normal');
legend('Location', 'southwest', 'FontSize', 7);
kaydet(fig, klasor, 'sekil_r4_soc_gercek');
end

function sekilSoH(sg, egim, BT, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 6.2], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
subplot(1, 2, 1); grid on; hold on;
plot(100 * sg, 1e3 * egim / 100, 'k-');
xlabel('SoC (%)'); ylabel('OCV eğimi (mV / %SoC)'); title('(a) Blok OCV eğimi', 'FontWeight', 'normal');
yline(5 / sqrt(3), 'k:', '\sigma_V = 2,9 mV', 'FontName', 'Times New Roman', 'LabelHorizontalAlignment', 'right');
ylim([0 30]);
subplot(1, 2, 2); grid on; hold on;
stl = {'-o', '--s'};
for j = 1:2
    ofs = [0.10 0.02]; b = BT(BT.UstSoC == 100 & abs(BT.AkimOfseti_A - ofs(j)) < 1e-9, :);
    plot(b.DeltaSoC, b.sigmaQ_bagil_yuzde, stl{j}, 'DisplayName', ['akım ofseti ' strrep(sprintf('%.2f', ofs(j)), '.', ',') ' A']);
end
xlabel('İki OCV noktası arasındaki \DeltaSoC (%)'); ylabel('\sigma_Q / Q (%)');
title('(b) Kapasite kestiriminin belirsizliği', 'FontWeight', 'normal'); legend('FontSize', 8);
kaydet(fig, klasor, 'sekil_r4_soh_belirsizlik');
end

function sekilDagilim(DS2, DMC, dagilimlar, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 7], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
subplot(1, 2, 1); hold on; grid on;
x0 = DS2(DS2.Dagilim == "Dengelemesiz", :);
x = DS2(DS2.Dagilim == "İdeal yığın", :); plot(x.ZayifBlok, x.Kapasite_Ah, 'k-', 'LineWidth', 2, 'DisplayName', 'İdeal yığın');
text(1.3, 49.75, ['Dengelemesiz: ' strrep(sprintf('%.1f', mean(x0.Kapasite_Ah)), '.', ',') ' Ah (tüm konumlar)'], ...
    'FontName', 'Times New Roman', 'FontSize', 8);
renk = lines(numel(dagilimlar));
for g = [1 3]
    ad = strjoin(string(dagilimlar{g}), '+');
    x = DS2(DS2.Dagilim == ad & DS2.Kural == "temel", :);
    plot(x.ZayifBlok, x.Kapasite_Ah, '--', 'Color', renk(g, :), 'DisplayName', ad + ", temel kural");
    x = DS2(DS2.Dagilim == ad & DS2.Kural == "uyarlanmis", :);
    plot(x.ZayifBlok, x.Kapasite_Ah, '-o', 'Color', renk(g, :), 'MarkerSize', 3, 'DisplayName', ad + ", uyarlanmış kural");
end
xlabel('%5 zayıf bloğun konumu'); ylabel('Kullanılabilir kapasite (Ah)'); xlim([1 13]); xticks(1:13);
ylim([49.65 50.8]); set(gca, 'XTickLabelRotation', 0);
title('(a) Zayıf bloğun konumuna göre', 'FontWeight', 'normal'); legend('Location', 'west', 'FontSize', 6.5);
subplot(1, 2, 2); hold on; grid on;
ad = DMC.Dagilim + " " + DMC.Kural; ad(1) = "İdeal yığın";
ad = strrep(strrep(ad, "uyarlanmis", "U"), "temel", "T");
b = barh(DMC.OrtKazanc_yuzde, 'FaceColor', [0.55 0.65 0.8]);
errorbar(DMC.OrtKazanc_yuzde, 1:height(DMC), DMC.OrtKazanc_yuzde - DMC.Kazanc_P5, DMC.Kazanc_P95 - DMC.OrtKazanc_yuzde, ...
    'horizontal', 'k.', 'LineWidth', 0.8); %#ok<NASGU>
yticks(1:height(DMC)); yticklabels(ad); set(gca, 'YDir', 'reverse', 'FontSize', 7.5);
xlabel('Ortalama kapasite kazancı (%), çizgi: %5–95'); title('(b) 100 rastgele paket, \sigma = %3', 'FontWeight', 'normal', 'FontSize', 9);
kaydet(fig, klasor, 'sekil_r4_altyigin_dagilim');
end

function sekilSoCHatasi(CT, yCad, klasor)
fig = figure('Units', 'centimeters', 'Position', [2 2 12 6.5], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
hold on; grid on;
for j = 1:numel(yCad)
    x = CT(CT.Yapi == yCad(j), :);
    plot(x.SoCHatasi_sigma_yuzde, x.OrtKazanc_yuzde, '-o', 'DisplayName', yCad(j) + " ortalama");
    plot(x.SoCHatasi_sigma_yuzde, x.Kazanc_P5, ':', 'HandleVisibility', 'off');
end
xline(3, 'k--', 'hedef \leq %3', 'FontName', 'Times New Roman');
xlabel('Blok başına SoC kestirim hatası, \sigma (%)'); ylabel('Kapasite kazancı (%)');
legend('Location', 'southwest', 'FontSize', 7.5);
kaydet(fig, klasor, 'sekil_r4_soc_hatasi_dengeleme');
end
