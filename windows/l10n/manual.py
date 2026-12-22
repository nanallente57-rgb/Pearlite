"""Windows 版的使用手冊：拿 docs/ 的同一份原稿，把 Mac 的說法換成 Windows 的，做成三種語言的網頁。
在 Mac 上跑（繁→簡用系統的轉換），結果放在 windows/manual/ 進版本庫，打包時直接放進去。
用法：python windows/l10n/manual.py"""
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "docs"))
import build_manual as mac  # noqa: E402

KEYS = [("⌃⌘=", "Ctrl+Shift+="), ("⌃⌘-", "Ctrl+="), ("⇧↩", "Shift+Enter"), ("⇧Tab", "Shift+Tab"), ("↩", "Enter")]
ZH = [("所有東西都在這台 Mac 上處理", "所有東西都在這台電腦上處理"), ("第一次使用要在「系統設定 › 隱私權與安全性 › 螢幕錄製」允許 Pearlite。", "也可以用 Win+Shift+S 截圖後按「貼上」。"),
      ("macOS 的文字辨識，不用另外安裝，離線使用。第一次約需半分鐘準備", "Windows 的文字辨識，離線使用。中文欄名要 Windows 裝有中文，數字要裝有 English 才讀得準"),
      ("介面語言、App 圖示、介面風格、選單列、識圖的辨識方式", "介面語言、介面風格、識圖的辨識方式"),
      ("`~/Library/Application Support/Pearlite`，可以從「輔助說明 › 資料夾」打開", "`%APPDATA%\\Pearlite`，可以從左上角選單的「資料夾」打開"),
      ("用新的 Pearlite 取代「應用程式」裡的舊版，資料不受影響", "先關閉 Pearlite，再用新版的資料夾取代舊的，資料不受影響"),
      ("把 Pearlite 移到垃圾桶", "刪除 Pearlite 所在的資料夾"), ("使用這台 Mac 安裝的字體", "使用這台電腦安裝的字體")]
EN = [("Everything runs on this Mac.", "Everything runs on this PC."), ("The first time, allow Pearlite in System Settings › Privacy & Security › Screen & System Audio Recording.", "You can also take a screenshot with Win+Shift+S and choose Paste."),
      ("Text recognition in macOS. Nothing to install, works offline. The first use takes about half a minute to prepare", "Text recognition in Windows. Works offline. Numbers are read best when English is one of your Windows languages"),
      ("interface language, app icon, interface style, menu bar and OCR", "interface language, interface style and OCR"),
      ("`~/Library/Application Support/Pearlite`. Open it from Help › Data Folder.", "`%APPDATA%\\Pearlite`. Open it from the menu at the top left › Data Folder."),
      ("replace the old Pearlite in Applications with the new one", "close Pearlite, then replace the old folder with the new one"),
      ("move Pearlite to the Trash", "delete the folder Pearlite is in"), ("installed on this Mac", "installed on this PC")]
CSS = [("-apple-system,\"PingFang TC\",\"PingFang SC\",sans-serif", "\"Segoe UI\",\"Microsoft JhengHei UI\",\"Microsoft YaHei UI\",sans-serif"), ("ui-monospace,Menlo,monospace", "Consolas,monospace")]


def windows(s, pairs):
    for a, b in pairs:
        if a not in s:
            sys.exit(f"手冊原稿改過了，找不到：{a}")
        s = s.replace(a, b)
    for a, b in KEYS:
        s = s.replace(a, b)
    s = re.sub(r"([⌃⌥⇧]*)⌘(\S)", lambda m: "Ctrl+" + "".join({"⌃": "", "⌥": "Alt+", "⇧": "Shift+"}[c] for c in m[1]) + m[2], s)
    left = re.search(r".*(?:[⌘⌥⌃⇧]|\bMac\b|macOS|Finder|訪達).*", s)
    if left:
        sys.exit(f"還有 Mac 的說法：{left[0]}")
    return s


hant = windows((ROOT / "docs/guide-zh-Hant.md").read_text(encoding="utf-8"), ZH)
with tempfile.TemporaryDirectory() as tmp:
    sdk = subprocess.run(["xcrun", "--show-sdk-path"], capture_output=True, text=True, check=True).stdout.strip()
    subprocess.run(["xcrun", "swiftc", "-sdk", sdk, str(ROOT / "app/l10n/hans.swift"), "-o", f"{tmp}/hans"], check=True)
    hans = json.loads(subprocess.run([f"{tmp}/hans"], input=json.dumps([hant]), capture_output=True, text=True, check=True).stdout)[hant]
for a, b in json.loads((ROOT / "app/l10n/zh-Hans-terms.json").read_text(encoding="utf-8")):
    hans = hans.replace(a, b)
out = ROOT / "windows" / "manual"
out.mkdir(exist_ok=True)
for lang, md in (("zh-Hant", hant), ("zh-Hans", hans), ("en", windows((ROOT / "docs/guide-en.md").read_text(encoding="utf-8"), EN))):
    page = mac.render(md, lang)
    for a, b in CSS:
        page = page.replace(a, b)
    (out / f"manual-{lang}.html").write_text(page, encoding="utf-8")
print("使用手冊：3 種語言")
