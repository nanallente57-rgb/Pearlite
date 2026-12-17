"""
figkit.py — 論文圖共用工具（templates/ 裡的範本都靠它）

最短用法：
    import figkit as fk
    fk.setup()                          # 套用 paper.mplstyle 和期刊字級
    fig, ax = fk.figure("single")       # 單欄寬的圖
    ...畫圖...
    fk.save(fig, "我的圖")               # 存到 output/：PDF（投稿）＋ PNG（預覽）

整套換期刊：改下面的 JOURNAL，或在範本裡寫 fk.setup("nature")。
"""
from __future__ import annotations

import io
import os
from pathlib import Path

import numpy as np
import pandas as pd
import matplotlib as mpl
import matplotlib.pyplot as plt
from matplotlib.ticker import AutoMinorLocator, NullLocator

ROOT = Path(__file__).resolve().parent
DATA = ROOT / "data"
OUTPUT = Path(os.environ.get("PEARLITE_OUTPUT") or ROOT / "output")      # App 執行範本程式時存到它的匯出資料夾

# ════════════════════════════════════════════════════════════════════
# 1. 期刊設定
# ════════════════════════════════════════════════════════════════════
JOURNAL = "acs"  # nature / acs / elsevier / rsc / wiley

# 寬度單位 mm；font＝內文字級（pt，最終印刷大小）；panel＝子圖標號格式
# 數字來源見使用手冊「參考來源」。投稿前請再對一次該期刊最新的作者須知。
JOURNALS = {
    "nature":   dict(single=89.0, onehalf=120.0, double=183.0, font=7, panel="{}"),
    "acs":      dict(single=82.5, onehalf=120.0, double=177.8, font=7, panel="({})"),
    "elsevier": dict(single=90.0, onehalf=140.0, double=190.0, font=7, panel="({})"),
    "rsc":      dict(single=83.0, onehalf=120.0, double=171.0, font=7, panel="({})"),
    "wiley":    dict(single=85.0, onehalf=120.0, double=175.0, font=7, panel="{})"),     # Wiley（Adv. Mater. 等）：a) b)
}

# ════════════════════════════════════════════════════════════════════
# 2. 配色與標記
# ════════════════════════════════════════════════════════════════════
PALETTE = "okabe"  # 預設配色；各組長相見 output/palettes.png（跑 palettes_preview.py 產生）

# 名稱 → (色碼清單, 說明)。色碼出處：
#   okabe        Okabe & Ito (2008)
#   tol_*        Paul Tol（經 SciencePlots 收錄）
#   npg、aaas…   ggsci（nanxstats/ggsci）仿各期刊風格的配色
PALETTES = {
    "okabe":       (["#0072B2", "#D55E00", "#009E73", "#CC79A7", "#E69F00", "#56B4E9", "#000000", "#F0E442"],
                    "Okabe–Ito：色盲友善、飽和、對比強（預設）"),
    "tol_bright":  (["#4477AA", "#EE6677", "#228833", "#CCBB44", "#66CCEE", "#AA3377", "#BBBBBB"],
                    "Paul Tol bright：色盲友善、明亮"),
    "tol_vibrant": (["#0077BB", "#EE7733", "#009988", "#EE3377", "#33BBEE", "#CC3311", "#BBBBBB"],
                    "Paul Tol vibrant：色盲友善、鮮豔"),
    "tol_muted":   (["#332288", "#CC6677", "#117733", "#DDCC77", "#88CCEE", "#882255", "#44AA99", "#999933", "#AA4499"],
                    "Paul Tol muted：色盲友善、柔和沉穩"),
    "tol_light":   (["#77AADD", "#EE8866", "#44BB99", "#EEDD88", "#FFAABB", "#99DDFF", "#BBCC33", "#AAAA00"],
                    "Paul Tol light：色盲友善、淡色，適合柱子"),
    "npg":         (["#E64B35", "#4DBBD5", "#00A087", "#3C5488", "#F39B7F", "#8491B4", "#91D1C2", "#DC0000", "#7E6148", "#B09C85"],
                    "Nature 風格（ggsci npg）"),
    "aaas":        (["#3B4992", "#EE0000", "#008B45", "#631879", "#008280", "#BB0021", "#5F559B", "#A20056", "#808180"],
                    "Science 風格（ggsci aaas）"),
    "lancet":      (["#00468B", "#ED0000", "#42B540", "#0099B4", "#925E9F", "#FDAF91", "#AD002A", "#ADB6B6"],
                    "Lancet 風格（ggsci lancet）"),
    "nejm":        (["#BC3C29", "#0072B5", "#E18727", "#20854E", "#7876B1", "#6F99AD", "#FFDC91", "#EE4C97"],
                    "NEJM 風格（ggsci nejm）"),
    "jama":        (["#374E55", "#DF8F44", "#00A1D5", "#B24745", "#79AF97", "#6A6599", "#80796B"],
                    "JAMA 風格（ggsci jama）：低飽和、穩重"),
    "jco":         (["#0073C2", "#EFC000", "#868686", "#CD534C", "#7AA6DC", "#003C67", "#8F7700", "#3B3B3B"],
                    "JCO 風格（ggsci jco）"),
    "gray":        (["#252525", "#737373", "#BDBDBD", "#F0F0F0", "#525252", "#969696", "#D9D9D9"],
                    "灰階：黑白印刷用（柱狀圖建議再打開 HATCH 花紋）"),
}

# 舊名稱保留（範本或你自己的程式裡用到也不會壞）
COLORS = PALETTES["okabe"][0]
TOL_BRIGHT = PALETTES["tol_bright"][0]
GRAY = "#8C8C8C"
LIGHT_GRAY = "#BDBDBD"
MARKERS = ["o", "s", "^", "D", "v", "p", "h", "<", ">"]
HATCHES = ["", "///", "...", "xxx", "\\\\\\", "ooo", "---", "+++"]

_state = {"journal": JOURNAL, "font": JOURNALS[JOURNAL]["font"], "palette": PALETTE}


def palette(name: str | None = None, n: int | None = None) -> list:
    """取某組配色的前 n 個顏色。name 不給就用目前的配色；n 超過組內數量時會循環。"""
    name = name or _state["palette"]
    if name not in PALETTES:
        raise ValueError(f"沒有 {name!r} 這組配色，可用：{', '.join(PALETTES)}")
    cols = PALETTES[name][0]
    n = n or len(cols)
    return [cols[i % len(cols)] for i in range(n)]


def colors(n: int) -> list:
    """目前配色的前 n 個顏色（setup(palette=...) 決定用哪一組）。"""
    return palette(None, n)


def setup(journal: str | None = None, font_size: float | None = None,
          palette: str | None = None) -> None:
    """套用共用樣式。
    journal ：期刊（不給就用上面的 JOURNAL）
    palette ：配色名稱（不給就用上面的 PALETTE），例如 "npg"、"tol_muted"
    font_size：內文字級 pt（不給就用期刊預設）"""
    j = journal or JOURNAL
    if j not in JOURNALS:
        raise ValueError(f"不認得的期刊 {j!r}，可用：{', '.join(JOURNALS)}")
    p = palette or PALETTE
    if p not in PALETTES:
        raise ValueError(f"沒有 {p!r} 這組配色，可用：{', '.join(PALETTES)}")
    plt.style.use(str(ROOT / "paper.mplstyle"))
    fs = font_size or JOURNALS[j]["font"]
    mpl.rcParams.update({
        "font.size": fs, "axes.labelsize": fs, "axes.titlesize": fs,
        "xtick.labelsize": fs, "ytick.labelsize": fs, "legend.fontsize": fs - 0.5,
        "axes.prop_cycle": mpl.cycler(color=PALETTES[p][0]),
    })
    _state.update(journal=j, font=fs, palette=p)


def lighten(color, amount: float = 0.45):
    """把顏色往白色調淡。amount＝0 不變、1 全白。柱子用淡色、線用原色時好用。"""
    r, g, b = mpl.colors.to_rgb(color)
    return (r + (1 - r) * amount, g + (1 - g) * amount, b + (1 - b) * amount)


def seq_colors(n: int, cmap: str = "viridis", lo: float = 0.05, hi: float = 0.85) -> list:
    """有順序的參數（溫度、濃度、掃速…）用連續色帶取 n 個顏色。
    viridis 最亮那端是淡黃色，白底上看不清，所以預設只取到 0.85。"""
    cm = mpl.colormaps[cmap]
    return [cm(v) for v in np.linspace(lo, hi, n)]


# ════════════════════════════════════════════════════════════════════
# 3. 建立圖、尺寸、子圖標號
# ════════════════════════════════════════════════════════════════════
def mm(x: float) -> float:
    """毫米換英吋（matplotlib 的尺寸單位是英吋）。"""
    return x / 25.4


def width_mm(width="single") -> float:
    if isinstance(width, str):
        return JOURNALS[_state["journal"]][width]
    return float(width)


def figure(width="single", height=None, aspect=0.75, nrows=1, ncols=1, **kw):
    """照期刊欄寬建立圖。
    width ：'single' 單欄／'onehalf' 一欄半／'double' 雙欄，或直接給 mm 數字
    height：高度 mm；不給就用 寬 × aspect
    其餘參數（sharex、height_ratios…）原樣交給 plt.subplots"""
    w = width_mm(width)
    h = float(height) if height is not None else w * aspect
    fig, axes = plt.subplots(nrows, ncols, figsize=(mm(w), mm(h)), **kw)
    return fig, axes


def label_panels(fig, axes, labels=None, start: str = "a", size=None) -> None:
    """在每張子圖左上角加粗體標號 (a)(b)(c)…，對齊到含 y 軸標題的最左邊。
    格式跟著期刊：nature 是 a、b、c；其他預設 (a)、(b)、(c)。"""
    axes = [ax for ax in np.ravel(axes)]
    fmt = JOURNALS[_state["journal"]]["panel"]
    if labels is None:
        labels = [chr(ord(start) + i) for i in range(len(axes))]
    size = size or _state["font"] + 1
    # pad 要夠大，免得和 y 軸最上面那個刻度數字撞在一起
    titles = [ax.set_title(fmt.format(t), loc="left", fontweight="bold",
                           fontsize=size, pad=size * 0.9) for ax, t in zip(axes, labels)]
    # 要先畫一次才知道 y 軸標題有多寬；畫兩次讓位置穩定下來
    for _ in range(2):
        fig.draw_without_rendering()
        r = fig.canvas.get_renderer()
        for ax, t in zip(axes, titles):
            box = ax.get_window_extent(r)
            left = min(ax.yaxis.get_tightbbox(r).x0, box.x0)
            t.set_x((left - box.x0) / box.width)


# ════════════════════════════════════════════════════════════════════
# 4. 讀數據與統計
# ════════════════════════════════════════════════════════════════════
def read(source, **kw) -> pd.DataFrame:
    """讀數據。source 可以是：
    ・檔名：CSV 或 Excel（只給檔名時會到 data/ 資料夾找）
    ・直接貼在程式裡的表格文字（三個引號包起來、有換行），交給 table() 解析"""
    if isinstance(source, str) and "\n" in source:
        return table(source, **kw)
    p = Path(source)
    if not p.is_absolute() and not p.exists():
        p = DATA / p
    if p.suffix.lower() in (".xlsx", ".xls"):
        return pd.read_excel(p, **kw)
    return pd.read_csv(p, **kw)


def table(text: str, **kw) -> pd.DataFrame:
    """把直接打在程式裡的表格變成 DataFrame。第一列是欄名，之後每列一筆。
    欄位之間可以用：Tab（從 Excel／Origin 複製貼上就是這種）、逗號、或兩個以上空白。
    名稱裡有空白（例如 Sample A）時，欄位之間要用 Tab、逗號，或至少兩個空白。
    # 開頭的行當作註解。"""
    lines = [ln.strip() for ln in text.strip("\n").splitlines()]
    lines = [ln for ln in lines if ln and not ln.startswith("#")]
    body = "\n".join(lines)
    if "\t" in body:
        seps = ["\t"]
    elif "," in body:
        seps = [","]
    else:
        seps = [r"\s{2,}", r"\s+"]   # 先試「兩個以上空白」，欄數對不上再試「任何空白」
    ncol = None
    for sep in seps:
        df = pd.read_csv(io.StringIO(body), sep=sep, engine="python", **kw)
        ncol = df.shape[1]
        if ncol > 1 and not df.isna().all(axis=0).any():
            break
    df.columns = [str(c).strip() for c in df.columns]
    for c in df.columns:
        if df[c].dtype == object:
            df[c] = df[c].str.strip()
    return df


def replicates(df: pd.DataFrame, keys, value_name="value") -> pd.DataFrame:
    """「一列＝一組，後面接好幾次量測」的表 → 每列一次量測的長表。
    例如 sample, r1, r2, r3 → sample, value。keys 是組別欄位（例如 ["sample"]）。"""
    keys = [keys] if isinstance(keys, str) else list(keys)
    vals = [c for c in df.columns if c not in keys]
    out = df.melt(id_vars=keys, value_vars=vals, value_name=value_name)
    return out.drop(columns="variable").dropna(subset=[value_name]).reset_index(drop=True)


def wide_to_long(df: pd.DataFrame, var_name="sample", value_name="value") -> pd.DataFrame:
    """把「每欄一個樣品、每列一次量測」的寬表（Origin 常見）轉成長表。"""
    return df.melt(var_name=var_name, value_name=value_name).dropna()


def stats(df: pd.DataFrame, by, y="value", err="sd", yerr=None) -> pd.DataFrame:
    """把數據整理成 平均值 mean／誤差 err／次數 n。兩種輸入都可以：
    ・原始數據（每列一次量測）：yerr 不給，自動算平均值和 SD（或 SEM）
    ・已經算好的平均值和誤差（Origin 的習慣）：yerr 給誤差那一欄的欄名，
      y 那一欄就當成平均值直接用
    by ：分組欄位（字串或清單）
    err：'sd' 標準差（樣本標準差，ddof=1）、'sem' 標準誤（只在自動計算時有用）"""
    by = [by] if isinstance(by, str) else list(by)
    if yerr is not None:
        out = df[by].copy()
        out["mean"] = df[y].to_numpy(float)
        out["err"] = df[yerr].to_numpy(float)
        out["n"] = np.nan
        return out.reset_index(drop=True)
    if "mean" in df.columns:
        out = df.copy()
        for c in (err, "sd", "sem", "err"):
            if c in out.columns:
                out["err"] = out[c]
                break
        else:
            out["err"] = 0.0
        if "n" not in out.columns:
            out["n"] = np.nan
        return out[by + ["mean", "err", "n"]].reset_index(drop=True)
    g = df.groupby(by, sort=False)[y]
    out = g.agg(mean="mean", sd="std", n="count").reset_index()
    out["err"] = out["sd"] if err == "sd" else out["sd"] / np.sqrt(out["n"])
    return out[by + ["mean", "err", "n"]]


def _spread(n: int, half_width: float) -> np.ndarray:
    """把同一組的數據點左右攤開，避免疊在一起。"""
    return np.zeros(1) if n <= 1 else np.linspace(-half_width, half_width, n)


# ════════════════════════════════════════════════════════════════════
# 5. 座標軸小工具
# ════════════════════════════════════════════════════════════════════
def categorical_x(ax) -> None:
    """x 軸是類別（樣品名稱）時：拿掉 x 的小刻度和刻度線。"""
    ax.xaxis.set_minor_locator(NullLocator())
    ax.tick_params(axis="x", which="both", length=0, top=False)


def intensity_axis(ax, label="Intensity (a.u.)") -> None:
    """任意單位（a.u.）的強度軸：不標數字、不畫刻度。"""
    ax.set_yticks([])
    ax.yaxis.set_minor_locator(NullLocator())
    ax.set_ylabel(label)


def twin_y(ax):
    """右邊再加一條 y 軸（雙 y 軸）。會順便把兩邊互相干擾的刻度關掉。"""
    ax2 = ax.twinx()
    ax.tick_params(axis="y", which="both", right=False)
    ax2.tick_params(axis="y", which="both", left=False, right=True, direction="in")
    ax2.yaxis.set_minor_locator(AutoMinorLocator())
    return ax2


def legend(ax, **kw):
    """和 ax.legend() 一樣，但圖例裡只畫「線＋點」，不畫誤差棒（比較乾淨）。"""
    from matplotlib.container import ErrorbarContainer
    handles, labels = ax.get_legend_handles_labels()
    handles = [h.lines[0] if isinstance(h, ErrorbarContainer) else h for h in handles]
    return ax.legend(handles, labels, **kw)


def plain_log_ticks(ax, axis="y", ticks=None) -> None:
    """對數軸改用一般數字（5、10、20、50…）而不是 10¹、10²。
    ticks 不給就只換格式；給清單就只標這些數字。"""
    from matplotlib.ticker import FixedLocator, NullFormatter, ScalarFormatter
    a = ax.yaxis if axis == "y" else ax.xaxis
    if ticks is not None:
        a.set_major_locator(FixedLocator(ticks))
    fmt = ScalarFormatter()
    fmt.set_scientific(False)
    a.set_major_formatter(fmt)
    a.set_minor_formatter(NullFormatter())


def color_axis(ax, side: str, color) -> None:
    """把某一邊的 y 軸（刻度、數字、標題）染成指定顏色，雙 y 軸時用來對應曲線。"""
    ax.spines[side].set_color(color)
    ax.tick_params(axis="y", which="both", colors=color)
    ax.yaxis.label.set_color(color)


# ════════════════════════════════════════════════════════════════════
# 6. 統計圖：柱狀圖、分組柱狀圖、帶誤差棒的折線
# ════════════════════════════════════════════════════════════════════
def bar_points(ax, df, x, y="value", order=None, colors=None, err="sd", yerr=None,
               points=True, width=0.62, hatches=None) -> pd.DataFrame:
    """單一性能、多個樣品：柱子＝平均值，誤差棒＝SD（或 SEM），白點＝每次量測。
    yerr 給誤差欄名（例如 "error"）時：y 當平均值直接畫，不畫白點。"""
    s = stats(df, x, y, err, yerr)
    order = list(order) if order is not None else list(dict.fromkeys(s[x]))
    s = s.set_index(x).loc[order].reset_index()
    colors = colors or palette(None, len(order))
    pos = np.arange(len(order))
    bars = ax.bar(pos, s["mean"], width, color=colors, edgecolor="black", zorder=2)
    if hatches:
        for b, h in zip(bars, hatches):
            b.set_hatch(h)
    ax.errorbar(pos, s["mean"], yerr=s["err"], fmt="none", ecolor="black",
                elinewidth=0.6, capthick=0.6, zorder=3)
    if points and yerr is None and "mean" not in df.columns and y in df.columns:
        for i, k in enumerate(order):
            v = df.loc[df[x] == k, y].dropna().to_numpy()
            ax.scatter(pos[i] + _spread(len(v), width * 0.25), v, s=8,
                       facecolor="white", edgecolor="black", linewidth=0.5, zorder=4)
    ax.set_xticks(pos, [str(o) for o in order])
    ax.set_xlim(-0.6, len(order) - 0.4)
    ax.set_ylim(bottom=0)
    categorical_x(ax)
    return s


def grouped_bars(ax, df, x, hue, y="value", order=None, hue_order=None, colors=None,
                 err="sd", yerr=None, points=True, width=0.8, hatches=None,
                 labels=None) -> pd.DataFrame:
    """多組柱狀圖：x＝條件（溫度、濃度…），hue＝材料；同一材料全篇用同一個顏色。
    yerr 給誤差欄名時：y 當平均值直接畫，不畫白點。
    hatches 給花紋清單（例如 fk.HATCHES）時，每種材料再加一種花紋，黑白印刷也分得出。"""
    s = stats(df, [x, hue], y, err, yerr)
    order = list(order) if order is not None else list(dict.fromkeys(s[x]))
    hue_order = list(hue_order) if hue_order is not None else list(dict.fromkeys(s[hue]))
    colors = colors or palette(None, len(hue_order))
    if yerr is not None or "mean" in df.columns:
        points = False
    nh = len(hue_order)
    bw = width / nh
    pos = np.arange(len(order))
    for j, h in enumerate(hue_order):
        sub = s[s[hue] == h].set_index(x).reindex(order)
        xs = pos - width / 2 + bw * (j + 0.5)
        ax.bar(xs, sub["mean"], bw * 0.9, color=colors[j], edgecolor="black",
               hatch=(hatches[j] if hatches else None),
               label=(labels[j] if labels else str(h)), zorder=2)
        ax.errorbar(xs, sub["mean"], yerr=sub["err"], fmt="none", ecolor="black",
                    elinewidth=0.6, capthick=0.6, zorder=3)
        if points and y in df.columns:
            for i, k in enumerate(order):
                v = df.loc[(df[x] == k) & (df[hue] == h), y].dropna().to_numpy()
                ax.scatter(xs[i] + _spread(len(v), bw * 0.22), v, s=5,
                           facecolor="white", edgecolor="black", linewidth=0.4, zorder=4)
    ax.set_xticks(pos, [str(o) for o in order])
    ax.set_xlim(-0.6, len(order) - 0.4)
    ax.set_ylim(bottom=0)
    categorical_x(ax)
    return s


def line_err(ax, df, x, y="value", hue=None, hue_order=None, colors=None, markers=None,
             err="sd", yerr=None, ls="-", open_markers=False, labels=None, **kw) -> pd.DataFrame:
    """性能隨參數變化的折線（帶誤差棒）；hue 給材料欄位就會畫多條。
    yerr 給誤差欄名時：y 當平均值直接畫。
    open_markers=True 畫空心點（和另一組實心點區分時好用）。"""
    s = stats(df, [hue, x] if hue else [x], y, err, yerr)
    groups = (list(hue_order) if hue_order is not None else list(dict.fromkeys(s[hue]))) if hue else [None]
    cols = colors or palette(None, len(groups))
    for i, g in enumerate(groups):
        sub = (s if g is None else s[s[hue] == g]).sort_values(x)
        c = cols[i]
        m = markers[i] if markers else MARKERS[i % len(MARKERS)]
        lab = labels[i] if labels else (None if g is None else str(g))
        ax.errorbar(sub[x], sub["mean"], yerr=sub["err"], color=c, marker=m, ls=ls,
                    mfc=("white" if open_markers else c), mec=c, label=lab,
                    elinewidth=0.6, capthick=0.6, **kw)
    return s


# ════════════════════════════════════════════════════════════════════
# 7. 曲線圖：XRD／Raman／FTIR／XPS 疊圖、標準卡片、峰標記
# ════════════════════════════════════════════════════════════════════
def stack(ax, x, ys, labels=None, colors=None, offset=1.15, normalize=True,
          baseline=True, lw=None, label_side="right", label_pad=0.06) -> list:
    """把多條曲線上下錯開疊在同一張圖（第一條在最下面）。
    x        ：共用的 x 陣列；每條 x 不同時給清單
    ys       ：每條曲線的 y（清單）
    normalize：每條除以自己的最大值（a.u. 圖的慣例）
    offset   ：每條往上移多少（以歸一化後高度 1 為單位）
    回傳每條曲線的基線高度，方便之後加峰標記。"""
    bases = []
    for i, y in enumerate(ys):
        xi = np.asarray(x[i] if isinstance(x, (list, tuple)) else x, float)
        yi = np.asarray(y, float)
        if baseline:
            yi = yi - np.nanmin(yi)
        if normalize:
            yi = yi / np.nanmax(yi)
        b = i * offset
        c = colors[i] if colors else palette(None, len(ys))[i]
        ax.plot(xi, yi + b, color=c, lw=lw or mpl.rcParams["lines.linewidth"])
        if labels:
            lo, hi = np.nanmin(xi), np.nanmax(xi)
            span = hi - lo
            if label_side == "right":
                region = xi >= hi - 0.18 * span
                tx, ha = hi - 0.01 * span, "right"
            else:
                region = xi <= lo + 0.18 * span
                tx, ha = lo + 0.01 * span, "left"
            ty = b + np.nanmax(yi[region]) + label_pad
            ax.text(tx, ty, labels[i], color=c, ha=ha, va="bottom")
        bases.append(b)
    intensity_axis(ax)
    return bases


def sticks(ax, pos, inten, base=0.0, height=1.0, color="black", lw=0.8, label=None):
    """標準卡片（PDF/JCPDS、ICSD…）的豎線。強度會換算成最高＝height。"""
    inten = np.asarray(inten, float)
    h = inten / inten.max() * height
    ax.vlines(pos, base, base + h, color=color, lw=lw, label=label)


def peak_labels(ax, pos, texts, y, color="black", rotation=0, size=None, dy=0.0) -> None:
    """在峰的上方寫字，例如晶面指數 (111)、(200)。y 可以是單一高度或每個峰各一個。"""
    ys = np.broadcast_to(np.asarray(y, float), (len(pos),))
    for p, t, yy in zip(pos, texts, ys):
        ax.text(p, yy + dy, t, ha="center", va="bottom", rotation=rotation,
                color=color, fontsize=size or _state["font"] - 0.5)


def mark_peaks(ax, pos, y, marker="*", color="black", size=14, label=None) -> None:
    """用符號標出某一相的峰（例如雜相用 *、另一相用 ▼）。"""
    ys = np.broadcast_to(np.asarray(y, float), (len(pos),))
    ax.scatter(pos, ys, marker=marker, s=size, color=color, linewidth=0.4,
               zorder=5, label=label)


def peak_y(x, y_norm, base, pos, pad=0.05) -> np.ndarray:
    """找出某條已歸一化曲線在指定峰位附近的高度，用來把標記放在峰頂上方。"""
    x = np.asarray(x, float)
    y_norm = np.asarray(y_norm, float)
    out = []
    for p in np.atleast_1d(pos):
        m = np.abs(x - p) < 0.6
        out.append(base + (np.nanmax(y_norm[m]) if m.any() else 0) + pad)
    return np.array(out)


def norm01(y) -> np.ndarray:
    """減掉最小值、除以最大值，讓曲線落在 0–1（和 stack() 的做法一樣）。"""
    y = np.asarray(y, float)
    y = y - np.nanmin(y)
    return y / np.nanmax(y)


def xps_fit(ax, d: pd.DataFrame, comps: list, colors=None, base=0.0,
            raw="raw", bg="background", env="envelope", be="BE",
            every=3, fill_alpha=0.35, show_legend_labels=True) -> float:
    """畫一個樣品的 XPS 分峰結果。d 是分峰軟體（CasaXPS、Avantage、XPSPeak…）
    匯出的表：結合能、原始數據、背景、包絡線，以及每個成分一欄（成分欄是含背景的絕對值）。
    會自動縮放到高度 1、往上移 base，回傳這一組的頂端高度。"""
    colors = colors or palette(None, len(comps))
    lo = np.nanmin(d[bg])
    scale = 1.0 / (np.nanmax(d[raw]) - lo)
    f = lambda c: (d[c].to_numpy(float) - lo) * scale + base
    x = d[be].to_numpy(float)
    for c, col in zip(comps, colors):
        ax.fill_between(x, f(bg), f(c), color=col, alpha=fill_alpha, lw=0,
                        label=(c if show_legend_labels else None))
        ax.plot(x, f(c), color=col, lw=0.6)
    ax.plot(x, f(bg), color=GRAY, lw=0.6, ls="--",
            label=("Background" if show_legend_labels else None))
    ax.plot(x[::every], f(raw)[::every], ls="none", marker="o", ms=2.2, mfc="none",
            mec="black", mew=0.4, label=("Raw data" if show_legend_labels else None))
    ax.plot(x, f(env), color="#C00000", lw=0.8,
            label=("Envelope" if show_legend_labels else None))
    return base + float(np.nanmax(f(raw)) - base)


# ════════════════════════════════════════════════════════════════════
# 8. 文獻比較圖（Ragone、Ashby…）
# ════════════════════════════════════════════════════════════════════
def compare(ax, lit: pd.DataFrame, this: pd.DataFrame, x="x", y="y", label="label",
            this_label="This work", this_color="#D55E00", lit_color=GRAY,
            annotate=True, markers=None, this_offset=None) -> None:
    """文獻數據＝灰色空心點（同一個 label 有多列就連成線），自己的數據＝彩色實心星號。
    文獻標號寫在每條線右端，太擠時會自動上下錯開並拉一條細引線。
    ※ 先設好對數座標和 xlim／ylim 再呼叫，標號位置才算得準。"""
    ends = []
    for i, (name, g) in enumerate(lit.groupby(label, sort=False)):
        m = (markers or {}).get(str(name)) or MARKERS[i % len(MARKERS)]      # markers：{文獻: 符號}，自己選的
        g = g.sort_values(x)
        ax.plot(g[x], g[y], color=lit_color, lw=0.6, marker=m, ms=3.2,
                mfc="white", mec=lit_color, mew=0.6)
        ends.append((name, g[x].iloc[-1], g[y].iloc[-1]))
    if annotate and ends:
        _label_ends(ax, ends, color=lit_color, size=_state["font"] - 1)
    t = this.sort_values(x)
    if t.empty:                                    # 還沒有自己的數據：只畫文獻
        return
    ax.plot(t[x], t[y], color=this_color, lw=1.0, marker="*", ms=7,
            mec="black", mew=0.4, zorder=5)
    if annotate and this_offset is not None and len(this_offset) == 2:
        # 自己拖過的位置（文字中心離第一個點幾 pt）；離得遠就拉一條細線指回去
        dx, dy = float(this_offset[0]), float(this_offset[1])
        far = (dx * dx + dy * dy) ** 0.5 > 14
        ax.annotate(this_label, (t[x].iloc[0], t[y].iloc[0]), xytext=(dx, dy), textcoords="offset points",
                    ha="center", va="center", color=this_color, fontweight="bold",
                    arrowprops=(dict(arrowstyle="-", color=this_color, lw=0.6, shrinkA=2, shrinkB=4) if far else None))
    elif annotate:
        # 從第一個點往右寫（往左會壓到軸線）；線往下走就寫在上面，往上走就寫在下面，不壓到自己的線
        up = len(t) > 1 and t[y].iloc[1] > t[y].iloc[0]
        ax.annotate(this_label, (t[x].iloc[0], t[y].iloc[0]), xytext=(-4, -6 if up else 6),
                    textcoords="offset points", ha="left", va="top" if up else "bottom", color=this_color,
                    fontweight="bold")


# ════════════════════════════════════════════════════════════════════
# 8b. 雷達圖（多項性能一起比）
# ════════════════════════════════════════════════════════════════════
def _nice(v: float) -> float:
    """往上取一個好看的整數：1、2、2.5、5、10 × 10ⁿ。"""
    if v <= 0:
        return 1.0
    e = 10 ** np.floor(np.log10(v))
    for m in (1, 2, 2.5, 5, 10):
        if v <= m * e * 1.0001:
            return m * e
    return 10 * e


def _fmt(v: float) -> str:
    return f"{v:g}"


def radar(ax, df: pd.DataFrame, name=None, dims=None, ranges=None, invert=(),
          labels=None, colors=None, rings=5, fill_alpha=0.10, lw=1.2,
          show_max=True, start_angle=90.0) -> list:
    """雷達圖：邊數＝維度數，自動決定（3 個維度是三角形、6 個是六邊形…）。
    df      ：第一欄（或 name 指定的欄）是材料名稱，其餘每一欄是一個維度
    dims    ：要畫哪些維度、照什麼順序（不給就用全部欄位，照表格順序，從正上方順時針排）
    ranges  ：{維度: (最小, 最大)}，每個維度自己的刻度範圍；沒給的自動取 0 到「好看的最大值」
    invert  ：越小越好的維度（例如成本、過電位），反過來畫，讓外圈永遠代表「比較好」
    labels  ：{維度: 顯示的名稱}，可以含單位和 \\n 換行
    show_max：在每個頂點外側用灰色小字寫出外圈代表的數值
    回傳實際用到的維度順序。"""
    name = name or df.columns[0]
    dims = list(dims) if dims is not None else [c for c in df.columns if c != name]
    n = len(dims)
    if n < 3:
        raise ValueError("雷達圖至少要 3 個維度（3 個以下請改用柱狀圖）")
    invert = set(invert or ())
    labels = labels or {}
    rng = {}
    for d in dims:
        if ranges and d in ranges:
            rng[d] = tuple(float(v) for v in ranges[d])
        else:
            rng[d] = (0.0, _nice(float(df[d].max())))
    ang = np.deg2rad(start_angle) - 2 * np.pi * np.arange(n) / n   # 從正上方順時針
    ux, uy = np.cos(ang), np.sin(ang)
    close = lambda a: np.append(a, a[0])

    # 網格：每一圈都是 n 邊形；最外圈深一點
    for k in range(1, rings + 1):
        r = k / rings
        ax.plot(close(ux * r), close(uy * r), color=(GRAY if k == rings else LIGHT_GRAY),
                lw=(0.7 if k == rings else 0.4), zorder=1)
    for i in range(n):
        ax.plot([0, ux[i]], [0, uy[i]], color=LIGHT_GRAY, lw=0.4, zorder=1)

    # 數據：每種材料一個多邊形
    cols = colors or palette(None, len(df))
    for j, (_, row) in enumerate(df.iterrows()):
        r = []
        for d in dims:
            lo, hi = rng[d]
            v = (float(row[d]) - lo) / (hi - lo)
            r.append(1 - v if d in invert else v)
        r = np.clip(np.array(r), 0, 1.08)
        xs, ys = ux * r, uy * r
        ax.fill(xs, ys, color=cols[j], alpha=fill_alpha, lw=0, zorder=2)
        ax.plot(close(xs), close(ys), color=cols[j], lw=lw, marker=MARKERS[j % len(MARKERS)],
                ms=3, label=str(row[name]), zorder=3)

    # 頂點外側：維度名稱，以及外圈代表的數值
    fs = _state["font"]
    texts = []
    for i, d in enumerate(dims):
        ha = "left" if ux[i] > 0.15 else ("right" if ux[i] < -0.15 else "center")
        va = "bottom" if uy[i] > 0.15 else ("top" if uy[i] < -0.15 else "center")
        lo, hi = rng[d]
        if show_max:
            outer = lo if d in invert else hi
            texts.append(ax.text(ux[i] * 1.04, uy[i] * 1.04, _fmt(outer), ha=ha, va=va,
                                 color=GRAY, fontsize=fs - 1.5, zorder=4))
        texts.append(ax.text(ux[i] * 1.2, uy[i] * 1.2, labels.get(d, d), ha=ha, va=va,
                             multialignment="center", zorder=4))

    ax.set_aspect("equal")
    ax.set_axis_off()
    # 量出文字實際佔的位置，把範圍擴大到能裝下所有文字（改範圍會改比例，所以多量幾次）
    ax.set_xlim(-1.1, 1.1)
    ax.set_ylim(-1.1, 1.1)
    fig = ax.figure
    for _ in range(4):
        fig.draw_without_rendering()
        r = fig.canvas.get_renderer()
        inv = ax.transData.inverted()
        xs, ys = [ux.min(), ux.max()], [uy.min(), uy.max()]
        for t in texts:
            bb = t.get_window_extent(r)
            (x0, y0), (x1, y1) = inv.transform([[bb.x0, bb.y0], [bb.x1, bb.y1]])
            xs += [x0, x1]
            ys += [y0, y1]
        ax.set_xlim(min(xs) - 0.03, max(xs) + 0.03)
        ax.set_ylim(min(ys) - 0.03, max(ys) + 0.03)
    return dims


def _label_ends(ax, ends, color, size, gap_lines=1.2) -> None:
    """標籤排成一欄，放在最右邊那個端點的右側；用「軸內比例座標」把太近的上下推開，
    標籤和端點之間拉細引線。"""
    to_axes = ax.transScale + ax.transLimits          # 資料座標 → 軸內 0–1
    pts = np.array([to_axes.transform((ex, ey)) for _, ex, ey in ends])
    fig_h_pt = ax.figure.get_size_inches()[1] * 72
    ax_h_pt = fig_h_pt * ax.get_position().height     # 軸的高度（pt，約略值）
    gap = size * gap_lines / ax_h_pt                  # 兩行字之間最少要隔多少
    order = np.argsort(pts[:, 1])
    ys = pts[:, 1].copy()
    for k in range(1, len(order)):
        a, b = order[k], order[k - 1]
        ys[a] = max(ys[a], ys[b] + gap)
    over = ys.max() - 0.97
    if over > 0:                                      # 推到頂了就整組往下移
        ys -= over
    tx = pts[:, 0].max() + 0.04                       # 所有標籤對齊同一欄
    for (name, ex, ey), (px, py), ty in zip(ends, pts, ys):
        ax.annotate(name, (ex, ey), xytext=(tx, ty), textcoords="axes fraction",
                    va="center", ha="left", color=color, fontsize=size,
                    arrowprops=dict(arrowstyle="-", lw=0.3, color=color,
                                    shrinkA=1, shrinkB=2.5))


# ════════════════════════════════════════════════════════════════════
# 9. 存檔
# ════════════════════════════════════════════════════════════════════
def save(fig, name: str, formats=("pdf", "png"), dpi: int = 600, preview_dpi: int = 300, folder=None) -> list:
    """存到 output/（folder＝存到別的資料夾，例如專案的 output/專案名稱/）。
    pdf ：向量檔，投稿和進 Affinity／Illustrator 排版都用它（文字可編輯）
    png ：預覽用（300 dpi）
    tiff：期刊要點陣檔時用（600 dpi、RGB、LZW 壓縮），在 formats 加 'tiff'
    svg ：要在網頁或其他軟體編輯時用"""
    out = Path(folder) if folder else OUTPUT
    out.mkdir(parents=True, exist_ok=True)
    paths = []
    for f in formats:
        f = f.lower().lstrip(".")
        p = out / f"{name}.{f}"
        if f in ("tif", "tiff"):
            from PIL import Image
            buf = io.BytesIO()
            fig.savefig(buf, format="png", dpi=dpi)
            buf.seek(0)
            Image.open(buf).convert("RGB").save(p, compression="tiff_lzw", dpi=(dpi, dpi))
        elif f == "png":
            fig.savefig(p, dpi=preview_dpi)
        else:
            fig.savefig(p)
        paths.append(p)
    w, h = fig.get_size_inches() * 25.4
    print(f"已輸出 {name}（{w:.0f} × {h:.0f} mm）：" + "、".join(p.name for p in paths))
    return paths
