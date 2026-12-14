function ltspice_sekiller(klasor, sekilKlasoru)
% LTSPICE_SEKILLER  LTC3300-1 kanal benzetimlerinin (ltc3300_kanal.py) şekilleri.
%   klasor: snubber_tarama.json, tasarim_kosulari.json, tasarim_kosulari_s33.json ve *_dalga.csv dosyalarının klasörü
if ~exist(sekilKlasoru, 'dir'), mkdir(sekilKlasoru); end
set(groot, 'DefaultAxesFontName', 'Times New Roman', 'DefaultTextFontName', 'Times New Roman', ...
    'DefaultAxesFontSize', 10, 'DefaultLineLineWidth', 1.1);
sn = oku(fullfile(klasor, 'snubber_tarama.json'));
t1 = oku(fullfile(klasor, 'tasarim_kosulari.json'));

%% şekil 1: seçilen tasarımın dalga biçimleri (S = 12, 3,7 V, 33 Ω + 470 pF)
fig = figure('Units', 'centimeters', 'Position', [2 2 16 10.5], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
kos = {'d_S12_sn33', '(a) Deşarj (blok → yığın): sargı akımları', '(b) Deşarj: savak gerilimleri'; ...
       's33_c_S12_V37', '(c) Şarj (yığın → blok): sargı akımları', '(d) Şarj: savak gerilimleri'};
for r = 1:2
    d = readtable(fullfile(klasor, [kos{r, 1} '_dalga.csv']));
    subplot(2, 2, 2 * r - 1); hold on; grid on;
    plot(d.t_us, d.I_L1, 'k-', 'DisplayName', 'birincil, i_{L1}');
    plot(d.t_us, d.I_L2, '-', 'Color', [0 0.45 0.74], 'DisplayName', 'ikincil, i_{L2}');
    xlabel('Süre (µs)'); ylabel('Akım (A)'); title(kos{r, 2}, 'FontWeight', 'normal', 'FontSize', 9);
    xlim([0 20]); legend('Location', 'northeast', 'FontSize', 7);
    subplot(2, 2, 2 * r); hold on; grid on;
    plot(d.t_us, d.V_dP, 'k-', 'DisplayName', 'birincil FET, v_{DS,P}');
    plot(d.t_us, d.V_dS, '-', 'Color', [0.85 0.33 0.10], 'DisplayName', 'ikincil FET, v_{DS,S}');
    yline(100, 'k--', '100 V anma', 'FontName', 'Times New Roman', 'FontSize', 8, 'LabelHorizontalAlignment', 'left', ...
        'HandleVisibility', 'off');
    xlabel('Süre (µs)'); ylabel('Gerilim (V)'); title(kos{r, 3}, 'FontWeight', 'normal', 'FontSize', 9);
    xlim([0 20]); ylim([-5 110]); legend('Location', 'east', 'FontSize', 7);
end
kaydet(fig, sekilKlasoru, 'sekil_r4_flyback_dalga');

%% şekil 2: RC bastırıcı taraması (S = 12, 3,7 V, deşarj)
etiket = ["330 Ω / 100 pF", "100 Ω / 470 pF", "47 Ω / 1 nF", "22 Ω / 2,2 nF", "10 Ω / 4,7 nF"];
R = [330 100 47 22 10]; C = [100 470 1000 2200 4700];
fig = figure('Units', 'centimeters', 'Position', [2 2 16 6.8], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
for T = [2 1]
    v = zeros(numel(R), 3);
    for k = 1:numel(R)
        s = sn(strcmp({sn.ad}, sprintf('sn_T%d_R%d_C%d', T, R(k), C(k))));
        v(k, :) = [100 * s.eta, s.vds_p_max, s.vds_s_max];
    end
    V.(sprintf('T%d', T)) = v;
end
s33 = t1(strcmp({t1.ad}, 'd_S12_sn33'));
subplot(1, 2, 1); hold on; grid on;
plot(1:5, V.T2(:, 1), 'k-o', 'DisplayName', '1:2');
plot(1:5, V.T1(:, 1), '--s', 'Color', [0.5 0.5 0.5], 'DisplayName', '1:1');
plot(6, 100 * s33.eta, 'kp', 'MarkerFaceColor', 'k', 'MarkerSize', 9, 'DisplayName', '1:2, 33 Ω / 470 pF');
xticks(1:6); xticklabels([etiket "33 Ω / 470 pF"]); set(gca, 'XTickLabelRotation', 35, 'FontSize', 8);
ylabel('Aktarım verimi (%)'); title('(a) Verim', 'FontWeight', 'normal'); legend('Location', 'southwest', 'FontSize', 7);
xlim([0.5 6.5]); ylim([60 100]);
subplot(1, 2, 2); hold on; grid on;
plot(1:5, V.T2(:, 2), 'k-o', 'DisplayName', '1:2 birincil');
plot(1:5, V.T2(:, 3), '-^', 'Color', [0.85 0.33 0.10], 'DisplayName', '1:2 ikincil');
plot(1:5, V.T1(:, 2), '--s', 'Color', [0.5 0.5 0.5], 'DisplayName', '1:1 birincil');
plot(6, s33.vds_p_max, 'kp', 'MarkerFaceColor', 'k', 'MarkerSize', 9, 'HandleVisibility', 'off');
plot(6, s33.vds_s_max, 'p', 'Color', [0.85 0.33 0.10], 'MarkerFaceColor', [0.85 0.33 0.10], 'MarkerSize', 9, 'HandleVisibility', 'off');
yline(100, 'k--', '100 V', 'FontName', 'Times New Roman', 'FontSize', 8, 'HandleVisibility', 'off');
yline(80, 'k:', '80 V (%20 pay)', 'FontName', 'Times New Roman', 'FontSize', 8, 'HandleVisibility', 'off');
xticks(1:6); xticklabels([etiket "33 Ω / 470 pF"]); set(gca, 'XTickLabelRotation', 35, 'FontSize', 8);
ylabel('Tepe savak gerilimi (V)'); title('(b) FET tepe gerilimi', 'FontWeight', 'normal'); legend('Location', 'southwest', 'FontSize', 7);
xlim([0.5 6.5]); ylim([20 110]);
kaydet(fig, sekilKlasoru, 'sekil_r4_flyback_snubber');
end

function s = oku(yol)
s = jsondecode(fileread(yol));
if iscell(s), s = [s{:}]; end
end

function kaydet(fig, klasor, ad)
drawnow;
for ax = findall(fig, 'Type', 'axes')'
    for E_ = [ax.XAxis(:); ax.YAxis(:)]'
        if isa(E_, 'matlab.graphics.axis.decorator.NumericRuler')
            E_.TickLabels = strrep(E_.TickLabels, '.', ',');
        end
    end
end
exportgraphics(fig, fullfile(klasor, [ad '.png']), 'Resolution', 300);
close(fig);
end
