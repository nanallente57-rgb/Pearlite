#!/bin/zsh
# 內建識圖考試：zsh tests/ocr.sh <暫存資料夾>
set -e
ROOT=${0:A:h:h}; D=${1:A}
"$ROOT/.venv/bin/python" "$ROOT/tests/ocr/make_cases.py" "$D"
xcrun swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 -O "$ROOT/app/swift/TableOCR.swift" "$ROOT/tests/ocr/main.swift" -o "$D/ocr-test"
"$D/ocr-test" "$D" > "$D/builtin.json"
"$ROOT/.venv/bin/python" -B "$ROOT/tests/ocr/score.py" "$ROOT" "$D" "$D/builtin.json"
