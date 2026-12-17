# 顯示名稱：柱狀圖＋誤差棒
"""
01 柱狀圖＋誤差棒（單一性能、多個樣品）

適用：比較不同樣品的同一項性能（硬度、比表面積、導電率、產率…）
數據直接打在下面設定區的表格裡，不用另外存檔（要讀檔也可以，把表格換成檔名）。
兩種輸入方式，用 MODE 切換：
  MODE = "mean" → 用 DATA_MEAN：每列一個樣品，填 平均值 value 和 誤差 error（Origin 的習慣）
  MODE = "raw"  → 用 DATA_RAW ：每列一個樣品，後面接每次量測（r1, r2, r3…，幾次都可以），
                  程式自動算平均值和 SD，並把每次量測畫成白點
圖說記得寫：誤差棒是 SD 還是 SEM、每組 n 是多少。
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))  # 讓範本找得到 figkit.py
import figkit as fk

# ═══ 設定區：大部分時候只要改這裡 ═══════════════════════════════════════
MODE = "raw"            # "raw"：輸入每次量測（畫數據點）／"mean"：輸入平均值和誤差

# 表格寫法：第一列是欄名；欄位之間用 Tab（從 Excel 貼上）、逗號、或「兩個以上空白」隔開
DATA_MEAN = """
sample     value    error
Pristine   8.175    0.386
1%-Doped   9.037    0.104
3%-Doped   10.487   0.125
5%-Doped   9.403    0.351
"""

DATA_RAW = """
sample     r1       r2      r3       r4      r5
Pristine   7.962    8.272   7.631    8.619   8.391
1%-Doped   8.983    8.975   9.222    8.993   9.01
3%-Doped   10.652   10.58   10.378   10.37   10.456
5%-Doped   9.293    9.398   9.874    9.535   8.913
"""
# 要改用檔案：DATA_RAW = "01_bar_points.csv"（data/ 裡的 CSV 或 Excel）

YLABEL = "Hardness (GPa)"     # y 軸標題：物理量 (單位)
XLABEL = ""                   # x 軸標題；樣品名已經寫在柱子下面，通常留空
YLIM = (0, 12)                # y 軸範圍；柱狀圖從 0 開始
PALETTE = None                # None＝預設；或 "npg"、"tol_muted"…（看 output/palettes.png）
SEQUENTIAL = True             # True：樣品有順序（摻雜 0→5%），用同一色系由淺到深
OUT = "01_bar_points" if MODE == "raw" else "01_bar_mean"   # 輸出檔名
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

# ① 讀數據 ─────────────────────────────────────────────────────────
df = fk.read(DATA_RAW if MODE == "raw" else DATA_MEAN)
if MODE == "raw" and "value" not in df.columns:
    df = fk.replicates(df, ["sample"])      # r1, r2, r3… 攤成每列一次量測

# ② 建圖：單欄寬，高＝寬 × 0.72 ───────────────────────────────────────
fig, ax = fk.figure("single", aspect=0.72)

# ③ 畫 ─────────────────────────────────────────────────────────────
n = df["sample"].nunique()
colors = fk.seq_colors(n, "Blues", 0.30, 0.85) if SEQUENTIAL else fk.colors(n)
summary = fk.bar_points(ax, df, x="sample", y="value", colors=colors,
                        yerr=("error" if MODE == "mean" else None))

# ④ 軸標題與範圍 ─────────────────────────────────────────────────────
ax.set_ylabel(YLABEL)
ax.set_xlabel(XLABEL)
ax.set_ylim(*YLIM)

# ⑤ 存檔：output/<OUT>.pdf（投稿）＋ .png（預覽）─────────────────────────
fk.save(fig, OUT)
print(summary.round(3).to_string(index=False))  # 平均值、誤差、n，寫圖說時對照
