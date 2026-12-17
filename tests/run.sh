#!/bin/zsh
# 用 App 裡的 Python 跑 render_all.py：zsh tests/run.sh <結果.json> [--fuzz] [--docs 資料夾]
ROOT=${0:A:h:h}; R="$ROOT/build.noindex/Pearlite.app/Contents/Resources"
export PYTHONHOME="$R/python" PYTHONNOUSERSITE=1 PYTHONDONTWRITEBYTECODE=1 PEARLITE_L10N="$R" PEARLITE_DATA="${PEARLITE_DATA:-$HOME/Library/Application Support/Pearlite}"
exec "$R/python/bin/PearliteEngine" "$ROOT/tests/render_all.py" "$R" "$@"
