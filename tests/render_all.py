"""把每一種圖、每一種輸入方式、每一個開關和選項都畫一遍，記下畫面和點擊區域。
改了引擎之後用來確認「沒動到的圖一模一樣」：
    <python> tests/render_all.py <引擎所在資料夾> <結果.json>        （資料夾裡有 engine/、figkit.py、data/）
    <python> tests/render_all.py --compare 舊.json 新.json
加 --shard 1/4 只畫其中四分之一（分幾份同時跑比較快）。
加 --fuzz 會另外把每個選項的每個值都試一遍（只看有沒有出錯）；--docs <資料夾> 連同存好的圖（.json）一起畫。"""
import copy
import hashlib
import io
import json
import sys
import traceback
from pathlib import Path

args = sys.argv[1:]
if args[0] == "--compare":
    a, b = (json.loads(Path(p).read_text()) for p in args[1:3])
    diff = [k for k in a["figs"] if a["figs"][k] != b["figs"].get(k)]
    print(f"比對 {len(a['figs'])} 張：{len(diff)} 張不同", diff, "少了：" + str(sorted(set(a['figs']) - set(b['figs']))) if set(a['figs']) - set(b['figs']) else "")
    print("出錯：", b["errors"])
    sys.exit(bool(diff or b["errors"]))

root, out = Path(args[0]).resolve(), Path(args[1])
sys.path[:0] = [str(root / "engine"), str(root)]
import numpy as np  # noqa: E402
import logging
import warnings

logging.getLogger("matplotlib").setLevel(logging.ERROR)
warnings.simplefilter("ignore")
import matplotlib.pyplot as plt  # noqa: E402
import server  # noqa: E402
import specs  # noqa: E402

figs, errors = {}, []


def draw(name, doc, keep=True):
    try:
        fig = server.build(copy.deepcopy(doc))
        fig.set_dpi(110)
        buf = io.BytesIO()
        fig.savefig(buf, format="rgba", dpi=110)
        hs = server.hits(fig, doc)
        json.dumps(server._plain(hs), allow_nan=False)
        if keep:
            boxes = [(h["id"], [round(float(v), 4) for v in h.get("rect", h.get("box", []))] if isinstance(h.get("rect", h.get("box")), (list, tuple)) else 0) for h in hs]
            figs[name] = hashlib.md5(buf.getvalue()).hexdigest() + hashlib.md5(json.dumps(boxes).encode()).hexdigest()
    except Exception as e:  # noqa: BLE001
        errors.append(f"{name}: {type(e).__name__}: {e} @ {traceback.extract_tb(e.__traceback__)[-1].lineno}")
    plt.close("all")


def doc_of(s, mode, options=None, tables=None):
    d = s["defaults"]
    return {"template": s["id"], "mode": mode, "tables": copy.deepcopy(tables or d["tables"]), "options": {**copy.deepcopy(d["options"]), **(options or {})}}


k, n = map(int, args[args.index("--shard") + 1].split("/")) if "--shard" in args else (1, 1)
for s in specs.SPECS[k - 1::n]:
    for m in s["modes"]:
        draw(f"{s['id']}/{m['id']}", doc_of(s, m["id"]))
        draw(f"{s['id']}/{m['id']}/empty", {**doc_of(s, m["id"]), "tables": {k: {**t, "rows": []} for k, t in s["defaults"]["tables"].items()}})
    for i, e in enumerate(s.get("examples", [])):
        draw(f"{s['id']}/example{i}", doc_of(s, s["defaults"].get("mode", s["modes"][0]["id"]), e.get("options"), e["tables"]))
    if "--fuzz" in args:
        for o in s["options"]:
            vals = {"toggle": [True, False], "number": ["0", "1", "37.5", "x", ""], "range": [["", ""], ["0", "1"], ["1", ""]]}.get(o["kind"])
            if vals is None and o.get("choices"):
                vals = [c[0] if isinstance(c, (list, tuple)) else c for c in o["choices"]]
            if vals is None and o["kind"] in ("cmap", "colormode", "palette"):
                vals = ["palette", "black", "viridis", "no-such-map"]
            for v in vals or ["", "測試 $x_2$"]:
                draw(f"{s['id']}/{o['key']}={v}", doc_of(s, s["defaults"].get("mode", s["modes"][0]["id"]), {o["key"]: v}))
if "--docs" in args:
    for f in sorted(Path(args[args.index("--docs") + 1]).glob("*.json")):
        draw(f"doc/{f.stem}", json.loads(f.read_text()))
out.write_text(json.dumps({"figs": figs, "errors": errors}, ensure_ascii=False))
print(f"{len(figs)} 張，出錯 {len(errors)}", *errors[:20], sep="\n  ")
