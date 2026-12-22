"""打包時把使用手冊做成 HTML（從 App 的「輔助說明」打開）：guide-zh-Hant.md、guide-en.md；简体由繁體轉換
用法：build_manual.py <hans 工具> <Resources 資料夾>"""
import html
import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CSS = """
:root{color-scheme:light dark;--fg:#1d1d1f;--sub:#6e6e73;--line:#d2d2d7;--bg:#fff;--soft:#f5f5f7}
@media(prefers-color-scheme:dark){:root{--fg:#f5f5f7;--sub:#a1a1a6;--line:#424245;--bg:#1d1d1f;--soft:#2c2c2e}}
body{font:15px/1.65 -apple-system,"PingFang TC","PingFang SC",sans-serif;color:var(--fg);background:var(--bg);max-width:720px;margin:48px auto 96px;padding:0 24px}
h1{font-size:30px;line-height:1.25;margin:0 0 12px}h2{font-size:21px;margin:44px 0 10px}h3{font-size:16px;margin:26px 0 6px}
p{margin:10px 0}ul,ol{padding-left:22px}li{margin:5px 0}a{color:#0066cc;text-decoration:none}a:hover{text-decoration:underline}
@media(prefers-color-scheme:dark){a{color:#2997ff}}
nav{columns:2;margin:24px 0;padding:16px 20px;background:var(--soft);border-radius:10px}nav a{display:block;padding:2px 0}
table{border-collapse:collapse;width:100%;margin:14px 0;font-size:14px}th{text-align:left;color:var(--sub);font-weight:500}
th,td{padding:7px 12px 7px 0;border-bottom:1px solid var(--line);vertical-align:top}td:first-child{white-space:nowrap;padding-right:24px}
code{font:13px ui-monospace,Menlo,monospace;background:var(--soft);padding:1px 5px;border-radius:4px}
"""


def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    return re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)


def render(md, lang):
    out, toc, mode, n, title = [], [], None, 0, "Pearlite"

    def close():
        nonlocal mode
        if mode:
            out.append({"ul": "</ul>", "ol": "</ol>", "table": "</table>"}[mode])
        mode = None
    for line in md.split("\n"):
        if re.match(r"\|[-| ]+\|$", line):
            continue
        m = re.match(r"(#+) (.*)", line)
        kind = "ul" if line.startswith("- ") else "ol" if re.match(r"\d+\. ", line) else "table" if line.startswith("|") else None
        if kind != mode:
            close()
            if kind:
                out.append(f"<{kind}>")
        if m:
            lv, text = len(m.group(1)), inline(m.group(2))
            if lv == 1:
                title = text
                out.append(f"<h1>{text}</h1>")
            else:
                n += 1
                out.append(f'<h{lv} id="s{n}">{text}</h{lv}>')
                if lv == 2:
                    toc.append(f'<a href="#s{n}">{text}</a>')
        elif kind == "table":
            cells = [c.strip() for c in line.strip("|").split("|")]
            tag = "td" if mode == "table" else "th"
            out.append("<tr>" + "".join(f"<{tag}>{inline(c)}</{tag}>" for c in cells) + "</tr>")
        elif kind:
            out.append("<li>" + inline(re.sub(r"^(- |\d+\. )", "", line)) + "</li>")
        elif line.strip():
            out.append(f"<p>{inline(line)}</p>")
        mode = kind
    close()
    i = next(k for k, s in enumerate(out) if s.startswith("<h2"))
    out.insert(i, "<nav>" + "".join(toc) + "</nav>")
    return (f'<!DOCTYPE html>\n<html lang="{lang}"><head><meta charset="utf-8"><title>{title}</title>'
            f'<meta name="viewport" content="width=device-width"><style>{CSS}</style></head><body>\n' + "\n".join(out) + "\n</body></html>\n")


def main():
    tool, res = sys.argv[1], Path(sys.argv[2])
    hant = (HERE / "guide-zh-Hant.md").read_text(encoding="utf-8")
    hans = json.loads(subprocess.run([tool], input=json.dumps([hant]), capture_output=True, text=True, check=True).stdout)[hant]
    l10n = HERE.parent / "app" / "l10n"
    for a, b in json.loads((l10n / "zh-Hans-terms.json").read_text(encoding="utf-8")):
        hans = hans.replace(a, b)
    for lang, md in (("zh-Hant", hant), ("zh-Hans", hans), ("en", (HERE / "guide-en.md").read_text(encoding="utf-8"))):
        (res / f"manual-{lang}.html").write_text(render(md, lang), encoding="utf-8")
    print("使用手冊：3 種語言")


if __name__ == "__main__":
    main()
