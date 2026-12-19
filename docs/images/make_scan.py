"""README 第一張動圖：儀器給的照片和線掃檔 → 自動分區 → 對齊照片 → 組圖。
make_scan.py <錄好的畫面資料夾> <en|zh-TW|zh-CN>      （畫面由 tests/scan_demo.sh 錄，素材是公開數據，見 README 最後）"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

D, LANG = Path(sys.argv[1]), sys.argv[2]
OUT = Path(__file__).resolve().parent / ("" if LANG == "en" else LANG)
ARIAL, HAN = "/System/Library/Fonts/Supplemental/Arial.ttf", "/System/Library/Fonts/STHeiti Medium.ttc"
W, H, BAR = 1000, 712, 60
SAY = {
    "en": ("1  From the microscope: a photo and a line scan file", "2  Drop in the line scan. Regions are found for you", "3  Add the photo. The scan line snaps to the layers",
           "4  Photo and elements share one distance axis", "5  Combine. Scale bars and axes are done", "Export to PDF, SVG or TIFF"),
    "zh-TW": ("1  儀器給你的：一張照片、一個線掃檔", "2  放入線掃檔，自動分出各個區域", "3  加上照片，掃描線會吸附到分層上", "4  照片和元素曲線，用同一個距離軸", "5  拼成一張，比例尺和座標軸都處理好了", "匯出 PDF、SVG 或 TIFF"),
    "zh-CN": ("1  仪器给你的：一张照片、一个线扫文件", "2  放入线扫文件，自动分出各个区域", "3  加上照片，扫描线会吸附到分层上", "4  照片和元素曲线，用同一个距离轴", "5  拼成一张，比例尺和坐标轴都处理好了", "导出 PDF、SVG 或 TIFF"),
}[LANG]


def font(n):
    return ImageFont.truetype(ARIAL, n) if LANG == "en" else ImageFont.truetype(HAN, n, index=1 if LANG == "zh-CN" else 0)


def board(k):
    im = Image.new("RGB", (W, H + BAR), (246, 247, 249)); d = ImageDraw.Draw(im)
    d.rectangle([0, 0, W, BAR], fill=(29, 78, 148)); d.text((26, 14), SAY[k], font=font(28), fill="white")
    return im


def put(im, pic, box):
    x0, y0, x1, y1 = box
    k = min((x1 - x0) / pic.width, (y1 - y0) / pic.height); p = pic.resize((round(pic.width * k), round(pic.height * k)), Image.LANCZOS)
    im.paste(p, (round((x0 + x1 - p.width) / 2), round((y0 + y1 - p.height) / 2)))


def view(name, box):
    """視窗截圖的一塊（1280×800 的座標），放大到整個畫面"""
    a = Image.open(D / f"{name}.png").convert("RGB"); q = a.width / 1280
    return a.crop(tuple(round(v * q) for v in box)).resize((W, H), Image.LANCZOS)


def shot(k, name, box=None):
    im = board(k); im.paste(view(name, box or WIN), (0, BAR)); return im


WIN = (212, 800 - 1068 * H / W, 1280, 800)                # 去掉側邊欄和最上面的工具列
ZOOM = (560, 396, 560 + 320, 396 + 320 * H / W)           # 掃描線附近
frames, times = [], []


def add(im, ms):
    frames.append(im); times.append(ms)


a = board(0); d = ImageDraw.Draw(a)                       # 1. 儀器原本給的
for x, w, f, t in ((24, 494, "photo.tif", "photo.tif"), (534, 442, "raw.png", {"en": "scan.xls, seen in the EDS software", "zh-TW": "scan.xls（儀器軟體畫的樣子）", "zh-CN": "scan.xls（仪器软件画的样子）"}[LANG])):
    d.rounded_rectangle([x, BAR + 110, x + w, BAR + 498], 12, fill="white", outline=(220, 223, 229), width=2)
    put(a, Image.open(D / "scan" / f).convert("RGB"), (x + 14, BAR + 124, x + w - 14, BAR + 484))
    d.text((x + 8, BAR + 516), t, font=font(25), fill=(70, 75, 85))
add(a, 2600)
add(shot(1, "scan-import"), 1300); add(shot(1, "scan-curves"), 2200)
n = sorted(D.glob("drag-[0-9]*.png"))[::2]
add(shot(2, n[0].stem), 900)


def mix(a, b, e):
    return tuple(p + (q - p) * e for p, q in zip(a, b))


for i, p in enumerate(n[1:], 1):                          # 拖的時候鏡頭慢慢拉近
    e = i / (len(n) - 1); add(shot(2, p.stem, mix(WIN, ZOOM, e * e * (3 - 2 * e))), 120)
times[-1] = 500
add(shot(2, "drag-snap", ZOOM), 1500)
add(shot(3, "scan-named"), 2600)
add(shot(4, "scan-panels"), 1500)
f = board(5); dr = ImageDraw.Draw(f); dr.rounded_rectangle([28, BAR + 26, W - 28, BAR + H - 26], 14, fill="white", outline=(220, 223, 229), width=2)
put(f, Image.open(D / "scan-final.png").convert("RGB"), (44, BAR + 42, W - 44, BAR + H - 42)); add(f, 3600)

# 共用一張色盤：64 階灰（照片）＋圖上真正的顏色。整張一起挑的話，灰階會把名額佔光，曲線的顏色就跑掉了
keys, tiny = [0, 2, len(frames) - 4, len(frames) - 3, len(frames) - 2, len(frames) - 1], []
for k in keys:
    tiny += [c for c in frames[k].get_flattened_data() if max(c) - min(c) > 24] if hasattr(frames[k], "get_flattened_data") else [c for c in frames[k].getdata() if max(c) - min(c) > 24]
tiny = tiny[::7]; c = Image.new("RGB", (len(tiny), 1)); c.putdata(tiny)
col = c.quantize(184, method=Image.Quantize.MAXCOVERAGE, dither=Image.Dither.NONE).getpalette()[:184 * 3]
pal = Image.new("P", (1, 1)); pal.putpalette((col + [v for g in range(64) for v in [round(g * 255 / 63)] * 3] + [246, 247, 249, 255, 255, 255]).__add__([0] * 768)[:768])
out = [x.quantize(palette=pal, dither=Image.Dither.NONE) for x in frames]
OUT.mkdir(exist_ok=True); p = OUT / "scan-to-figure.gif"
out[0].save(p, save_all=True, append_images=out[1:], duration=times, loop=0, optimize=True, disposal=1)
print(p.name, LANG, len(out), "格", round(sum(times) / 1000, 1), "秒", p.stat().st_size // 1024, "KB")
