function sekil_soc_hatasi(sonucKlasoru, sekilKlasoru)
%SEKIL_SOC_HATASI  Rapor 4 Şekil "SoC kestirim hatası - dengeleme kazancı" çizimini C_soc_hatasi.csv'den yeniden üretir.
%   r4_benzetim.m'deki sekilSoCHatasi ile aynı veriyi kullanır; ortalama ve %5 dilimi aynı renkte çizilir,
%   dengelemesiz pakete karşılık gelen sıfır kazanç çizgisi lejanta girmez.
CT = readtable(fullfile(sonucKlasoru, 'C_soc_hatasi.csv'), 'TextType', 'string', 'VariableNamingRule', 'preserve');
yapilar = ["İdeal yığın", "Seçilen düzen (3+4+6, uyarlanmış kural)", "Seçilen düzen, ölü bant 2σ"];
renk = [0.00 0.45 0.74; 0.85 0.33 0.10; 0.47 0.67 0.19];
isaret = ["o", "s", "^"];
fig = figure('Units', 'centimeters', 'Position', [2 2 12 7], 'Color', 'w', 'Visible', 'off'); theme(fig, 'light');
hold on; grid on;
yline(0, 'k--', 'LineWidth', 0.8, 'HandleVisibility', 'off');
for j = 1:numel(yapilar)
    x = CT(CT.Yapi == yapilar(j), :);
    plot(x.SoCHatasi_sigma_yuzde, x.OrtKazanc_yuzde, '-', 'Marker', isaret(j), 'Color', renk(j, :), 'LineWidth', 1.3, ...
        'MarkerFaceColor', 'w', 'DisplayName', yapilar(j) + ": ortalama");
    plot(x.SoCHatasi_sigma_yuzde, x.Kazanc_P5, ':', 'Color', renk(j, :), 'LineWidth', 1.3, 'HandleVisibility', 'off');
end
xlabel('Bloklar arası SoC kestirim hatası, \sigma (%)'); ylabel('Kapasite kazancı (%)');
xlim([0 5]); xticks(0:5);
text(0.08, -0.45, 'dengelemesiz paket', 'HorizontalAlignment', 'left', 'FontName', 'Times New Roman', 'FontSize', 8);
legend('Location', 'southwest', 'FontSize', 7, 'NumColumns', 1);
set(findall(fig, '-property', 'FontName'), 'FontName', 'Times New Roman');
drawnow;
for ax = findall(fig, 'Type', 'axes')'
    for E_ = [ax.XAxis(:); ax.YAxis(:)]'
        E_.TickLabels = strrep(E_.TickLabels, '.', ',');
    end
end
exportgraphics(fig, fullfile(sekilKlasoru, 'sekil_r4_soc_hatasi_dengeleme.png'), 'Resolution', 300);
close(fig);
end
