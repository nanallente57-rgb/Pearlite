"""產生識圖的考題：各種樣子的表格截圖（Excel 格線、論文三線表、深色、網頁斑馬紋、沒有線…）＋標準答案（cases.json）
用法：make_cases.py <輸出資料夾>"""
import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
F = {"arial": "/System/Library/Fonts/Supplemental/Arial.ttf", "arialb": "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
     "times": "/System/Library/Fonts/Supplemental/Times New Roman.ttf", "menlo": "/System/Library/Fonts/Menlo.ttc",
     "hei": "/System/Library/Fonts/STHeiti Medium.ttc", "song": "/System/Library/Fonts/Supplemental/Songti.ttc"}
if sys.platform == "win32":                           # 沒有的字體用相近的代替
    W = Path("C:/Windows/Fonts")
    pick = lambda *names: str(next(W / n for n in names if (W / n).exists()))  # noqa: E731
    F = {"arial": pick("arial.ttf"), "arialb": pick("arialbd.ttf"), "times": pick("times.ttf"), "menlo": pick("consola.ttf"),
         "hei": pick("msjh.ttc", "msyh.ttc", "simsun.ttc", "arial.ttf"), "song": pick("simsun.ttc", "msyh.ttc", "msjh.ttc", "arial.ttf")}


def draw(name, rows, style="grid", font="arial", size=13, scale=2, widths=None, dark=False, align="right", excel=False, pad=6, caption=None):
    f = ImageFont.truetype(F[font], size * scale)
    fb = ImageFont.truetype(F["arialb"] if font == "arial" else F[font], size * scale)
    tmp = ImageDraw.Draw(Image.new("RGB", (9, 9)))
    n = max(map(len, rows))
    body = [list(r) + [""] * (n - len(r)) for r in rows]
    if excel:
        body = [[""] + [chr(65 + i) for i in range(n)]] + [[str(i + 1)] + r for i, r in enumerate(body)]
        n += 1
    w = [max(int(tmp.textlength(r[c], font=fb)) for r in body) + 2 * pad * scale + (14 * scale if style in ("plain", "three") else 8 * scale) for c in range(n)]
    if excel:
        w[0] = 34 * scale
    h = int((size + 2 * pad) * scale)
    top = 26 * scale if caption else 8 * scale
    W, H = sum(w) + 16 * scale, h * len(body) + top + 10 * scale
    bg, fg, line = ((30, 30, 32), (235, 235, 235), (80, 80, 84)) if dark else ((255, 255, 255), (20, 20, 20), (208, 208, 208))
    im = Image.new("RGB", (W, H), bg); d = ImageDraw.Draw(im)
    if caption:
        d.text((8 * scale, 6 * scale), caption, font=f, fill=fg)
    x0 = 8 * scale
    for r, row in enumerate(body):
        y = top + r * h; x = x0
        if style == "zebra" and r % 2:
            d.rectangle([x0, y, x0 + sum(w), y + h], fill=(242, 245, 250))
        for c, t in enumerate(row):
            head = (r == 0)
            if excel and (r == 0 or c == 0):
                d.rectangle([x, y, x + w[c], y + h], fill=(230, 230, 230) if not dark else (50, 50, 52))
            ft = fb if head and not excel else f
            tw = d.textlength(t, font=ft)
            left = (align == "left" or (c == 0 and not excel)) and not (excel and (r == 0 or c == 0))
            tx = x + pad * scale if left else (x + (w[c] - tw) / 2 if align == "center" or (excel and (r == 0 or c == 0)) else x + w[c] - tw - pad * scale)
            d.text((tx, y + h / 2), t, font=ft, fill=fg, anchor="lm")
            if style == "grid" or excel:
                d.rectangle([x, y, x + w[c], y + h], outline=line, width=max(1, scale // 2))
            x += w[c]
    if style == "three":
        for yy, lw in ((top, 2), (top + h, 1), (top + h * len(body), 2)):
            d.line([x0, yy, x0 + sum(w), yy], fill=fg, width=lw * scale // 2 or 1)
    im.save(out / f"{name}.png")
    return {"file": f"{name}.png", "rows": [[t for t in list(r) + [""] * (max(map(len, rows)) - len(r))] for r in rows]}


A = [["Temperature (°C)", "Sample A", "Sample B", "Sample C"], ["300", "8.946", "8.12", "6.307"], ["400", "12.13", "13.9", "12.1"],
     ["500", "13.84", "18.42", "18.31"], ["600", "13.235", "18.6", "23.94"], ["700", "7.954", "13.31", "17.82"]]
E = [["Sample", "Hardness (GPa)", "Modulus (GPa)"], ["Pristine", "8.18 ± 0.39", "182 ± 6"], ["1%-Doped", "9.04 ± 0.10", "191 ± 4"],
     ["3%-Doped", "10.49 ± 0.13", "204 ± 5"], ["5%-Doped", "9.40 ± 0.35", "197 ± 7"]]
Z = [["樣品", "硬度 (HV)", "抗拉強度 (MPa)", "延伸率 (%)"], ["鑄態", "312", "845", "6.2"], ["固溶", "287", "902", "11.5"], ["時效", "398", "1124", "4.8"]]
S = [["成分", "温度 (K)", "时间 (h)", "晶粒尺寸 (μm)"], ["合金一", "1173", "2", "15.3"], ["合金二", "1273", "4", "28.7"], ["合金三", "1373", "8", "46.1"]]
N = [["x", "y1", "y2", "y3"], ["-1.5", "-0.032", "1.2e-5", "0"], ["-1.0", "-0.018", "3.4e-5", "1"], ["-0.5", "0.007", "7.9e-5", "1"], ["0.0", "0.011", "1.6e-4", "0"]]
X = [["Alloy", "Ni", "Cr", "Al", "Ti"], ["A1", "58.2", "19.5", "", "2.4"], ["A2", "61.7", "", "5.1", "1.1"], ["A3", "55.0", "21.3", "3.8", ""]]
L = [[f"{10 + i * 0.02:.2f}", str(60 + (i * 37) % 41), str(128 + (i * 53) % 67)] for i in range(24)]
P = [["Ref.", "Power density (W/kg)", "Energy density (Wh/kg)"], ["12", "135", "17.32"], ["15", "540", "14.6"], ["21", "2250", "10.87"], ["This work", "8100", "7.97"]]
B = [["1", "0.1234", "0.9987"], ["2", "0.2468", "0.9951"], ["3", "0.3702", "0.9876"], ["4", "0.4936", "0.9713"]]
cases = [
    draw("excel", A, excel=True), draw("excel_1x", A, excel=True, scale=1), draw("excel_dark", A, excel=True, dark=True), draw("excel_empty", X, excel=True),
    draw("grid", A, align="center"), draw("three_line", A, "three", "times", align="center", caption="Table 1. Specific capacity at different temperatures."),
    draw("errors", E, "three", "times", align="center"), draw("errors_grid", E), draw("zh_hant", Z, font="hei", align="center"), draw("zh_hans", S, "three", "song", align="center"),
    draw("negative", N, "grid"), draw("negative_plain", N, "plain"), draw("empty", X, "three", align="center"), draw("long", L, "plain", "menlo", size=11, pad=3),
    draw("zebra", P, "zebra"), draw("no_header", B, "grid"), draw("single_digits", [["Run", "N", "Pass"], ["1", "5", "4"], ["2", "8", "7"], ["3", "1", "0"]], "grid", align="center"),
]
R = [["Sample ID", "Density (g/cm³)", "Porosity (%)", "Range (μm)", "p-value"], ["HEA-1", "7.89", "0.8%", "10–25", "<0.001"], ["HEA-2", "7.95", "1.2%", "15–40", "0.032"],
     ["HEA-3", "8.02", "0.5%", "5–12", "0.41"]]
G = [["2θ (°)", "Intensity", "hkl"], ["28.442", "100", "(111)"], ["47.303", "55", "(220)"], ["56.121", "30", "(311)"], ["69.130", "6", "(400)"]]
J = [["x", "y"], ["1", "2"], ["2", "4"], ["3", "9"], ["4", "16"], ["5", "25"]]
K = [["材料", "導熱係數 (W/mK)", "比熱 (J/gK)"], ["Al2O3 陶瓷", "30.2", "0.88"], ["TiB2", "96", "0.61"], ["不鏽鋼 304", "16.2", "0.50"]]
M = [["Time (s)", "I (A)", "V (V)"], ["1000000", "0.000125", "3.70000"], ["2000000", "0.000250", "3.65012"], ["3000000", "0.000375", "3.60499"]]
cases += [
    draw("helvetica_small", A, "plain", size=10, scale=2), draw("tiny_1x", A, "grid", size=11, scale=1), draw("mixed", R, "three", "times", align="center"),
    draw("xrd", G, "grid", align="center"), draw("two_col_digits", J, "grid", align="center"), draw("two_col_plain", J, "plain"),
    draw("zh_mixed", K, "grid", font="hei", align="center"), draw("long_numbers", M, excel=True), draw("errors_dark", E, dark=True), draw("zh_dark", Z, font="hei", dark=True),
    draw("big_scale", A, "three", "times", size=16, scale=3, align="center"), draw("wide", [["Cycle"] + [f"Cell {i}" for i in range(1, 11)]] + [[str(r * 50)] + [f"{98.7 - r * 0.31 - i * 0.17:.2f}" for i in range(10)] for r in range(6)], excel=True),
]
(out / "cases.json").write_text(json.dumps(cases, ensure_ascii=False, indent=1), encoding="utf-8")
print(len(cases))
