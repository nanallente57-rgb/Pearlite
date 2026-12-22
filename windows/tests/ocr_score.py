"""內建識圖打分數：ocr_score.py <App 或原始碼資料夾> <考題資料夾> <data.json>；印出只讀整張、沒有英文辨識、App 實際用的成績"""
import contextlib
import io
import json
import os
import runpy
import sys
from pathlib import Path

app, cases, data = (Path(p).resolve() for p in sys.argv[1:4])
os.environ.setdefault("PEARLITE_DATA", str(cases / "data"))
os.environ.setdefault("PEARLITE_CACHE", str(cases / "cache"))
sys.path.insert(0, str(app / "backend" if (app / "backend").exists() else app / "windows" / "backend"))
import ocr  # noqa: E402

d = json.loads(data.read_text(encoding="utf-8"))
print("辨識語言", d[0]["language"])
for name, k in (("只讀整張", "first"), ("沒有英文辨識", "alone"), ("App 實際用的", "words")):
    if d[0].get(k) is None:
        continue
    f = cases / f"{k}.json"
    f.write_text(json.dumps([{"file": r["file"], "rows": ocr.table_from_words(r[k]), "t": r["t"]} for r in d], ensure_ascii=False), encoding="utf-8")
    sys.argv = ["score.py", str(app), str(cases), str(f)]
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        runpy.run_path(str(Path(__file__).resolve().parents[2] / "tests" / "ocr" / "score.py"), run_name="__main__")
    print(f"── {name} ──\n" + (out.getvalue() if k == "words" else out.getvalue().strip().splitlines()[-1]))
