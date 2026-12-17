"""README 的圖：全部用內建的示範數據（程式合成的，不是真實樣品）重畫。三種語言各一份（圖上的說明字不同）。
用法：.venv/bin/python docs/images/make_images.py        （App 截圖和動圖由 tests/shots.sh 產生）"""
import copy
import io
import json
import os
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(ROOT / "engine"), str(ROOT)]
_LIB = Path(tempfile.mkdtemp())                        # 對齊示範要用「圖庫裡的圖」：放在暫存資料夾，不碰使用者的
(_LIB / "Library").mkdir()
os.environ["PEARLITE_DATA"] = str(_LIB)
import matplotlib  # noqa: E402

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from PIL import Image, ImageDraw, ImageFont  # noqa: E402
import server  # noqa: E402
import specs  # noqa: E402

ARIAL, BOLD = "/System/Library/Fonts/Supplemental/Arial.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
HAN = "/System/Library/Fonts/STHeiti Medium.ttc"
INK, SUB, LINE = (29, 29, 31), (110, 110, 115), (226, 226, 230)
LANG = "en"
W_ = {                                                  # 圖上的說明字：English、繁體、简体
    "photo": ("Micrograph", "電鏡照片", "电镜照片"), "linescan": ("EDS line scan", "EDS 線掃", "EDS 线扫"), "line": ("Line", "折線", "折线"),
    "scatter": ("Scatter and fit", "散佈與擬合", "散点与拟合"), "bar": ("Bar", "直條", "柱状"), "combo": ("Double-Y", "雙軸", "双轴"), "radar": ("Radar", "雷達", "雷达"),
    "compare": ("Literature comparison", "文獻對比", "文献对比"), "series": ("Series", "系列曲線", "系列曲线"), "xrd": ("XRD", "XRD 繞射", "XRD 衍射"), "xps": ("XPS", "XPS 分峰", "XPS 分峰"),
    "dta": ("DTA / DSC", "DTA / DSC 差熱", "DTA / DSC 差热"), "surface": ("3D surface", "立體曲面", "立体曲面"), "multi": ("Multi-panel", "拼版", "拼版"),
    "defaults": ("matplotlib defaults", "matplotlib 預設畫法", "matplotlib 默认画法"), "wide": ("mm wide, double column", "mm 寬，雙欄", "mm 宽，双栏"),
    "pasted": ("Pasted together by hand", "自己貼在一起", "自己拼贴"), "pearlite": ("Put together in Pearlite", "用 Pearlite 拼", "用 Pearlite 拼"),
    "p1": ("Axes don’t line up. Scale bars don’t match.", "座標軸沒對齊，比例尺不一樣", "坐标轴没对齐，比例尺不一样"),
    "p2": ("Axes lined up. Scale bars match.", "座標軸對齊，比例尺統一", "坐标轴对齐，比例尺统一"),
    "tag": (("Good paper figures,", "without learning", "Origin."), ("不用學 Origin，", "也能畫好論文圖"), ("不用学 Origin，", "也能画好论文图")),
}


def say(k):
    return W_[k][("en", "zh-TW", "zh-CN").index(LANG)]


def dest(name):
    d = HERE if LANG == "en" else HERE / LANG
    d.mkdir(exist_ok=True)
    return d / name


def keep(im, name):
    """256 色存檔：圖表、灰階照片看不出差別，檔案小一半"""
    im.quantize(256, dither=Image.Dither.NONE).save(dest(name), optimize=True)


def doc(t, **o):
    s = specs.BY_ID[t]
    d = s["defaults"]
    return {"template": t, "mode": d.get("mode", s["modes"][0]["id"]), "tables": copy.deepcopy(d["tables"]), "options": {**copy.deepcopy(d["options"]), **o}}


def pic(d, dpi=300):
    f = server.build(d)
    b = io.BytesIO()
    f.savefig(b, dpi=dpi, facecolor="white")
    size = tuple(f.get_size_inches())
    plt.close("all")
    b.seek(0)
    return Image.open(b).convert("RGB"), size


def fit(im, w, h):
    k = min(w / im.width, h / im.height)
    return im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)


def font(size, bold=False):
    return ImageFont.truetype(HAN, size, index=1 if LANG == "zh-CN" else 0) if LANG != "en" else ImageFont.truetype(BOLD if bold else ARIAL, size)


def before_after():
    """同一組 XRD 數據：matplotlib 預設畫法和 Pearlite"""
    d = doc("xrd", xlim=[10, 78])
    rows = d["tables"]["default:spectra"]
    cols = rows["columns"]
    g = {}
    for r in rows["rows"]:
        v = dict(zip(cols, r))
        g.setdefault(v[cols[0]], []).append((float(r[1]), float(r[2])))
    with plt.rc_context(matplotlib.rcParamsDefault):
        f, ax = plt.subplots(figsize=(5.2, 4.8), dpi=230)
        for n, p in g.items():
            p = [q for q in p if 10 <= q[0] <= 78]
            ax.plot([q[0] for q in p], [q[1] for q in p], label=n)
        ax.set_xlabel("two_theta"); ax.set_ylabel("intensity"); ax.legend()
        f.tight_layout()
        b = io.BytesIO(); f.savefig(b); plt.close(f); b.seek(0)
        left = Image.open(b).convert("RGB")
    right, _ = pic(d, 600)
    W, H, pad = 2400, 1180, 60
    out = Image.new("RGB", (W, H), "white"); dr = ImageDraw.Draw(out)
    dr.text((pad, 44), say("defaults"), font=font(46, True), fill=(140, 140, 145))
    dr.text((W // 2 + 40, 44), "Pearlite", font=font(46, True), fill=INK)
    a, b_ = fit(left, W // 2 - 2 * pad, H - 170), fit(right, W // 2 - 2 * pad, H - 170)
    out.paste(a, (pad, 130 + (H - 170 - a.height) // 2)); out.paste(b_, (W // 2 + 40, 130 + (H - 170 - b_.height) // 2))
    keep(out, "before-after.png")


def gallery():
    order = ["photo", "linescan", "xrd", "xps", "dta", "line", "scatter", "bar", "combo", "compare", "series", "radar", "surface"]
    cw, ch, cap, gap, cols = 460, 390, 56, 28, 5
    W = cols * cw + (cols + 1) * gap
    H = 3 * (ch + cap) + 4 * gap
    out = Image.new("RGB", (W, H), "white"); dr = ImageDraw.Draw(out)
    cells = [(t, 1) for t in order] + [("multi", 2)]
    c = r = 0
    for t, span in cells:
        x, y, w = gap + c * (cw + gap), gap + r * (ch + cap + gap), span * cw + (span - 1) * gap
        dr.rounded_rectangle([x, y, x + w, y + ch + cap], 14, outline=LINE, width=2)
        im = fit(pic(doc(t), 400 if t != "multi" else 350)[0], w - 36, ch - 30)
        out.paste(im, (x + (w - im.width) // 2, y + 18 + (ch - 30 - im.height) // 2))
        n = say(t); tw = dr.textlength(n, font=font(27))
        dr.text((x + (w - tw) / 2, y + ch + 6), n, font=font(27), fill=SUB)
        c += span
        if c >= cols:
            c, r = 0, r + 1
    keep(out, "figure-types.png")


def journals():
    """同一張圖換期刊：欄寬、字級、標號都跟著變（照實際印刷大小的比例擺在一起）"""
    made = [(n, *pic({**doc("multi", journal=j), }, 300)) for n, j in (("ACS", "acs"), ("Nature", "nature"))]
    k = 1120 / max(s[0] for _, _, s in made)
    W, pad = 2400, 60
    ims = [(n, im.resize((round(s[0] * k), round(s[1] * k)), Image.LANCZOS), s) for n, im, s in made]
    H = 150 + max(i.height for _, i, _ in ims) + 30
    out = Image.new("RGB", (W, H), "white"); dr = ImageDraw.Draw(out)
    for i, (n, im, s) in enumerate(ims):
        x = pad + i * (W // 2 - 20)
        dr.text((x, 36), n, font=font(42, True), fill=INK)
        dr.text((x + dr.textlength(n, font=font(42, True)) + 22, 46), f"{s[0] * 25.4:.0f} {say('wide')}", font=font(30), fill=SUB)
        out.paste(im, (x, 120))
    keep(out, "journals.png")


def linescan():
    if LANG != "en":                                    # 圖上沒有說明字，三種語言共用
        return
    # EDS 線掃放大看：照片那一條、各元素的曲線、分區底色用同一個距離軸
    im, _ = pic(doc("linescan"), 400)
    keep(im.resize((1100, round(im.height * 1100 / im.width)), Image.LANCZOS), "line-scan.png")


def align():
    """同樣四張圖：各自匯出再貼到一起，和在 Pearlite 裡拼（座標軸對齊、同倍率的照片用一樣的比例尺）"""
    left = doc("photo", crop=[0.02, 0.03, 0.47, 0.60], sb_style="classic", sb_nm=2000)
    right = doc("photo", crop=[0.50, 0.30, 0.95, 0.87], sb_style="box", sb_nm=1000, sb_pos="lower left")
    bar = doc("bar", ylabel="Hardness (GPa)")
    line = doc("line", ylabel="Specific capacity (mAh g$^{-1}$)", aspect=0.62, ylim=[0, 27])
    four = [left, right, bar, line]
    for k, d in enumerate(four):
        auto = {**d, "id": f"p{k}", "name": f"p{k}", "options": {a: v for a, v in d["options"].items() if a != "sb_nm"}}     # 拼的時候比例尺長度用自動
        (_LIB / "Library" / f"p{k}.json").write_text(json.dumps(auto))
    m = doc("multi", sb_style="classic", sb_pos="lower right")
    t = m["tables"]["default:panels"]
    c = t["columns"].index("fig")
    for k in range(4):
        t["rows"][k][c] = f"id:p{k}"

    colw, gap, pad, top = 520, 46, 60, 190
    W = 2400
    made = []                                          # 左：每張自己的大小，縮到一樣寬，上緣對齊
    for d in four:
        f = server.build(d)
        f.canvas.draw()
        ax = f.axes[0].get_position()
        b = io.BytesIO(); f.savefig(b, dpi=400, facecolor="white"); plt.close("all"); b.seek(0)
        im = Image.open(b).convert("RGB")
        k = colw / im.width
        made.append((im.resize((colw, round(im.height * k)), Image.LANCZOS), ax))
    r0 = max(made[0][0].height, made[1][0].height) + 44
    H0 = r0 + max(made[2][0].height, made[3][0].height)
    f = server.build(m)
    f.canvas.draw()
    pos = [a.get_position() for a in f.axes[:4]]
    b = io.BytesIO(); f.savefig(b, dpi=400, facecolor="white"); plt.close("all"); b.seek(0)
    whole = Image.open(b).convert("RGB")
    rw = 2 * colw + gap
    whole = whole.resize((rw, round(whole.height * rw / whole.width)), Image.LANCZOS)
    H = top + max(H0, whole.height) + 50
    out = Image.new("RGB", (W, H), "white"); dr = ImageDraw.Draw(out)
    bad, good = (214, 60, 50), (20, 140, 90)
    x2 = W - pad - rw
    for x, a, b_, col in ((pad, "pasted", "p1", bad), (x2, "pearlite", "p2", good)):
        dr.text((x, 40), say(a), font=font(42, True), fill=INK)
        dr.text((x, 104), say(b_), font=font(30), fill=col)

    def dash(p, q, col):
        (xa, ya), (xb, yb) = p, q
        n = int(max(abs(xb - xa), abs(yb - ya)) // 16)
        for i in range(0, n, 2):
            dr.line([xa + (xb - xa) * i / n, ya + (yb - ya) * i / n, xa + (xb - xa) * (i + 1) / n, ya + (yb - ya) * (i + 1) / n], fill=col, width=3)
    for k, (im, ax) in enumerate(made):
        out.paste(im, (pad + (k % 2) * (colw + gap), top + (k // 2) * r0))
    for k, (im, ax) in enumerate(made):
        x, y = pad + (k % 2) * (colw + gap), top + (k // 2) * r0
        if k == 2:                                     # 第一張圖表的上下緣一路畫過去：隔壁那張對不上
            for v in (ax.y0, ax.y1):
                dash((x + im.width * ax.x0, y + im.height * (1 - v)), (x + 2 * colw + gap, y + im.height * (1 - v)), bad)
    out.paste(whole, (x2, top))
    charts = pos[2:4]
    for v in (charts[0].y0, charts[0].y1):
        yy = top + whole.height * (1 - v)
        dash((x2 + rw * charts[0].x0, yy), (x2 + rw, yy), good)
    keep(out, "auto-align.png")


def social():
    """GitHub 社群預覽：1280 × 640、1 MB 以內、不透明底色"""
    out = Image.new("RGB", (1280, 640), (246, 248, 251)); dr = ImageDraw.Draw(out)
    icon = Image.open(ROOT / "icon/AppIcon-ellipse-pearl-1024.png").convert("RGBA").resize((168, 168), Image.LANCZOS)
    out.paste(icon, (64, 84), icon)
    dr.text((76, 276), "Pearlite", font=font(84, True), fill=INK)
    for i, t in enumerate(say("tag")):
        dr.text((80, 388 + i * 54), t, font=font(42), fill=(70, 74, 82))
    im, _ = pic(doc("xrd", xlim=[10, 78]), 500)
    im = fit(im, 560, 520)
    x, y = 1280 - 50 - im.width, (640 - im.height) // 2
    dr.rounded_rectangle([x - 22, y - 22, x + im.width + 22, y + im.height + 22], 18, fill="white", outline=LINE, width=2)
    out.paste(im, (x, y))
    out.save(dest("social-preview.png"), optimize=True)


for LANG in ("en", "zh-TW", "zh-CN"):
    for f in (before_after, align, linescan, gallery, journals, social):
        f()
    print(LANG)
