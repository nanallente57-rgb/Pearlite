# 顯示名稱：柱＋線雙軸圖
"""
04 柱狀圖＋折線同一張圖（兩種性能、雙 y 軸，幾種材料）

適用：同一個 x（例如添加量）下有兩種性能要一起看，像「強度和延伸率」
      「容量和庫侖效率」「產率和選擇性」。一種畫成柱子（左軸）、一種畫成線（右軸）。
數據直接打在設定區的表格裡，或填檔名。用 MODE 切換：
  MODE = "mean" → DATA_MEAN：每列一組（材料＋x），兩種性能各一欄平均值、一欄誤差
  MODE = "raw"  → DATA_RAW ：每列一個試樣（一次量測），兩種性能各一欄，自動算 SD
設計重點：
  • 顏色代表材料、「柱子／線」代表哪一種性能——兩個意思分開，讀者才不會混
  • 圖例分兩組：一組講材料，一組講「柱＝左軸、線＝右軸」
  • 雙 y 軸容易被說誤導，兩軸都要從有意義的範圍開始，必要時改成上下兩張子圖
"""
import sys
from pathlib import Path

from matplotlib.lines import Line2D
from matplotlib.patches import Patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
MODE = "raw"            # "raw"：每列一個試樣／"mean"：輸入平均值和誤差

DATA_MEAN = """
material   content   strength   strength_error   elongation   elongation_error
Alloy A    0         309.437    2.509            28.693       0.659
Alloy A    1         341.633    16.461           24.89        0.596
Alloy A    2         373.45     10.32            22.147       0.92
Alloy A    3         386.623    6.798            20.1         0.851
Alloy A    4         395.86     13.378           16.97        1.062
Alloy B    0         343.623    17.688           22.363       0.67
Alloy B    1         372.243    19.939           19.133       1.129
Alloy B    2         409.96     6.255            16.37        1.133
Alloy B    3         415.8      4.719            13.643       0.875
Alloy B    4         416.187    13.924           11.8         0.531
"""

# 每個試樣一列（material, content, strength, elongation），30 列，所以放在檔案裡；
# 也可以照 DATA_MEAN 的寫法直接貼表格
DATA_RAW = "04_combo.csv"

XLABEL = "Additive content (wt%)"
YLABEL_LEFT = "Tensile strength (MPa)"      # 柱子用的左軸
YLABEL_RIGHT = "Elongation (%)"             # 線用的右軸
KIND_LABELS = ("Strength (left)", "Elongation (right)")   # 第二組圖例的文字
YLIM_LEFT = (0, 640)
YLIM_RIGHT = (0, 40)
PALETTE = None          # None＝預設；或 "npg"、"aaas"…（看 output/palettes.png）
OUT = "04_combo_bar_line" if MODE == "raw" else "04_combo_mean"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

df = fk.read(DATA_RAW if MODE == "raw" else DATA_MEAN)
err_s = "strength_error" if MODE == "mean" else None
err_e = "elongation_error" if MODE == "mean" else None
materials = list(dict.fromkeys(df["material"]))     # 照表格裡出現的順序
colors = fk.colors(len(materials))
contents = sorted(df["content"].unique())

fig, ax = fk.figure("single", aspect=0.78)

# ① 柱子（左軸）：強度。柱子用淡色，讓上面的線比較突出
width = 0.7
fk.grouped_bars(ax, df, x="content", hue="material", y="strength", yerr=err_s,
                order=contents, hue_order=materials,
                colors=[fk.lighten(c, 0.45) for c in colors], width=width, points=False)

# ② 線（右軸）：延伸率。把每個材料的點放在自己那根柱子的正中間
ax2 = fk.twin_y(ax)
bw = width / len(materials)
pos = {c: i for i, c in enumerate(contents)}
for j, (mat, c) in enumerate(zip(materials, colors)):
    sub = df[df["material"] == mat].copy()
    sub["x"] = sub["content"].map(pos) - width / 2 + bw * (j + 0.5)
    fk.line_err(ax2, sub, x="x", y="elongation", yerr=err_e, colors=[c],
                markers=[fk.MARKERS[j]], open_markers=True, ls="--")

# ③ 軸與範圍
ax.set_xticks(range(len(contents)), [f"{c:g}" for c in contents])
ax.set_xlabel(XLABEL)
ax.set_ylabel(YLABEL_LEFT)
ax2.set_ylabel(YLABEL_RIGHT)
ax.set_ylim(*YLIM_LEFT)
ax2.set_ylim(*YLIM_RIGHT)

# ④ 兩組圖例：材料（顏色）／性能（柱或線）
mat_handles = [Patch(facecolor=fk.lighten(c, 0.45), edgecolor="black", label=m)
               for m, c in zip(materials, colors)]
kind_handles = [Patch(facecolor="white", edgecolor="black", label=KIND_LABELS[0]),
                Line2D([], [], color="black", ls="--", marker="o", mfc="white",
                       label=KIND_LABELS[1])]
leg1 = ax.legend(handles=mat_handles, loc="upper left")
ax.add_artist(leg1)  # 加第二個圖例前先把第一個釘住
ax.legend(handles=kind_handles, loc="upper right")

fk.save(fig, OUT)
