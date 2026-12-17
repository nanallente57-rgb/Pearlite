#!/bin/zsh
# 做一份可以放進 App 的 Python：從這台電腦的 Python.framework 複製需要的部分＋ .venv 裡的套件，
# 去掉用不到的（測試、tkinter、SSL、curses…）和 Intel 的部分，函式庫改成用相對路徑找。
# 用法：python_runtime.sh <放到哪裡>；套件版本沒變就不重做。
set -e
ROOT=${0:A:h:h}
DEST=${1:A}
V=3.14
FW=/Library/Frameworks/Python.framework/Versions/$V
SITE="$ROOT/.venv/lib/python$V/site-packages"
KEY="$("$FW/bin/python$V" -V) $(ls "$SITE" | grep dist-info | tr '\n' ' ') $(md5 -q "$0")"
[[ -f "$DEST/.key" && "$(cat "$DEST/.key")" == "$KEY" ]] && exit 0

echo "整理 Python…"
rm -rf "$DEST"; mkdir -p "$DEST/bin" "$DEST/lib/python$V"
LIB="$DEST/lib/python$V"
rsync -a --exclude __pycache__ --exclude site-packages --exclude test --exclude tests --exclude idlelib --exclude tkinter \
  --exclude turtledemo --exclude turtle.py --exclude ensurepip --exclude venv --exclude lib2to3 --exclude pydoc_data --exclude curses \
  --exclude 'config-*' --exclude '*.a' \
  --exclude '_tkinter*' --exclude '_test*' --exclude '_xxtest*' --exclude 'xx*' --exclude '_ctypes_test*' \
  --exclude '_ssl.*' --exclude '_hashlib.*' --exclude '_curses*' --exclude 'readline.*' --exclude '_dbm.*' --exclude '_gdbm.*' \
  --exclude '_sqlite3.*' --exclude sqlite3 --exclude '_zstd.*' "$FW/lib/python$V/" "$LIB/"
rsync -a --exclude __pycache__ --exclude tests --exclude 'pip*' --exclude sample_data --exclude '*.pyi' --exclude '*.pxd' --exclude '*.h' \
  --exclude '*.a' --exclude '*.c' --exclude '*.lib' "$SITE/" "$LIB/site-packages/"

cp "$FW/Resources/Python.app/Contents/MacOS/Python" "$DEST/bin/PearliteEngine"
cp "$FW/Python" "$DEST/lib/libpython$V.dylib"
chmod -R u+w "$DEST"

# 只留 Apple 晶片的部分
find "$DEST" -type f \( -name '*.so' -o -name '*.dylib' -o -name PearliteEngine \) | while read -r f; do
  if [[ "$(lipo -archs "$f")" == *" "* ]]; then lipo "$f" -thin arm64 -output "$f.thin" && mv "$f.thin" "$f"; fi
done
chmod +x "$DEST/bin/PearliteEngine"
{ install_name_tool -id "@rpath/libpython$V.dylib" "$DEST/lib/libpython$V.dylib"
  install_name_tool -change "$FW/Python" "@executable_path/../lib/libpython$V.dylib" "$DEST/bin/PearliteEngine"
} 2>/dev/null
codesign --force --sign - "$DEST/lib/libpython$V.dylib" "$DEST/bin/PearliteEngine" 2>/dev/null

# 確認沒有任何檔案還指回系統上的 Python
bad=$(find "$DEST" -type f \( -name '*.so' -o -name '*.dylib' -o -name PearliteEngine \) -exec otool -L {} + | grep -v ':$' | grep 'Python.framework' || true)
[[ -z $bad ]] || { echo "還有檔案連到系統的 Python："; echo "$bad"; exit 1; }
PYTHONHOME="$DEST" "$DEST/bin/PearliteEngine" -m compileall -q -j 0 -s "$DEST" -p Pearlite/python --invalidation-mode unchecked-hash "$LIB" >/dev/null || true
PYTHONHOME="$DEST" PYTHONNOUSERSITE=1 "$DEST/bin/PearliteEngine" -B -c "import sys, matplotlib.pyplot, pandas, numpy, openpyxl, PIL.Image; assert all(p.startswith(sys.prefix) for p in sys.path if p), sys.path"
print -r -- "$KEY" > "$DEST/.key"
echo "Python 整理好了：$(du -sh "$DEST" | cut -f1 | tr -d ' ')"
