"""LTC3300-1 tek kanal flyback benzetimi (LTspice, toplu kip).

LTspice'ın kendi örnek devresinin (examples/Applications/LTC3300-1.asc) bağlantı yapısı korunur; yalnız 1. kanal
(hücre 1) çalıştırılır, diğer kanallar kapalıdır. Yığın, örnekteki gibi ayrı bir ideal kaynakla (S hücre × Vhücre)
temsil edilir; böylece verim = yığına aktarılan güç / hücreden çekilen güç (deşarj) ya da tersi (şarj) olarak ölçülür.

Kullanım (çalışma klasörü ASCII yol olmalı):
  python -I ltc3300_kanal.py <calisma_klasoru> <cikti.json>
Çıktı: her koşu için ortalama hücre/yığın akımı, verim, anahtarlama frekansı ve dalga biçimi CSV'si."""
import json
import math
import os
import re
import struct
import subprocess
import sys

LTSPICE = os.path.expandvars(r"%LOCALAPPDATA%\Programs\ADI\LTspice\LTspice.exe")
LIBMOS = os.path.expandvars(r"%LOCALAPPDATA%\LTspice\lib\cmp\standard.mos")
LIBDIO = os.path.expandvars(r"%LOCALAPPDATA%\LTspice\lib\cmp\standard.dio")
WORK, OUT = sys.argv[1:3]
os.makedirs(WORK, exist_ok=True)

LP = 3.46e-6           # Würth 750312504, N1 (100 kHz)
LLEAK = 0.12e-6        # kaçak endüktans (en çok)
RDC = 0.010            # sargı başına (en çok), paralel bağlı iki tel
FET_P, FET_S = "BSC123N10LS", "BSC205N10LS"   # 100 V lojik seviyeli (Infineon), LTspice kütüphanesinde


def netlist(ad, vcell, S, T, rsp, rss, mod, rsn=330, csn=100e-12, t_son=3.0e-3, t_kayit=2.2e-3):
    """mod: 2 = senkron deşarj (hücre -> yığın), 3 = şarj (yığın -> hücre)."""
    ls = T * T * LP
    rs = RDC if T == 1 else 4 * RDC                  # 1:2: ikincil teller seri (2 × 2·RDC)
    k = math.sqrt(1 - LLEAK / LP)
    # maksimum iletim süresi dirençleri (datasheet: tON(MAX) > L·IPEAK/VCELL(MIN), %32 pay; VCELL(MIN) = 2,8 V)
    ipp, ips = 0.050 / rsp, 0.050 / rss
    ton_p = 1.32 * LP * ipp / 2.8
    ton_s = 1.32 * LP * ips * T / (S * 2.8)
    r_tonp = max(5e3, ton_p / 7.2e-6 * 20e3)
    r_tons = max(5e3, ton_s / 1.2e-6 * 15e3)
    bal = " ".join(f"Bal_Act_0{i}={mod if i == 1 else 0}" for i in range(1, 7))
    L = []
    L.append(f"* LTC3300-1 tek kanal: Vhucre={vcell} V, S={S}, 1:{T}, RSNS_P={rsp*1e3:.1f} mOhm, RSNS_S={rss*1e3:.1f} mOhm, mod={mod}")
    L.append("XU1 N006 N003 N007 N005 N026 N027 N035 N036 N044 N048 N043 N047 N034 N032 MP_01 MP_02 MP_03 MP_04 MP_05 MP_06 0 "
             "N039 N041 N037 N040 N042 N038 N033 N029 N028 N024 N021 N014 N013 N017 N011 N010 N016 N008 N020 N015 N025 "
             f"MP_07 MP_08 MP_09 MP_10 MP_11 N025 LTC3300-1 {bal} Freq=500K PHs_0=0 PHs_1=180 Ton0_delay=.3m Ton0_rise=.5m "
             "Ton1_delay=.3m Ton1_rise=.5m Toff0_delay=.2m Toff0_fall=.3m Toff1_delay=.2m Toff1_fall=.3m Vout0_range=0 Vout1_range=0")
    L.append("C1 N025 0 10u")
    L.append("C2 N020 N018 0.1u")
    L.append("R1 N019 N018 6.81")
    L.append("D1 N008 N019 1N5817")
    L.append(f"R3 N034 0 {r_tons:.0f}")
    L.append(f"R4 N032 0 {r_tonp:.0f}")
    # kanal 1 (etkin): birincil, ikincil, algılama dirençleri, anahtarlar
    L.append(f"L1 N037 N045 {LP} Rser={RDC}")
    L.append(f"R2 N039 0 {rsp}")
    L.append(f"M1 N045 N041 N039 N039 {FET_P}")
    L.append(f"L2 N049 N001 {ls} Rser={rs}")
    L.append(f"M2 N049 N043 N047 N047 {FET_S}")
    L.append(f"R5 N047 0 {rss}")
    L.append("K1 L1 L2 %.5f" % k)
    L.append(f"Rsn1 N045 Nsn1 {rsn}")          # RC bastırıcı (datasheet başlangıcı: 330 Ω + 100 pF)
    L.append(f"Csn1 Nsn1 N037 {csn}")
    L.append(f"Rsn2 N049 Nsn2 {rsn}")
    L.append(f"Csn2 Nsn2 N001 {csn}")
    L.append(f"V1 N037 0 {vcell} Rser=1m")
    # kapalı kanallar 2-6: hücre kaynakları ve sürücü yükleri (kapılar boşta kalmasın)
    hucre = ["N037", "N038", "N028", "N014", "N011", "N008"]
    for i in range(1, 6):
        L.append(f"V{i+1} {hucre[i]} {hucre[i-1]} {vcell} Rser=1m")
    for g, s in (("N042", "N040"), ("N029", "N033"), ("N021", "N024"), ("N017", "N013"), ("N016", "N010"),
                 ("N044", "N048"), ("N035", "N036"), ("N026", "N027"), ("N007", "N005"), ("N006", "N003")):
        L.append(f"Rg_{g} {g} {s} 100k")
    for isn, ref in (("N040", "N037"), ("N033", "N038"), ("N024", "N028"), ("N013", "N014"), ("N010", "N011"),
                     ("N048", "0"), ("N036", "0"), ("N027", "0"), ("N005", "0"), ("N003", "0")):
        L.append(f"Rs_{isn} {isn} {ref} 25m")
    L.append(f"V7 N001 0 {S * vcell} Rser=10m")
    L.append("C3 N011 N015 220n")
    L.append("D2 N018 N015 1N5817")
    L.append(f".lib {LIBDIO}")
    L.append(f".lib {LIBMOS}")
    L.append(".lib LTC3300-1.sub")
    L.append(f".tran 0 {t_son} {t_kayit} 20n startup")
    L.append(".save V(N037) V(N001) V(N045) V(N049) I(L1) I(L2) I(V1) I(V7) V(N041) V(N043)")
    L.append(".options plotwinsize=0 numdgt=7")
    L.append(".end")
    yol = os.path.join(WORK, ad + ".net")
    open(yol, "w", encoding="ascii").write("\n".join(L) + "\n")
    return yol, dict(ls=ls, rs=rs, k=k, r_tonp=r_tonp, r_tons=r_tons, ipp=ipp, ips=ips)


def oku_raw(yol):
    b = open(yol, "rb").read()
    i = b.find("Binary:\n".encode("utf-16-le"))
    bas = b[:i].decode("utf-16-le")
    veri = b[i + len("Binary:\n".encode("utf-16-le")):]
    nvar = int(re.search(r"No\. Variables:\s*(\d+)", bas).group(1))
    npt = int(re.search(r"No\. Points:\s*(\d+)", bas).group(1))
    adlar = re.findall(r"^\s*\d+\s+(\S+)\s+\S+\s*$", re.split(r"(?m)^Variables:", bas)[1], re.M)
    cift = "double" in bas.split("Flags:")[1].splitlines()[0]
    adlar = [a.upper() for a in adlar]
    sutun = {a: [] for a in adlar}
    adim = 8 * nvar if cift else 8 + 4 * (nvar - 1)
    for p in range(npt):
        o = p * adim
        if cift:
            vals = struct.unpack_from(f"<{nvar}d", veri, o)
        else:
            t = struct.unpack_from("<d", veri, o)[0]
            vals = (t,) + struct.unpack_from(f"<{nvar - 1}f", veri, o + 8)
        for a, v in zip(adlar, vals):
            sutun[a].append(v)
    sutun["time"] = [abs(t) for t in sutun.pop("TIME")]
    return sutun


def ort(t, y):
    s = sum((t[i + 1] - t[i]) * (y[i + 1] + y[i]) / 2 for i in range(len(t) - 1))
    return s / (t[-1] - t[0])


def frekans(t, ig, esik):
    gec = [t[i] for i in range(1, len(t)) if ig[i - 1] < esik <= ig[i]]
    return (len(gec) - 1) / (gec[-1] - gec[0]) if len(gec) > 2 else float("nan")


def kos(ad, **kw):
    yol, ek = netlist(ad, **kw)
    if not (os.environ.get("YALNIZ_OKU") and os.path.exists(yol[:-4] + ".raw")):
        for f in (".raw", ".log"):
            if os.path.exists(yol[:-4] + f):
                os.remove(yol[:-4] + f)
        subprocess.run([LTSPICE, "-b", yol], cwd=WORK, timeout=900, check=False)
    d = oku_raw(yol[:-4] + ".raw")
    t = d["time"]
    i_cell = -ort(t, d["I(V1)"])           # hücreden çekilen (deşarjda +)
    i_stk = ort(t, d["I(V7)"])             # yığına giren (deşarjda +)
    v_cell = ort(t, d["V(N037)"]); v_stk = ort(t, d["V(N001)"])
    p_cell, p_stk = v_cell * i_cell, v_stk * i_stk
    eta = p_stk / p_cell if kw["mod"] == 2 else p_cell / p_stk
    vg = d["V(N041)"] if kw["mod"] == 2 else d["V(N043)"]
    orta = (min(vg) + max(vg)) / 2
    f = frekans(t, [v - orta for v in vg], 0.0)
    vds_p = max(d["V(N045)"]) - 0                                      # birincil savak (V- referanslı)
    vds_s = max(d["V(N049)"])
    sonuc = dict(ad=ad, **{k: v for k, v in kw.items()}, **ek, i_cell=i_cell, i_stk=i_stk, p_cell=p_cell, p_stk=p_stk,
                 eta=eta, f_sw=f, vds_p_max=vds_p, vds_s_max=vds_s,
                 il1_max=max(d["I(L1)"]), il1_min=min(d["I(L1)"]), il2_max=max(d["I(L2)"]), il2_min=min(d["I(L2)"]))
    # dalga biçimi (son 20 µs) CSV
    t1 = t[-1] - 20e-6
    with open(os.path.join(WORK, ad + "_dalga.csv"), "w", encoding="utf-8") as fh:
        fh.write("t_us,I_L1,I_L2,V_dP,V_dS,V_gP,V_gS\n")
        for j in range(len(t)):
            if t[j] >= t1:
                fh.write(f"{(t[j]-t1)*1e6:.4f},{d['I(L1)'][j]:.4f},{d['I(L2)'][j]:.4f},{d['V(N045)'][j]:.3f},"
                         f"{d['V(N049)'][j]:.3f},{d['V(N041)'][j]:.3f},{d['V(N043)'][j]:.3f}\n")
    print(f"{ad}: Ihucre={i_cell:.3f} A Iyigin={i_stk:.3f} A verim={eta*100:.1f} % f={f/1e3:.0f} kHz "
          f"VdsP={vds_p:.1f} V VdsS={vds_s:.1f} V", flush=True)
    return sonuc


if __name__ == "__main__":
    kosular = json.loads(os.environ.get("KOSULAR", "[]")) or [
        dict(ad="T2_S12_des", vcell=3.7, S=12, T=2, rsp=0.010, rss=0.020, mod=2),
    ]
    sonuclar = [kos(**k) for k in kosular]
    json.dump(sonuclar, open(OUT, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
