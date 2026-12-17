# 顯示名稱：參數折線圖
"""
03 性能隨參數變化的折線圖＋誤差棒（同一組材料、不同參數）

適用：退火溫度、摻雜量、壓力、循環次數…對某項性能的影響，幾種材料畫在同一張
數據直接打在設定區的表格裡（要讀檔也可以，把表格換成檔名）。用 MODE 切換：
  MODE = "mean" → DATA_MEAN：每列一個點（材料＋參數），填 平均值 value 和 誤差 error
  MODE = "raw"  → DATA_RAW ：每列一個點，後面接每次量測 r1, r2, r3…，自動算 SD
  ※ 折線圖兩種模式畫出來一樣，差別只在輸入格式
設計重點：
  • 每條線同時用「顏色＋點的形狀」區分，黑白印刷也分得出來
  • x 是有大小的數字就用折線；x 是互不相關的類別（樣品名）就用 01／02 的柱狀圖
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
MODE = "raw"            # "raw"：輸入每次量測／"mean"：輸入平均值和誤差

DATA_MEAN = """
material   anneal_T   value    error
Sample A   300        8.946    0.585
Sample A   400        12.13    0.24
Sample A   500        13.84    0.299
Sample A   600        13.235   0.894
Sample A   700        7.954    0.722
Sample B   300        8.135    1.163
Sample B   400        13.918   0.619
Sample B   500        18.446   1.227
Sample B   600        18.611   1.384
Sample B   700        13.329   0.929
Sample C   300        6.288    0.214
Sample C   400        12.177   1.375
Sample C   500        18.29    1.27
Sample C   600        23.919   1.816
Sample C   700        17.823   0.666
"""

DATA_RAW = """
material   anneal_T   r1       r2       r3
Sample A   300        8.421    8.841    9.576
Sample A   400        12.407   12       11.984
Sample A   500        13.983   13.497   14.041
Sample A   600        14.157   12.371   13.176
Sample A   700        7.743    8.758    7.36
Sample B   300        7.423    9.477    7.504
Sample B   400        14.546   13.9     13.308
Sample B   500        17.47    19.823   18.046
Sample B   600        20.114   17.389   18.331
Sample B   700        13.91    13.82    12.257
Sample C   300        6.229    6.525    6.109
Sample C   400        13.012   12.93    10.59
Sample C   500        17.248   17.918   19.705
Sample C   600        25.948   22.446   23.363
Sample C   700        18.197   18.218   17.054
"""

XLABEL = "Annealing temperature (°C)"
YLABEL = "Specific capacity (mAh g$^{-1}$)"
XLIM = (260, 740)
YLIM = (0, 27)
PALETTE = None          # None＝預設；或 "npg"、"tol_vibrant"…（看 output/palettes.png）
OUT = "03_line_param" if MODE == "raw" else "03_line_mean"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

df = fk.read(DATA_RAW if MODE == "raw" else DATA_MEAN)
if MODE == "raw" and "value" not in df.columns:
    df = fk.replicates(df, ["material", "anneal_T"])

fig, ax = fk.figure("single", aspect=0.72)

fk.line_err(ax, df, x="anneal_T", y="value", hue="material",
            yerr=("error" if MODE == "mean" else None))

ax.set_xlabel(XLABEL)
ax.set_ylabel(YLABEL)
ax.set_xlim(*XLIM)
ax.set_ylim(*YLIM)
fk.legend(ax, loc="upper left")   # 和 ax.legend 一樣，但圖例裡不畫誤差棒

fk.save(fig, OUT)
