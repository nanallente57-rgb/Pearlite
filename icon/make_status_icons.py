"""
選單列的小圖示（單色，系統會依淺色／深色選單列自動換顏色），跟著 App 圖示的兩套：
  StatusIcon-spiral-blue(@2x).png   黃金螺線
  StatusIcon-phyllo-paper(@2x).png  向日葵葉序
  StatusIcon-ellipse-pearl(@2x).png 黃金橢圓
用法：.venv/bin/python icon/make_status_icons.py
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
PHI = (1 + 5 ** 0.5) / 2
SS = 8                                   # 先畫 8 倍大再縮小，邊緣才平滑


def spiral(px):
    n = px * SS
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    b = math.log(PHI) / (math.pi / 2)    # 每轉 90° 放大 φ 倍
    pts = [(math.exp(b * t), t) for t in [i * 0.02 for i in range(0, int(4.6 * math.pi / 0.02))]]
    raw = [(r * math.cos(t), -r * math.sin(t)) for r, t in pts]
    x0, x1 = min(x for x, _ in raw), max(x for x, _ in raw)
    y0, y1 = min(y for _, y in raw), max(y for _, y in raw)
    w = max(1, round(n * 0.09))
    scale = (n * 0.86 - w) / max(x1 - x0, y1 - y0)          # 依螺線實際範圍放大、置中
    ox, oy = (n - (x1 - x0) * scale) / 2 - x0 * scale, (n - (y1 - y0) * scale) / 2 - y0 * scale
    xy = [(ox + x * scale, oy + y * scale) for x, y in raw]
    d.line(xy, fill=255, width=w, joint="curve")
    for x, y in (xy[0], xy[-1]):
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=255)
    return im


def phyllo(px):
    n = px * SS
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    golden = math.pi * (3 - 5 ** 0.5)
    # 多放一些點、再裁成正圓：最外圈本來就排不滿一圈，直接畫會缺一塊、看起來不對稱
    count, cut = 40, 0.93
    keep = [k for k in range(1, count + 1) if math.sqrt(k) <= cut * math.sqrt(count)]
    rmax = math.sqrt(keep[-1])
    c = n * 0.42 / rmax
    for k in keep:
        r = c * math.sqrt(k)
        a = k * golden
        x, y = n / 2 + r * math.cos(a), n / 2 + r * math.sin(a)
        s = n * (0.028 + 0.03 * math.sqrt(k) / rmax)
        d.ellipse([x - s, y - s, x + s, y + s], fill=255)
    return im


def ellipse(px):
    """黃金橢圓：長短軸比 φ 的橢圓轉三個角度（小圖示只畫 3 個才清楚）"""
    n = px * SS
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    a = n * 0.44
    b = a / PHI
    for i in range(3):
        rot = math.pi * i / 3
        pts = [(n / 2 + a * math.cos(t) * math.cos(rot) - b * math.sin(t) * math.sin(rot),
                n / 2 + a * math.cos(t) * math.sin(rot) + b * math.sin(t) * math.cos(rot))
               for t in [j * 2 * math.pi / 400 for j in range(401)]]
        d.line(pts, fill=255, width=max(1, round(n * 0.06)), joint="curve")
    return im


def save(fn, name):
    for scale, suffix in ((1, ""), (2, "@2x")):
        px = 18 * scale
        mask = fn(px).resize((px, px), Image.LANCZOS)
        out = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        out.putalpha(mask)
        out.save(HERE / f"StatusIcon-{name}{suffix}.png")


save(spiral, "spiral-blue")
save(phyllo, "phyllo-paper")
save(ellipse, "ellipse-pearl")
print("ok")
