#!/bin/zsh
# 重錄 README 第一張動圖（線掃對齊照片 → 組圖）：zsh tests/scan_demo.sh <數據資料夾> [en zh-TW zh-CN]
# 數據：https://zenodo.org/records/3362837（CC BY 4.0）解壓後的「…/Nb3Sn TVL-190623-T3/Radial direction」
# 先跑過 build.sh；每種語言會跳出「Pearlite UI Test」約一分鐘，自己會關
set -e
ROOT=${0:A:h:h}; SRC=${1:A}; shift; PY="$ROOT/.venv/bin/python"
[[ $# -gt 0 ]] || set -- en zh-TW zh-CN
for L in "$@"; do
  D=$(mktemp -d); mkdir "$D/scan"
  cp "$SRC/T3_2.xls" "$D/scan/scan.xls"; cp "$SRC/T3_2.png" "$D/scan/raw.png"
  cp "$SRC/T3_Sub-elem structure.tif" "$D/scan/photo.tif"; cp "$SRC/T3 Overview.tif" "$D/scan/overview.tif"
  # 這條線掃在大照片上的真正位置（起點、終點，照片寬高的比例）：儀器截圖和大照片比對出來的，相關係數 0.96
  echo '[0.7378, 0.7525, 0.6014, 0.6656]' > "$D/scan/scan.json"
  UITEST_SHOTS=1 zsh "$ROOT/tests/ui.sh" "${${L/zh-TW/zh-Hant}/zh-CN/zh-Hans}" "$D" native 2> "$D/err.log"
  cat "$D/scan-log.txt"
  "$PY" -B "$ROOT/docs/images/make_scan.py" "$D" "$L"
  [[ -n $KEEP ]] && cp -R "$D" "$KEEP/$L"
  rm -rf "$D"
done
