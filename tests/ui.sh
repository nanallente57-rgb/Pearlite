#!/bin/zsh
# 介面截圖：zsh tests/ui.sh <en|zh-Hans|zh-Hant> <輸出資料夾> [風格 native|zeiss|claude]
# 先跑過 build.sh（用它包好的引擎和 Python）。UITEST_ONLY=fig-photo,project 只拍名字這樣開頭的頁
set -e
ROOT=${0:A:h:h}; LANGUAGE=$1; OUT=${2:A}; THEME=${3:-native}
T="$ROOT/build.noindex/uitest/Pearlite UI Test.app"
mkdir -p "$OUT" "$T/Contents/MacOS"
rm -rf "$T/Contents/Resources"; cp -Rc "$ROOT/build.noindex/Pearlite.app/Contents/Resources" "$T/Contents/Resources"
cp "$ROOT/app/Info.plist" "$T/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string app.pearlite.Pearlite.uitest "$T/Contents/Info.plist"
if [[ -z $(find "$T/Contents/MacOS/Pearlite" -newer "$ROOT/tests/ui/UITest.swift" -newer "$ROOT/tests/ui/Shots.swift" 2>/dev/null) || -n $(find "$ROOT/app/swift" -name '*.swift' -newer "$T/Contents/MacOS/Pearlite") ]]; then
  SRC=$(mktemp -d); cp "$ROOT"/app/swift/*.swift "$SRC/"          # 玻璃材質存不進圖片：測試版換成實色
  sed -i '' -e 's/\.glassEffect(/.solidGlass(/g' -e 's/buttonStyle(\.glassProminent)/buttonStyle(.borderedProminent)/g' -e 's/buttonStyle(\.glass)/buttonStyle(.bordered)/g' "$SRC"/*.swift
  xcrun swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 -parse-as-library -D UITEST \
    "$SRC"/*.swift "$ROOT"/tests/ui/*.swift -o "$T/Contents/MacOS/Pearlite"
fi
codesign --force --sign - "$T" 2>/dev/null
DATA=${$(mktemp -d):A}                    # 真正的路徑（/var 是捷徑）：App 才認得出圖庫裡的圖
"$ROOT/.venv/bin/python" "$ROOT/tests/mock_api.py" 8791 > "$OUT/api.log" 2>&1 & MOCK=$!
trap "kill $MOCK 2>/dev/null" EXIT
open -n -g -W "$T" --env UITEST_OUT="$OUT" --env UITEST_ONLY="${UITEST_ONLY:-}" --env UITEST_SHOTS="${UITEST_SHOTS:-}" --env UITEST_HEIGHT="${UITEST_HEIGHT:-}" --env PEARLITE_TEST_ROOT="$DATA" --env PEARLITE_TEST_API=http://127.0.0.1:8791 \
  --args -AppleLanguages "($LANGUAGE)" -uiTheme "$THEME" -ocrSource "${UITEST_OCR:-builtin}" -ApplePersistenceIgnoreState YES
rm -rf "$DATA"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$T" 2>/dev/null || true
echo "$(ls "$OUT"/*.png | wc -l | tr -d ' ') 張，在 $OUT"
