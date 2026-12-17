"""把 ui.sh 拍的圖拼成總覽：sheet.py <資料夾> <開頭> <輸出.png> [panel]   panel＝只留右邊的設定面板"""
import sys
from pathlib import Path
from PIL import Image
d, pre, out = Path(sys.argv[1]), sys.argv[2].split(","), sys.argv[3]
ims = []
for f in sorted(d.glob("*.png")):
    if any(f.stem.startswith(p) for p in pre):
        im = Image.open(f).convert("RGB")
        if "panel" in sys.argv:
            im = im.crop((int(im.width * 0.695), int(im.height * 0.06), im.width, im.height))
        ims.append(im.resize((im.width // 2, im.height // 2), Image.LANCZOS))
w, h = sum(i.width + 8 for i in ims), max(i.height for i in ims)
s = Image.new("RGB", (w, h), "white")
x = 0
for i in ims:
    s.paste(i, (x, 0)); x += i.width + 8
s.save(out); print(len(ims), s.size)
