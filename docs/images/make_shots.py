"""把 tests/shots.sh 錄的畫面做成 README 用的截圖和動圖：make_shots.py <畫面資料夾> <en|zh-TW|zh-CN>
make_shots.py <資料夾> --table：先畫好示範用的表格截圖（給 App 真的去辨識）"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT, D = Path(__file__).resolve().parent, Path(sys.argv[1])
LANG = sys.argv[2] if len(sys.argv) > 2 else "en"
HERE = ROOT if LANG.startswith(("en", "--")) else ROOT / LANG
ARIAL, HAN = "/System/Library/Fonts/Supplemental/Arial.ttf", "/System/Library/Fonts/STHeiti Medium.ttc"
STEPS = {"en": ("1  Select a table on your screen", "2  Pearlite reads the numbers", "3  Your figure is ready"),
         "zh-TW": ("1  框選螢幕上的表格", "2  數據自動填好", "3  圖就出來了"), "zh-CN": ("1  框选屏幕上的表格", "2  数据自动填好", "3  图就出来了")}
TABLE = [["Temperature (°C)", "As-milled", "Coated", "Doped"], ["300", "9.8", "11.2", "12.5"], ["400", "13.6", "15.9", "18.1"], ["500", "15.1", "19.4", "22.7"],
         ["600", "14.2", "20.8", "25.3"], ["700", "10.5", "16.7", "21.9"], ["800", "6.9", "11.8", "15.4"]]


def window(name, out):
    im = Image.open(D / f"{name}.png").convert("RGB")
    m = Image.new("L", im.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, im.width - 1, im.height - 1], 40, fill=255)
    bg = Image.new("RGB", (im.width + 8, im.height + 8), "white")
    ImageDraw.Draw(bg).rounded_rectangle([0, 0, bg.width - 1, bg.height - 1], 44, fill=(205, 205, 210))
    bg.paste(im, (4, 4), m)
    bg.resize((1800, round(1800 * bg.height / bg.width)), Image.LANCZOS).quantize(255, dither=Image.Dither.NONE).save(HERE / out, optimize=True)


def cursor(im, x, y, down):
    """Mac 的箭頭游標（白邊黑底）；按下時加一個淡圈"""
    if down:
        o = Image.new("RGBA", im.size, (0, 0, 0, 0))
        ImageDraw.Draw(o).ellipse([x - 26, y - 26, x + 26, y + 26], fill=(40, 120, 255, 70))
        im.paste(o, (0, 0), o)
    p = [(0, 0), (0, 33), (8, 26), (13, 39), (19, 36), (14, 24), (24, 24)]
    ImageDraw.Draw(im).polygon([(x + a, y + b) for a, b in p], fill="black", outline="white", width=3)


def edit():
    info = json.loads((D / "edit.json").read_text())
    px, py, pw, ph = info["paper"]
    frames, times = [], []
    for i, f in enumerate(info["frames"]):
        im = Image.open(D / f"edit-{i:03d}.png").convert("RGB")
        k = im.width / info["width"]
        cursor(im, f["x"] * k, f["y"] * k, f["down"])
        im = im.crop(tuple(round(v * k) for v in (px - 24, py - 24, px + pw + 24, py + ph + 24)))
        frames.append(im.resize((1000, round(1000 * im.height / im.width)), Image.LANCZOS)); times.append(round(f["hold"] * 1000))
    pal = frames[len(frames) // 2].quantize(160, dither=Image.Dither.NONE)
    out = [f.quantize(palette=pal, dither=Image.Dither.NONE) for f in frames]
    out[0].save(HERE / "click-to-edit.gif", save_all=True, append_images=out[1:], duration=times, loop=0, optimize=True, disposal=1)
    print("動圖", len(out), "格", sum(times) / 1000, "秒", (HERE / "click-to-edit.gif").stat().st_size // 1024, "KB")


def sheet():
    """一張試算表（畫出來的，不是哪個軟體的截圖）；回傳圖和表格的範圍"""
    k, f = 2, ImageFont.truetype(ARIAL, 26)
    ws, h, x0, y0 = [60, 250, 170, 170, 170, 170, 170], 46, 0, 0
    W, H = sum(ws), h * 11
    im = Image.new("RGB", (W, H), "white"); d = ImageDraw.Draw(im)
    for r in range(11):
        x = 0
        for c, w in enumerate(ws):
            head = r == 0 or c == 0
            if head:
                d.rectangle([x, r * h, x + w, r * h + h], fill=(240, 241, 243))
            d.rectangle([x, r * h, x + w, r * h + h], outline=(214, 216, 220), width=1)
            t = (chr(64 + c) if c else "") if r == 0 else str(r) if c == 0 else (TABLE[r - 1][c - 1] if r - 1 < len(TABLE) and c - 1 < 4 else "")
            if t:
                tw = d.textlength(t, font=f)
                d.text((x + (w - tw) / 2 if head else x + w - tw - 14, r * h + 8), t, font=f, fill=(90, 92, 98) if head else (25, 26, 30))
            x += w
    return im, (ws[0], h, ws[0] + sum(ws[1:5]), h * 8)


def ocr():
    W, H, bar = 1100, 700, 64
    f = ImageFont.truetype(ARIAL if LANG == "en" else HAN, 30, index=1 if LANG == "zh-CN" else 0)

    def base(step):
        im = Image.new("RGB", (W, H + bar), (244, 245, 247)); d = ImageDraw.Draw(im)
        d.rectangle([0, 0, W, bar], fill=(29, 78, 148)); d.text((28, 15), STEPS[LANG][step], font=f, fill="white")
        return im
    sh, box = sheet()
    k = 0.8
    sh = sh.resize((round(sh.width * k), round(sh.height * k)), Image.LANCZOS)
    sx, sy = (W - sh.width) // 2, bar + (H - sh.height) // 2
    frames, times = [], []
    bx = [sx + box[0] * k - 8, sy + box[1] * k - 8, sx + box[2] * k + 8, sy + box[3] * k + 8]
    for n in range(0, 11):                              # 拖出選取框
        e = n / 10
        e = e * e * (3 - 2 * e)
        im = base(0); im.paste(sh, (sx, sy))
        x1, y1 = bx[0] + (bx[2] - bx[0]) * e, bx[1] + (bx[3] - bx[1]) * e
        if n:
            dark = Image.new("RGBA", (W, H + bar), (0, 0, 0, 0)); dd = ImageDraw.Draw(dark)
            dd.rectangle([0, bar, W, H + bar], fill=(20, 24, 32, 70)); dd.rectangle([bx[0], bx[1], x1, y1], fill=(0, 0, 0, 0), outline=(255, 255, 255, 255), width=2)
            im.paste(dark, (0, 0), dark)
        d = ImageDraw.Draw(im); d.line([x1 - 13, y1, x1 + 13, y1], fill="black", width=2); d.line([x1, y1 - 13, x1, y1 + 13], fill="black", width=2)
        frames.append(im); times.append(700 if n == 0 else 60 if n < 10 else 600)
    for name, step, hold in (("ocr-1", 1, 700), ("ocr-2", 1, 2200), ("ocr-3", 2, 2800)):
        a = Image.open(D / f"{name}.png").convert("RGB")
        q = a.width / 1280
        a = a.crop(tuple(round(v * q) for v in (212, 54, 1280, 54 + 1068 * H / W)))
        im = base(step); im.paste(a.resize((W, H), Image.LANCZOS), (0, bar)); frames.append(im); times.append(hold)
    pal = Image.new("RGB", (W, (H + bar) * 2)); pal.paste(frames[-1], (0, 0)); pal.paste(frames[8], (0, H + bar)); pal = pal.quantize(200, dither=Image.Dither.NONE)
    out = [x.quantize(palette=pal, dither=Image.Dither.NONE) for x in frames]
    out[0].save(HERE / "screenshot-to-figure.gif", save_all=True, append_images=out[1:], duration=times, loop=0, optimize=True, disposal=1)
    print("識圖動圖", sum(times) / 1000, "秒", (HERE / "screenshot-to-figure.gif").stat().st_size // 1024, "KB")


if "--table" in sys.argv:
    im, b = sheet()
    im.crop((b[0] - 10, b[1] - 10, b[2] + 10, b[3] + 10)).save(D / "table.png")
    sys.exit()
HERE.mkdir(exist_ok=True)
window("app", "app.png")
edit()
ocr()
read = [r.split("\t") for r in (D / "ocr-read.txt").read_text().splitlines()]
print("辨識結果和表格一致：", read == TABLE, "" if read == TABLE else read)
