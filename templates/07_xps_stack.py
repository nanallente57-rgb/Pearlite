# 顯示名稱：XPS 分峰疊圖
"""
07 多個樣品的高解析 XPS 分峰疊圖（O 1s 為例；Ni 2p、C 1s 等都一樣）

數據：每個樣品一個 CSV（data/07_xps_O1s_<樣品>.csv），是分峰軟體匯出的表：
      BE（結合能）, raw（原始數據）, background（背景）, envelope（擬合包絡線）,
      再加每個成分一欄（欄名就是圖例上的名字；數值是「背景＋該成分」）
      CasaXPS、Avantage、XPSPEAK、Origin 的分峰結果都能匯出成這種表
設計重點：
  • XPS 的 x 軸習慣由大到小（高結合能在左）
  • 原始數據用空心小圓點、擬合用線、成分用半透明填色
  • 同一個成分在每個樣品都用同一個顏色；圖例只放一次
  • 右邊寫出每個樣品的成分比例（從匯出的數據直接算面積）
"""
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
XLABEL = "Binding energy (eV)"
YLABEL = "Intensity (a.u.)"
XLIM = (536, 526)       # XPS 由大到小
PALETTE = None
OUT = "07_xps_stack"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

samples = ["Pristine", "3%-Doped", "5%-Doped"]          # 由下往上
comps = ["Lattice O", "O vacancy", "Adsorbed O"]        # 要和 CSV 的欄名一致
comp_colors = fk.colors(3)                              # 跟著目前的配色
target = "O vacancy"                                    # 右邊要標比例的成分

fig, ax = fk.figure("single", aspect=1.05)
STEP = 1.25
for i, name in enumerate(samples):
    d = fk.read(f"07_xps_O1s_{name}.csv")
    base = i * STEP
    fk.xps_fit(ax, d, comps, colors=comp_colors, base=base, show_legend_labels=(i == 0))
    # 樣品名放左上（高結合能那側）
    ax.text(535.7, base + 0.55, name, ha="left", va="bottom")
    # 成分比例：每個成分扣掉背景後的面積
    areas = {c: np.trapezoid(d[c] - d["background"], d["BE"]) for c in comps}
    frac = areas[target] / sum(areas.values()) * 100
    ax.text(526.3, base + 0.55, f"O$_V$ {abs(frac):.0f}%", ha="right", va="bottom",
            color=comp_colors[comps.index(target)])

ax.set_xlim(*XLIM)
ax.set_xlabel(XLABEL)
fk.intensity_axis(ax, YLABEL)
ax.set_ylim(-0.05, (len(samples) - 1) * STEP + 1.25)
fig.legend(loc="outside upper center", ncol=3, columnspacing=0.8, handlelength=1.2)

fk.save(fig, OUT)
