#!/bin/zsh
# 編譯 Pearlite 並包成一個完整的 App（Python、繪圖引擎、範例都在裡面，別台 Mac 拖進「應用程式」就能用）
# 用法：zsh build.sh            做好放在 build.noindex/Pearlite.app
#       zsh build.sh --install   做好再換掉 /Applications/Pearlite.app（Pearlite 要先結束）
# 需要：Xcode Command Line Tools、python.org 的 Python 3.14、.venv（python3.14 -m venv .venv && .venv/bin/pip install -r requirements.txt）
# 27.x 的 Command Line Tools 缺 SwiftUI 的巨集外掛，有 26.5 SDK 就用它；要用別的：SDK=路徑 zsh build.sh
set -e
ROOT=${0:A:h}
SDK=${SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
[[ -d $SDK ]] || SDK=$(xcrun --sdk macosx --show-sdk-path)
OUT="$ROOT/build.noindex"                 # .noindex：Spotlight 不會把這份也列成一個 App
APP="$OUT/Pearlite.app"
RES="$APP/Contents/Resources"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

# 1. Python：只在第一次、或套件換了版本時重做（放在 build.noindex/python，之後直接複製）
zsh "$ROOT/app/python_runtime.sh" "$OUT/python"

# 2. App
xcrun swiftc -sdk "$SDK" -target arm64-apple-macos26.0 -parse-as-library -O "$ROOT"/app/swift/*.swift -o "$TMP/Pearlite"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$RES"
cp "$TMP/Pearlite" "$APP/Contents/MacOS/Pearlite"
cp "$ROOT/app/Info.plist" "$APP/Contents/Info.plist"

# 3. 引擎、範例數據、範本程式、圖示
mkdir -p "$RES/engine"
cp "$ROOT"/engine/*.py "$RES/engine/"
cp "$ROOT/figkit.py" "$ROOT/paper.mplstyle" "$RES/"
cp -R "$ROOT/data" "$RES/data"
mkdir -p "$RES/templates"; cp "$ROOT"/templates/[0-9][0-9]_*.py "$RES/templates/"
cp "$ROOT/icon/AppIcon-ellipse-pearl.icns" "$RES/AppIcon.icns"        # 內建的圖示（AppIcon.swift 的 standard 要一致）
cp "$ROOT"/icon/AppIcon-*.icns "$ROOT"/icon/StatusIcon-*.png "$RES/"
ditto "$OUT/python" "$RES/python"

# 4. 介面語言（繁體是原文；English、简体的對照表）和使用手冊
xcrun swiftc -sdk "$SDK" -O "$ROOT/app/l10n/hans.swift" -o "$TMP/hans"
"$ROOT/.venv/bin/python" -B "$ROOT/app/l10n/build.py" "$TMP/hans" "$RES"
"$ROOT/.venv/bin/python" -B "$ROOT/docs/build_manual.py" "$TMP/hans" "$RES"

# 5. 先編好 .pyc（包好之後 App 裡不能再寫東西）。-s、-p：.pyc 會記下原始檔的完整路徑（帶著使用者名稱），換成 Pearlite/…
for d in engine templates figkit.py; do
  PYTHONHOME="$RES/python" "$RES/python/bin/PearliteEngine" -m compileall -q -s "$RES" -p Pearlite --invalidation-mode unchecked-hash "$RES/$d"
done
find "$RES" -name .DS_Store -delete
xattr -cr "$APP"
# 成品裡不能有這台電腦的使用者名稱、家目錄
LEAK=$(grep -rlaE "$HOME|/Users/$(id -un)" "$APP" | head -5 || true)
[[ -z $LEAK ]] || { echo "這些檔案裡有個人路徑，停止打包："; echo "$LEAK"; exit 1; }

# 6. 簽名：.signing 檔裡寫自己的憑證名稱（固定用同一張，更新後「螢幕錄製」權限才不會失效）；沒有這個檔就用臨時簽名
IDENTITY=-
[[ -s "$ROOT/.signing" ]] && IDENTITY=$(<"$ROOT/.signing")
find "$RES/python" -type f \( -name '*.so' -o -name '*.dylib' -o -name PearliteEngine \) -print0 \
  | xargs -0 codesign --force --sign "$IDENTITY" --timestamp=none 2>/dev/null
codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
codesign --verify --strict --deep "$APP"
echo "已做好 $APP（$(du -sh "$APP" | cut -f1 | tr -d ' ')）"

# 7. 安裝
if [[ ${1:-} == --install ]]; then
  DEST=/Applications/Pearlite.app
  if pgrep -f '^/Applications/Pearlite(/Pearlite)?\.app/Contents/MacOS/Pearlite$' >/dev/null; then
    echo "Pearlite 正在執行，請先結束再安裝"; exit 1
  fi
  [[ -e $DEST ]] && mv "$DEST" "$TMP/old.app"
  ditto "$APP" "$DEST"
  touch "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
  mdimport "$DEST" 2>/dev/null || true
  echo "已安裝到 $DEST"
fi
