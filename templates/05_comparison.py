# 顯示名稱：文獻比較圖
"""
05 和文獻比較的散佈圖（Ragone 圖；Ashby 圖、強度–延展性圖也是同一種）

適用：把自己的結果放進文獻數據裡比較，證明「This work」比較好
數據：直接打在設定區的 LIT（文獻）和 THIS（自己）表格裡，或改成檔名
設計重點：
  • 文獻＝灰色空心點，自己的＝彩色實心星號，一眼就看到主角
  • 數據跨好幾個數量級就用對數座標
  • 文獻標號直接寫在點旁邊（Ref. 12…），比另外放一個長圖例好讀
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
# 文獻數據：label＝文獻標號，x、y＝數值；同一篇有好幾個點就寫好幾列（會連成線）
LIT = """
label     x       y
Ref. 12   135     17.32
Ref. 12   540     14.6
Ref. 12   2250    10.87
Ref. 12   8100    7.97
Ref. 15   165     26.18
Ref. 15   660     22.13
Ref. 15   2750    16.88
Ref. 15   9900    11.2
Ref. 21   120     36.24
Ref. 21   480     27.54
Ref. 21   2000    22.45
Ref. 21   7200    15.43
Ref. 24   240     22.48
Ref. 24   960     18.29
Ref. 24   4000    14.17
Ref. 24   14400   10.37
Ref. 30   195     40.08
Ref. 30   780     33.79
Ref. 30   3250    26.12
Ref. 30   11700   17.67
Ref. 33   300     30.49
Ref. 33   1200    23.98
Ref. 33   5000    18.03
Ref. 33   18000   13.57
"""

# 自己的數據
THIS = """
x       y
200     58
900     49.05
3500    40.97
12000   33.64
"""

XLABEL = "Power density (W kg$^{-1}$)"
YLABEL = "Energy density (Wh kg$^{-1}$)"
XLIM = (80, 60000)      # 右邊留空間給文獻標號
YLIM = (5, 100)
YTICKS = [5, 10, 20, 50, 100]   # 對數 y 軸要標的數字；None＝用 10¹、10² 的寫法
PALETTE = None
OUT = "05_comparison"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

lit = fk.read(LIT)        # 也可以改成檔名，例如 fk.read("05_literature.csv")
this = fk.read(THIS)

fig, ax = fk.figure("single", aspect=0.8)

# 先設好對數座標和範圍，再畫（文獻標號要靠範圍算位置、自動錯開）
ax.set_xscale("log")
ax.set_yscale("log")
ax.set_xlim(*XLIM)
ax.set_ylim(*YLIM)
if YTICKS:
    fk.plain_log_ticks(ax, "y", YTICKS)   # y 軸寫 5、10、20…，不寫 10¹

fk.compare(ax, lit, this, x="x", y="y", label="label")

ax.set_xlabel(XLABEL)
ax.set_ylabel(YLABEL)

fk.save(fig, OUT)
