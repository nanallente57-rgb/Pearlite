"""引擎的其他指令：匯入、匯出、辨識表格、讀照片資訊。用法和 render_all.py 一樣：commands.py <引擎資料夾> <暫存資料夾> [--ocr]"""
import copy
import sys
from pathlib import Path

root, tmp = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
sys.path[:0] = [str(root / "engine"), str(root)]
import pandas as pd  # noqa: E402
import server  # noqa: E402
import specs  # noqa: E402

ok = server.handle
df = pd.DataFrame({"T": [300, 400, 500], "Sample A": ["1.0 ± 0.1", "2.0 ± 0.2", "3.0 ± 0.1"]})
df.to_excel(tmp / "a.xlsx", index=False); df.to_csv(tmp / "a.csv", index=False)
(tmp / "b.xy").write_text("10 1\n11 2\n12 5\n")
for f in ("a.xlsx", "a.csv", "b.xy"):
    r = ok({"cmd": "import", "path": str(tmp / f)})
    print("匯入", f, r.get("columns"), len(r.get("rows", [])))
for t in ("bar", "photo", "multi", "surface"):
    d = specs.BY_ID[t]["defaults"]
    doc = {"template": t, "mode": d.get("mode", specs.BY_ID[t]["modes"][0]["id"]), **copy.deepcopy({k: d[k] for k in ("tables", "options")})}
    r = ok({"cmd": "export", "doc": doc, "name": t, "formats": ["pdf", "png", "tiff", "svg"], "folder": str(tmp)})
    print("匯出", t, [f"{Path(p).suffix} {Path(p).stat().st_size // 1024}K" for p in r["files"]])
print("照片資訊", {k: v for k, v in specs.photo_meta(str(root / "data/14_sem_fei.tif")).items() if k != "bar"} if hasattr(specs, "photo_meta") else "")
if "--ocr" in sys.argv:
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(figsize=(4, 1.6)); ax.axis("off")
    ax.table(cellText=[["300", "8.95"], ["400", "12.13"], ["500", "13.84"]], colLabels=["T (K)", "Value"], loc="center").scale(1, 1.4)
    fig.savefig(tmp / "table.png", dpi=200)
    r = ok({"cmd": "ocr", "path": str(tmp / "table.png")})
    print("辨識", r.get("columns"), r.get("rows"))
