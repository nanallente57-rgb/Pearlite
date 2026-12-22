"""打包時產生介面語言的對照表。
收集所有要翻的字：Swift 的 T("…")、引擎的 tr("…")、範本規格（名稱、設定、選項、說明）、點圖小卡的標題；
English 查 en.json；简体用系統的繁→簡轉換（hans 小工具）＋zh-Hans-terms.json 的用詞，個別句子寫在 zh-Hans-fix.json。
用法：build.py <hans 工具> <Resources 資料夾>     只檢查：build.py --check"""
import ast
import glob
import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
APP, ROOT = HERE.parent, HERE.parent.parent
CJK = re.compile(r"[\u3400-\u9fff\u3000-\u3003\uff01-\uff5e]")     # 中文字和全形標點
# Swift 裡當資料用、不給人看的字（舊資料夾名稱、表格裡的值、檔案裡的標記、語言自己的名字）
DATA_WORDS = {"圖庫", "專案", "匯出", "是", "新論文", "新彙整", "未命名", "圖", "图", "圖 1", "圖 2-1", "图 1", "图 2-1", "繁體中文", "简体中文",
              "已輸出 ", "誤差", "误差", "標準差", "标准差", "偏差",
              "品粒", "晶粒", "産", "產"}
# 使用者取名時的預設名稱
EXTRA = ["新論文", "新彙整", "未命名", "範例數據"]


def swift_literals(src):
    """(開頭, 原文)；插值換成 {0}、{1}…，插值裡面的字串另外列出"""
    out, n = [], len(src)

    def string(i):                                   # i 在開頭的引號
        s, key, k = i, "", 0
        i += 1
        while src[i] != '"':
            if src[i] == "\\":
                c = src[i + 1]
                if c == "(":
                    key += "{%d}" % k
                    k += 1
                    i = code(i + 2, True)
                    continue
                if c == "u":
                    j = src.index("}", i)
                    key += chr(int(src[i + 3:j], 16))
                    i = j + 1
                    continue
                key += {"n": "\n", "t": "\t", "0": "\0"}.get(c, c)
                i += 2
                continue
            key += src[i]
            i += 1
        out.append((s, key))
        return i + 1

    def code(i, stop):
        depth = 0
        while i < n:
            c = src[i]
            if src.startswith("//", i):
                i = src.find("\n", i)
                if i < 0:
                    return n
            elif src.startswith("/*", i):
                i = src.index("*/", i) + 2
            elif src.startswith('#"', i):
                i = src.index('"#', i + 2) + 2
            elif src.startswith('"""', i):
                i = src.index('"""', i + 3) + 3
            elif c == '"':
                i = string(i)
            else:
                if c == "(":
                    depth += 1
                elif c == ")":
                    if stop and depth == 0:
                        return i + 1
                    depth -= 1
                i += 1
        return i
    code(0, False)
    return out


def collect():
    keys, bare = {}, []
    for f in sorted(glob.glob(str(APP / "swift" / "*.swift"))):
        src = open(f, encoding="utf-8").read()
        name = Path(f).stem
        for pos, key in swift_literals(src):
            if not CJK.search(key):
                continue
            if src[:pos].endswith("T("):
                keys.setdefault(key, name)
            elif name != "L10n":
                bare.append((name, src.count("\n", 0, pos) + 1, key))
    sys.path[:0] = [str(ROOT / "engine"), str(ROOT)]
    for p in (ROOT / "engine" / "server.py", ROOT / "engine" / "check.py", ROOT / "engine" / "specs.py"):
        for node in ast.walk(ast.parse(p.read_text(encoding="utf-8"))):
            if (isinstance(node, ast.Call) and getattr(node.func, "id", "") == "tr" and node.args
                    and isinstance(node.args[0], ast.Constant) and CJK.search(node.args[0].value)):
                keys.setdefault(node.args[0].value, p.stem)
            # 點圖小卡的標題：寫在圖上的屬性裡
            tagged = (any(getattr(t, "attr", "").startswith("_pearlite") for a in node.targets for t in ast.walk(a)) if isinstance(node, ast.Assign)
                      else isinstance(node, ast.Call) and getattr(getattr(node.func, "value", None), "attr", "").startswith("_pearlite"))
            if tagged:
                for c in ast.walk(node):
                    if isinstance(c, ast.Constant) and isinstance(c.value, str) and CJK.search(c.value):
                        keys.setdefault(c.value, p.stem)
            if isinstance(node, ast.Call) and getattr(node.func, "id", "") == "add" and len(node.args) >= 5:
                for c in ast.walk(node.args[4]):
                    if isinstance(c, ast.Constant) and isinstance(c.value, str) and CJK.search(c.value):
                        keys.setdefault(c.value, p.stem)
    import specs
    pub = specs.public_specs()

    def add(s):
        if isinstance(s, str) and CJK.search(s):
            if s.startswith("$") and "|" in s:
                s = s.split("|", 1)[1]
            keys.setdefault(s, "規格")

    def walk(x):
        if isinstance(x, dict):
            for k, v in x.items():
                if k in ("defaults", "rows") or (k == "tables" and isinstance(v, dict)):
                    continue
                if k == "examples":
                    for e in v:
                        add(e.get("name"))
                elif k in ("name", "desc", "title", "section", "help", "placeholder", "addTitle"):
                    add(v)
                elif k == "choices" and isinstance(v, list):
                    for c in v:
                        add(c[1] if isinstance(c, list) and len(c) > 1 else None)
                else:
                    walk(v)
        elif isinstance(x, list):
            for v in x:
                walk(v)
    walk(pub)
    for s in ["X 軸刻度", "Y 軸刻度", "左 Y 軸刻度", "右 Y 軸刻度", "維度名稱", "文字", "圖例"] + EXTRA:
        keys.setdefault(s, "server")
    return keys, bare


def main():
    keys, bare = collect()
    en = json.loads((HERE / "en.json").read_text(encoding="utf-8"))
    missing = [k for k in keys if k not in en]
    if sys.argv[1:] == ["--check"]:
        print(f"要翻的字 {len(keys)} 段；English 缺 {len(missing)} 段")
        for k in missing:
            print(f"  [{keys[k]}] {k!r}")
        print(f"沒有包 T() 的中文字 {len(bare)} 處")
        for b in bare:
            print("  ", *b)
        print("en.json 裡已經沒在用的：", [k for k in en if k not in keys])
        bad = [k for k in keys if k in en and set(re.findall(r"\{(\d+)", k)) - set(re.findall(r"\{(\d+)", en[k]))]
        print("插值對不上的：", bad)
        return
    tool, res = sys.argv[1], Path(sys.argv[2])
    raw = subprocess.run([tool], input=json.dumps(list(keys)), capture_output=True, text=True, check=True).stdout
    hans = json.loads(raw)
    terms = json.loads((HERE / "zh-Hans-terms.json").read_text(encoding="utf-8"))
    fix = json.loads((HERE / "zh-Hans-fix.json").read_text(encoding="utf-8"))
    for k in hans:
        for a, b in terms:
            hans[k] = hans[k].replace(a, b)
    hans.update({k: v for k, v in fix.items() if k in hans})
    dump = lambda p, d: p.write_text(json.dumps(d, ensure_ascii=False, indent=0), encoding="utf-8")  # noqa: E731
    dump(res / "en.json", {k: en[k] for k in keys if k in en})
    dump(res / "zh-Hans.json", hans)
    dump(res / "zh-Hans-terms.json", terms)
    for lang, copyright_ in (("zh-Hant", "論文圖工具，MIT 授權"), ("zh-Hans", "论文图工具，MIT 许可"), ("en", "Figures for papers. MIT License.")):
        (res / f"{lang}.lproj").mkdir(exist_ok=True)       # 有這幾個資料夾，系統的選單才會跟著變語言
        (res / f"{lang}.lproj" / "InfoPlist.strings").write_text(f'"NSHumanReadableCopyright" = "{copyright_}";\n', encoding="utf-8")
    print(f"介面語言：{len(keys)} 段" + (f"，English 還缺 {len(missing)} 段：{missing[:5]}…" if missing else "，English、简体都齊了"))
    left = [b for b in bare if b[2] not in DATA_WORDS and re.search(r"[\u3400-\u9fff]", b[2])]
    if left:
        print("注意，這些中文字沒有包 T()：", left[:5])


if __name__ == "__main__":
    main()
