# 顯示名稱：系列曲線＋小圖
"""
09 同一材料、不同參數的一組曲線（不錯開、疊在一起比）＋ 內插小圖

適用：不同退火溫度的 UV-vis／PL、不同掃速的 CV、不同溫度的 Raman…
      參數有大小順序 → 用「連續色帶」由淺到深，讀者一看就知道趨勢方向
數據：data/09_uvvis.csv     寬表：第一欄 x，其餘每欄一個參數
      data/09_bandgap.csv   內插小圖用：anneal_T, band_gap
設計重點：
  • 有順序的參數用連續色帶（viridis），不要用彩虹色或隨意配色
  • 用箭頭標出趨勢（例如吸收邊紅移），比在文字裡講清楚
  • 內插小圖（inset）放從主圖算出來的量，省一張子圖
"""
import sys
from pathlib import Path

from matplotlib.ticker import MultipleLocator

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
XLABEL = "Wavelength (nm)"
YLABEL = "Absorbance (a.u.)"
XLIM = (300, 800)
YLIM = (0, 1.9)
LEGEND_TITLE = "Annealing"
INSET_XLABEL = "T (°C)"
INSET_YLABEL = "E$_g$ (eV)"
PALETTE = None
OUT = "09_series_curves"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

uv = fk.read("09_uvvis.csv")
gap = fk.read("09_bandgap.csv")
x = uv["wavelength"]
series = [c for c in uv.columns if c != "wavelength"]
colors = fk.seq_colors(len(series))          # viridis：紫 → 綠

fig, ax = fk.figure("single", aspect=0.75)
for name, c in zip(series, colors):
    ax.plot(x, uv[name], color=c, label=name)

ax.set_xlabel(XLABEL)
ax.set_ylabel(YLABEL)
ax.set_xlim(*XLIM)
ax.set_ylim(*YLIM)
ax.yaxis.set_major_locator(MultipleLocator(0.5))   # 主刻度每 0.5 一格
ax.legend(loc="upper right", title=LEGEND_TITLE, title_fontsize=fk._state["font"] - 0.5)

# 趨勢箭頭：橫跨吸收邊，文字放在箭頭右邊（不壓在曲線上）
ax.annotate("", xy=(472, 0.95), xytext=(380, 0.95),
            arrowprops=dict(arrowstyle="->", lw=0.8, color="black"))
ax.text(477, 0.95, "Red shift", ha="left", va="center")

# 內插小圖：位置用「主圖的比例座標」[左, 下, 寬, 高]
ins = ax.inset_axes([0.50, 0.12, 0.30, 0.30])
ins.plot(gap["anneal_T"], gap["band_gap"], color="black", marker="o", ms=2.5, lw=0.8)
ins.set_xlabel(INSET_XLABEL, labelpad=1)
ins.set_ylabel(INSET_YLABEL, labelpad=1)
ins.tick_params(labelsize=fk._state["font"] - 1)
ins.xaxis.label.set_size(fk._state["font"] - 1)
ins.yaxis.label.set_size(fk._state["font"] - 1)

fk.save(fig, OUT)
