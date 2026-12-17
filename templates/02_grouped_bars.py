# 顯示名稱：分組柱狀圖
"""
02 分組柱狀圖＋誤差棒（幾種材料 × 幾種條件）

適用：同一項性能，幾種材料在不同條件（溫度、濃度、時間…）下的比較
數據直接打在設定區的表格裡（要讀檔也可以，把表格換成檔名）。用 MODE 切換：
  MODE = "mean" → DATA_MEAN：每列一組（材料＋條件），填 平均值 value 和 誤差 error
  MODE = "raw"  → DATA_RAW ：每列一組，後面接每次量測 r1, r2, r3…，自動算 SD 並畫數據點
設計重點：
  • 一組裡的柱子不要超過 4–5 根，太多就改用 03 的折線圖
  • 柱狀圖的 y 軸一定從 0 開始，不然高度比例會誤導讀者
  • 配色分不太開時，換一組 PALETTE，或打開 HATCH 加花紋
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
MODE = "raw"            # "raw"：輸入每次量測（畫數據點）／"mean"：輸入平均值和誤差

# 名稱有空白（Sample A）時，欄位之間要用 Tab、逗號，或至少兩個空白
DATA_MEAN = """
material   temperature   value    error
Sample A   25            2.326    0.083
Sample A   200           3.826    0.218
Sample A   400           5.168    0.428
Sample A   600           6.898    0.518
Sample B   25            3.212    0.206
Sample B   200           4.908    0.201
Sample B   400           7.285    0.142
Sample B   600           9.245    0.698
Sample C   25            4.484    0.222
Sample C   200           7.226    0.845
Sample C   400           9.75     0.655
Sample C   600           12.459   0.547
"""

DATA_RAW = """
material   temperature   r1       r2       r3
Sample A   25            2.262    2.42     2.296
Sample A   200           3.624    3.797    4.057
Sample A   400           5.007    5.653    4.844
Sample A   600           6.921    6.369    7.404
Sample B   25            3.301    3.358    2.976
Sample B   200           5.139    4.783    4.801
Sample B   400           7.276    7.432    7.148
Sample B   600           8.898    8.788    10.048
Sample C   25            4.341    4.372    4.74
Sample C   200           6.26     7.593    7.826
Sample C   400           10.329   9.882    9.04
Sample C   600           13.064   12.001   12.312
"""

XLABEL = "Temperature (°C)"
YLABEL = "Conductivity (mS cm$^{-1}$)"
YLIM = (0, 16)          # 上面留一點空間給圖例
PALETTE = None          # None＝預設；或 "npg"、"aaas"、"tol_light"…（看 output/palettes.png）
HATCH = False           # True：每種材料再加一種花紋（黑白印刷也分得出）
OUT = "02_grouped_bars" if MODE == "raw" else "02_grouped_mean"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

df = fk.read(DATA_RAW if MODE == "raw" else DATA_MEAN)
if MODE == "raw" and "value" not in df.columns:
    df = fk.replicates(df, ["material", "temperature"])

fig, ax = fk.figure("single", aspect=0.72)

fk.grouped_bars(ax, df, x="temperature", hue="material", y="value",
                yerr=("error" if MODE == "mean" else None),
                hatches=(fk.HATCHES if HATCH else None))

ax.set_xlabel(XLABEL)
ax.set_ylabel(YLABEL)
ax.set_ylim(*YLIM)
ax.legend(loc="upper left")

fk.save(fig, OUT)
