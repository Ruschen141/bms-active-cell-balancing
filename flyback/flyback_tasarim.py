"""LTC3300-1 tabanlı blok <-> alt yığın flyback dengeleme katının analitik tasarımı (Rapor 4).

Kaynak bağıntılar LTC3300-1 veri föyünden (Rev. C) alınmıştır:
  I_DIS  = (I_PP/2) * S/(S+T)                      (birincil tepe akımı I_PP = 50 mV / R_SNS,P)
  I_CHG  = (I_PS/2) * S*T/(S+T) * eta              (ikincil tepe akımı I_PS = 50 mV / R_SNS,S)
  f_DIS  = S/(S+T) * V_C / (L_P * I_PP)
  f_CHG  = S/(S+T) * V_C / (L_P * I_PS * T)
  tON(MAX)_P = 7,2 us * R_TONP / 20 k  >  1,32 * L_P * I_PP / V_C(MIN)
  tON(MAX)_S = 1,2 us * R_TONS / 15 k  >  1,32 * L_P * I_PS * T / (S * V_C(MIN))
  V_DS,P > V_C (1 + S/T) + V_D / T ;  V_DS,S > V_C (S + T) + T V_D  (+%20 çınlama payı)
Kullanım: python -I flyback_tasarim.py <cikti_klasoru> [ltspice_sonuc.json ...] [--dagilim 5,4,4] [--trafo-fiyat 3.10,2.40]
"""
import json
import math
import os
import sys

LP = 3.46e-6           # Würth 750312504, sargı başına (paralel iki tel)
ISAT = 10.2            # A, 1:1 bağlantıda (N sarım)
T = 2                  # 1:2 (ikincilde teller seri: 2N sarım)
VC_MIN, VC_NOM, VC_MAX = 2.8, 3.7, 4.2
VD = 0.8               # FET gövde diyodu (kötümser)
ETA = 0.90             # hesapta kullanılan dönüşüm verimi (LTspice ile karşılaştırılır)
I_HEDEF = 2.0          # A, blok tarafında ortalama dengeleme akımı hedefi
R_SERI = [5, 6, 7, 8, 9, 10, 12, 15, 18, 20, 22, 25, 30]   # mΩ, PRL1632 ailesinde bulunan değerler
VDS_ANMA = 100.0


def kanal(S, rsp_m, rss_m, vc=VC_NOM, eta=ETA):
    ipp, ips = 0.050 / (rsp_m * 1e-3), 0.050 / (rss_m * 1e-3)
    k = S / (S + T)
    d = dict(S=S, rsp_mohm=rsp_m, rss_mohm=rss_m, ipp=ipp, ips=ips,
             i_dis=ipp / 2 * k, i_chg=ips / 2 * S * T / (S + T) * eta,
             i_yigin_dis=ipp / 2 / (S + T) * eta, i_yigin_chg=ips / 2 * T / (S + T),
             f_dis=k * vc / (LP * ipp), f_chg=k * vc / (LP * ips * T))
    ton_p = 1.32 * LP * ipp / VC_MIN
    ton_s = 1.32 * LP * ips * T / (S * VC_MIN)
    d.update(ton_p_us=ton_p * 1e6, ton_s_us=ton_s * 1e6,
             rtonp_k=ton_p / 7.2e-6 * 20, rtons_k=max(ton_s / 1.2e-6 * 15, 5.0))
    d.update(vds_p=VC_MAX * (1 + S / T) + VD / T, vds_s=VC_MAX * (S + T) + T * VD)
    d.update(vds_p_pay=1.2 * d["vds_p"], vds_s_pay=1.2 * d["vds_s"])
    d.update(isat_p_oran=ipp / ISAT, isat_s_oran=ips / (ISAT / T))      # ikincil seri: doyma akımı ISAT/T
    # kanal kaybı (blok tarafı gücü üzerinden): deşarjda P = Vc I_DIS (1-eta), şarjda P = Vc I_CHG (1/eta - 1)
    d.update(p_kayip_dis=vc * d["i_dis"] * (1 - eta), p_kayip_chg=vc * d["i_chg"] * (1 / eta - 1))
    return d


def sec(S):
    """Hedef akıma en yakın (aşmayan tercihli) standart algılama dirençleri."""
    k = S / (S + T)
    rsp = min(R_SERI, key=lambda r: abs(0.050 / (r * 1e-3) / 2 * k - I_HEDEF) + (0.05 if 0.050 / (r * 1e-3) / 2 * k > 2.3 else 0))
    rss = min(R_SERI, key=lambda r: abs(0.050 / (r * 1e-3) / 2 * S * T / (S + T) * ETA - I_HEDEF)
              + (0.05 if 0.050 / (r * 1e-3) / 2 * S * T / (S + T) * ETA > 2.3 else 0))
    return rsp, rss


def main():
    arg = sys.argv[1:]
    cik = arg.pop(0)
    dagilim = [5, 4, 4]
    trafo = None
    lts = []
    while arg:
        a = arg.pop(0)
        if a == "--dagilim":
            dagilim = [int(x) for x in arg.pop(0).split(",")]
        elif a == "--trafo-fiyat":
            trafo = [float(x) for x in arg.pop(0).split(",")]
        else:
            lts += json.load(open(a, encoding="utf-8"))
    os.makedirs(cik, exist_ok=True)
    N = sum(dagilim)
    # entegre başına ikincil kapsamı (S): alt uçtan yukarı en çok 12 blok
    ent = []
    alt = 0
    for g, n in enumerate(dagilim):
        S = min(12, N - alt)
        rsp, rss = sec(S)
        d = kanal(S, rsp, rss)
        d.update(entegre=g + 1, bloklar=f"{alt + 1}–{alt + n}", kapsam=f"{alt + 1}–{alt + S}", kanal_sayisi=n)
        ent.append(d)
        alt += n
    # DC2100B doğrulaması (resmî demo kartı: 1:2, 5/10 mΩ, 12 hücre, 3,6 V; ölçülen değerler kılavuzdan)
    dc = kanal(12, 5, 10, vc=3.6, eta=0.879)
    dc_olcum = dict(i_dis=4.25, eta_dis=0.879, f_dis=95.7e3, i_chg=3.96, eta_chg=0.897, f_chg=106.6e3)
    dc_l30 = dict(f_dis=12 / 14 * 3.6 / (3.0e-6 * 10), f_chg=12 / 14 * 3.6 / (3.0e-6 * 5 * 2))  # BOM'daki 3,0 µH ile
    # ısıl yük: tüm kanalların aynı anda çalıştığı en kötü durum ve tipik durum (zayıf blok + 2 kanal)
    p_kanal = max(max(e["p_kayip_dis"], e["p_kayip_chg"]) for e in ent)
    isil = dict(p_kanal_max=p_kanal, p_tum=sum(max(e["p_kayip_dis"], e["p_kayip_chg"]) * e["kanal_sayisi"] for e in ent),
                p_tipik=3 * p_kanal)
    # malzeme listesi, 03.12.2026 fiyatları: birim fiyat, bir kart (prototip) ve 100 kart (seri) için gereken adetteki
    # kademeden alınmıştır. Kaynaklar: DigiKey (Würth 750312504), LCSC (diğer elemanlar), ADI liste fiyatı (LTC3300-1;
    # LCSC'de stok olmadığından 1000 adet liste fiyatı iki sütunda da kötümser değer olarak kullanılmıştır).
    kalemler = [
        ("LTC3300-1 dengeleme denetleyicisi", "ADI LTC3300ILXE-1#PBF, eLQFP-48", len(dagilim), 8.95, 8.95),
        ("Flyback transformatörü (1:2 bağlı)", "Würth 750312504, EP13, 3,46 µH", N, *(trafo or (4.85, 3.93))),
        ("Birincil MOSFET", "Vishay SiR882ADP, 100 V, PowerPAK SO-8", N, 2.15, 2.15),
        ("İkincil MOSFET (lojik seviye)", "Vishay SiS892ADN, 100 V, PowerPAK 1212-8", N, 0.73, 0.71),
        ("Akım algılama direnci", "Susumu PRL1632, 1 W, %1", 2 * N, 0.47, 0.18),
        ("RC bastırıcı", "2× 470 pF/100 V X7R + 2× 33 Ω", N, 2 * 0.027 + 2 * 0.02, 2 * 0.021 + 2 * 0.01),
        ("Hücre tarafı kondansatörü", "2× 100 µF/6,3 V X5R 1210", N, 2 * 0.30, 2 * 0.25),
        ("Yığın tarafı kondansatörü", "2,2 µF/100 V X7R 1210", N, 0.27, 0.21),
        ("Hücre bağlantı sigortası", "Eaton 3216FF12, 12 A, 1206", N, 0.13, 0.08),
        ("Entegre çevre elemanları", "tON dirençleri, VREG ve önyükleme devresi, kapı dirençleri", len(dagilim), 0.40, 0.20),
        ("Kart alanı ve dizgi artışı", "tahmini (13 kanal + 3 entegre)", 1, 8.00, 2.50),
    ]
    bom = []
    for ad, model, adet, p1, p100 in kalemler:
        bom.append(dict(kalem=ad, model=model, adet=adet, birim_proto=p1, birim_seri=p100,
                        toplam_proto=adet * p1, toplam_seri=adet * p100))
    top_p = sum(b["toplam_proto"] for b in bom)
    top_s = sum(b["toplam_seri"] for b in bom)
    sonuc = dict(dagilim=dagilim, LP=LP, T=T, entegreler=ent, dc2100b_hesap=dc, dc2100b_olcum=dc_olcum, dc2100b_l30=dc_l30,
                 isil=isil, bom=bom, bom_toplam_proto=top_p, bom_toplam_seri=top_s, ltspice=lts)
    json.dump(sonuc, open(os.path.join(cik, "flyback_tasarim.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    sys.stdout.reconfigure(encoding="utf-8")
    for e in ent:
        print(f"Entegre {e['entegre']} bloklar {e['bloklar']} kapsam {e['kapsam']} S={e['S']}: RSNS {e['rsp_mohm']}/{e['rss_mohm']} mΩ "
              f"Ipp {e['ipp']:.2f} A Ips {e['ips']:.2f} A | I_DIS {e['i_dis']:.2f} A I_CHG {e['i_chg']:.2f} A | "
              f"f {e['f_dis']/1e3:.0f}/{e['f_chg']/1e3:.0f} kHz | RTONP {e['rtonp_k']:.1f}k RTONS {e['rtons_k']:.1f}k | "
              f"VDS {e['vds_p']:.1f}/{e['vds_s']:.1f} V (+%20: {e['vds_p_pay']:.1f}/{e['vds_s_pay']:.1f}) | "
              f"ISAT oranı {e['isat_p_oran']:.2f}/{e['isat_s_oran']:.2f} | kayıp {e['p_kayip_dis']:.2f}/{e['p_kayip_chg']:.2f} W")
    print(f"DC2100B hesap: I_DIS {dc['i_dis']:.2f} A (ölçüm 4,25) I_CHG {kanal(12, 5, 10, vc=3.6, eta=0.897)['i_chg']:.2f} A "
          f"(ölçüm 3,96) f {dc['f_dis']/1e3:.0f}/{dc['f_chg']/1e3:.0f} kHz; 3,0 µH ile {dc_l30['f_dis']/1e3:.0f}/{dc_l30['f_chg']/1e3:.0f} kHz "
          f"(ölçüm 95,7/106,6)")
    print(f"Isıl: kanal başına en çok {isil['p_kanal_max']:.2f} W, tüm kanallar {isil['p_tum']:.1f} W")
    for b in bom:
        print(f"  {b['kalem']:<36} {b['adet']:>3} × {b['birim_proto']:.2f} / {b['birim_seri']:.2f} = {b['toplam_proto']:.2f} / {b['toplam_seri']:.2f}")
    print(f"TOPLAM dengeleme katı: prototip ${top_p:.2f}, seri ${top_s:.2f}")


if __name__ == "__main__":
    main()
