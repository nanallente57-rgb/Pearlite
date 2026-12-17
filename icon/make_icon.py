"""
Pearlite 的 App 圖示：淺色底上畫一個「有數學美感」的圖案，當成一張論文圖版。

三套成品（PRESETS），都會產生，用 app/set_icon.sh 或 Pearlite 選單裡的 App Icon 切換：
  spiral-blue   黃金螺線＋淺藍漸層：斐波那契正方形拼成黃金矩形，螺線穿過每個方塊的角，
                角上的橙點像論文圖裡的數據點
  phyllo-paper  向日葵葉序＋紙色：第 n 個點放在 半徑 √n、角度 n × 137.5°（黃金角）的位置，
                就是向日葵種子的排法，像一張散佈圖；顏色用 plasma 色帶

  ellipse-pearl 黃金橢圓＋珍珠灰：長短軸比 = φ 的橢圓轉 8 個角度疊成玫瑰花紋，中心一個橙點

格線照 macOS 圖示規範：1024 畫布、824 圓角方形（直邊＋連續曲率圓角）、四周留 100、柔和陰影。
小尺寸（≤64 px）另外畫簡化版，縮小後才看得清楚。

執行：/Applications/Pearlite/.venv/bin/python icon/make_icon.py
產生：icon/AppIcon-<成品>.icns、icon/AppIcon-<成品>-1024.png
"""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
SS = 4                                   # 先畫 4 倍大再縮小，邊緣才平滑
PHI = (1 + 5 ** 0.5) / 2
GOLDEN_ANGLE = 360 * (1 - 1 / PHI)       # 137.507…°

# 底色（BG）：上、下兩個顏色做漸層；hair 是斐波那契正方形那種淡輔助線的顏色
BACKGROUNDS = {
    "paper": dict(top=(0xFC, 0xFA, 0xF5), bot=(0xEF, 0xE9, 0xDC), hair=(178, 196, 216)),  # 淺色紙
    "blue":  dict(top=(0xF3, 0xF8, 0xFD), bot=(0xCF, 0xE1, 0xF3), hair=(150, 178, 210)),  # 淺藍漸層
    "pearl": dict(top=(0xFA, 0xFA, 0xFC), bot=(0xE2, 0xE5, 0xEC), hair=(170, 180, 198)),  # 珍珠灰（冷調）
}
BG = "paper"
INK = (36, 58, 92)              # 深藍墨色：外框、刻度
HAIR = (178, 196, 216)          # 淡藍灰：輔助線
BLUE = (31, 86, 156)            # 主線：普魯士藍（延續 Pearlite 的藍）
ORANGE = (230, 140, 30)         # 點睛：暖橙


def squircle(cx, cy, half, r=185.4 / 412, n=4.6, k=120):
    """Apple 風格的圓角方形：四邊直線，四個角用 superellipse 做連續曲率。"""
    R = half * r * 1.3
    pts = []
    for qi, (sx, sy) in enumerate([(1, -1), (-1, -1), (-1, 1), (1, 1)]):
        ox, oy = cx + sx * (half - R), cy + sy * (half - R)
        t = np.linspace(0, np.pi / 2, k)
        if qi % 2 == 1:
            t = t[::-1]
        for a in t:
            pts.append((ox + sx * R * np.cos(a) ** (2 / n), oy + sy * R * np.sin(a) ** (2 / n)))
    return pts


def base_body(W, P, simple):
    """淺色紙底：上淺下暖的漸層＋極淡的紙紋。"""
    yy, xx = np.mgrid[0:W, 0:W] / W
    t = np.clip(yy * 0.85 + xx * 0.15, 0, 1)[..., None]
    top = np.array(BACKGROUNDS[BG]["top"], float)
    bot = np.array(BACKGROUNDS[BG]["bot"], float)
    rgb = top * (1 - t) + bot * t
    if not simple:
        rng = np.random.default_rng(11)
        grain = rng.normal(0, 1.6, (W // 2, W // 2))
        rgb = rgb + np.kron(grain, np.ones((2, 2)))[:W, :W][..., None]
    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB").convert("RGBA")


def ticks(d, box, P, simple, sides="lb"):
    """論文圖的圖框：四邊框線＋朝內刻度（sides 決定哪幾邊有刻度）。"""
    x0, y0, x1, y1 = box
    d.rectangle(box, outline=INK, width=int(P(12 if not simple else 22)))
    if simple:
        return
    tl, tw = P(26), int(P(9))
    for i in range(1, 5):
        gx = x0 + (x1 - x0) * i / 5
        gy = y0 + (y1 - y0) * i / 5
        if "b" in sides:
            d.line([gx, y1, gx, y1 - tl], fill=INK, width=tw)
        if "t" in sides:
            d.line([gx, y0, gx, y0 + tl], fill=INK, width=tw)
        if "l" in sides:
            d.line([x0, gy, x0 + tl, gy], fill=INK, width=tw)
        if "r" in sides:
            d.line([x1, gy, x1 - tl, gy], fill=INK, width=tw)


def dot(d, x, y, r, fill, ring=None, ring_w=0):
    d.ellipse([x - r, y - r, x + r, y + r], fill=fill, outline=ring, width=int(ring_w))


# ── 圖案一：黃金螺線 ─────────────────────────────────────────────────
def motif_spiral(body, P, simple):
    d = ImageDraw.Draw(body)
    # 黃金矩形：寬 = φ × 高，置中
    Wr = P(690 if not simple else 720)
    Hr = Wr / PHI
    x, y = P(512) - Wr / 2, P(512) - Hr / 2
    box = (x, y, x + Wr, y + Hr)
    w, h = Wr, Hr
    n_sq = 7 if simple else 9
    arcs, corners = [], []
    for i in range(n_sq):
        k = i % 4
        if k == 0:      # 正方形在左；圓心在它的右下角
            s = h; sq = (x, y, x + s, y + s); c = (x + s, y + s); a = (180, 270)
            start = (x, y + s); x, w = x + s, w - s
        elif k == 1:    # 在上；圓心在左下角
            s = w; sq = (x, y, x + s, y + s); c = (x, y + s); a = (270, 360)
            start = (x, y); y, h = y + s, h - s
        elif k == 2:    # 在右；圓心在左上角
            s = h; sq = (x + w - s, y, x + w, y + s); c = (x + w - s, y); a = (0, 90)
            start = (x + w, y); w = w - s
        else:           # 在下；圓心在右上角
            s = w; sq = (x, y + h - s, x + s, y + h); c = (x + s, y + h - s); a = (90, 180)
            start = (x + s, y + h); h = h - s
        arcs.append((c, s, a))
        corners.append(start)
        if not simple:  # 斐波那契正方形：淡淡的輔助線
            d.rectangle(sq, outline=BACKGROUNDS[BG]["hair"], width=int(P(5)))
    if simple:   # 小尺寸：框線細、螺線粗，縮小後主角才是螺線
        d.rectangle(box, outline=INK, width=int(P(16)))
    else:
        ticks(d, box, P, simple, sides="lb")
    lw = int(P(18 if not simple else 44))
    for (cx, cy), s, (a0, a1) in arcs:
        d.arc([cx - s, cy - s, cx + s, cy + s], a0, a1, fill=BLUE, width=lw)
    # 螺線經過的方塊角＝數據點（前幾個大、越往裡越小）；小尺寸只留起點一顆
    if not simple:
        for i, (px, py) in enumerate(corners[:6]):
            r = P(22 - i * 2.2)
            dot(d, px, py, r, fill=ORANGE, ring=(255, 255, 255), ring_w=P(5))
    else:
        px, py = corners[0]
        dot(d, px, py, P(46), fill=ORANGE)


# ── 圖案二：向日葵葉序（黃金角散佈圖）────────────────────────────────
def motif_phyllo(body, P, simple):
    """顏色用 matplotlib 的 plasma 色帶（感知均勻的連續色帶）：
    花心暖橙 → 粉紫 → 外圈深靛藍，就像範本裡「有順序的參數用連續色帶」。"""
    import matplotlib
    cmap = matplotlib.colormaps["plasma"]
    d = ImageDraw.Draw(body)
    box = (P(238), P(238), P(786), P(786))
    if simple:
        d.rectangle(box, outline=INK, width=int(P(14)))
    else:
        ticks(d, box, P, simple, sides="lbtr")
    cx, cy = P(512), P(512)
    N = 55 if simple else 240
    R = P(222 if not simple else 214)
    c = R / np.sqrt(N)
    for n in range(1, N + 1):
        t = n / N
        rgba = cmap(0.74 - 0.68 * t)                 # 0.74 暖橙 → 0.06 深靛藍
        col = tuple(int(255 * v) for v in rgba[:3])
        r = c * np.sqrt(n)
        th = np.deg2rad(n * GOLDEN_ANGLE)
        rad = P((6.5 + 4.5 * t) if not simple else (14 + 8 * t))
        dot(d, cx + r * np.cos(th), cy + r * np.sin(th), rad, fill=col)


# ── 圖案三：黃金橢圓玫瑰 ──────────────────────────────────────────────
def motif_ellipse(body, P, simple):
    W = body.size[0]
    # 和另外兩套一樣畫論文圖框（外框＋刻度），橢圓放在框裡
    d0 = ImageDraw.Draw(body)
    box = (P(238), P(238), P(786), P(786))
    if simple:
        d0.rectangle(box, outline=INK, width=int(P(14)))
    else:
        ticks(d0, box, P, simple, sides="lbtr")
    over = Image.new("RGBA", body.size, (0, 0, 0, 0))
    cx, cy = P(512), P(512)
    a = P(232 if not simple else 222)
    b = a / PHI
    n = 5 if simple else 8
    t = np.linspace(0, 2 * np.pi, 600)
    for i in range(n):
        rot = np.deg2rad(i * 180 / n)
        xs = cx + a * np.cos(t) * np.cos(rot) - b * np.sin(t) * np.sin(rot)
        ys = cy + a * np.cos(t) * np.sin(rot) + b * np.sin(t) * np.cos(rot)
        mix = i / max(n - 1, 1)
        col = tuple(int(v) for v in np.array(BLUE) * (1 - mix) + np.array((86, 180, 233)) * mix)
        ImageDraw.Draw(over).line(list(zip(xs, ys)) + [(xs[0], ys[0])], fill=col + (235,),
                                  width=int(P(11 if not simple else 22)), joint="curve")
    body.alpha_composite(over)
    d = ImageDraw.Draw(body)
    dot(d, cx, cy, P(30 if not simple else 50), fill=ORANGE, ring=(255, 255, 255), ring_w=P(6))


MOTIFS = {"spiral": motif_spiral, "phyllo": motif_phyllo, "ellipse": motif_ellipse}


def render(px: int, simple: bool, variant: str = "phyllo", bg: str | None = None) -> Image.Image:
    global BG
    if bg:
        BG = bg
    W = px * SS
    u = W / 1024.0
    P = lambda v: v * u

    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).polygon(squircle(P(512), P(512), P(412)), fill=255)

    # 陰影：往下 12、模糊 28；淺色圖示陰影稍淡
    sm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(sm).polygon(squircle(P(512), P(524), P(412)), fill=int(255 * 0.32))
    sm = sm.filter(ImageFilter.GaussianBlur(P(28) / 2))
    shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    shadow.putalpha(sm)

    body = base_body(W, P, simple)
    MOTIFS[variant](body, P, simple)
    body.putalpha(mask)

    # 淺色圖示放在淺色背景上要有邊：一圈很淡的深色描邊
    rim = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(rim).polygon(squircle(P(512), P(512), P(411)),
                                outline=(40, 50, 70, 40), width=max(1, int(P(3))))
    out = Image.alpha_composite(shadow, body)
    out = Image.alpha_composite(out, rim)
    return out.resize((px, px), Image.LANCZOS)


PRESETS = {
    "spiral-blue": ("spiral", "blue"),
    "phyllo-paper": ("phyllo", "paper"),
    "ellipse-pearl": ("ellipse", "pearl"),
}


def build(name: str) -> None:
    variant, bg = PRESETS[name]
    render(1024, False, variant, bg).save(HERE / f"AppIcon-{name}-1024.png")
    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir()
        for base in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                px = base * scale
                render(px, px <= 64, variant, bg).save(
                    iconset / f"icon_{base}x{base}{'' if scale == 1 else '@2x'}.png")
        subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o",
                        str(HERE / f"AppIcon-{name}.icns")], check=True)
    print(f"已產生 icon/AppIcon-{name}.icns")


if __name__ == "__main__":
    for name in (sys.argv[1:] or PRESETS):
        build(name)
