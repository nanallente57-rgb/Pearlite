# 顯示名稱：XRD 疊圖
"""
06 多個樣品的 XRD 疊圖＋標準卡片（Raman、FTIR 等一維光譜也照這樣做）

數據：data/06_xrd_samples.csv   寬表：第一欄 2θ，其餘每欄一個樣品（和 Origin 工作表一樣）
      data/06_xrd_reference.csv two_theta, intensity, hkl（標準卡片的峰位、強度、晶面）
設計重點：
  • 每條歸一化（a.u.）後往上錯開，第一欄樣品在最下面；樣品名直接寫在曲線旁，不用圖例
  • y 軸是任意單位就不標數字
  • 標準卡片放在下方的窄子圖，和上面共用 x 軸
  • 晶面指數標在最上面那條的峰頂；雜相用符號（*）標出並在圖例說明
  • 灰色虛線對齊主峰，讓摻雜造成的峰位偏移一眼看得到
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import figkit as fk

# ═══ 設定區 ═══════════════════════════════════════════════════════════
XLABEL = "2θ (°)"
YLABEL = "Intensity (a.u.)"
XLIM = (10, 80)
REF_TEXT = "Reference (PDF #xx-xxxx)"   # 換成實際比對的卡片
PALETTE = None
OUT = "06_xrd_stack"
# ════════════════════════════════════════════════════════════════════

fk.setup(palette=PALETTE)

xrd = fk.read("06_xrd_samples.csv")
ref = fk.read("06_xrd_reference.csv")
x = xrd["two_theta"]
names = [c for c in xrd.columns if c != "two_theta"]   # 要換順序就直接寫清單
colors = ["black"] + fk.colors(2)   # 第一條（原始樣品）用黑色，其他跟著目前的配色

# 上：樣品（高 4 份）；下：標準卡片（高 1 份）；共用 x 軸、上下貼齊
fig, (ax, axr) = fk.figure("single", aspect=0.95, nrows=2, sharex=True,
                           gridspec_kw=dict(height_ratios=[4, 1], hspace=0))

OFFSET = 1.1
bases = fk.stack(ax, x, [xrd[n] for n in names], labels=names, colors=colors,
                 offset=OFFSET, label_side="left")

# 晶面指數：寫在最上面那條的峰頂上方；峰靠得近時轉 90° 才不會疊字
top = fk.norm01(xrd[names[-1]])
fk.peak_labels(ax, ref["two_theta"], ref["hkl"],
               fk.peak_y(x, top, bases[-1], ref["two_theta"] - 0.2, pad=0.04),
               rotation=90)

# 雜相：5%-Doped 在 35.6°、57.2° 多出來的峰
imp = [35.6, 57.2]
fk.mark_peaks(ax, imp, fk.peak_y(x, top, bases[-1], imp, pad=0.08), marker="*",
              color=colors[-1], label="Impurity phase")
ax.legend(loc="upper right", handletextpad=0.2)

# 對齊主峰 (200) 的虛線
for a in (ax, axr):
    a.axvline(43.28, color=fk.GRAY, lw=0.5, ls=":", zorder=0)

ax.set_ylim(-0.05, bases[-1] + 1.6)   # 上面留空間給晶面指數

# 標準卡片
fk.sticks(axr, ref["two_theta"], ref["intensity"], color="black")
fk.intensity_axis(axr, label="")
axr.set_ylim(0, 1.15)
axr.text(0.02, 0.88, REF_TEXT, transform=axr.transAxes,
         ha="left", va="top")
axr.set_xlabel(XLABEL)
axr.set_xlim(*XLIM)
ax.set_ylabel(YLABEL)

fk.save(fig, OUT)
