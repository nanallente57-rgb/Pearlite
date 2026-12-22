"""隨機考題（調規則時不要看這一份，留著當公平的驗收）：make_random.py <輸出資料夾> [種子] [張數]"""
import json
import random
import sys
from pathlib import Path

sys.argv, argv = [sys.argv[0], sys.argv[1]], sys.argv
import make_cases as mc  # noqa: E402  （借它的畫法；它產生的固定考題等一下會被蓋掉）

rnd = random.Random(int(argv[2]) if len(argv) > 2 else 7)
out = Path(argv[1])
for f in out.glob("*.png"):
    f.unlink()
B = "/System/Library/Fonts/Supplemental/"
mc.F.update({"verdana": B + "Verdana.ttf", "georgia": B + "Georgia.ttf", "tahoma": B + "Tahoma.ttf", "trebuchet": B + "Trebuchet MS.ttf", "courier": B + "Courier New.ttf"})
if sys.platform == "win32":
    W = "C:/Windows/Fonts/"
    mc.F.update({"verdana": W + "verdana.ttf", "georgia": W + "georgia.ttf", "tahoma": W + "tahoma.ttf", "trebuchet": W + "trebuc.ttf", "courier": W + "cour.ttf"})
mc.F = {k: v for k, v in mc.F.items() if Path(v).exists()}
EN = ["Temperature (K)", "Pressure (MPa)", "Strain (%)", "Stress (MPa)", "Time (min)", "pH", "Current (mA)", "Voltage (V)", "Capacity (mAh/g)", "Efficiency (%)",
      "Grain size (μm)", "Hardness (HV)", "Wavelength (nm)", "Absorbance", "Rate (C)", "Cycle", "Thickness (nm)", "Yield (%)", "Ni (wt%)", "Al (at%)"]
ZH = ["溫度 (K)", "應力 (MPa)", "應變 (%)", "時間 (min)", "電流 (mA)", "硬度 (HV)", "厚度 (nm)", "產率 (%)", "導電率 (S/cm)", "晶粒 (μm)"]
CN = ["温度 (K)", "应力 (MPa)", "应变 (%)", "时间 (min)", "电流 (mA)", "硬度 (HV)", "厚度 (nm)", "产率 (%)", "电导率 (S/cm)", "晶粒 (μm)"]
NAMES = ["Pristine", "Al-doped", "TiO2", "Al2O3", "SiC", "Ref. 12", "Sample A", "Sample B", "S1", "S2", "N-GO", "As-cast", "HT-600", "HT-800", "Alloy 718"]


def num():
    k = rnd.random()
    if k < .15:
        return str(rnd.randint(0, 9))
    if k < .35:
        return str(rnd.randint(10, 9999))
    if k < .45:
        return f"-{rnd.uniform(0, 30):.{rnd.randint(1, 3)}f}"
    if k < .52:
        return f"{rnd.uniform(1, 9.99):.2f}e-{rnd.randint(3, 9)}"
    return f"{rnd.uniform(0, 10 ** rnd.randint(0, 3)):.{rnd.randint(1, 4)}f}"


cases = []
for i in range(int(argv[3]) if len(argv) > 3 else 40):
    kind = rnd.choice(["en", "en", "en", "zh", "cn"])
    nc, nr = rnd.randint(2, 6), rnd.randint(3, 14)
    heads = rnd.sample({"en": EN, "zh": ZH, "cn": CN}[kind], nc)
    rows = [heads]
    pm = {c for c in range(1, nc) if rnd.random() < .18}
    for r in range(nr):
        rows.append([rnd.choice(NAMES) if rnd.random() < .5 and i % 2 else num()] + [f"{rnd.uniform(1, 300):.2f} ± {rnd.uniform(0.01, 9):.2f}" if c in pm else ("" if rnd.random() < .04 else num()) for c in range(1, nc)])
    font = rnd.choice([f for f in mc.F if f not in ("hei", "song", "arialb")]) if kind == "en" else ("hei" if kind == "zh" else "song")
    excel = rnd.random() < .3
    cases.append(mc.draw(f"r{i:02}", rows, rnd.choice(["grid", "three", "plain", "zebra"]), font, rnd.randint(10, 15), rnd.choice([1, 2, 2, 2]),
                         dark=rnd.random() < .2, align=rnd.choice(["right", "center", "left"]), excel=excel))
(out / "cases.json").write_text(json.dumps(cases, ensure_ascii=False, indent=1), encoding="utf-8")
print(len(cases), "張")
