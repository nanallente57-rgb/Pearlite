# 顯示名稱：配色預覽
"""
00 配色預覽：把 figkit 裡每一組配色套在同一張分組柱狀圖上，方便挑選
輸出：output/palettes.png（看哪組喜歡，把它的名字填進範本設定區的 PALETTE）

怎麼挑：
  • 投稿首選色盲友善的（okabe、tol_*）；期刊風格那幾組（npg、aaas…）好看但不一定色盲友善
  • 柱子多、顏色要分得很開：okabe、tol_vibrant、aaas、lancet
  • 想要柔和、不刺眼：tol_muted、jama、npg
  • 淡色柱子配黑框：tol_light
  • 只能黑白印：gray，再加 HATCH 花紋
"""
import sys
from pathlib import Path

import numpy as np
from matplotlib.patches import Rectangle

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

from matplotlib import font_manager as fm

fk.setup()


def first_font(candidates):
    """回傳這台電腦上第一個找得到的字型（Mac 是蘋方、Windows 是微軟正黑體）。"""
    for name in candidates:
        try:
            fm.findfont(fm.FontProperties(family=name), fallback_to_default=False)
            return name
        except ValueError:
            pass
    return None


# 這張是給自己看的預覽，說明文字是中文，只有說明文字換中文字型（論文圖不需要）
CJK = first_font(["PingFang TC", "Heiti TC", "Microsoft JhengHei", "Noto Sans CJK TC"])

names = list(fk.PALETTES)
ncols = 3
nrows = int(np.ceil(len(names) / ncols))
fig, axs = fk.figure("double", height=62 * nrows, nrows=nrows, ncols=ncols)

# 示範數據：4 個條件 × 4 種材料
rng = np.random.default_rng(1)
means = np.array([[3, 4, 5, 6], [4, 5.5, 6.5, 8], [5, 6.5, 8, 9.5], [6, 7.5, 9, 11]], float)
errs = means * 0.07
cats = ["25", "200", "400", "600"]

for ax, name in zip(axs.flat, names):
    cols, desc = fk.PALETTES[name]
    k = 4
    bw = 0.8 / k
    x = np.arange(len(cats))
    for j in range(k):
        xs = x - 0.4 + bw * (j + 0.5)
        ax.bar(xs, means[j], bw * 0.9, color=cols[j], edgecolor="black",
               hatch=(fk.HATCHES[j] if name == "gray" else None), zorder=2)
        ax.errorbar(xs, means[j], yerr=errs[j], fmt="none", ecolor="black",
                    elinewidth=0.5, capthick=0.5, zorder=3)
    ax.set_xticks(x, cats)
    fk.categorical_x(ax)
    ax.set_ylim(0, 15.5)
    ax.set_yticks([0, 5, 10, 15])
    # 頂端一排色塊：這組全部的顏色和順序
    for i, c in enumerate(cols):
        ax.add_patch(Rectangle((0.03 + i * 0.094, 0.84), 0.085, 0.11, transform=ax.transAxes,
                               facecolor=c, edgecolor="black", lw=0.3, zorder=5))
    ax.set_title(f"{name}", loc="left", fontweight="bold", pad=2)
    ax.text(0.0, -0.13, desc, transform=ax.transAxes, ha="left", va="top",
            fontsize=fk._state["font"] - 0.5, color="0.2", fontfamily=CJK)

for ax in list(axs.flat)[len(names):]:
    ax.set_axis_off()

fk.save(fig, "palettes")
