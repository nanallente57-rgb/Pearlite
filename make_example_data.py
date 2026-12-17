"""
產生範本用的「示範數據」到 data/。
注意：全部是程式合成的假數據，只用來示範格式和畫法，不代表任何真實材料。
換成自己的數據時，照同樣的欄位格式做一份 CSV（或 Excel）放進 data/ 就好。
"""
from pathlib import Path

import numpy as np
import pandas as pd

DATA = Path(__file__).resolve().parent / "data"
DATA.mkdir(exist_ok=True)
rng = np.random.default_rng(2026)


def save(df, name):
    df.to_csv(DATA / name, index=False, encoding="utf-8")
    print("data/" + name, df.shape)


# ── 01 柱狀圖＋數據點：長表，每列＝一次量測 ─────────────────────────────
rows = []
for sample, mu, sd in [("Pristine", 8.2, 0.30), ("1%-Doped", 9.1, 0.40),
                       ("3%-Doped", 10.4, 0.35), ("5%-Doped", 9.6, 0.50)]:
    for v in rng.normal(mu, sd, 5):
        rows.append((sample, round(v, 3)))
save(pd.DataFrame(rows, columns=["sample", "value"]), "01_bar_points.csv")

# ── 02 分組柱狀圖：材料 × 溫度，每組 3 次 ────────────────────────────────
rows = []
base = {"Sample A": 1.0, "Sample B": 1.35, "Sample C": 1.8}
for mat, k in base.items():
    for T in (25, 200, 400, 600):
        mu = k * (2.0 + T / 160) ** 1.1
        for v in rng.normal(mu, 0.06 * mu, 3):
            rows.append((mat, T, round(v, 3)))
save(pd.DataFrame(rows, columns=["material", "temperature", "value"]), "02_grouped_bars.csv")

# ── 03 性能隨參數變化（折線＋誤差棒）──────────────────────────────────────
rows = []
for mat, peakT, amp in [("Sample A", 500, 12), ("Sample B", 550, 16), ("Sample C", 600, 20)]:
    for T in (300, 400, 500, 600, 700):
        mu = amp * np.exp(-((T - peakT) / 230) ** 2) + 3
        for v in rng.normal(mu, 0.05 * mu + 0.3, 3):
            rows.append((mat, T, round(v, 3)))
save(pd.DataFrame(rows, columns=["material", "anneal_T", "value"]), "03_line_param.csv")

# ── 04 柱＋線同圖：兩種性能（強度、延伸率）× 兩種材料 × 含量 ────────────────
rows = []
for mat, s0, e0 in [("Alloy A", 310, 28), ("Alloy B", 345, 22)]:
    for c in (0, 1, 2, 3, 4):
        strength = s0 + 38 * c - 4.5 * c ** 2
        elong = e0 - 3.2 * c + 0.15 * c ** 2
        for _ in range(3):
            rows.append((mat, c, round(rng.normal(strength, 9), 2),
                         round(rng.normal(elong, 0.9), 2)))
save(pd.DataFrame(rows, columns=["material", "content", "strength", "elongation"]), "04_combo.csv")

# ── 05 文獻比較（Ragone 圖）：x＝功率密度、y＝能量密度 ──────────────────────
rows = []
refs = [("Ref. 12", 18, 0.9), ("Ref. 15", 26, 1.1), ("Ref. 21", 35, 0.8),
        ("Ref. 24", 22, 1.6), ("Ref. 30", 41, 1.3), ("Ref. 33", 30, 2.0)]
for name, e_max, p_scale in refs:
    P = np.array([150, 600, 2500, 9000]) * p_scale
    E = e_max * (1 - 0.55 * np.log10(P / P[0]) / np.log10(P[-1] / P[0])) * rng.uniform(0.95, 1.05, 4)
    rows += [(name, round(p, 1), round(e, 2)) for p, e in zip(P, E)]
save(pd.DataFrame(rows, columns=["label", "x", "y"]), "05_literature.csv")
P = np.array([200, 900, 3500, 12000])
E = 58 * (1 - 0.42 * np.log10(P / P[0]) / np.log10(P[-1] / P[0]))
save(pd.DataFrame({"x": P, "y": E.round(2)}), "05_this_work.csv")

# ── 06 XRD：寬表，第一欄 2θ、其餘每欄一個樣品（和 Origin 工作表一樣）──────────
tt = np.round(np.arange(10, 80.001, 0.02), 3)
ref = pd.DataFrame({
    "two_theta": [37.25, 43.28, 62.88, 75.42, 79.38],
    "intensity": [60, 100, 50, 15, 12],
    "hkl": ["(111)", "(200)", "(220)", "(311)", "(222)"],
})


def pv(x, x0, w, eta=0.5):
    g = np.exp(-4 * np.log(2) * ((x - x0) / w) ** 2)
    l = 1 / (1 + 4 * ((x - x0) / w) ** 2)
    return eta * l + (1 - eta) * g


xrd = {"two_theta": tt}
for name, shift, width, impurity in [("Pristine", 0.0, 0.28, 0),
                                     ("3%-Doped", -0.12, 0.34, 0),
                                     ("5%-Doped", -0.20, 0.40, 9)]:
    y = 40 + 25 * np.exp(-(tt - 10) / 18)  # 背景
    for p, a in zip(ref.two_theta, ref.intensity):
        y = y + 10 * a * pv(tt, p + shift, width + 0.002 * p)
    if impurity:
        y = y + 10 * impurity * pv(tt, 35.6, 0.35) + 10 * 5 * pv(tt, 57.2, 0.4)
    y = rng.poisson(np.clip(y, 1, None)).astype(float)
    xrd[name] = y
save(pd.DataFrame(xrd), "06_xrd_samples.csv")
save(ref, "06_xrd_reference.csv")

# ── 07 XPS O 1s 分峰結果：每個樣品一個檔，欄位和分峰軟體匯出的一樣 ────────────
be = np.round(np.arange(536.0, 525.999, -0.05), 2)
for name, ratios in [("Pristine", (1.0, 0.35, 0.18)),
                     ("3%-Doped", (1.0, 0.62, 0.22)),
                     ("5%-Doped", (1.0, 0.85, 0.25))]:
    comps = {}
    for cname, center, fw, r in [("Lattice O", 529.5, 1.2, ratios[0]),
                                 ("O vacancy", 531.2, 1.5, ratios[1]),
                                 ("Adsorbed O", 532.6, 1.6, ratios[2])]:
        comps[cname] = 1000 * r * pv(be, center, fw, 0.3)
    signal = sum(comps.values())
    # 簡化的 Shirley 型背景：低結合能端低、高結合能端高
    cum = np.cumsum(signal[::-1])[::-1]
    bg = 300 + 120 * (cum / cum.max())
    env = bg + signal
    raw = rng.normal(env, np.sqrt(env) * 0.9)
    d = pd.DataFrame({"BE": be, "raw": raw.round(1), "background": bg.round(1),
                      "envelope": env.round(1)})
    for k, v in comps.items():
        d[k] = (bg + v).round(1)  # 成分欄＝背景＋成分（軟體匯出的慣例）
    save(d, f"07_xps_O1s_{name}.csv")

# ── 09 同一材料、不同參數的一組曲線（UV-vis 吸收，退火溫度）＋ 內插小圖數據 ──
wl = np.arange(300, 801, 1)
uv = {"wavelength": wl}
gaps = []
for T, edge in [(300, 395), (400, 405), (500, 418), (600, 430), (700, 445)]:
    a = 1.6 / (1 + np.exp((wl - edge) / 12)) + 0.08 + 0.04 * (800 - wl) / 500
    uv[f"{T} °C"] = (a + rng.normal(0, 0.004, wl.size)).round(4)
    gaps.append((T, round(1240 / (edge + 18), 3)))
save(pd.DataFrame(uv), "09_uvvis.csv")
save(pd.DataFrame(gaps, columns=["anneal_T", "band_gap"]), "09_bandgap.csv")


# ── 「直接輸入平均值和誤差」格式（Origin 的習慣）：從上面的原始數據算出來 ──────
def to_mean(df, by, cols, err_names):
    g = df.groupby(by, sort=False)
    out = g[cols].mean().round(3)
    for c, e in zip(cols, err_names):
        out[e] = g[c].std().round(3)
    return out.reset_index()[by + [x for pair in zip(cols, err_names) for x in pair]]


save(to_mean(pd.read_csv(DATA / "01_bar_points.csv"), ["sample"], ["value"], ["error"]),
     "01_bar_mean.csv")
save(to_mean(pd.read_csv(DATA / "02_grouped_bars.csv"), ["material", "temperature"],
             ["value"], ["error"]), "02_grouped_mean.csv")
save(to_mean(pd.read_csv(DATA / "03_line_param.csv"), ["material", "anneal_T"],
             ["value"], ["error"]), "03_line_mean.csv")
save(to_mean(pd.read_csv(DATA / "04_combo.csv"), ["material", "content"],
             ["strength", "elongation"], ["strength_error", "elongation_error"]),
     "04_combo_mean.csv")
