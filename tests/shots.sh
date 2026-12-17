#!/bin/zsh
# 重做 README 的 App 截圖和動圖（三種語言）：zsh tests/shots.sh [en zh-TW zh-CN]
# 先跑過 build.sh；每種語言會跳出「Pearlite UI Test」約一分鐘，自己會關
set -e
ROOT=${0:A:h:h}; PY="$ROOT/.venv/bin/python"
[[ $# -gt 0 ]] || set -- en zh-TW zh-CN
for L in "$@"; do
  D=$(mktemp -d); "$PY" -B "$ROOT/docs/images/make_shots.py" "$D" --table
  UITEST_SHOTS=1 zsh "$ROOT/tests/ui.sh" "${${L/zh-TW/zh-Hant}/zh-CN/zh-Hans}" "$D" native
  "$PY" -B "$ROOT/docs/images/make_shots.py" "$D" "$L"
  rm -rf "$D"
done
