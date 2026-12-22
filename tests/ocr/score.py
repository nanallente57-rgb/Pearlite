"""識圖考試打分數：經過引擎的整理步驟（去掉 Excel 的欄名列號、拆開 ±），和標準答案逐格比
用法：score.py <引擎資料夾> <考題資料夾> <辨識結果.json>"""
import json
import re
import sys
import unicodedata

root, d, res = sys.argv[1:4]
sys.path[:0] = [root + "/engine", root]
import server  # noqa: E402


def n(s):
    s = re.sub(r"[\s$\\{}]", "", unicodedata.normalize("NFKC", str(s)).replace("circ", "°").replace("mu", "μ").replace("^", ""))
    return s.replace("−", "-").replace("–", "-").replace("μ", "u").replace("µ", "u").replace("()", "")


cases = {c["file"]: c["rows"] for c in json.load(open(d + "/cases.json", encoding="utf-8"))}
tot = ok = full = 0
for r in json.load(open(res, encoding="utf-8")):
    want, got = server.clean_rows(cases[r["file"]]), server.clean_rows(r["rows"], ocr=True)
    same = len(want) == len(got) and all(len(a) == len(b) for a, b in zip(want, got))
    bad = [(i, j, w, got[i][j] if i < len(got) and j < len(got[i]) else None) for i, row in enumerate(want) for j, w in enumerate(row)
           if n(w) != n(got[i][j] if i < len(got) and j < len(got[i]) else "")]
    c = sum(map(len, want)); tot += c; ok += c - len(bad); full += same and not bad
    print(f"{r['file']:22}{'✓' if same and not bad else '✗'} {c - len(bad)}/{c}  {r['t']:.2f}s", bad[:5] or "", "" if same else f"形狀 {len(got)}×{max(map(len, got), default=0)}，應該 {len(want)}×{len(want[0])}")
print(f"整張全對 {full}/{len(cases)}，格子 {ok}/{tot}（{ok / tot:.1%}）")
