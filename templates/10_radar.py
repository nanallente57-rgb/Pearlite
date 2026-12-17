# 顯示名稱：雷達圖
"""
10 雷達圖（幾種材料的多項性能一起比）

邊數自動跟著維度數：表格有幾個性能欄位，就畫幾邊形（3 個＝三角形、6 個＝六邊形…）。
數據直接打在下面的 DATA 裡：第一欄是材料，其餘每欄一個性能。
想加一個維度就多加一欄，想刪就刪一欄，圖會自己變成對應的邊數。

設計重點（雷達圖很好看，但也很容易誤導，所以要注意）：
  • 每個維度單位不同，所以各自換算到 0–1：RANGES 給每個維度的「最小, 最大」
    範圍要自己定、而且要合理，不然隨便改範圍就能讓某個材料看起來很強
  • 越小越好的維度（成本、過電位、極化…）放進 INVERT，反過來畫，讓「外圈＝比較好」
  • 維度 4–8 個、材料 2–4 種最好讀；太多就改用 02 的分組柱狀圖
  • 多邊形的面積會受維度順序影響，論文裡別拿面積下結論
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
# 數據：直接打在三個引號之間（從 Excel 複製幾格貼上也可以），也可以改成檔名 "my_radar.csv"
# 欄位之間用 Tab、逗號或「兩個以上空白」隔開；名稱有空白（Sample A）時至少隔兩個空白
DATA = """
material     Capacity   Rate   Retention   CE     Density   Cost
Sample A     148        62     78          97.2   1.6       3.6
Sample B     163        71     86          98.1   1.9       4.3
This work    182        85     94          99.4   2.2       2.9
"""

# 每個維度在圖上顯示的名稱（可以加單位、用 \n 換行）；沒寫的就直接用欄名
LABELS = {
    "Capacity":  "Specific capacity\n(mAh g$^{-1}$)",
    "Rate":      "Rate capability\n(%)",
    "Retention": "Capacity retention\n(%)",
    "CE":        "Coulombic\nefficiency (%)",
    "Density":   "Tap density\n(g cm$^{-3}$)",
    "Cost":      "Cost\n(USD kg$^{-1}$)",
}

# 每個維度的範圍（最小, 最大）；沒寫的自動用 0 到「好看的最大值」
RANGES = {
    "Capacity": (0, 200), "Rate": (0, 100), "Retention": (0, 100),
    "CE": (90, 100), "Density": (0, 2.5), "Cost": (0, 5),
}
INVERT = ["Cost"]        # 越小越好的維度
PALETTE = None           # None＝預設；或 "npg"、"tol_vibrant"…（看 output/palettes.png）
OUT = "10_radar"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)
df = fk.read(DATA)

fig, ax = fk.figure("single", aspect=0.92)
fk.radar(ax, df, ranges=RANGES, invert=INVERT, labels=LABELS)
fig.legend(loc="outside lower center", ncol=len(df), handlelength=1.4)

fk.save(fig, OUT)
