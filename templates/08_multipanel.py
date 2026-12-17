# 顯示名稱：多子圖拼版
"""
08 多張子圖拼成一張（雙欄寬、2 × 2，加 (a)(b)(c)(d) 標號）

論文裡一張 Figure 通常包含好幾張子圖。直接在程式裡排好，比之後在軟體裡一張張拼準：
  • 所有子圖的字級、線寬自動一致
  • 子圖標號自動對齊到每格最左上角
  • 改數據重跑就好，不用重新排版
要放電鏡照片、示意圖這類不是程式畫的東西：先在這裡留空格，或輸出後到 Affinity 再拼。
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

fk.setup()

fig, axs = fk.figure("double", height=118, nrows=2, ncols=2)
(a, b), (c, d) = axs

# (a) XRD 疊圖，標準卡片直接畫在同一格的最下面
xrd = fk.read("06_xrd_samples.csv")
ref = fk.read("06_xrd_reference.csv")
names = [n for n in xrd.columns if n != "two_theta"]
fk.sticks(a, ref["two_theta"], ref["intensity"], base=0, height=0.7)
a.text(11, 0.1, "Reference", ha="left", va="bottom")
fk.stack(a, xrd["two_theta"], [xrd[n] for n in names], labels=names,
         colors=["black"] + fk.colors(2), offset=1.1, label_side="left")
for line in a.lines:                       # 曲線整體往上挪，讓出卡片的位置
    line.set_ydata(line.get_ydata() + 1.0)
for t in a.texts[1:]:
    t.set_y(t.get_position()[1] + 1.0)
a.set_xlim(10, 80)
a.set_ylim(-0.05, 1.0 + 2 * 1.1 + 1.3)
a.set_xlabel("2θ (°)")

# (b) 柱狀圖＋數據點
fk.bar_points(b, fk.read("01_bar_points.csv"), x="sample",
              colors=fk.seq_colors(4, "Blues", 0.30, 0.85))
b.set_ylabel("Hardness (GPa)")
b.set_ylim(0, 12)

# (c) 性能隨參數變化
fk.line_err(c, fk.read("03_line_param.csv"), x="anneal_T", hue="material")
c.set_xlabel("Annealing temperature (°C)")
c.set_ylabel("Specific capacity (mAh g$^{-1}$)")
c.set_xlim(260, 740)
c.set_ylim(0, 27)
fk.legend(c, loc="upper left")

# (d) 文獻比較：先設座標和範圍再畫
d.set_xscale("log")
d.set_yscale("log")
d.set_xlim(80, 60000)
d.set_ylim(5, 100)
fk.plain_log_ticks(d, "y", [5, 10, 20, 50, 100])
fk.compare(d, fk.read("05_literature.csv"), fk.read("05_this_work.csv"))
d.set_xlabel("Power density (W kg$^{-1}$)")
d.set_ylabel("Energy density (Wh kg$^{-1}$)")

fk.label_panels(fig, axs)     # 自動加 (a)(b)(c)(d)
fk.save(fig, "08_multipanel")
