# Active Cell Balancing BMS for Mobile Robots (simulation & design)

Senior design project (Sakarya University, EEE), also submitted as a TÜBİTAK 2209-A research proposal.
Reference pack: 48 V, 13S22P Li-ion (NMC, Molicel INR-18650-P26A cells), 55 Ah — a mobile robot / AGV battery.

*Mobil robotlar için aktif dengelemeli BMS – bitirme tasarımı. Kod yorumları Türkçedir.*

## What is in here

| Folder | Content |
|---|---|
| `matlab/dengeleme_benzetimi.m` | Average-current model of the 13-block pack (OCV(SoC) + R0 + RC per block). Compares no balancing, passive balancing and active topologies (adjacent block, block↔stack, direct block–block, switched capacitor, inductor, Ćuk, flyback, LC resonant). Scenarios: rest equalisation (S1), constant 20 A discharge with a weak block (S2), 5 charge/discharge cycles with a duty profile (S3), 100-pack Monte Carlo (MC), sensitivity to transfer efficiency and balancing current (DY). Analytical checks for S1/S2. |
| `matlab/r4_benzetim.m` | 2RC block model. SoC estimation: Coulomb counting, OCV-corrected Coulomb counting, EKF and EKF with capacity update. SoH (capacity) uncertainty between two rested OCV points with ±5 mV AFE error. Effect of SoC estimation error on balancing gain. LTC3300-1 sub-stack layouts for 13 blocks. |
| `matlab/*.csv` | Cell data: P26A OCV–SoC and R0 table (MATLAB Simscape Battery parametrisation), 2RC ratios from Tran et al. (2021). |
| `ltspice/ltc3300_kanal.py` | Generates LTspice netlists for one LTC3300-1 bidirectional flyback channel, runs LTspice in batch (cell voltage, stack size, snubber sweeps) and extracts waveforms. `ltspice_sekiller.m` plots them. |
| `flyback/flyback_tasarim.py` | Analytical design of the block↔sub-stack flyback stage from the LTC3300-1 datasheet equations: sense resistors, peak currents, switching frequency, tON limits, MOSFET V_DS rating, transformer (Würth 750312504). |
| `results/` | CSV summaries produced by the scripts. |
| `figures/` | Plots from the simulations. |

## Run

MATLAB R2024+ (base MATLAB is enough for the average-current model):

```matlab
cd matlab
dengeleme_benzetimi('sonuclar','sekiller')
r4_benzetim('sonuclar','sekiller')          % synthetic profiles
```

```bash
python flyback/flyback_tasarim.py out --dagilim 3,4,6
python ltspice/ltc3300_kanal.py            # needs LTspice installed
```

Field telemetry recorded on the robot is not included in this repository.

## Author

Semih Ruşen Ünüvar — [linkedin.com/in/ruschen](https://linkedin.com/in/ruschen)
