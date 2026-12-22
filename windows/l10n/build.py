"""Windows 版的介面語言對照表（在 Mac 上跑：繁→簡用系統的轉換；結果放進 ui/l10n/ 一起進版本庫，Windows 打包時直接用）。
字的來源：介面的 T('…')、後端的 tr("…")、引擎和範本規格。和 Mac 版一樣的句子查 app/l10n/en.json，Windows 才有的寫在旁邊的 en.json。
用法：python windows/l10n/build.py"""
import ast
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MAC = ROOT / "app" / "l10n"
sys.path.insert(0, str(MAC))
import build as mac  # noqa: E402

CJK = mac.CJK
# 後端裡當資料用、不給人看的字
NOT_WORDS = {"(（", ")）", "±(（", "radius|bond|lattice|mass|weight|半徑|半径|鍵|键|質量|质量", "、", "已輸出 ", "（", "／＼：＊？＂＜＞｜", r"(Figure|Fig\.|圖|图) S?[\d.\-]+\.(pdf|png|tiff|svg)", r"(?<=\d)\s*[±土士]\s*(?=\d)"}
keys, bare = {}, []
STR = r"'((?:\\.|[^'\\\n])*)'"
for f in sorted((HERE.parent / "ui").glob("*.js")):
    s = re.sub(r"/\*.*?\*/", "", f.read_text(encoding="utf-8"), flags=re.S)
    s = "\n".join(re.sub(r"(^|\s)//\s.*$", "", ln) for ln in s.split("\n"))
    un = lambda t: t.replace("\\'", "'").replace("\\n", "\n").replace("\\\\", "\\")  # noqa: E731
    for m in re.finditer(STR, s):
        t = un(m.group(1))
        if not CJK.search(t):
            continue
        if re.search(r"\b(T|tr)\($", s[:m.start()]):
            keys.setdefault(t, f.stem)
        else:
            bare.append((f.stem, s.count("\n", 0, m.start()) + 1, t))
for f in sorted((HERE.parent / "backend").glob("*.py")):
    tree = ast.parse(f.read_text(encoding="utf-8"))
    skip = {id(n.value) for n in ast.walk(tree) if isinstance(n, ast.Expr)}          # 說明文字
    for n in ast.walk(tree):
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and CJK.search(n.value) and id(n) not in skip and n.value not in NOT_WORDS and not re.search(r"\(\?[:<=!]|^\[.+\]$|^丿$", n.value):      # 比對用的規則不是給人看的
            keys.setdefault(n.value, f.stem)
ui = set(keys)
allmac, _ = mac.collect()
swift = {f.stem for f in (ROOT / "app" / "swift").glob("*.swift")}
for k, src in allmac.items():
    if src not in swift:                               # 引擎、範本規格的字；Swift 介面的字只拿 Windows 版也用到的
        keys.setdefault(k, src)
en = json.loads((MAC / "en.json").read_text(encoding="utf-8"))
more = json.loads((HERE / "en.json").read_text(encoding="utf-8"))
for t in {b[2] for b in bare} & set(en):               # 沒包 T() 但寫在清單裡、之後才翻的（例如佔位文字）
    keys.setdefault(t, "清單")
miss = [k for k in keys if k not in en and k not in more and k in ui]
with tempfile.TemporaryDirectory() as tmp:
    sdk = subprocess.run(["xcrun", "--show-sdk-path"], capture_output=True, text=True, check=True).stdout.strip()
    subprocess.run(["xcrun", "swiftc", "-sdk", sdk, str(MAC / "hans.swift"), "-o", f"{tmp}/hans"], check=True)
    hans = json.loads(subprocess.run([f"{tmp}/hans"], input=json.dumps(list(keys)), capture_output=True, text=True, check=True).stdout)
for k in hans:
    for a, b in json.loads((MAC / "zh-Hans-terms.json").read_text(encoding="utf-8")):
        hans[k] = hans[k].replace(a, b)
fix = json.loads((MAC / "zh-Hans-fix.json").read_text(encoding="utf-8"))
hans.update({k: v for k, v in fix.items() if k in hans})
out = HERE.parent / "ui" / "l10n"
out.mkdir(exist_ok=True)
for name, d in (("en", {k: more.get(k) or en[k] for k in keys if k in en or k in more}), ("zh-Hans", hans),
                ("zh-Hans-terms", json.loads((MAC / "zh-Hans-terms.json").read_text(encoding="utf-8")))):
    (out / f"{name}.json").write_text(json.dumps(d, ensure_ascii=False, indent=0, sort_keys=True) + "\n", encoding="utf-8")
print(f"{len(keys)} 段（介面 {len(ui)}）；English 還缺 {len(miss)} 段")
for k in miss:
    print(f"  [{keys[k]}] {k}")
print("沒包 T() 的中文字：")
for b in bare:
    print("  ", *b, "" if b[2] in en else "（對照表裡沒有）")
print("windows/l10n/en.json 裡沒在用的：", [k for k in more if k not in keys])
