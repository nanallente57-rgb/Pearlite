"""
Pearlite 2 的範本規格與繪圖函式。

每個範本 = 一份 SPEC（App 照它自動生成設定面板和表格）＋ 一個 render(doc) 函式。
doc（一張圖庫裡的圖）長這樣：
    {
      "template": "bar", "name": "圖2b 硬度", "mode": "mean",
      "tables":  {"mean:data": {"columns": [...], "rows": [[...], ...]}, ...},
      "options": {"ylabel": "Hardness (GPa)", "ylim": [0, 12], "palette": "okabe", ...}
    }
表格裡的值一律是字串（照使用者打的樣子存），畫圖前才轉成數字。

誤差棒的三種輸入方式（雷達圖、散點圖、文獻對比圖沒有）：
    plain＝不畫誤差棒（和 mean 共用同一張表，只是誤差欄藏起來）
    mean ＝輸入誤差值（已經算好的平均值和誤差）
    raw  ＝輸入重複值（每次量測都填，自動算平均值和 SD／SEM）
"""
from __future__ import annotations

import copy
import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
# 使用者的資料（圖庫、照片、匯出）：App 啟動引擎時告訴它在哪裡（~/Library/Application Support/Pearlite）；沒有就用舊的位置
import os as _os
sys.path.insert(0, str(Path(__file__).resolve().parent))
from i18n import tr
DATA_ROOT = Path(_os.environ.get("PEARLITE_DATA") or ROOT)
import figkit as fk  # noqa: E402

# ── 共用的設定項目 ─────────────────────────────────────────────────────
JOURNAL_CHOICES = [["acs", "ACS"], ["nature", "Nature"], ["elsevier", "Elsevier"],
                   ["rsc", "RSC"], ["wiley", "Wiley"]]
WIDTH_CHOICES = [["single", "單欄"], ["onehalf", "一欄半"], ["double", "雙欄"]]
LEGEND_CHOICES = [["upper left", "左上"], ["upper right", "右上"], ["lower left", "左下"],
                  ["lower right", "右下"], ["best", "自動"], ["none", "不顯示"]]


def opt(key, title, kind, section, **kw):
    d = {"key": key, "title": title, "kind": kind, "section": section}
    d.update(kw)
    return d


# 一組曲線、柱子照順序上色用的色帶（顏色：配色／黑色／色帶 的「色帶」）
SEQ_CMAPS = [["viridis", "Viridis（紫→綠）"], ["plasma", "Plasma（紫→橘）"], ["cividis", "Cividis（色盲友善）"], ["magma", "Magma（黑→黃）"],
             ["Blues", "藍色由淺到深"], ["Reds", "紅色由淺到深"], ["Greens", "綠色由淺到深"], ["Purples", "紫色由淺到深"],
             ["Oranges", "橙色由淺到深"], ["Greys", "灰階"]]
_PERCEPTUAL = ("viridis", "plasma", "cividis", "magma")


def scheme_colors(scheme, n, light=(0.35, 0.95)):
    """「顏色」設定換成 n 個顏色：palette＝照配色、black＝全部黑色、其他＝色帶（單色的由淺到深用 light 這段）"""
    if scheme == "black":
        return ["black"] * n
    import matplotlib
    if scheme in (None, "", "palette") or scheme not in matplotlib.colormaps:      # 認不得的色帶名稱（手改、舊檔）：照配色
        return fk.colors(n)
    return fk.seq_colors(n, scheme, *((0.05, 0.85) if scheme in _PERCEPTUAL else light))


# ── 字體：預設跟期刊（目前五種期刊都是 Arial），選了別的就整張圖都換 ──────────
TYPEFACE_CHOICES = [["default", "預設（Arial）"], ["Arial", "Arial"], ["Helvetica Neue", "Helvetica Neue"],
                    ["Calibri", "Calibri"], ["Times New Roman", "Times New Roman"], ["STIX Two Text", "STIX Two（類 Times）"],
                    ["Cambria", "Cambria"], ["Georgia", "Georgia"], ["Palatino", "Palatino"]]
_OFFICE_FONTS = Path("/Applications/Microsoft Word.app/Contents/Resources/DFonts")
_office_loaded = []


def apply_typeface(o):
    """在 fk.setup 之後呼叫：換掉內文和公式（上下標）的字體"""
    import matplotlib as mpl
    from matplotlib import font_manager as fm
    t = o.get("typeface") or "default"
    if sys.platform == "win32" and t != "default":              # Windows 的 Palatino 叫 Palatino Linotype；電腦上沒有的字體用預設
        t = {"Palatino": "Palatino Linotype"}.get(t, t)
        if t not in {f.name for f in fm.fontManager.ttflist}:
            t = "default"
    # 這幾項樣式檔裡沒有：每次先還原，換回預設字體時才不會留著 LaTeX 風格的設定
    mpl.rcParams.update({"axes.unicode_minus": True, "axes.formatter.use_mathtext": False, "mathtext.fallback": "cm"})
    if t == "default":
        return
    if t in ("Calibri", "Cambria") and not _office_loaded:     # Office 附的字體，從 Word 裡載入
        for f in ("Calibri.ttf", "Calibrib.ttf", "Calibrii.ttf", "Calibriz.ttf",
                  "Cambria.ttc", "Cambriab.ttf", "Cambriai.ttf", "Cambriaz.ttf"):
            if (_OFFICE_FONTS / f).exists():
                fm.fontManager.addfont(str(_OFFICE_FONTS / f))
        _office_loaded.append(True)
    mpl.rcParams.update({"font.family": [t, "Arial", "DejaVu Sans"],
                         "mathtext.fontset": "custom", "mathtext.rm": t, "mathtext.sf": t,
                         "mathtext.it": f"{t}:italic", "mathtext.bf": f"{t}:bold", "mathtext.cal": f"{t}:italic"})


def common_look():
    return [
        opt("palette", "配色", "palette", "外觀"),
        # 版面：整張圖的尺寸和字（和畫布上點白邊出來的小卡同一組）；繪圖區小卡只放顏色、花紋這些
        opt("journal", "期刊", "choice", "版面", choices=JOURNAL_CHOICES),
        opt("width", "寬度", "choice", "版面", choices=WIDTH_CHOICES),
        opt("aspect", "高寬比", "number", "版面", help="空白時自動", placeholder="自動"),
        opt("typeface", "字體", "choice", "版面", choices=TYPEFACE_CHOICES),
        opt("font", "字級", "number", "版面"),
    ]


ERR_KIND = opt("err_kind", "誤差類型", "choice", "外觀", modes=["raw"],
               choices=[["sd", "標準差 SD"], ["sem", "標準誤 SEM"]])
POINTS = opt("points", "數據點", "toggle", "外觀", modes=["raw"])


def col(key, title, kind="text", width=None, key2=None, help=None, fmt=None, source=None):
    """一個表格欄位：key＝內部名稱（存檔用），title＝顯示的欄名；
    width＝欄寬（pt），key2＝「範圍」欄的最大值存在哪一欄，help＝滑過欄名時的說明；
    fmt＝rich 欄可以用的格式（"sub"＝只有下標、"sub,italic"＝下標和斜體；不給＝全部）；
    source＝kind "pick" 的選項從哪張表的標籤頁來"""
    d = {"key": key, "title": title, "kind": kind}
    for k, v in (("width", width), ("key2", key2), ("help", help), ("format", fmt), ("source", source)):
        if v is not None:
            d[k] = v
    return d


def table(key, title, columns, extra=None, group=None, keys=None, values=None, hidden=None, bulk=None, toggle=None,
          markers=None, hideIf=None, auto=None, options=None, hide_option=None):
    """group：用標籤頁分組（例如每種材料一頁）；keys／values：換輸入方式時怎麼帶數據過去；
    hidden：存在表格裡、但不在表格顯示的欄（在別的區塊編輯，例如雷達圖的顯示名稱、範圍）；
    bulk：數據點很多（光譜）——App 只顯示前幾列和摘要，整批用匯入／貼上換；
    toggle：這張表有開關（設定項目的 key），像誤差棒一樣：開了才顯示表格、圖上才畫；
    markers：可以自己選符號（平常自動）。{"by": "group"＝右鍵標籤頁、或欄名＝右鍵那一列, "option": 存在哪個設定}；
    hideIf：這些設定都符合時整張表不顯示（"@set"＝有值，例如線掃疊在照片上就不用區域）；
    auto：這張表不匯入／貼上／識圖，而是照別的數據「自動判斷」（server 的 autofill）；
    options：跟著這張表的設定（放在表格下面，不另外成一個區塊，例如區域的「交界虛線」）"""
    return {"key": key, "title": title, "columns": columns, "extra": extra, "group": group,
            "keys": keys, "values": values, "hidden": hidden, "bulk": bulk, "toggle": toggle, "markers": markers,
            "hideIf": hideIf, "auto": auto, "options": options, "hideOption": hide_option}


MARKS_BY_GROUP = {"by": "group", "option": "markers"}


def marker_for(o, name, i, key="markers", cycle=None):
    """第 i 組（名稱 name）用哪個符號：自己選過就用選的，否則照順序自動"""
    cycle = cycle or fk.MARKERS
    m = (o.get(key) or {}).get(str(name))
    return m if m else cycle[i % len(cycle)]


def group(key, title, prefix="Sample ", next="letter", copy=()):
    """標籤頁：key＝分組欄；新增一頁時名稱＝prefix＋下一個字母（或數字），copy＝從目前這頁複製過去的欄"""
    return {"key": key, "title": title, "prefix": prefix, "next": next, "copy": list(copy)}


REPS = {"kind": "number", "prefix": "r", "addTitle": "＋ 新增量測", "editableHeader": False}


def err_modes(plain, mean, raw, raw_extra=REPS, **kw):
    """誤差棒的三種輸入方式。plain 和 mean 共用同一張表（store＝mean），誤差欄只是藏起來。"""
    return [
        {"id": "plain", "name": "無誤差棒", "store": "mean", "tables": [table("data", "數據", plain, **kw)]},
        {"id": "mean", "name": "誤差值", "tables": [table("data", "數據", mean, **kw)]},
        {"id": "raw", "name": "重複值", "tables": [table("data", "數據", raw, raw_extra, **kw)]},
    ]


def T(columns, rows):
    return {"columns": columns, "rows": [[("" if v is None else f"{v:g}" if isinstance(v, float) else str(v)) for v in r] for r in rows]}


# ── 讀表格 ─────────────────────────────────────────────────────────────
def mode_of(doc):
    spec = BY_ID.get(doc["template"], {})
    return next((m for m in spec.get("modes", []) if m["id"] == doc["mode"]), {"id": doc["mode"]})


def store_of(doc):
    """這個輸入方式的數據存在哪張表（無誤差棒和輸入誤差值共用 mean）"""
    m = mode_of(doc)
    return m.get("store", m["id"])


_CLAMP = {"font": (3.0, 30.0), "aspect": (0.1, 5.0)}


def sanitize(doc):
    """畫之前整理設定：數字欄的字串（「0,68」也算）轉成數字、讀不懂的當空白；範圍兩端都要是數字、
    不能一樣，不然當自動；字級、高寬比限在合理範圍（打錯成 1000000 不會整張畫不出來）。舊檔、手改的檔都適用"""
    import math
    spec = BY_ID.get((doc or {}).get("template"))
    o = doc.setdefault("options", {}) if isinstance(doc, dict) else {}
    if not isinstance(doc.get("tables"), dict):
        doc["tables"] = {}
    if spec and not doc.get("mode"):                    # 舊檔、手改的檔沒有輸入方式：用範本預設的
        doc["mode"] = spec["defaults"].get("mode", "default")
    if o.get("arrange") == "3d" and "stack3d" not in o:      # 舊的「排列：平面錯開／立體」改成「立體排列」開關
        o["stack3d"] = True
    if "sequential" in o and "bar_colors" not in o:         # 舊的直條「由淺到深」開關改成「顏色：配色／色帶」
        o["bar_colors"] = "Blues" if o.get("sequential") else "palette"
    if o.get("palette") not in fk.PALETTES and o.get("palette") not in (None, ""):      # 這一版沒有的配色：用預設的
        o["palette"] = ((spec or {}).get("defaults", {}).get("options") or {}).get("palette") or "okabe"
    kinds = {x["key"]: x["kind"] for x in (spec or {}).get("options", [])}
    kinds.setdefault("font", "number"); kinds.setdefault("aspect", "number")
    for k in list(o):
        kind, v = kinds.get(k), o[k]
        if kind == "number" and v not in (None, ""):
            try:
                f = float(str(v).replace(",", ".").strip())
            except ValueError:
                o[k] = None
                continue
            if not math.isfinite(f):
                o[k] = None
            elif k in _CLAMP:
                lo, hi = _CLAMP[k]
                o[k] = None if f <= 0 else min(max(f, lo), hi)
            else:
                o[k] = f
        elif kind == "range" and v is not None:
            try:
                a, b = float(v[0]), float(v[1])
                o[k] = [a, b] if math.isfinite(a) and math.isfinite(b) and a != b else None
            except (TypeError, ValueError, IndexError, KeyError):
                o[k] = None
    return doc


def _table_columns(doc, key):
    """範本裡這張表有哪些欄（表格整個不見時，給一張空的、欄位齊全的表）"""
    spec = BY_ID.get(doc.get("template")) or {}
    for m in spec.get("modes", []):
        for t in m.get("tables", []):
            if t.get("key") == key:
                return [c["key"] for c in t.get("columns", [])] + [c["key2"] for c in t.get("columns", []) if c.get("key2")]
    return []


def frame(doc, key, numeric=()):
    """把 doc 裡的表格轉成 DataFrame；空白列丟掉，數字欄轉成數字。"""
    t = doc["tables"].get(f"{store_of(doc)}:{key}") or doc["tables"].get(key)
    if not t:
        return pd.DataFrame(columns=_table_columns(doc, key))
    cols = t["columns"]
    rows = [r + [""] * (len(cols) - len(r)) for r in t["rows"]]
    df = pd.DataFrame(rows, columns=cols).replace({"": np.nan})
    df = df.dropna(how="all")
    for c in df.columns:
        if c in numeric or c.startswith("r") and c[1:].isdigit():
            df[c] = pd.to_numeric(df[c], errors="coerce")
    return df


def reps_long(df, keys):
    """r1, r2, r3… 攤成每列一次量測（欄名 value）。"""
    vals = [c for c in df.columns if c not in keys]
    out = df.melt(id_vars=keys, value_vars=vals, value_name="value").drop(columns="variable")
    out["value"] = pd.to_numeric(out["value"], errors="coerce")
    return out.dropna(subset=["value"])


def no_err(doc, df, *cols):
    """無誤差棒：誤差欄全部當作空的（matplotlib 遇到 NaN 就不畫那根誤差棒）"""
    for c in cols:
        if doc["mode"] == "plain" or c not in df.columns:
            df[c] = np.nan
    return df


# 拼版時：子圖畫進拼版裡指定的那一格（字級、期刊、字體跟拼版走，配色跟子圖自己的）
_PANEL = None


def in_panel():
    return _PANEL is not None


def setup(doc, aspect=0.72, **fig_kw):
    """建立圖。fig_kw 原樣交給 fk.figure（例如 nrows=2）；拼版時一律只回傳拼版給的那一格"""
    o = doc["options"]
    if _PANEL:
        p = _PANEL["opts"]
        fk.setup(p.get("journal", "acs"), font_size=(float(p["font"]) if p.get("font") else None),
                 palette=o.get("palette", "okabe"))
        apply_typeface(p)
        return _PANEL["fig"], _PANEL["ax"], o
    fk.setup(o.get("journal", "acs"), font_size=(float(o["font"]) if o.get("font") else None),
             palette=o.get("palette", "okabe"))
    apply_typeface(o)
    fig, ax = fk.figure(o.get("width", "single"), aspect=float(o.get("aspect") or aspect), **fig_kw)   # 空白＝自動
    return fig, ax, o


def apply_axes(ax, o, x=True, y=True):
    if x:
        ax.set_xlabel(o.get("xlabel", ""))
        if o.get("xlim"):
            ax.set_xlim(*o["xlim"])
    if y:
        ax.set_ylabel(o.get("ylabel", ""))
        if o.get("ylim"):
            ax.set_ylim(*o["ylim"])


def _legend(ax, o, default="upper left"):
    loc = o.get("legend", default)
    if loc != "none" and ax.get_legend_handles_labels()[0]:
        fk.legend(ax, loc=loc)


# ════════════════════════════════════════════════════════════════════
# 01 柱狀圖：一個標籤頁＝一般柱狀圖；兩個以上＝分組柱狀圖（像 Excel 的群組直條圖）
# ════════════════════════════════════════════════════════════════════
def _bar_frame(doc, numeric=()):
    df = frame(doc, "data", numeric=numeric)
    if "sample" in df.columns and "condition" not in df.columns:     # 舊版柱狀圖的格式
        df = df.rename(columns={"sample": "condition"})
    if "material" not in df.columns:
        df.insert(0, "material", "Series 1")
    df["material"] = df["material"].fillna("Series 1")
    return df


def render_bar(doc):
    fig, ax, o = setup(doc)
    if doc["mode"] == "raw":
        df = reps_long(_bar_frame(doc), ["material", "condition"])
        yerr = None
    else:
        df = no_err(doc, _bar_frame(doc, numeric=("value", "error")), "error")
        yerr = "error"
    df = df.dropna(subset=["condition"] + (["value"] if "value" in df.columns else []))
    if df.empty:
        _empty(ax, tr("在右邊輸入數據"))
        return fig
    groups = list(dict.fromkeys(df["material"]))
    err = o.get("err_kind", "sd")
    if len(groups) <= 1:                       # 一組：每根柱子一個顏色
        n = df["condition"].nunique()
        colors = scheme_colors(o.get("bar_colors", "Blues"), n, light=(0.30, 0.85))
        fk.bar_points(ax, df, x="condition", y="value", colors=colors, yerr=yerr, err=err,
                      points=o.get("points", True), hatches=(fk.HATCHES[:n] if o.get("hatch") else None))
    else:                                      # 多組：同一組同一個顏色，並排
        fk.grouped_bars(ax, df, x="condition", hue="material", y="value", yerr=yerr, err=err,
                        hatches=(fk.HATCHES if o.get("hatch") else None), points=o.get("points", True))
        if o.get("legend", "upper left") != "none":
            ax.legend(loc=o.get("legend", "upper left"))
    apply_axes(ax, o)
    return fig


def _grouped_rows(mean):
    base = {"Sample A": [(2.326, .083, [2.262, 2.42, 2.296]), (3.826, .218, [3.624, 3.797, 4.057]), (5.168, .428, [5.007, 5.653, 4.844]), (6.898, .518, [6.921, 6.369, 7.404])],
            "Sample B": [(3.212, .206, [3.301, 3.358, 2.976]), (4.908, .201, [5.139, 4.783, 4.801]), (7.285, .142, [7.276, 7.432, 7.148]), (9.245, .698, [8.898, 8.788, 10.048])],
            "Sample C": [(4.484, .222, [4.341, 4.372, 4.74]), (7.226, .845, [6.26, 7.593, 7.826]), (9.75, .655, [10.329, 9.882, 9.04]), (12.459, .547, [13.064, 12.001, 12.312])]}
    rows = []
    for m, vals in base.items():
        for T_, (mu, sd, r) in zip(["25", "200", "400", "600"], vals):
            rows.append([m, T_, mu, sd] if mean else [m, T_] + r)
    return rows


_BAR_SINGLE = {
    "mean:data": T(["material", "condition", "value", "error"], [["Hardness", "Pristine", 8.175, 0.386], ["Hardness", "1%-Doped", 9.037, 0.104], ["Hardness", "3%-Doped", 10.487, 0.125], ["Hardness", "5%-Doped", 9.403, 0.351]]),
    "raw:data": T(["material", "condition", "r1", "r2", "r3", "r4", "r5"], [["Hardness", "Pristine", 7.962, 8.272, 7.631, 8.619, 8.391], ["Hardness", "1%-Doped", 8.983, 8.975, 9.222, 8.993, 9.01], ["Hardness", "3%-Doped", 10.652, 10.58, 10.378, 10.37, 10.456], ["Hardness", "5%-Doped", 9.293, 9.398, 9.874, 9.535, 8.913]]),
}
_BAR_GROUPED = {"mean:data": T(["material", "condition", "value", "error"], _grouped_rows(True)),
                "raw:data": T(["material", "condition", "r1", "r2", "r3"], _grouped_rows(False))}

_SERIES = group("material", "組", copy=["condition"])
BAR = {
    "id": "bar", "file": "01_bar_points.py", "name": "直條", "icon": "chart.bar",
    "desc": "單組或分組",
    "modes": err_modes(
        [col("material", "組"), col("condition", "X 軸"), col("value", "Y 軸", "number")],
        [col("material", "組"), col("condition", "X 軸"), col("value", "Y 軸", "number"), col("error", "誤差", "number")],
        [col("material", "組"), col("condition", "X 軸")],
        group=_SERIES, keys=["material", "condition"], values=["value"]),
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"),
        opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("ylim", "Y 軸範圍", "range", "座標軸"),
        opt("bar_colors", "顏色", "colormode", "外觀", groups="single", choices=SEQ_CMAPS, colorModes=["palette", "cmap"],
            help="只有一組時每根柱子的顏色：照配色，或照順序用色帶由淺到深"),
        opt("legend", "圖例", "choice", "外觀", choices=LEGEND_CHOICES, groups="multi"),
        opt("hatch", "花紋", "toggle", "外觀"),
        POINTS, ERR_KIND,
    ] + common_look(),
    "render": render_bar,
    "defaults": {
        "template": "bar", "name": "柱狀圖", "mode": "mean", "tables": _BAR_SINGLE,
        "options": {"ylabel": "Hardness (GPa)", "xlabel": "", "ylim": [0, 12], "bar_colors": "Blues", "points": True,
                    "legend": "upper left", "hatch": False, "err_kind": "sd",
                    "palette": "okabe", "journal": "acs", "width": "single", "aspect": 0.72, "font": 7},
    },
    "examples": [
        {"name": "一組：四樣品硬度", "tables": _BAR_SINGLE,
         "options": {"ylabel": "Hardness (GPa)", "xlabel": "", "ylim": [0, 12]}},
        {"name": "多組：3 種材料 × 4 種溫度", "tables": _BAR_GROUPED,
         "options": {"ylabel": "Conductivity (mS cm$^{-1}$)", "xlabel": "Temperature (°C)", "ylim": [0, 16]}},
    ],
}

# ════════════════════════════════════════════════════════════════════
# 03 折線圖（每條線一個標籤頁）
# ════════════════════════════════════════════════════════════════════
def render_line(doc):
    fig, ax, o = setup(doc)
    if doc["mode"] == "raw":
        df = reps_long(frame(doc, "data", numeric=("x",)), ["material", "x"])
        yerr = None
    else:
        df = no_err(doc, frame(doc, "data", numeric=("x", "value", "error")), "error")
        yerr = "error"
    df = df.dropna(subset=["material", "x"])
    names = list(dict.fromkeys(df["material"]))
    fk.line_err(ax, df, x="x", y="value", hue="material", yerr=yerr, err=o.get("err_kind", "sd"),
                hue_order=names, markers=[marker_for(o, m, i) for i, m in enumerate(names)])
    apply_axes(ax, o)
    _legend(ax, o)
    return fig


_LINE = {"Sample A": [(300, 8.946, .585, [8.421, 8.841, 9.576]), (400, 12.13, .24, [12.407, 12, 11.984]), (500, 13.84, .299, [13.983, 13.497, 14.041]), (600, 13.235, .894, [14.157, 12.371, 13.176]), (700, 7.954, .722, [7.743, 8.758, 7.36])],
         "Sample B": [(300, 8.135, 1.163, [7.423, 9.477, 7.504]), (400, 13.918, .619, [14.546, 13.9, 13.308]), (500, 18.446, 1.227, [17.47, 19.823, 18.046]), (600, 18.611, 1.384, [20.114, 17.389, 18.331]), (700, 13.329, .929, [13.91, 13.82, 12.257])],
         "Sample C": [(300, 6.288, .214, [6.229, 6.525, 6.109]), (400, 12.177, 1.375, [13.012, 12.93, 10.59]), (500, 18.29, 1.27, [17.248, 17.918, 19.705]), (600, 23.919, 1.816, [25.948, 22.446, 23.363]), (700, 17.823, .666, [18.197, 18.218, 17.054])]}

_LINE_G = group("material", "線", copy=["x"])
LINE = {
    "id": "line", "file": "03_line_param.py", "name": "折線", "icon": "chart.xyaxis.line",
    "desc": "性能隨參數變化",
    "modes": err_modes(
        [col("material", "線"), col("x", "X 軸", "number"), col("value", "Y 軸", "number")],
        [col("material", "線"), col("x", "X 軸", "number"), col("value", "Y 軸", "number"), col("error", "誤差", "number")],
        [col("material", "線"), col("x", "X 軸", "number")],
        group=_LINE_G, keys=["material", "x"], values=["value"], markers=MARKS_BY_GROUP),
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸"), opt("ylim", "Y 軸範圍", "range", "座標軸"),
        opt("legend", "圖例", "choice", "外觀", choices=LEGEND_CHOICES),
        ERR_KIND,
    ] + common_look(),
    "render": render_line,
    "defaults": {
        "template": "line", "name": "折線圖", "mode": "mean",
        "tables": {"mean:data": T(["material", "x", "value", "error"], [[m, x, mu, sd] for m, v in _LINE.items() for x, mu, sd, _ in v]),
                   "raw:data": T(["material", "x", "r1", "r2", "r3"], [[m, x] + r for m, v in _LINE.items() for x, _, _, r in v])},
        "options": {"ylabel": "Specific capacity (mAh g$^{-1}$)", "xlabel": "Annealing temperature (°C)",
                    "xlim": [260, 740], "ylim": [0, 27], "legend": "upper left", "err_kind": "sd",
                    "palette": "okabe", "journal": "acs", "width": "single", "aspect": 0.72, "font": 7},
    },
}

# ════════════════════════════════════════════════════════════════════
# 04 雙 Y 軸圖：左軸柱狀、右軸點線（Origin 的 Double-Y Column-Line+Symbol）
# ════════════════════════════════════════════════════════════════════
def render_combo(doc):
    from matplotlib.lines import Line2D
    from matplotlib.patches import Patch
    fig, ax, o = setup(doc)
    mode = doc["mode"]
    df = frame(doc, "data", numeric=("x", "left", "left_error", "right", "right_error")).dropna(subset=["material", "x"])
    if mode != "raw":
        df = no_err(doc, df, "left_error", "right_error")
    err = o.get("err_kind", "sd")
    if df.empty or df["left"].isna().all():
        _empty(ax, tr("在右邊輸入數據"))
        return fig
    materials = list(dict.fromkeys(df["material"]))
    colors = fk.colors(len(materials))
    xs = sorted(df["x"].unique())
    width = 0.7
    fk.grouped_bars(ax, df, x="x", hue="material", y="left", yerr=(None if mode == "raw" else "left_error"), err=err,
                    order=xs, hue_order=materials, colors=[fk.lighten(c, 0.45) for c in colors],
                    width=width, points=False)
    ax2 = fk.twin_y(ax)
    bw = width / max(len(materials), 1)
    pos = {c: i for i, c in enumerate(xs)}
    for j, (m, c) in enumerate(zip(materials, colors)):
        sub = df[df["material"] == m].copy()
        sub["px"] = sub["x"].map(pos) - width / 2 + bw * (j + 0.5)
        fk.line_err(ax2, sub, x="px", y="right", yerr=(None if mode == "raw" else "right_error"), err=err, colors=[c],
                    markers=[marker_for(o, m, j)], open_markers=True, ls="--")
    ax.set_xticks(range(len(xs)), [f"{v:g}" for v in xs])
    ax.set_xlabel(o.get("xlabel", ""))
    ax.set_ylabel(o.get("ylabel", ""))
    ax2.set_ylabel(o.get("ylabel_right", ""))
    if o.get("ylim"):
        ax.set_ylim(*o["ylim"])
    if o.get("ylim_right"):
        ax2.set_ylim(*o["ylim_right"])
    # 兩個圖例各自一個設定：點哪個就只改那個（位置、不顯示）
    loc1, loc2 = o.get("legend", "upper left"), o.get("legend_kind", "upper right")
    if loc1 != "none":
        h1 = [Patch(facecolor=fk.lighten(c, 0.45), edgecolor="black", label=m) for m, c in zip(materials, colors)]
        leg1 = ax.legend(handles=h1, loc=loc1)
        leg1._pearlite_keys, leg1._pearlite_title = ["legend"], "材料圖例"
        ax.add_artist(leg1)
    if loc2 != "none":
        h2 = [Patch(facecolor="white", edgecolor="black", label=o.get("kind_left", "左 Y 軸")),
              Line2D([], [], color="black", ls="--", marker="o", mfc="white", label=o.get("kind_right", "右 Y 軸"))]
        leg2 = ax.legend(handles=h2, loc=loc2)
        leg2._pearlite_keys, leg2._pearlite_title = ["legend_kind", "kind_left", "kind_right"], "柱／線圖例"
    return fig


_COMBO = [("Alloy A", 0, 309.437, 2.509, 28.693, .659), ("Alloy A", 1, 341.633, 16.461, 24.89, .596), ("Alloy A", 2, 373.45, 10.32, 22.147, .92), ("Alloy A", 3, 386.623, 6.798, 20.1, .851), ("Alloy A", 4, 395.86, 13.378, 16.97, 1.062),
          ("Alloy B", 0, 343.623, 17.688, 22.363, .67), ("Alloy B", 1, 372.243, 19.939, 19.133, 1.129), ("Alloy B", 2, 409.96, 6.255, 16.37, 1.133), ("Alloy B", 3, 415.8, 4.719, 13.643, .875), ("Alloy B", 4, 416.187, 13.924, 11.8, .531)]

_ALLOY = group("material", "材料", prefix="Alloy ", copy=["x"])
_CK = {"group": _ALLOY, "keys": ["material", "x"], "values": ["left", "right"], "markers": MARKS_BY_GROUP}
COMBO = {
    "id": "combo", "file": "04_combo_bar_line.py", "name": "雙軸", "icon": "chart.bar.doc.horizontal",
    "desc": "左軸直條、右軸點線（Origin 的 Double-Y）",
    "modes": [
        {"id": "plain", "name": "無誤差棒", "store": "mean", "tables": [table("data", "數據", [
            col("material", "材料"), col("x", "X 軸", "number"), col("left", "左 Y 軸", "number"),
            col("right", "右 Y 軸", "number")], **_CK)]},
        {"id": "mean", "name": "誤差值", "tables": [table("data", "數據", [
            col("material", "材料"), col("x", "X 軸", "number"), col("left", "左 Y 軸", "number"),
            col("left_error", "左誤差", "number"), col("right", "右 Y 軸", "number"),
            col("right_error", "右誤差", "number")], **_CK)]},
        {"id": "raw", "name": "重複值", "tables": [table("data", "數據", [
            col("material", "材料"), col("x", "X 軸", "number"), col("left", "左 Y 軸", "number"),
            col("right", "右 Y 軸", "number")], **_CK)]},
    ],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"),
        opt("ylabel", "左 Y 軸", "text", "座標軸"), opt("ylim", "左 Y 軸範圍", "range", "座標軸"),
        opt("ylabel_right", "右 Y 軸", "text", "座標軸"), opt("ylim_right", "右 Y 軸範圍", "range", "座標軸"),
        opt("legend", "材料圖例", "choice", "外觀", choices=LEGEND_CHOICES),
        opt("legend_kind", "柱／線圖例", "choice", "外觀", choices=LEGEND_CHOICES),
        opt("kind_left", "柱代表", "text", "外觀"), opt("kind_right", "線代表", "text", "外觀"),
        ERR_KIND,
    ] + common_look(),
    "render": render_combo,
    "defaults": {
        "template": "combo", "name": "Double-Y", "mode": "mean",
        "tables": {"mean:data": T(["material", "x", "left", "left_error", "right", "right_error"], [list(r) for r in _COMBO]),
                   "raw:data": T(["material", "x", "left", "right"], [[m, x, round(l + d, 2), round(r - e, 2)] for m, x, l, _, r, _ in _COMBO for d, e in ((-8, .6), (0, 0), (8, -.6))])},
        "options": {"xlabel": "Additive content (wt%)", "ylabel": "Tensile strength (MPa)", "ylim": [0, 640],
                    "ylabel_right": "Elongation (%)", "ylim_right": [0, 40],
                    "kind_left": "Strength (left)", "kind_right": "Elongation (right)", "legend": "upper left", "legend_kind": "upper right", "err_kind": "sd",
                    "palette": "okabe", "journal": "acs", "width": "single", "aspect": 0.78, "font": 7},
    },
}

# ════════════════════════════════════════════════════════════════════
# 05 散點圖＋擬合曲線（自動擬合）
# ════════════════════════════════════════════════════════════════════
FIT_CHOICES = [["linear", "線性　y = a + bx"], ["poly2", "二次多項式"], ["poly3", "三次多項式"],
               ["exp", "指數　y = a·e^(bx)"], ["expdec", "指數衰減　y = y₀ + A·e^(−x/t)"],
               ["power", "冪函數　y = a·x^b"], ["log", "對數　y = a + b·ln x"]]


def _lm(f, p, x, y, iters=200):
    """Levenberg–Marquardt 非線性最小平方（Origin 的非線性擬合用的也是這個方法）"""
    p = np.asarray(p, float)
    lam = 1e-3

    def sse(q):
        with np.errstate(all="ignore"):
            r = y - f(x, q)
        return float(np.sum(r * r)) if np.all(np.isfinite(r)) else np.inf

    cur = sse(p)
    for _ in range(iters):
        f0 = f(x, p)
        J = np.empty((len(x), len(p)))
        for k in range(len(p)):
            h = 1e-6 * max(abs(p[k]), 1e-6)
            q = p.copy()
            q[k] += h
            with np.errstate(all="ignore"):
                J[:, k] = (f(x, q) - f0) / h
        if not np.all(np.isfinite(J)):
            return p
        A, g = J.T @ J, J.T @ (y - f0)
        while True:
            try:
                step = np.linalg.solve(A + lam * np.diag(np.diag(A) + 1e-12), g)
            except np.linalg.LinAlgError:
                return p
            new = sse(p + step)
            if new < cur:
                gain = cur - new
                p, cur, lam = p + step, new, max(lam / 3, 1e-12)
                break
            lam *= 10
            if lam > 1e12:
                return p
        if gain <= 1e-12 * (cur + 1e-300):
            break
    return p


def _num(v):
    """數字 → mathtext 和純文字兩種寫法（3 位有效數字，太大太小用 ×10ⁿ）"""
    s = f"{v:.3g}"
    if "e" in s:
        m, e = s.split("e")
        return rf"{m}\times10^{{{int(e)}}}", f"{m}×10^{int(e)}"
    return s, s


def _term(c, tex_body, txt_body, first=False):
    a, b = _num(abs(c))
    if first:
        return ("-" if c < 0 else "") + a + tex_body, ("−" if c < 0 else "") + b + txt_body
    return f" {'-' if c < 0 else '+'} {a}{tex_body}", f" {'−' if c < 0 else '+'} {b}{txt_body}"


def fit_curve(x, y, kind):
    """回傳 (函式, 方程式 mathtext, 方程式純文字, R²)；數據不適合這種曲線時丟 ValueError（附中文原因）"""
    x, y = np.asarray(x, float), np.asarray(y, float)
    need = {"linear": 2, "poly2": 3, "poly3": 4, "exp": 3, "expdec": 4, "power": 3, "log": 2}[kind]
    if len(x) < need:
        raise ValueError(tr("至少要 {0} 個點才能擬合", need))
    if kind in ("linear", "poly2", "poly3"):
        deg = {"linear": 1, "poly2": 2, "poly3": 3}[kind]
        c = np.polyfit(x, y, deg)
        f = lambda t: np.polyval(c, t)  # noqa: E731
        pows = {3: ("x^3", "x³"), 2: ("x^2", "x²"), 1: ("x", "x"), 0: ("", "")}
        tex, txt = "", ""
        for i, ci in enumerate(c):
            a, b = _term(ci, *pows[deg - i], first=(i == 0))
            tex, txt = tex + a, txt + b
    elif kind == "log":
        if np.any(x <= 0):
            raise ValueError(tr("x 要全部大於 0 才能用對數擬合"))
        b, a = np.polyfit(np.log(x), y, 1)
        f = lambda t: a + b * np.log(t)  # noqa: E731
        t1, s1 = _term(a, "", "", first=True)
        t2, s2 = _term(b, r"\,\ln x", " ln x")
        tex, txt = t1 + t2, s1 + s2
    elif kind == "power":
        if np.any(x <= 0) or np.any(y <= 0):
            raise ValueError(tr("x、y 都要大於 0 才能用冪函數擬合"))
        b, la = np.polyfit(np.log(x), np.log(y), 1)
        g = lambda t, p: p[0] * np.power(t, p[1])  # noqa: E731
        p = _lm(g, [np.exp(la), b], x, y)
        f = lambda t: g(t, p)  # noqa: E731
        (a1, a2), (b1, b2) = _num(p[0]), _num(p[1])
        tex, txt = rf"{a1}\,x^{{{b1}}}", f"{a2}·x^{b2}"
    elif kind == "exp":
        if np.any(y <= 0):
            raise ValueError(tr("y 要全部大於 0 才能用指數擬合"))
        b, la = np.polyfit(x, np.log(y), 1)
        g = lambda t, p: p[0] * np.exp(p[1] * t)  # noqa: E731
        p = _lm(g, [np.exp(la), b], x, y)
        f = lambda t: g(t, p)  # noqa: E731
        (a1, a2), (b1, b2) = _num(p[0]), _num(p[1])
        tex, txt = rf"{a1}\,e^{{{b1}x}}", f"{a2}·e^({b2}x)"
    else:   # expdec：y = y0 + A·exp(−x/t)
        o = np.argsort(x)
        xs, ys = x[o], y[o]
        t0 = (xs[-1] - xs[0]) / 3 or 1.0
        g = lambda t, p: p[0] + p[1] * np.exp(-t / p[2])  # noqa: E731
        p = _lm(g, [ys[-1], (ys[0] - ys[-1]) * np.exp(xs[0] / t0), t0], x, y)
        f = lambda t: g(t, p)  # noqa: E731
        t1, s1 = _term(p[0], "", "", first=True)
        t2, s2 = _term(p[1], r"\,e^{-x/" + _num(p[2])[0] + "}", "·e^(−x/" + _num(p[2])[1] + ")")
        tex, txt = t1 + t2, s1 + s2
    with np.errstate(all="ignore"):
        pred = f(x)
    if not np.all(np.isfinite(pred)):
        raise ValueError(tr("擬合失敗，換一種曲線試試"))
    ss_res, ss_tot = np.sum((y - pred) ** 2), np.sum((y - y.mean()) ** 2)
    r2 = 1 - ss_res / ss_tot if ss_tot > 0 else 1.0
    return f, f"$y = {tex}$", f"y = {txt}", r2


# 方程式放在圖例的對角（不會疊在一起）：(x, y, ha, va, 往下排還是往上排)
_OPPOSITE = {"upper left": (0.97, 0.04, "right", "bottom", 1),
             "upper right": (0.03, 0.04, "left", "bottom", 1),
             "lower left": (0.97, 0.96, "right", "top", -1),
             "lower right": (0.03, 0.96, "left", "top", -1)}


def _plain_log(ax, o):
    """對數軸寫成一般數字（0.3、4、200），不寫 3×10⁻¹；範圍跨到很小或很大（數字太長）才維持 10ⁿ。
    不到一個數量級時數字寫在次刻度上（2、3、5…），規則和 matplotlib 一樣"""
    from matplotlib.ticker import LogFormatter

    class Plain(LogFormatter):
        def _num_to_string(self, x, vmin, vmax):      # 0.3、4、200（matplotlib 原本小於 1 會寫成 3e-01）
            return f"{x:.6g}"
    for which, axis, get in (("x", ax.xaxis, ax.get_xlim), ("y", ax.yaxis, ax.get_ylim)):
        if not o.get(which + "log") or axis.get_scale() != "log":
            continue
        lo, hi = sorted(get())
        if lo < 1e-3 or hi > 1e5:
            continue
        axis.set_major_formatter(Plain(labelOnlyBase=False))
        axis.set_minor_formatter(Plain(labelOnlyBase=False, minor_thresholds=(1, 0.4)))


def render_scatter(doc):
    fig, ax, o = setup(doc)
    df = frame(doc, "data", numeric=("x", "y")).dropna(subset=["series", "x", "y"])
    if o.get("xlog"):
        ax.set_xscale("log")
    if o.get("ylog"):
        ax.set_yscale("log")
    series = list(dict.fromkeys(df["series"]))
    cols = fk.colors(len(series))
    eqs, notes = [], []
    for i, (s, c) in enumerate(zip(series, cols)):
        sub = df[df["series"] == s].sort_values("x")
        ax.scatter(sub["x"], sub["y"], marker=marker_for(o, s, i), s=16, linewidth=0.8,
                   facecolor=("white" if o.get("open") else c), edgecolor=c, label=str(s), zorder=3)
        if o.get("fit"):
            try:
                f, tex, txt, r2 = fit_curve(sub["x"], sub["y"], o.get("fit_type", "linear"))
                lo, hi = float(sub["x"].min()), float(sub["x"].max())
                xx = np.geomspace(lo, hi, 300) if (o.get("xlog") and lo > 0) else np.linspace(lo, hi, 300)
                ax.plot(xx, f(xx), color=c, lw=1.0, zorder=2)
                eqs.append((c, tex, r2))
                notes.append(tr("{0}：{1}", s, f"{txt},  R² = {r2:.4f}"))
            except (ValueError, np.linalg.LinAlgError) as e:
                notes.append(tr("{0}：{1}", s, e))
    apply_axes(ax, o)
    _plain_log(ax, o)
    _legend(ax, o)
    if eqs and o.get("show_eq", True):
        x0, y0, ha, va, d = _OPPOSITE.get(o.get("legend", "upper left"), _OPPOSITE["upper left"])
        step = (fk._state["font"] + 2.5) / 72 / fig.get_size_inches()[1] / ax.get_position().height
        lines = eqs if d < 0 else eqs[::-1]
        texts = [ax.text(x0, y0 + d * k * step, f"{tex},  $R^2 = {r2:.4f}$", color=c, ha=ha, va=va,
                         transform=ax.transAxes, fontsize=fk._state["font"] - 0.5)
                 for k, (c, tex, r2) in enumerate(lines)]
        fig._pearlite_hits = [(t, ["fit", "fit_type", "show_eq"], "擬合曲線") for t in texts]
    fig._pearlite_notes = notes
    return fig


def _hp(a, b, noise):
    xs = [0.25, 0.35, 0.45, 0.55, 0.65, 0.75, 0.85]
    return [(x, round(a + b * x + n, 3)) for x, n in zip(xs, noise)]


SCATTER = {
    "id": "scatter", "file": "", "name": "散佈", "icon": "chart.dots.scatter",
    "desc": "x–y 關係與曲線擬合",
    "modes": [{"id": "default", "name": "", "tables": [
        table("data", "數據", [col("series", "系列"), col("x", "X 軸", "number"), col("y", "Y 軸", "number")],
              group=group("series", "系列"), markers=MARKS_BY_GROUP)]}],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸"), opt("ylim", "Y 軸範圍", "range", "座標軸"),
        opt("logscale", "對數刻度", "chips", "座標軸", choices=[["xlog", "X 軸"], ["ylog", "Y 軸"]], sep="/"),
        opt("fit", "擬合曲線", "toggle", "曲線擬合"),
        opt("fit_type", "曲線類型", "choice", "曲線擬合", choices=FIT_CHOICES, requires="fit"),
        opt("show_eq", "顯示方程式", "toggle", "曲線擬合", requires="fit"),
        opt("open", "空心點", "toggle", "外觀"),
        opt("legend", "圖例", "choice", "外觀", choices=LEGEND_CHOICES),
    ] + common_look(),
    "render": render_scatter,
    "defaults": {
        "template": "scatter", "name": "散點圖", "mode": "default",
        "tables": {"default:data": T(["series", "x", "y"],
                                     [["Sample A", x, y] for x, y in _hp(1.20, 4.10, [0.05, -0.08, 0.06, -0.03, 0.07, -0.05, 0.02])] +
                                     [["Sample B", x, y] for x, y in _hp(0.85, 5.30, [-0.06, 0.04, -0.07, 0.08, -0.02, 0.05, -0.04])])},
        "options": {"xlabel": "d$^{-1/2}$ (μm$^{-1/2}$)", "ylabel": "Hardness (GPa)", "fit": True, "fit_type": "linear",
                    "show_eq": True, "open": False, "legend": "upper left", "xlog": False, "ylog": False,
                    "palette": "okabe", "journal": "acs", "width": "single", "aspect": 0.8, "font": 7},
    },
}

# ════════════════════════════════════════════════════════════════════
# 06 文獻對比圖（每篇文獻一個標籤頁）
# ════════════════════════════════════════════════════════════════════
def _nice_log_ticks(lo, hi):
    ticks = []
    e = int(np.floor(np.log10(lo)))
    while 10 ** e <= hi * 1.0001:
        for m in (1, 2, 5):
            v = m * 10 ** e
            if lo * 0.9999 <= v <= hi * 1.0001:
                ticks.append(v)
        e += 1
    return ticks


def render_compare(doc):
    fig, ax, o = setup(doc)
    lit = frame(doc, "lit", numeric=("x", "y")).dropna(subset=["x", "y"])
    this = frame(doc, "this", numeric=("x", "y")).dropna(subset=["x", "y"])
    if o.get("xlog", True):
        ax.set_xscale("log")
    if o.get("ylog", True):
        ax.set_yscale("log")
    apply_axes(ax, o)
    if lit.empty and this.empty:
        _empty(ax, tr("在右邊輸入文獻和本文的數據"))
        return fig
    if o.get("ylog", True) and o.get("ylim") and min(o["ylim"]) > 0:
        fk.plain_log_ticks(ax, "y", _nice_log_ticks(*o["ylim"]))
    if this.empty:                                     # 只有文獻：先畫文獻
        this = lit.iloc[:0]
    fk.compare(ax, lit, this, x="x", y="y", label="label", this_label=o.get("this_label", "This work"),
               markers=o.get("markers"), this_offset=o.get("this_offset"))
    return fig


_LIT = [("Ref. 12", 135, 17.32), ("Ref. 12", 540, 14.6), ("Ref. 12", 2250, 10.87), ("Ref. 12", 8100, 7.97),
        ("Ref. 15", 165, 26.18), ("Ref. 15", 660, 22.13), ("Ref. 15", 2750, 16.88), ("Ref. 15", 9900, 11.2),
        ("Ref. 21", 120, 36.24), ("Ref. 21", 480, 27.54), ("Ref. 21", 2000, 22.45), ("Ref. 21", 7200, 15.43),
        ("Ref. 24", 240, 22.48), ("Ref. 24", 960, 18.29), ("Ref. 24", 4000, 14.17), ("Ref. 24", 14400, 10.37),
        ("Ref. 30", 195, 40.08), ("Ref. 30", 780, 33.79), ("Ref. 30", 3250, 26.12), ("Ref. 30", 11700, 17.67),
        ("Ref. 33", 300, 30.49), ("Ref. 33", 1200, 23.98), ("Ref. 33", 5000, 18.03), ("Ref. 33", 18000, 13.57)]

COMPARE = {
    "id": "compare", "file": "05_comparison.py", "name": "對比", "icon": "books.vertical",
    "desc": "本研究和文獻數據比較（Ragone、Ashby 圖）",
    "modes": [{"id": "default", "name": "", "tables": [
        table("lit", "文獻", [col("label", "文獻"), col("x", "X 軸", "number"), col("y", "Y 軸", "number")],
              group=group("label", "文獻", prefix="Ref. ", next="number"), markers=MARKS_BY_GROUP),
        table("this", "本文", [col("x", "X 軸", "number"), col("y", "Y 軸", "number")])]}],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸"), opt("ylim", "Y 軸範圍", "range", "座標軸"),
        opt("logscale", "對數刻度", "chips", "座標軸", choices=[["xlog", "X 軸"], ["ylog", "Y 軸"]], sep="/"),
        opt("this_label", "本文標籤", "text", "外觀", drag="this_offset"),   # 圖上可以拖動位置
    ] + common_look(),
    "render": render_compare,
    "defaults": {
        "template": "compare", "name": "文獻對比圖", "mode": "default",
        "tables": {"default:lit": T(["label", "x", "y"], [list(r) for r in _LIT]),
                   "default:this": T(["x", "y"], [[200, 58], [900, 48.9], [3500, 40.5], [12000, 33.6]])},
        "options": {"xlabel": "Power density (W kg$^{-1}$)", "ylabel": "Energy density (Wh kg$^{-1}$)",
                    "xlim": [80, 60000], "ylim": [5, 100], "xlog": True, "ylog": True, "this_label": "This work",
                    "palette": "okabe", "journal": "acs", "width": "single", "aspect": 0.8, "font": 7},
    },
}

# ════════════════════════════════════════════════════════════════════
# 07 雷達圖：一列＝一個維度（幾列就是幾邊形），材料是後面的欄
# ════════════════════════════════════════════════════════════════════
def radar_label(r):
    """圖上每一軸的名稱：名稱在上、單位在下（加括號）。舊格式的 label 欄有填就照它。"""
    if pd.notna(r.get("label")) and str(r["label"]).strip():
        return str(r["label"]).replace("\\n", "\n")
    name = str(r["dim"]).replace("\\n", "\n")
    unit = str(r["unit"]).strip() if pd.notna(r.get("unit")) else ""
    if not unit:
        return name
    if not unit.startswith(("(", "[", "（")):
        unit = f"({unit})"
    return f"{name}\n{unit}"


def render_radar(doc):
    fig, ax, o = setup(doc, aspect=0.92)
    t = frame(doc, "dims", numeric=("min", "max"))
    for c in ("dim", "unit", "label", "min", "max", "invert"):   # 在「維度」區塊編輯的欄，表格裡可能整欄都還沒有
        if c not in t:
            t[c] = np.nan
    t = t.dropna(subset=["dim"])
    mats = [c for c in t.columns if c not in ("dim", "unit", "label", "min", "max", "invert")]
    if len(t) < 3 or not mats:
        ax.text(0.5, 0.5, tr("至少需要 3 個維度和 1 種材料"), ha="center", transform=ax.transAxes,
                fontfamily=HINT_FONT)
        ax.set_axis_off()
        return fig
    vals = pd.DataFrame({"material": mats})
    for _, r in t.iterrows():
        vals[r["dim"]] = [pd.to_numeric(r[m], errors="coerce") for m in mats]
    ranges = {r["dim"]: (r["min"], r["max"]) for _, r in t.iterrows()
              if pd.notna(r["min"]) and pd.notna(r["max"])}
    labels = {r["dim"]: radar_label(r) for _, r in t.iterrows()}
    invert = [r["dim"] for _, r in t.iterrows() if str(r.get("invert", "")).strip() in ("是", "y", "yes", "1", "True", "true", "v", "✓")]
    fk.radar(ax, vals, name="material", ranges=ranges, invert=invert, labels=labels)
    if in_panel():
        ax.legend(loc="upper center", bbox_to_anchor=(0.5, 0.0), ncol=len(mats), handlelength=1.4)
    else:
        fig.legend(loc="outside lower center", ncol=len(mats), handlelength=1.4)
    # 記下每個維度名稱是哪段文字，App 才能「點名稱直接改」（對應表格 dims 的 dim 欄；單位在面板改）
    cells, texts = [], list(ax.texts)
    for idx, r in t.iterrows():
        want = labels.get(r["dim"], r["dim"])
        for tx in texts:
            if tx.get_text() == want:
                cells.append((tx, "dims", idx, "dim"))
                texts.remove(tx)
                break
    fig._pearlite_cells = cells
    return fig


RADAR = {
    "id": "radar", "file": "10_radar.py", "name": "雷達", "icon": "hexagon",
    "desc": "多項性能比較",
    "modes": [{"id": "default", "name": "", "tables": [
        table("dims", "數據", [col("dim", "維度", "rich", width=150)],
              {"kind": "number", "prefix": "Sample ", "addTitle": "＋ 新增樣品", "editableHeader": True},
              hidden=["unit", "label", "min", "max", "invert"])]}],
    # 每個維度自己的設定，排成第二張表（和數據表是同一張表的同幾列）：名稱｜單位｜範圍｜越小越好
    "rowsSection": {"table": "dims", "title": "維度", "columns": [
        col("dim", "維度", "rich", width=150),
        col("unit", "單位", "rich", width=110, help="寫在名稱下一行"),
        col("min", "範圍", "range", key2="max"),
        col("invert", "越小越好", "check",
            help="越低越好的指標（成本、阻抗）反過來畫")]},
    "options": common_look(),
    "render": render_radar,
    "defaults": {
        "template": "radar", "name": "雷達圖", "mode": "default",
        "tables": {"default:dims": T(["dim", "unit", "min", "max", "invert", "Sample A", "Sample B", "This work"], [
            ["Specific capacity", "mAh g$^{-1}$", 0, 200, "", 148, 163, 182],
            ["Rate capability", "%", 0, 100, "", 62, 71, 85],
            ["Capacity retention", "%", 0, 100, "", 78, 86, 94],
            ["Coulombic efficiency", "%", 90, 100, "", 97.2, 98.1, 99.4],
            ["Tap density", "g cm$^{-3}$", 0, 2.5, "", 1.6, 1.9, 2.2],
            ["Cost", "USD kg$^{-1}$", 0, 5, "是", 3.6, 4.3, 2.9]])},
        "options": {"palette": "okabe", "journal": "acs", "width": "single", "aspect": 0.92, "font": 7},
    },
}

# ── 範本清單 ───────────────────────────────────────────────────────────

# ════════════════════════════════════════════════════════════════════
# 光譜共用：一個標籤頁＝一條曲線（樣品名、x、y 三欄的長表）。
# 儀器多半一個樣品一個檔：匯入時只換掉目前這一頁；Excel 的寬表（第一欄 x、每欄一個樣品）會自動拆成多頁。
# ════════════════════════════════════════════════════════════════════
def _curves(doc, key, gkey, x="x", y="y"):
    df = frame(doc, key, numeric=(x, y))
    if df.empty or x not in df or y not in df:
        return []
    if gkey not in df:
        df[gkey] = "Sample A"
    df[gkey] = df[gkey].fillna("Sample A")
    df = df.dropna(subset=[x, y])
    out = []
    for name in dict.fromkeys(df[gkey]):
        sub = df[df[gkey] == name].sort_values(x)
        out.append((str(name), sub[x].to_numpy(float), sub[y].to_numpy(float)))
    return out


def _long(csv, xcol):
    """範例數據：寬表 CSV → 長表（樣品, x, y）"""
    d = pd.read_csv(ROOT / "data" / csv)
    return [[name, xv, yv] for name in d.columns if name != xcol for xv, yv in zip(d[xcol], d[name])]


HINT_FONT = (["Microsoft JhengHei", "Microsoft YaHei", "SimHei"] if sys.platform == "win32" else ["PingFang TC", "Heiti TC", "Arial Unicode MS"])     # 畫面上的中文提示（論文字體 Arial 沒有中文字）


def _empty(ax, text):
    ax.text(0.5, 0.5, text, ha="center", va="center", transform=ax.transAxes, color=fk.GRAY, fontfamily=HINT_FONT)
    ax.set_xticks([])
    ax.set_yticks([])


# ════════════════════════════════════════════════════════════════════
# 06 XRD 疊圖（Raman、FTIR 等一維光譜也一樣）：每條歸一化後往上錯開＋下方標準卡片
# ════════════════════════════════════════════════════════════════════
MARK_SYMBOLS = ["*", "v", "D", "o", "^", "s"]          # 峰位標記：第幾個名稱用哪個符號


# ════════════════════════════════════════════════════════════════════
# 立體（3D）：繞射、差熱的立體排列（Origin 的 3D Waterfall、matplotlib 的 fill under 3D line graphs）、曲面圖
# ════════════════════════════════════════════════════════════════════
def _to_3d(fig, ax, zoom=0.9):
    """把這一格（或整張圖）換成立體座標軸，位置照原本的；面板白底、灰色細格線、深灰框（Origin、SigmaPlot 常見的樣子）"""
    global _PANEL
    pos = ax.get_position()
    ax.remove()
    if in_panel():
        ax3 = fig.add_axes(pos.bounds, projection="3d")
        _PANEL["ax"] = ax3
        ax3._pearlite_target = pos.bounds
    else:
        fig.set_layout_engine("none")
        ax3 = fig.add_axes([0.0, 0.0, 1.0, 1.0], projection="3d")
        ax3._pearlite_target = (0.015, 0.015, 0.97, 0.97)
    for a in (ax3.xaxis, ax3.yaxis, ax3.zaxis):
        a.set_pane_color((1, 1, 1, 1))
        a.pane.set_edgecolor("#333333")
        a.pane.set_linewidth(0.8)
        a._axinfo["grid"].update(color="#d6d6d6", linewidth=0.45)
        a._axinfo["tick"].update(inward_factor=0.0, outward_factor=0.35)
        a.line.set_linewidth(0.8)
        a.line.set_color("#222222")
    ax3.tick_params(axis="both", which="major", pad=1)
    ax3._pearlite_zoom = zoom
    return ax3


# 拖動旋轉時的快速預覽：沿用上一次正式畫的版面（縮放、位置、Z 軸在哪邊），不再量字，一張約 0.05 秒
_PREVIEW = False
_LAYOUT = {}


def _fit_3d(fig, ax3, aspect):
    """立體圖連刻度字、軸標題一起量，縮放、置中到它的格子裡（字不會被切掉，也不會小小一塊在中間）"""
    from matplotlib.transforms import Bbox
    tx, ty, tw, th = ax3._pearlite_target
    key = ("fit", round(tx, 4), round(ty, 4), round(tw, 4), round(th, 4), tuple(aspect))
    if _PREVIEW and key in _LAYOUT:
        zoom, pos = _LAYOUT[key]
        ax3.set_box_aspect(aspect, zoom=zoom)
        ax3.set_position(pos)
        return
    W, H = fig.bbox.width, fig.bbox.height
    zoom = getattr(ax3, "_pearlite_zoom", 0.9)
    for _ in range(4):
        ax3.set_box_aspect(aspect, zoom=zoom)
        fig.draw_without_rendering()
        tb = ax3.get_tightbbox(fig.canvas.get_renderer())
        if tb is None or tb.width <= 0 or tb.height <= 0:
            break
        s_ = min(tw * W / tb.width, th * H / tb.height)
        p = ax3.get_position()
        dx = (tx + tw / 2) - (tb.x0 + tb.x1) / 2 / W
        dy = (ty + th / 2) - (tb.y0 + tb.y1) / 2 / H
        ax3.set_position([p.x0 + dx, p.y0 + dy, p.width, p.height])
        if abs(s_ - 1) < 0.02 and abs(dx) < 0.003 and abs(dy) < 0.003:
            break
        zoom = max(0.3, min(1.6, zoom * s_ * 0.98))
    ax3.set_box_aspect(aspect, zoom=zoom)
    _LAYOUT[key] = (zoom, ax3.get_position().bounds)


def _zside(fig, ax3, side):
    """Z 軸（刻度＋標題）放在左邊或右邊：matplotlib 的 lower／upper 會隨視角換邊，所以實際量一次、不對就換"""
    if side not in ("left", "right"):
        return
    key = ("zside", side, tuple(round(v, 4) for v in ax3._pearlite_target))
    if _PREVIEW and key in _LAYOUT:
        ax3.zaxis.set_ticks_position(_LAYOUT[key])
        ax3.zaxis.set_label_position(_LAYOUT[key])
        return
    for pos in ("lower", "upper"):
        _LAYOUT[key] = pos
        ax3.zaxis.set_ticks_position(pos)
        ax3.zaxis.set_label_position(pos)
        fig.draw_without_rendering()
        r = fig.canvas.get_renderer()
        lb = ax3.zaxis.label.get_window_extent(r) if ax3.zaxis.label.get_text() else None
        tl = [t.get_window_extent(r) for t in ax3.zaxis.get_ticklabels() if t.get_text()]
        boxes = ([lb] if lb is not None else []) + tl
        if not boxes:
            return
        cx = sum((b.x0 + b.x1) / 2 for b in boxes) / len(boxes)
        ab = ax3.get_window_extent(r)
        if (cx < (ab.x0 + ab.x1) / 2) == (side == "left"):
            return


def _view3d(ax3, o, elev=22, azim=-58):
    ax3.view_init(elev=float(o.get("elev") if o.get("elev") not in (None, "") else elev),
                  azim=float(o.get("azim") if o.get("azim") not in (None, "") else azim))


def _spectra_3d(doc, kind):
    """繞射、差熱的「立體」排列：每個樣品放在不同深度（Y 軸寫樣品名），X 軸照原本，Z 軸是強度；曲線底下淡淡填色。
    繞射的標準卡片放在最前面一排。立體時不畫峰位標記、對齊虛線（擠在立體裡看不清楚）"""
    o = doc["options"]
    key, gkey = ("spectra", "sample") if kind == "xrd" else ("curves", "sample")
    curves = _curves(doc, key, gkey)
    n0 = max(1, len(curves))
    fig, ax, o = setup(doc, aspect=min(1.05, 0.62 + 0.05 * n0))
    fig._pearlite_twins = []
    if not curves:
        _empty(ax, tr("在右邊貼上或匯入光譜") if kind == "xrd" else tr("在右邊貼上或匯入 DTA／DSC 曲線"))
        return fig
    if kind == "dta" and o.get("flip"):
        curves = [(nm, x, -y) for nm, x, y in curves]
    if o.get("xlim"):
        lo, hi = sorted(float(v) for v in o["xlim"])
        cut = [(nm, x[(x >= lo) & (x <= hi)], y[(x >= lo) & (x <= hi)]) for nm, x, y in curves]
        curves = [c for c in cut if len(c[1])] or curves
    names = [c[0] for c in curves]
    n = len(curves)
    if kind == "xrd":
        ys = [y - np.nanmin(y) for _, _, y in curves]
        if o.get("normalize", True):
            ys = [y / (np.nanmax(y) or 1) for y in ys]
        else:
            g = max(float(np.nanmax(y)) for y in ys) or 1
            ys = [y / g for y in ys]
        colors = (["black"] + fk.colors(max(n - 1, 1))[: n - 1]) if o.get("first_black", True) else fk.colors(n)
    else:
        ys = [y - float(np.nanmedian(y[: max(3, len(y) // 10)])) for _, _, y in curves]
        colors = scheme_colors(o.get("colors", "palette"), n, light=(0.4, 0.95))
    ax3 = _to_3d(fig, ax)
    fig._pearlite_main = ax3
    base = min(float(np.nanmin(y)) for y in ys)
    first = 0
    if kind == "xrd":                                      # 標準卡片：最前面一排的豎線
        ref = frame(doc, "ref", numeric=("x", "intensity"))
        if o.get("ref_show", True) and "x" in ref and len(ref.dropna(subset=["x"])):
            ref = ref.dropna(subset=["x"])
            xa = np.concatenate([c[1] for c in curves])
            ref = ref[(ref["x"] >= np.nanmin(xa)) & (ref["x"] <= np.nanmax(xa))]
            if len(ref):
                it = ref["intensity"].fillna(100).to_numpy(float)
                h = it / (it.max() or 1) * 0.6
                for xv, hv in zip(ref["x"].to_numpy(float), h):
                    ax3.plot([xv, xv], [0, 0], [0, hv], color="black", lw=0.8)
                names = [o.get("ref_text") or "Reference"] + names
                first = 1
    for i, ((nm, x, _), y, c) in enumerate(zip(curves, ys, colors)):
        yy = np.full_like(x, i + first, dtype=float)
        if o.get("fill3d", True):
            ax3.fill_between(x, yy, base, x, yy, y, facecolors=fk.lighten(c, 0.55) if c != "black" else "#bdbdbd",
                             alpha=0.35, edgecolor="none")
        ax3.plot(x, yy, y, color=c, lw=0.9)
    ax3.set_yticks(range(len(names)))
    ax3.set_yticklabels(names, va="center", ha="left")
    ax3.set_ylim(-0.4, len(names) - 0.6)
    ax3.set_xlabel(o.get("xlabel") or "", labelpad=2)
    ax3.set_zlabel(o.get("ylabel") or "", labelpad=0)
    if kind == "xrd":
        ax3.set_zticks([])                                 # 任意單位：不寫刻度
    xa = np.concatenate([c[1] for c in curves])
    ax3.set_xlim(*(sorted(float(v) for v in o["xlim"]) if o.get("xlim") else (float(np.nanmin(xa)), float(np.nanmax(xa)))))
    from matplotlib.ticker import MaxNLocator
    ax3.xaxis.set_major_locator(MaxNLocator(6, steps=[1, 2, 2.5, 5, 10]))
    if kind == "dta":
        ax3.zaxis.set_major_locator(MaxNLocator(4, steps=[1, 2, 2.5, 5, 10]))
        ax3.set_zlabel(o.get("ylabel") or "", labelpad=7)
    _view3d(ax3, o)
    _zside(fig, ax3, o.get("zside", "left"))
    _fit_3d(fig, ax3, (2.2, 0.8 + 0.2 * len(names), 1.0))
    return fig


def hkl_label(v):
    """晶面：只打數字（111、1-10、10-10）時自動加括號，負號畫成數字上面一橫；自己打了括號或別的寫法就照打的"""
    t = str(v).strip()
    if not t or t.lower() == "nan":
        return ""
    if not (any(ch.isdigit() for ch in t) and all(ch.isdigit() or ch in "-− ," for ch in t)):
        return t
    out, bar = "", False
    for ch in t:
        if ch in "-−":
            bar = True
            continue
        if ch.isdigit() and bar:
            out += rf"$\bar{{{ch}}}$"
            bar = False
        elif ch != " " or out:
            out += ch
    return "(" + out.strip() + ")"


def render_xrd(doc):
    o0 = doc["options"]
    if o0.get("stack3d"):
        return _spectra_3d(doc, "xrd")
    ref = frame(doc, "ref", numeric=("x", "intensity"))
    ref = ref.dropna(subset=["x"]) if "x" in ref else pd.DataFrame(columns=["x"])
    for c in ("intensity", "hkl"):
        if c not in ref:
            ref[c] = np.nan
    ref["intensity"] = ref["intensity"].fillna(100)
    want_ref = bool(o0.get("ref_show", True)) and len(ref) > 0
    axr = None
    # 高寬比沒指定＝自動：跟著曲線數（一條就扁一點，條數多就高一點），有標準卡片再高一點
    n0 = max(1, len(_curves(doc, "spectra", "sample")))
    auto_aspect = min(1.3, max(0.62, 0.5 + 0.13 * n0 + (0.15 if want_ref else 0)))
    if want_ref and not in_panel():
        fig, (ax, axr), o = setup(doc, aspect=auto_aspect, nrows=2, sharex=True,
                                  gridspec_kw=dict(height_ratios=[4, 1], hspace=0))
    else:
        fig, ax, o = setup(doc, aspect=auto_aspect)
    fig._pearlite_twins = []
    fig._pearlite_xaxis = axr if axr is not None else ax
    curves = _curves(doc, "spectra", "sample")
    xax = axr if axr is not None else ax
    if not curves:
        _empty(ax, tr("在右邊貼上或匯入光譜"))
        return fig
    if o.get("xlim"):        # 只用看得到的那段歸一化：低角度的背景尾巴（空氣散射）不會把峰壓扁
        lo, hi = sorted(float(v) for v in o["xlim"])
        curves = [(nm, x[(x >= lo) & (x <= hi)], y[(x >= lo) & (x <= hi)]) for nm, x, y in curves]
        curves = [c for c in curves if len(c[1])] or curves
        if not curves[0][1].size:
            _empty(ax, tr("X 軸範圍裡沒有數據"))
            return fig
    names = [c[0] for c in curves]
    n = len(names)
    colors = (["black"] + fk.colors(max(n - 1, 1))[: n - 1]) if o.get("first_black", True) else fk.colors(n)
    ys = [y - np.nanmin(y) for _, _, y in curves]
    if o.get("normalize", True):                     # 每條除以自己的最高峰
        ys = [y / (np.nanmax(y) or 1) for y in ys]
    else:                                            # 保留相對強度：全部除以最高的那一條
        g = max(float(np.nanmax(y)) for y in ys) or 1
        ys = [y / g for y in ys]
    inline = want_ref and axr is None                # 拼版：標準卡片畫在同一格最下面，曲線整體往上挪
    lift = 1.2 if inline else 0.0
    off = float(o.get("offset") or 1.1)
    bases = [b + lift for b in fk.stack(ax, [c[1] for c in curves], [y + lift for y in ys], labels=names,
                                         colors=colors, offset=off, normalize=False, baseline=False,
                                         label_side=o.get("label_side", "left"))]
    top_x, top_y = curves[-1][1], ys[-1]
    xa = np.concatenate([c[1] for c in curves])          # 標準卡片只畫看得到的範圍（遠在外面的晶面字不畫）
    x0_, x1_ = (sorted(float(v) for v in o["xlim"]) if o.get("xlim") else (float(np.nanmin(xa)), float(np.nanmax(xa))))
    pad_ = 0.02 * (x1_ - x0_ or 1)
    ref = ref[(ref["x"] >= x0_ - pad_) & (ref["x"] <= x1_ + pad_)]
    want_ref = want_ref and len(ref) > 0
    hk = ref.dropna(subset=["hkl"])
    show_hkl = want_ref and bool(o.get("hkl_show", True)) and len(hk) > 0      # 晶面跟著標準卡片：卡片關了就不標
    if show_hkl:                                     # 晶面指數寫在最上面那條的峰頂（轉 90° 才不會疊字）
        fk.peak_labels(ax, hk["x"].to_numpy(float), [hkl_label(v) for v in hk["hkl"]],
                       fk.peak_y(top_x, top_y, bases[-1], hk["x"].to_numpy(float), pad=0.04), rotation=90)
    # 峰位標記：每個名稱（例如某一相、雜相）一種符號、一個圖例；標在「那個位置真的有峰」的那條曲線上
    mk = frame(doc, "marks", numeric=("x",))
    groups = {}
    if "x" in mk and o.get("marks_show", True):
        if "name" not in mk:
            mk["name"] = np.nan
        for _, r in mk.dropna(subset=["x"]).iterrows():
            groups.setdefault(str(r["name"]).strip() if pd.notna(r["name"]) else "", []).append(float(r["x"]))
    handles = []
    from matplotlib.lines import Line2D
    for gi, (name, poss) in enumerate(groups.items()):
        sym = marker_for(o, name, gi, key="mark_symbols", cycle=MARK_SYMBOLS)
        placed = []
        for pos in poss:
            best = None
            for i, (_, x, _) in enumerate(curves):
                m = np.abs(x - pos) < 0.6
                if not m.any():
                    continue
                prom = float(np.nanmax(ys[i][m]) - np.nanmedian(ys[i]))
                if best is None or prom > best[0]:
                    best = (prom, i, float(np.nanmax(ys[i][m])))
            if best:
                placed.append((pos, bases[best[1]] + best[2] + 0.08, best[1]))
        if not placed:
            continue
        owners = {i for _, _, i in placed}
        c = colors[owners.pop()] if len(owners) == 1 else "black"      # 都在同一條上就用那條的顏色
        ax.scatter([q[0] for q in placed], [q[1] for q in placed], marker=sym, s=(14 if sym == "*" else 8),
                   color=c, linewidth=0.4, zorder=5)
        if name:
            handles.append(Line2D([], [], ls="none", marker=sym, ms=(4.2 if sym == "*" else 3), color=c, label=name))
    if handles:
        ax.legend(handles=handles, loc="upper right", handletextpad=0.2)
    if o.get("guide") not in (None, ""):             # 對齊主峰的灰色虛線：峰位偏移一眼看得到
        for a in (ax, axr):
            if a is not None:
                a.axvline(float(o["guide"]), color=fk.GRAY, lw=0.5, ls=":", zorder=0)
    ax.set_ylim(-0.05, bases[-1] + (1.6 if show_hkl else 1.25) + (0.35 if inline and show_hkl else 0))
    fit_after = True                                   # 字和符號都放好之後，再把上緣收到剛好包住（見下面 _fit_top）
    if inline:
        fk.sticks(ax, ref["x"], ref["intensity"], base=0, height=0.6, color="black")
        if o.get("ref_text"):                    # 卡片名稱寫在峰線上方、最下面那條曲線下方，小一號
            from matplotlib.transforms import blended_transform_factory
            ax.text(0.02, 0.66, o["ref_text"], ha="left", va="bottom", fontsize=fk._state["font"] - 1,
                    transform=blended_transform_factory(ax.transAxes, ax.transData))
    elif axr is not None:
        if len(ref):                                     # 範圍裡沒有卡片的峰：留空的卡片格
            fk.sticks(axr, ref["x"], ref["intensity"], color="black")
        fk.intensity_axis(axr, label="")
        axr.set_ylim(0, 1.15)
        if o.get("ref_text"):
            axr.text(0.02, 0.88, o["ref_text"], transform=axr.transAxes, ha="left", va="top")
    allx = np.concatenate([c[1] for c in curves])
    xl = o.get("xlim") or [float(np.nanmin(allx)), float(np.nanmax(allx))]
    xax.set_xlim(*xl)
    xax.set_xlabel(o.get("xlabel", ""))
    ax.set_ylabel(o.get("ylabel", ""))
    if fit_after:
        _fit_top(fig, ax, -0.05, ax.get_legend())
    return fig


def _fit_top(fig, ax, lo, legend=None, pad=0.06):
    """y 的上緣收到剛好包住所有東西（曲線、晶面標籤、符號、樣品名），曲線才不會擠在下面；
    右上角有圖例時，再往上留到圖例底下不壓到任何東西。字的大小是固定點數，改範圍後要重量幾次才會穩定
    （只量不畫；範圍不再變就停）"""
    for _ in range(4):
        fig.draw_without_rendering()
        r = fig.canvas.get_renderer()
        inv = ax.transData.inverted()
        pts = [np.c_[np.asarray(ln.get_xdata(), float), np.asarray(ln.get_ydata(), float)] for ln in ax.get_lines()
               if ln.get_transform() == ax.transData and len(ln.get_xdata()) > 1]
        pts += [np.asarray(np.ma.filled(c.get_offsets(), np.nan), float) for c in ax.collections if len(c.get_offsets())]
        boxes = []
        for t in ax.texts:
            bb = t.get_window_extent(r)
            (x0, y0), (x1, y1) = inv.transform([[bb.x0, bb.y0], [bb.x1, bb.y1]])
            boxes.append((x0, x1, y1))
        for c in ax.collections:                       # 標準卡片的峰線（拼版時畫在同一格）
            if hasattr(c, "get_segments"):
                for seg in c.get_segments():
                    seg = np.asarray(seg)
                    if len(seg):
                        boxes.append((seg[:, 0].min(), seg[:, 0].max(), seg[:, 1].max()))
        P = np.concatenate(pts) if pts else np.empty((0, 2))
        need = max([float(np.nanmax(P[:, 1])) if len(P) else 1.0] + [b[2] for b in boxes])
        hi = lo + (need - lo) / (1 - pad)
        if legend is not None:                         # 圖例底下的東西要低於圖例
            lb = legend.get_window_extent(r)
            ab = ax.get_window_extent(r)
            (lx0, _), (lx1, _) = inv.transform([[lb.x0, lb.y0], [lb.x1, lb.y1]])
            frac = (ab.y1 - lb.y0) / ab.height + 0.02  # 圖例佔掉上面多少（含邊距）
            inside = (P[:, 0] >= lx0) & (P[:, 0] <= lx1) if len(P) else np.zeros(0, bool)
            under = [float(np.nanmax(P[inside, 1]))] if inside.any() else []
            under += [b[2] for b in boxes if not (b[1] < lx0 or b[0] > lx1)]
            if under:
                hi = max(hi, lo + (max(under) - lo) / (1 - frac))
        cur = ax.get_ylim()[1]
        ax.set_ylim(lo, hi)
        if abs(hi - cur) <= 1e-4 * max(1e-12, abs(hi - lo)):
            break


_XRD_REF = pd.read_csv(ROOT / "data" / "06_xrd_reference.csv")
XRD = {
    "id": "xrd", "file": "06_xrd_stack.py", "name": "繞射", "icon": "waveform.path",
    "desc": "XRD 等圖譜錯開疊圖＋標準卡片（Raman、FTIR 也適用）",
    "modes": [{"id": "default", "name": "", "tables": [
        table("spectra", "光譜", [col("sample", "樣品"), col("x", "X 軸", "number"), col("y", "Y 軸", "number")],
              group=group("sample", "樣品", copy=["x"]), bulk=True),
        table("marks", "峰位標記", [col("x", "峰位", "number"), col("name", "名稱", "rich", width=140, fmt="sub")],
              toggle="marks_show", markers={"by": "name", "option": "mark_symbols"}),
        table("ref", "標準卡片", [col("x", "峰位", "number"), col("intensity", "強度", "number"), col("hkl", "晶面", "hkl", width=68)],
              toggle="ref_show")]}],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸"),
        opt("stack3d", "立體排列", "toggle", "曲線", help="關閉時曲線往上平面錯開；打開時每個樣品排在不同深度，從斜上方看"),
        opt("offset", "錯開距離", "number", "曲線", help="每條曲線往上移的距離", showIf={"stack3d": ["@empty"]}),
        opt("normalize", "各自歸一化", "toggle", "曲線", help="每條曲線各自歸一化；關掉會保留相對強度"),
        opt("first_black", "第一條用黑色", "toggle", "曲線", help="第一條通常是原始樣品或對照組"),
        opt("label_side", "樣品名", "choice", "曲線", choices=[["left", "寫在左邊"], ["right", "寫在右邊"]],
            showIf={"stack3d": ["@empty"]}),
        opt("fill3d", "曲線下填色", "toggle", "曲線", showIf={"stack3d": ["true"]}),
        opt("zside", "Z 軸位置", "choice", "曲線", choices=[["left", "左邊"], ["right", "右邊"]], showIf={"stack3d": ["true"]}),
        opt("elev", "仰角", "number", "曲線", placeholder="22", showIf={"stack3d": ["true"]}),
        opt("azim", "方位角", "number", "曲線", placeholder="-58", showIf={"stack3d": ["true"]}),
        opt("marks_show", "峰位標記", "toggle", "峰位"),            # 這兩個在「數據」裡加入／移除
        opt("ref_show", "標準卡片", "toggle", "峰位"),
        opt("ref_text", "卡片名稱", "text", "峰位", requires="ref_show"),
        opt("hkl_show", "標出晶面", "toggle", "峰位", requires="ref_show"),
        opt("guide", "對齊虛線", "number", "峰位", help="在這個峰位畫一條虛線，方便看峰位偏移"),
    ] + common_look(),
    "render": render_xrd,
    "defaults": {
        "template": "xrd", "name": "XRD 疊圖", "mode": "default",
        "tables": {"default:spectra": T(["sample", "x", "y"], _long("06_xrd_samples.csv", "two_theta")),
                   "default:ref": T(["x", "intensity", "hkl"], _XRD_REF[["two_theta", "intensity", "hkl"]].values.tolist()),
                   "default:marks": T(["x", "name"], [[35.6, "Impurity phase"], [57.2, "Impurity phase"]])},
        "options": {"xlabel": "2θ (°)", "ylabel": "Intensity (a.u.)", "xlim": [10, 78], "offset": 1.1, "stack3d": False, "fill3d": True, "zside": "left",
                    "normalize": True, "first_black": True, "label_side": "left", "ref_show": True,
                    "ref_text": "Reference (PDF #xx-xxxx)", "hkl_show": True, "guide": 43.28, "marks_show": True,
                    "palette": "okabe", "journal": "acs", "width": "single", "font": 7},
    },
}


# ════════════════════════════════════════════════════════════════════
# 07 XPS 分峰疊圖：每個樣品一頁（分峰軟體匯出的表：結合能、原始、背景、包絡線、各成分）
# ════════════════════════════════════════════════════════════════════
XPS_LEGEND = [["outside", "圖上方"], ["upper right", "右上"], ["upper left", "左上"], ["none", "不顯示"]]
_XPS_KEYS = ("sample", "x", "raw", "background", "envelope")


def render_xps(doc):
    fig, ax, o = setup(doc, aspect=1.05)
    fig._pearlite_twins = []
    df = frame(doc, "fit", numeric=("x", "raw", "background", "envelope"))
    if df.empty or "x" not in df or "raw" not in df:
        _empty(ax, tr("在右邊貼上或匯入分峰結果"))
        return fig
    comps = [c for c in df.columns if c not in _XPS_KEYS]
    for c in comps:
        df[c] = pd.to_numeric(df[c], errors="coerce")
    df["sample"] = df["sample"].fillna("Sample A") if "sample" in df else "Sample A"
    df = df.dropna(subset=["x", "raw"])
    comps = [c for c in comps if df[c].notna().any()]
    colors = fk.colors(len(comps)) if comps else []
    samples = list(dict.fromkeys(df["sample"]))
    step = float(o.get("step") or 1.25)
    xl = o.get("xlim") or [float(df["x"].max()), float(df["x"].min())]      # XPS 由大到小
    target = (o.get("ratio_comp") or "").strip()
    for i, name in enumerate(samples):
        d = df[df["sample"] == name].sort_values("x")
        x, raw = d["x"].to_numpy(float), d["raw"].to_numpy(float)
        bg = (d["background"].to_numpy(float) if "background" in d and d["background"].notna().any()
              else np.full_like(raw, np.nanmin(raw)))
        lo = np.nanmin(bg)
        scale = 1.0 / ((np.nanmax(raw) - lo) or 1)
        base = i * step
        f = lambda v: (v - lo) * scale + base   # noqa: E731
        areas = {}
        for c, colr in zip(comps, colors):
            v = d[c].to_numpy(float)
            if not np.isfinite(v).any():
                continue
            ax.fill_between(x, f(bg), f(v), color=colr, alpha=0.35, lw=0, label=(c if i == 0 else None))
            ax.plot(x, f(v), color=colr, lw=0.6)
            areas[c] = abs(np.trapezoid(np.nan_to_num(v - bg), x))
        ax.plot(x, f(bg), color=fk.GRAY, lw=0.6, ls="--", label=("Background" if i == 0 else None))
        ax.plot(x[::3], f(raw)[::3], ls="none", marker="o", ms=2.2, mfc="none", mec="black", mew=0.4,
                label=("Raw data" if i == 0 else None))
        if "envelope" in d and d["envelope"].notna().any():
            ax.plot(x, f(d["envelope"].to_numpy(float)), color="#C00000", lw=0.8, label=("Envelope" if i == 0 else None))
        if o.get("names", True):                 # 樣品名放在高結合能那側
            ax.text(xl[0] + 0.03 * (xl[1] - xl[0]), base + 0.55, name, ha="left", va="bottom")
        tot = sum(areas.values())
        if o.get("ratio", True) and target in areas and tot > 0:
            ax.text(xl[1] - 0.03 * (xl[1] - xl[0]), base + 0.55,
                    f"{o.get('ratio_label') or target} {areas[target] / tot * 100:.0f}%",
                    ha="right", va="bottom", color=colors[comps.index(target)])
    ax.set_xlim(*xl)
    ax.set_xlabel(o.get("xlabel", ""))
    fk.intensity_axis(ax, o.get("ylabel", ""))
    ax.set_ylim(-0.05, (len(samples) - 1) * step + 1.25)
    leg = o.get("legend", "outside")
    kw = dict(ncol=3, columnspacing=0.8, handlelength=1.2)
    if leg == "outside":
        if in_panel():
            ax.legend(loc="lower center", bbox_to_anchor=(0.5, 1.0), **kw)
        else:
            fig.legend(loc="outside upper center", **kw)
    elif leg != "none":
        ax.legend(loc=leg, handlelength=1.2)
    return fig


def _xps_rows():
    rows = []
    for name in ["Pristine", "3%-Doped", "5%-Doped"]:
        d = pd.read_csv(ROOT / "data" / f"07_xps_O1s_{name}.csv")
        for _, r in d.iterrows():
            rows.append([name, r["BE"], r["raw"], r["background"], r["envelope"], r["Lattice O"], r["O vacancy"], r["Adsorbed O"]])
    return rows


XPS = {
    "id": "xps", "file": "07_xps_stack.py", "name": "分峰", "icon": "waveform",
    "desc": "XPS 分峰結果疊圖，自動算成分比例",
    "modes": [{"id": "default", "name": "", "tables": [
        table("fit", "分峰數據", [col("sample", "樣品"), col("x", "結合能", "number"), col("raw", "原始", "number"),
                                 col("background", "背景", "number"), col("envelope", "包絡線", "number")],
              {"kind": "number", "prefix": "成分 ", "addTitle": "＋ 新增成分", "editableHeader": True},
              group=group("sample", "樣品", copy=["x"]), bulk=True)]}],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸", help="XPS 習慣由大到小"),
        opt("step", "錯開距離", "number", "曲線", help="每個樣品往上移的距離"),
        opt("names", "寫出樣品名", "toggle", "曲線"),
        opt("legend", "圖例", "choice", "曲線", choices=XPS_LEGEND),
        opt("ratio", "標出成分比例", "toggle", "成分比例", help="用扣掉背景後的面積算"),
        opt("ratio_comp", "要標的成分", "text", "成分比例", help="和表格裡成分的欄名一樣，例如 O vacancy"),
        opt("ratio_label", "比例前面的字", "text", "成分比例"),
    ] + common_look(),
    "render": render_xps,
    "defaults": {
        "template": "xps", "name": "XPS 分峰", "mode": "default",
        "tables": {"default:fit": T(["sample", "x", "raw", "background", "envelope", "Lattice O", "O vacancy", "Adsorbed O"], _xps_rows())},
        "options": {"xlabel": "Binding energy (eV)", "ylabel": "Intensity (a.u.)", "xlim": [536, 526], "step": 1.25,
                    "names": True, "legend": "outside", "ratio": True, "ratio_comp": "O vacancy", "ratio_label": "O$_V$",
                    "palette": "okabe", "journal": "acs", "width": "single", "aspect": 1.05, "font": 7},
    },
}


# ════════════════════════════════════════════════════════════════════
# 09 系列曲線：同一材料不同參數的一組曲線（不錯開）＋趨勢箭頭＋內插小圖
# ════════════════════════════════════════════════════════════════════
CMAP_CHOICES = [["viridis", "Viridis（紫→綠）"], ["plasma", "Plasma（紫→橘）"], ["cividis", "Cividis（色盲友善）"],
                ["Blues", "藍色由淺到深"], ["Reds", "紅色由淺到深"], ["Greys", "灰階"], ["palette", "不用色帶（照配色）"]]
INSET_CHOICES = [["auto", "自動（找空白處）"], ["lower center", "下方中間"], ["lower right", "右下"], ["upper left", "左上"], ["upper right", "右上"]]
_INSET_POS = {"lower center": [0.58, 0.24, 0.30, 0.28], "lower right": [0.66, 0.24, 0.30, 0.28],
              "upper left": [0.14, 0.60, 0.30, 0.30], "upper right": [0.64, 0.60, 0.30, 0.30]}


def _active_range(curves, pad=0.7):
    """曲線「有變化」的那段：每條在自己 5%–95% 之間的部分合起來，左右各多留 pad 倍寬度，再對齊到整數刻度。
    X 軸範圍設成自動時用：兩端平平的尾巴（吸收邊之後的長平台、PL 峰兩側的基線）不佔版面，曲線分得開"""
    allx = np.concatenate([c[1] for c in curves])
    full = (float(np.nanmin(allx)), float(np.nanmax(allx)))
    lo, hi = np.inf, -np.inf
    for _, x, y in curves:
        if len(x) < 20:
            return full
        k = max(3, len(y) // 100)                       # 先平滑，雜訊不會被當成變化
        ys = np.convolve(np.nan_to_num(y, nan=float(np.nanmean(y))), np.ones(k) / k, mode="same")[k:-k]
        xs = x[k:-k]
        rng = np.nanmax(ys) - np.nanmin(ys)
        if not rng:
            continue
        yn = (ys - np.nanmin(ys)) / rng
        idx = np.where((yn > 0.05) & (yn < 0.95))[0]
        if len(idx):
            lo, hi = min(lo, xs[idx.min()]), max(hi, xs[idx.max()])
    if not np.isfinite(lo) or hi <= lo:
        return full
    span = hi - lo
    lo, hi = max(full[0], lo - pad * span), min(full[1], hi + pad * span)
    if hi - lo > 0.85 * (full[1] - full[0]):            # 本來就幾乎整段都在變：照原本
        return full
    from matplotlib.ticker import MaxNLocator
    t = MaxNLocator(nbins=6, steps=[1, 2, 2.5, 5, 10]).tick_values(lo, hi)
    step = float(t[1] - t[0])
    return (max(full[0], np.floor(lo / step) * step), min(full[1], np.ceil(hi / step) * step))


def _auto_inset(fig, ax, curves, avoid, hw=0.78):
    """在主圖裡找一塊空白放小圖：不壓到曲線、圖例、箭頭和文字，還要留出小圖自己的刻度數字和標題；
    放得下就盡量大，並且靠向一個角落（版面整齊），和曲線之間留一點呼吸空間。找不到就回傳 None"""
    fig.draw_without_rendering()
    r = fig.canvas.get_renderer()
    inv = ax.transAxes.inverted()
    P = np.concatenate([inv.transform(ax.transData.transform(np.c_[x[::max(1, len(x) // 400)], y[::max(1, len(x) // 400)]]))
                        for _, x, y in curves])
    P = P[np.isfinite(P).all(1)]
    P = P[(P[:, 0] > -0.02) & (P[:, 0] < 1.02) & (P[:, 1] > -0.02) & (P[:, 1] < 1.02)]
    boxes = []
    for a in avoid:
        try:
            bb = a.get_window_extent(r)
        except Exception:  # noqa: BLE001
            continue
        (x0, y0), (x1, y1) = inv.transform([[bb.x0, bb.y0], [bb.x1, bb.y1]])
        boxes.append((min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)))
    ab = ax.get_window_extent(r)
    px = (fk._state["font"] - 1) * fig.dpi / 72          # 小圖的字（比主圖小一號）
    ml, mb = px * 3.4 / ab.width, px * 3.0 / ab.height   # 小圖左邊、下面要留給刻度數字和標題
    edge = 0.035
    fallback = None
    for w in (0.38, 0.34, 0.30, 0.26, 0.22):
        h = w * hw * ab.width / ab.height
        cands = []
        for x0 in np.arange(edge + ml, 1 - edge - w + 1e-9, 0.01):
            for y0 in np.arange(edge + mb, 1 - edge - h + 1e-9, 0.01):
                rx0, ry0, rx1, ry1 = x0 - ml, y0 - mb, x0 + w + 0.01, y0 + h + 0.025
                if any(not (bx1 < rx0 or bx0 > rx1 or by1 < ry0 or by0 > ry1) for bx0, by0, bx1, by1 in boxes):
                    continue
                if len(P):
                    dx = np.maximum(np.maximum(rx0 - P[:, 0], P[:, 0] - rx1), 0)
                    dy = np.maximum(np.maximum(ry0 - P[:, 1], P[:, 1] - ry1), 0)
                    dist = np.sqrt(dx ** 2 + dy ** 2)
                    d = float(dist.min())
                    if w == 0.22:                          # 最小的尺寸也放不下：記下壓到最少的位置
                        hit = int((dist == 0).sum())
                        if fallback is None or hit < fallback[0]:
                            fallback = (hit, [float(x0), float(y0), float(w), float(h)])
                else:
                    d = 1.0
                if d < 0.02:
                    continue
                corner = min(rx0 - edge, 1 - edge - rx1) + min(ry0 - edge, 1 - edge - ry1)
                cands.append((corner - 0.6 * min(d, 0.08), [float(x0), float(y0), float(w), float(h)]))
        if cands:
            return min(cands)[1]
    return fallback[1] if fallback else None


_LEG_LOCS = ["upper right", "upper left", "lower right", "lower left", "center right", "center left",
             "upper center", "lower center"]


def _place_legend(fig, ax, curves, keep_out, kw):
    """圖例「自動」：小圖先放，圖例再找剩下的空位（不壓小圖、箭頭，盡量不壓曲線）"""
    lg = ax.legend(loc="upper right", **kw)
    fig.draw_without_rendering()
    r = fig.canvas.get_renderer()
    inv = ax.transAxes.inverted()
    bb = lg.get_window_extent(r)
    (x0, y0), (x1, y1) = inv.transform([[bb.x0, bb.y0], [bb.x1, bb.y1]])
    w, h = x1 - x0, y1 - y0
    pad = 1 - x1                                        # 圖例和軸框的距離（borderaxespad）
    lg.remove()
    P = np.concatenate([inv.transform(ax.transData.transform(np.c_[x[::max(1, len(x) // 400)], y[::max(1, len(x) // 400)]]))
                        for _, x, y in curves])
    best = None
    for loc in _LEG_LOCS:
        vx, vy = loc.split()[1] if " " in loc else "center", loc.split()[0]
        bx0 = pad if vx == "left" else (1 - pad - w if vx == "right" else 0.5 - w / 2)
        by0 = 1 - pad - h if vy == "upper" else (pad if vy == "lower" else 0.5 - h / 2)
        bx1, by1 = bx0 + w, by0 + h
        cost = int(((P[:, 0] > bx0) & (P[:, 0] < bx1) & (P[:, 1] > by0) & (P[:, 1] < by1)).sum())
        for kx0, ky0, kx1, ky1 in keep_out:
            if not (kx1 < bx0 or kx0 > bx1 or ky1 < by0 or ky0 > by1):
                cost += 10000
        if best is None or cost < best[0]:
            best = (cost, loc)
    return best[1]


def render_series(doc):
    fig, ax, o = setup(doc, aspect=0.75)
    fig._pearlite_twins = []
    curves = _curves(doc, "curves", "series")
    if not curves:
        _empty(ax, tr("在右邊貼上或匯入曲線"))
        return fig
    n = len(curves)
    cm = o.get("cmap", "viridis")
    colors = scheme_colors(cm, n)
    if cm != "palette" and o.get("reverse"):
        colors = colors[::-1]
    for (name, x, y), c in zip(curves, colors):
        ax.plot(x, y, color=c, label=name)
    apply_axes(ax, o)
    if not o.get("xlim"):                                  # 自動：對準曲線有變化的那段
        ax.set_xlim(*_active_range(curves))
    loc = o.get("legend", "best")
    leg_kw = dict(title=(o.get("legend_title") or None), title_fontsize=fk._state["font"] - 0.5)
    ar, ay = o.get("arrow_x"), o.get("arrow_y") if o.get("arrow_y") != "" else None
    avoid = []
    y0_, y1_ = ax.get_ylim()
    if ay is not None and not (y0_ - abs(y1_ - y0_) <= float(ay) <= y1_ + abs(y1_ - y0_)):
        ay = None                                          # 箭頭高度遠在圖外（打錯）：不畫
    if o.get("arrow") and ar and ay is not None:          # 趨勢箭頭，文字放在箭頭尾端外側
        an = ax.annotate("", xy=(ar[1], ay), xytext=(ar[0], ay),
                         arrowprops=dict(arrowstyle="->", lw=0.8, color="black"))
        avoid.append(an.arrow_patch)
        if o.get("arrow_text"):
            span = abs(ax.get_xlim()[1] - ax.get_xlim()[0])
            right = ar[1] >= ar[0]
            avoid.append(ax.text(ar[1] + (0.01 if right else -0.01) * span, ay, o["arrow_text"],
                                 ha=("left" if right else "right"), va="center"))
    it = frame(doc, "inset", numeric=("x", "y"))
    want_inset = bool(o.get("inset")) and "x" in it and "y" in it and len(it.dropna(subset=["x", "y"])) > 0
    pos = o.get("inset_pos", "auto")
    if loc != "none" and not (want_inset and loc == "best"):
        ax.legend(loc=loc, **leg_kw)                       # 圖例位置是指定的（或沒有小圖）：先放，小圖避開它
        avoid.append(ax.get_legend())
    if want_inset:
        it = it.dropna(subset=["x", "y"])
        rect = (_auto_inset(fig, ax, curves, avoid) if pos == "auto" else None) or \
            _INSET_POS.get(pos, _INSET_POS["lower center"])
        if loc == "best":                                  # 圖例自動：放在小圖以外的空位
            fig.draw_without_rendering()
            r_ = fig.canvas.get_renderer()
            inv = ax.transAxes.inverted()
            keep = [(rect[0] - 0.12, rect[1] - 0.14, rect[0] + rect[2] + 0.02, rect[1] + rect[3] + 0.03)]
            for a in avoid:
                bb = a.get_window_extent(r_)
                (x0, y0), (x1, y1) = inv.transform([[bb.x0, bb.y0], [bb.x1, bb.y1]])
                keep.append((min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)))
            ax.legend(loc=_place_legend(fig, ax, curves, keep, leg_kw), **leg_kw)
        ins = ax.inset_axes(rect)
        ins.plot(it["x"], it["y"], color="black", marker="o", ms=2.5, lw=0.8)
        fs = fk._state["font"] - 1
        ins.set_xlabel(o.get("inset_xlabel", ""), labelpad=1, fontsize=fs)
        ins.set_ylabel(o.get("inset_ylabel", ""), labelpad=1, fontsize=fs)
        ins.tick_params(labelsize=fs)
        fig._pearlite_hits = [(ins, ["inset", "inset_xlabel", "inset_ylabel", "inset_pos"], "小圖")]
    return fig


_GAP = pd.read_csv(ROOT / "data" / "09_bandgap.csv")
SERIES = {
    "id": "series", "file": "09_series_curves.py", "name": "系列", "icon": "chart.line.uptrend.xyaxis",
    "desc": "同一材料、不同參數的一組曲線（UV-vis、PL、CV…）",
    "modes": [{"id": "default", "name": "", "tables": [
        table("curves", "曲線", [col("series", "參數"), col("x", "X 軸", "number"), col("y", "Y 軸", "number")],
              group=group("series", "參數", copy=["x"]), bulk=True),
        table("inset", "內插小圖", [col("x", "X 軸", "number"), col("y", "Y 軸", "number")], toggle="inset")]}],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸"), opt("ylim", "Y 軸範圍", "range", "座標軸"),
        opt("cmap", "顏色", "colormode", "曲線", choices=SEQ_CMAPS, colorModes=["palette", "cmap"],
            help="參數有大小順序時，用連續色帶表現趨勢"),
        opt("reverse", "色帶反過來", "toggle", "曲線", hideIf={"cmap": ["palette"]}),
        opt("legend", "圖例", "choice", "曲線", choices=LEGEND_CHOICES),
        opt("legend_title", "圖例標題", "text", "曲線"),
        opt("arrow", "趨勢箭頭", "toggle", "標註"),
        opt("arrow_text", "箭頭文字", "text", "標註"),
        opt("arrow_x", "箭頭起訖（X）", "range", "標註", help="箭頭的起點和終點"),
        opt("arrow_y", "箭頭高度（Y）", "number", "標註"),
        opt("inset", "內插小圖", "toggle", "小圖", help="在主圖裡放一張小圖"),
        opt("inset_xlabel", "小圖 X 軸", "text", "小圖", requires="inset"),
        opt("inset_ylabel", "小圖 Y 軸", "text", "小圖", requires="inset"),
        opt("inset_pos", "小圖位置", "choice", "小圖", choices=INSET_CHOICES, requires="inset"),
    ] + common_look(),
    "render": render_series,
    "defaults": {
        "template": "series", "name": "系列曲線", "mode": "default",
        "tables": {"default:curves": T(["series", "x", "y"], _long("09_uvvis.csv", "wavelength")),
                   "default:inset": T(["x", "y"], _GAP[["anneal_T", "band_gap"]].values.tolist())},
        "options": {"xlabel": "Wavelength (nm)", "ylabel": "Absorbance (a.u.)", "ylim": [0, 1.9],
                    "cmap": "viridis", "reverse": False, "legend": "best", "legend_title": "Annealing",
                    "arrow": True, "arrow_text": "Red shift", "arrow_x": [380, 472], "arrow_y": 0.95,
                    "inset": True, "inset_xlabel": "T (°C)", "inset_ylabel": "E$_g$ (eV)", "inset_pos": "auto",
                    "palette": "okabe", "journal": "acs", "width": "single", "aspect": 0.75, "font": 7},
    },
}


# ════════════════════════════════════════════════════════════════════
# 08 多子圖拼版：每一格放一張圖庫裡的圖或範本的範例，自動加 (a)(b)(c)
# 子圖用它自己的畫法畫進那一格（字級、期刊、字體跟拼版走），輸出的 PDF 還是向量。
# ════════════════════════════════════════════════════════════════════
PANEL_STYLES = [["auto", "跟著期刊"], ["lower", "a b c（Nature）"], ["upper", "A B C（Science、Cell）"], ["paren", "(a) (b) (c)（ACS、Elsevier、RSC）"],
                ["rparen", "a) b) c)（Wiley）"], ["none", "不加標號"]]
LABEL_POS = [["auto", "照片放裡面、圖放外面"], ["inside", "都放裡面"], ["outside", "都放外面"]]
# 版式（matplotlib subplot_mosaic 的寫法：每個字母一格、同字母連在一起＝跨格、「;」換列、「.」空著）
LAYOUTS = [["auto", "自動", ""], ["grid", "網格", ""], ["AB", "左右兩張", "AB"], ["A;B", "上下兩張", "A;B"],
           ["ABC", "一排三張", "ABC"], ["AB;CD", "四宮格", "AB;CD"], ["AA;BC", "上一大、下兩張", "AA;BC"],
           ["AAB;AAC", "左一大、右兩張", "AAB;AAC"], ["maps_r", "大圖＋面掃（右邊，張數自動）", ""],
           ["maps_b", "大圖＋面掃（下面，張數自動）", ""], ["AABC;AADE", "左一大、右 2×2（少一張就空一格）", "AABC;AADE"],
           ["ABC;DEF", "六宮格", "ABC;DEF"]]


def maps_layout(k, side="r"):
    """一張大圖＋k 張面掃：右邊＝面掃排成直的幾欄、大圖是正方的（3 張＝一欄三張；4 張＝2×2；5、6 張＝3 列兩欄，不夠的空著）；
    下面＝大圖在上、面掃排一排（多於 5 張排兩排）"""
    k = max(1, int(k))
    L = [chr(66 + i) if i < 25 else chr(97 + i - 25) for i in range(k)]
    if side == "b":
        per = k if k <= 5 else -(-k // 2)
        rows = [L[i:i + per] for i in range(0, k, per)]
        return ";".join(["A" * per] * max(1, per // 2) + ["".join(r) + "." * (per - len(r)) for r in rows])
    r = {1: 1, 2: 2, 3: 3, 4: 2}.get(k, 3 if k <= 6 else 4)
    c = -(-k // r)
    rows = []
    for i in range(r):
        cells = L[i * c:(i + 1) * c]
        rows.append("A" * r + "".join(cells) + "." * (c - len(cells)))
    return ";".join(rows)


def load_ref(ref):
    """「doc:檔名」＝我的圖；「tpl:範本」＝範本的範例；「file:路徑」＝直接用的圖片（不加比例尺、不裁）"""
    ref = str(ref or "").strip()
    if ref.startswith("file:") or ref.startswith("filec:"):     # filec:＝其他軟體做好的圖表圖片：守住比例、標號放外面
        path = ref.split(":", 1)[1]
        d = copy.deepcopy(PHOTO["defaults"])
        d["options"].update({"photo": path, "scalebar": False, "crop": [0, 0, 1, 1], "aspect_ratio": "orig", "marks": None})
        d["name"] = Path(path).name
        if ref.startswith("filec:"):
            d["_chart_image"] = True
        return d
    if ref.startswith("tpl:"):
        s_ = BY_ID.get(ref[4:])
        return copy.deepcopy(s_["defaults"]) if s_ else None
    if ref.startswith("id:"):                            # 固定編號：改名也找得到
        f = _doc_by_id(ref[3:])
        if f is not None:
            import json
            d = json.loads(f.read_text(encoding="utf-8"))
            if d.get("template") == "grouped":
                d["template"] = "bar"
            return d
        return None
    if ref.startswith("doc:"):
        f = DATA_ROOT / "Library" / (ref[4:] + ".json")
        if f.exists():
            import json
            d = json.loads(f.read_text(encoding="utf-8"))
            if d.get("template") == "grouped":
                d["template"] = "bar"
            return d
    return None


_ID_CACHE = {}                                           # 我的圖：檔案 → （修改時間、固定編號）


def _doc_by_id(id_):
    """用固定編號找我的圖的檔案（檔名改了也找得到）；只重讀改過的檔"""
    import json
    hit = None
    seen = set()
    for f in (DATA_ROOT / "Library").glob("*.json"):
        seen.add(f)
        try:
            mt = f.stat().st_mtime
        except OSError:
            continue
        c = _ID_CACHE.get(f)
        if c is None or c[0] != mt:
            try:
                c = (mt, json.loads(f.read_text(encoding="utf-8")).get("id"))
            except (OSError, ValueError):
                c = (mt, None)
            _ID_CACHE[f] = c
        if c[1] == id_:
            hit = f
    for f in list(_ID_CACHE):
        if f not in seen:
            del _ID_CACHE[f]
    return hit


def _mosaic(text):
    """「AAB;AAC」→ 列數、欄數、字母（照出現順序）、每個字母佔的 [列起, 列訖, 欄起, 欄訖]"""
    rows = [list(r.strip()) for r in text.split(";") if r.strip()]
    R, C = len(rows), max(len(r) for r in rows)
    order, span = [], {}
    for i, r in enumerate(rows):
        for j, ch in enumerate(r):
            if ch == ".":
                continue
            if ch not in span:
                span[ch] = [i, i, j, j]; order.append(ch)
            else:
                sp = span[ch]; sp[0] = min(sp[0], i); sp[1] = max(sp[1], i); sp[2] = min(sp[2], j); sp[3] = max(sp[3], j)
    return R, C, order, span


def _auto_layout(kinds, cols, maps=None):
    """自動版式：看有幾張、哪些是照片。一張照片＋後面幾張面掃（彩色或有元素名）＝大圖＋面掃；
    五張都是照片＝左一大右四張；其他照張數排"""
    n = len(kinds)
    if maps and n >= 3 and kinds[0] == "photo" and all(maps[1:]):
        return maps_layout(n - 1, "r")
    if n == 5 and all(k == "photo" for k in kinds):
        return "AABC;AADE"
    return {1: "A", 2: "AB", 3: "ABC", 4: "AB;CD", 6: "ABC;DEF"}.get(n) or _grid_layout(n, cols or 3)


def _grid_layout(n, cols):
    cols = max(1, min(int(cols), n))
    letters = [chr(65 + i) if i < 26 else chr(97 + i - 26) for i in range(n)]
    rows = [letters[i:i + cols] for i in range(0, n, cols)]
    return ";".join("".join(r) + "." * (cols - len(r)) for r in rows)


def _is_map(sub):
    """像面掃的照片：有角落文字（元素名），或是彩色的（其他軟體做好的圖表圖片不算）"""
    if not sub or sub.get("template") != "photo" or sub.get("_chart_image"):
        return False
    o = sub.get("options", {})
    if str(o.get("tag") or "").strip():
        return True
    a = _load_photo(o.get("photo"))
    if a is None or a.ndim != 3:
        return False
    sm = a[::8, ::8, :3].astype(float)
    return float((sm.max(2) - sm.min(2)).mean()) > 25


def _sub_aspect(sub):
    """子圖要的高÷寬：照片＝裁切後的比例（要守住）；圖表＝它自己的高寬比或 0.72（可以變）"""
    if sub and sub.get("template") == "photo":
        o = sub.get("options", {})
        m = photo_meta(o.get("photo"))
        if m:
            x0, y0, x1, y1 = _crop_px(o, m, photo_scale(o, m))
            return (y1 - y0) / max(1, x1 - x0), True
    a = (sub or {}).get("options", {}).get("aspect")
    return (float(a) if a else 0.72), False


def _label_text(style, i):
    fmt = {"paren": "({})", "lower": "{}", "upper": "{}", "rparen": "{})"}.get(style) or fk.JOURNALS[fk._state["journal"]]["panel"]
    start = "A" if style == "upper" else "a"
    return fmt.format(chr(ord(start) + i))


def _has_marks(sd):
    """這張圖有標註（照片上的點、線、框…）"""
    return bool(sd and sd.get("template") == "photo" and any(isinstance(m, dict) for m in (sd.get("options", {}).get("marks") or [])))


def multi_mark_style(o, subs):
    """拼版的標註粗細、大小：自己選了就照選的；沒選＝照有標註的那幾張圖裡最多的（平手時選中）。
    一張一張分開做的圖拼在一起時大小不一，拼版統一成多數的那一種"""
    from collections import Counter
    out = []
    for key in ("mark_lw", "mark_size"):
        if o.get(key):
            out.append(o[key]); continue
        c = Counter((sd.get("options", {}).get(key) or "normal") for sd in subs if _has_marks(sd))
        if not c:
            out.append("normal"); continue
        top = max(c.values())
        out.append("normal" if c.get("normal") == top else next(v for v, n in c.items() if n == top))
    return out[0], out[1]


def _align_plot_areas(groups, span, order, cell_rect, outside, band_h):
    """拼版裡的圖表：繪圖區（座標軸框）對齊——同一列的上下緣一樣高、同一欄的左右緣對齊，
    一樣大的格子並排時繪圖區也一樣大（參考 Scientific Inkscape 的 Scaler 對齊模式、ProPlot 的等大子圖）。
    只往裡縮，刻度字和軸標題還是留在自己的格子裡。雷達圖、固定比例的圖不動。"""
    items = []
    for k, grp in enumerate(groups):
        if not grp:
            continue
        main = grp[0]
        if main.name != "rectilinear" or main.get_aspect() != "auto":
            continue
        cx, cy, cw, ch = cell_rect(k)
        if outside[k]:
            ch -= band_h
        p = main.get_position()
        ins = [p.x0 - cx, cy + ch - p.y1, cx + cw - p.x1, p.y0 - cy]   # 左、上、右、下留了多少
        if min(ins) < -1e-6:
            continue
        items.append({"k": k, "grp": grp, "old": p.bounds, "cell": (cx, cy, cw, ch), "ins": ins, "sp": span[order[k]]})
    if len(items) < 2:
        return
    def same(a, b, i):
        return abs(a - b) < 1e-4 if i is not None else False
    for _ in range(4):                                   # 規則互相牽動，來回幾次就穩了
        changed = False
        for a in items:
            for b in items:
                if a is b:
                    continue
                (ar0, ar1, ac0, ac1), (br0, br1, bc0, bc1) = a["sp"], b["sp"]
                pairs = []
                if ar0 == br0: pairs.append(1)               # 同一列開始：上緣
                if ar1 == br1: pairs.append(3)               # 同一列結束：下緣
                if ac0 == bc0: pairs.append(0)               # 同一欄開始：左緣
                if ac1 == bc1: pairs.append(2)               # 同一欄結束：右緣
                if (ar0, ar1) == (br0, br1) and same(a["cell"][2], b["cell"][2], 0):
                    pairs += [0, 2]                          # 同一列、一樣寬的格子：繪圖區一樣寬
                if (ac0, ac1) == (bc0, bc1) and same(a["cell"][3], b["cell"][3], 0):
                    pairs += [1, 3]                          # 同一欄、一樣高的格子：繪圖區一樣高
                for i in pairs:
                    if b["ins"][i] > a["ins"][i] + 1e-6:
                        a["ins"][i] = b["ins"][i]; changed = True
        if not changed:
            break
    for it in items:
        cx, cy, cw, ch = it["cell"]
        L, T, R, B = it["ins"]
        w, h = cw - L - R, ch - T - B
        if w < 0.3 * it["old"][2] or h < 0.3 * it["old"][3]:  # 縮太多就算了（例如同一列有一張字特別多的）
            continue
        new = [cx + L, cy + B, w, h]
        for a in it["grp"]:
            if a.get_position().bounds == it["old"]:
                a.set_position(new)
    # 軸標題也對齊：同一欄左邊的 y 軸標題離座標軸一樣遠、同一列下面的 x 軸標題一樣高（matplotlib 的 align_labels 只認
    # subplots 排出來的子圖，拼版的格子是自己放的，所以直接把它們放進同一組）
    try:
        fig = items[0]["grp"][0].figure
        grp_y, grp_x = fig._align_label_groups["y"], fig._align_label_groups["x"]
    except Exception:  # noqa: BLE001
        return
    def twins(it, side):
        return [a for a in it["grp"] if a.get_position().bounds == it["grp"][0].get_position().bounds
                and a.yaxis.get_label_position() == side and a.get_ylabel()]
    for a in items:
        for b in items:
            if a is b:
                continue
            if a["sp"][2] == b["sp"][2]:
                for x in twins(a, "left"):
                    for y in twins(b, "left"):
                        grp_y.join(x, y)
            if a["sp"][3] == b["sp"][3]:
                for x in twins(a, "right"):
                    for y in twins(b, "right"):
                        grp_y.join(x, y)
            if a["sp"][1] == b["sp"][1] and a["grp"][0].get_xlabel() and b["grp"][0].get_xlabel():
                grp_x.join(a["grp"][0], b["grp"][0])


def render_multi(doc):
    """拼版：版式＝mosaic（同一個字母的格子連在一起）。照片守住自己的比例、決定那一列多高；圖表填滿格子
    （每格自己留軸標題的空間）。標號：照片放在照片裡（左上角、看底色自動黑白），圖表放在格子外的左上角"""
    global _PANEL
    import matplotlib.pyplot as plt
    import matplotlib.patheffects as pe
    o = doc["options"]
    fk.setup(o.get("journal", "acs"), font_size=(float(o["font"]) if o.get("font") else None), palette="okabe")
    apply_typeface(o)
    t = frame(doc, "panels")
    refs = [str(v) for v in t["fig"].dropna() if str(v).strip()] if "fig" in t else []
    n = len(refs)
    W = fk.width_mm(o.get("width", "double"))
    if not n:
        fig = plt.figure(figsize=(fk.mm(W), fk.mm(W * 0.5)))
        ax = fig.add_subplot()
        _empty(ax, tr("在右邊的「子圖」選擇圖"))
        fig._pearlite_subs = []
        return fig
    subs = [load_ref(r) for r in refs]
    for sd in subs:
        if sd:
            sanitize(sd)
    mlw, msz = multi_mark_style(o, subs)
    sbs = multi_bar_style(o, subs)
    keep = set(o.get("mark_keep") or [])                 # 「維持原本」的照片：標註、比例尺都照它自己的
    for r, sd in zip(refs, subs):                        # 每格照片的標註、比例尺樣式：照拼版的
        if sd and r not in keep:
            so = sd.setdefault("options", {})
            so["mark_lw_base"], so["mark_size_base"] = so.get("mark_lw") or "normal", so.get("mark_size") or "normal"
            so["mark_lw"], so["mark_size"] = mlw, msz
            if _has_bar(sd):
                so.update(sbs)
        elif sd:
            sd.setdefault("options", {})["_keep"] = True
    info = [_sub_aspect(sd) for sd in subs]
    kinds = ["photo" if ph else "chart" for _, ph in info]
    lay = o.get("layout", "auto")
    if lay == "grid":
        text = _grid_layout(n, int(float(o.get("cols") or 2)))
    elif lay == "auto" or not lay:
        text = _auto_layout(kinds, int(float(o.get("cols") or 0)) or None, [_is_map(sd) for sd in subs])
    elif lay in ("maps_r", "maps_b"):
        text = maps_layout(n - 1, lay[-1])
    else:
        text = lay
    links = _zoom_links(o, refs, subs)
    style0 = o.get("panel_style", "auto")
    for fk_, bi, tk in links:                            # 放大區域的框：字自動＝放大那一格的標號
        boxes = [m for m in (subs[fk_]["options"].get("marks") or []) if isinstance(m, dict) and m.get("t") == "box"]
        if bi < len(boxes):
            boxes[bi]["s"] = _label_text("lower" if style0 == "none" else style0, tk)
    R, C, order, span = _mosaic(text)
    if len(order) < n:                                   # 版式的格子不夠：後面的照網格接下去
        text = _grid_layout(n, C)
        R, C, order, span = _mosaic(text)
    style, lpos = o.get("panel_style", "auto"), o.get("label_pos", "auto")
    fs = fk._state["font"] + {"small": 0.0, "large": 2.5}.get(o.get("label_size"), 1.0)   # 子圖標號大小：中＝字級 +1（期刊常見）
    gap = 2.4                                            # 格子之間（mm）
    band = fs * 1.45 * 25.4 / 72                         # 外面的標號那一條（mm）
    colw = (W - gap * (C - 1)) / C
    chart_asp = float(o.get("aspect") or 0.72)
    want = [[] for _ in range(R)]
    outside = []
    for k in range(n):
        r0, r1, c0, c1 = span[order[k]]
        cw = colw * (c1 - c0 + 1) + gap * (c1 - c0)
        asp, photo = info[k]
        asp = asp if photo else chart_asp
        inside = style != "none" and (lpos == "inside" or (lpos == "auto" and photo and not (subs[k] or {}).get("_chart_image")))
        outside.append(style != "none" and not inside)
        per = (cw * asp - gap * (r1 - r0)) / (r1 - r0 + 1)
        for r in range(r0, r1 + 1):
            want[r].append((per, 3.0 if photo else 1.0))
    row_h = [sum(h * w_ for h, w_ in v) / sum(w_ for _, w_ in v) if v else colw * chart_asp for v in want]
    top_band = [0.0] * R                                 # 照片的標號放外面時，那一列上面留一條（圖表的標號放在自己的格子裡）
    for k in range(n):
        if outside[k] and kinds[k] == "photo":
            top_band[span[order[k]][0]] = band
    H = sum(row_h) + sum(top_band) + gap * (R - 1)
    fig = plt.figure(figsize=(fk.mm(W), fk.mm(H)), layout="none")
    y_top = []                                           # 每一列格子的上緣（mm，從上往下）
    y = 0.0
    for r in range(R):
        y += top_band[r]
        y_top.append(y)
        y += row_h[r] + gap
    def cell_rect(k):
        r0, r1, c0, c1 = span[order[k]]
        x0 = c0 * (colw + gap); x1 = c1 * (colw + gap) + colw
        yt = y_top[r0]; yb = y_top[r1] + row_h[r1]
        return [x0 / W, 1 - yb / H, (x1 - x0) / W, (yb - yt) / H]   # 圖寬高的比例（左、下、寬、高）
    axes, groups, boxes_of = [], [], []
    fig._pearlite_panel_of = {}
    fig._pearlite_zoom_pairs = [(a, b) for a, _, b in links]
    for k, (ref, sd) in enumerate(zip(refs, subs)):
        rect = cell_rect(k)
        before = set(fig.axes)
        ax = fig.add_axes(rect)
        axes.append(ax)
        fig._pearlite_boxes = []
        boxes_of.append(fig._pearlite_boxes)
        if not sd or sd.get("template") not in BY_ID or sd.get("template") == "multi":
            _empty(ax, tr("找不到這張圖") if not sd else tr("拼版不能再放拼版"))
            groups.append(None); continue
        _PANEL = {"fig": fig, "ax": ax, "opts": o, "k": k}
        try:
            BY_ID[sd["template"]]["render"](sd)
            if _PANEL["ax"] is not ax:                    # 這一格換成了立體座標軸（曲面、立體排列）
                ax = axes[k] = _PANEL["ax"]
        except Exception:  # noqa: BLE001
            ax.clear(); _empty(ax, tr("這張圖畫不出來"))
        finally:
            _PANEL = None
        groups.append(None if kinds[k] == "photo" else [a for a in fig.axes if a not in before])
        for a in fig.axes:
            if a not in before:
                fig._pearlite_panel_of[a] = k                # 投稿前檢查：哪個軸是哪一格
    for it_ in range(3):                                 # 圖表：軸標題、刻度字都要留在自己的格子裡
        if it_ == 0:
            fig.draw_without_rendering()                 # 第一次整張量一遍（圖例位置等等定下來）；之後只量圖表的框
        rr = fig.canvas.get_renderer()
        Wpx, Hpx = fig.bbox.width, fig.bbox.height
        for k, grp in enumerate(groups):
            if not grp:
                continue
            cx, cy, cw_, ch_ = cell_rect(k)
            if outside[k]:                                # 標號在格子左上角：圖表往下讓出那一條
                ch_ -= band / H
            pad = 0.6 / W                                 # 一點點留白
            boxes = [a.get_tightbbox(rr) for a in grp if a.get_visible()]
            boxes = [b for b in boxes if b is not None]
            if not boxes:
                continue
            from matplotlib.transforms import Bbox
            u = Bbox.union(boxes)
            main = grp[0]
            p_ = main.get_position()
            dl = max(0.0, cx + pad - u.x0 / Wpx); dr = max(0.0, u.x1 / Wpx - (cx + cw_ - pad))
            db = max(0.0, cy + pad - u.y0 / Hpx); dt = max(0.0, u.y1 / Hpx - (cy + ch_ - pad))
            if max(dl, dr, db, dt) < 1e-4:
                continue
            new = [p_.x0 + dl, p_.y0 + db, max(0.05 * cw_, p_.width - dl - dr), max(0.05 * ch_, p_.height - db - dt)]
            for a in grp:
                if a.get_position().bounds == p_.bounds:
                    a.set_position(new)
    if o.get("align_charts") is not False:              # 沒設、空值＝開（App 打開時存的是空值）
        _align_plot_areas(groups, span, order, cell_rect, outside, band / H)
    if getattr(fig, "_pearlite_names", None):
        fig.draw_without_rendering()
        for top, names in fig._pearlite_names:              # 線掃的區域名稱：格子大小定了再推開一次
            _spread_labels(fig, top, names)
    if o.get("sb_match") is not False:
        _match_bars(fig)
    if links and o.get("zoom_lines") is not False:
        _zoom_lines(fig, axes, boxes_of, links, W, H, MARK_LW.get(mlw, 1.0))
    for k in ("_pearlite_hits", "_pearlite_cells", "_pearlite_notes", "_pearlite_twins", "_pearlite_xaxis", "_pearlite_photo",
              "_pearlite_scalebar", "_pearlite_regions", "_pearlite_bounds", "_pearlite_tag", "_pearlite_marks", "_pearlite_boxes", "_pearlite_bars"):
        if hasattr(fig, k):
            delattr(fig, k)
    fk.setup(o.get("journal", "acs"), font_size=(float(o["font"]) if o.get("font") else None), palette="okabe")
    apply_typeface(o)
    if style != "none":
        m_in = 1.6 / W                                     # 照片裡的標號離邊 1.6 mm
        for k, ax in enumerate(axes):
            lab = _label_text(style, k)
            cx, cy, cw_, ch_ = cell_rect(k)
            if outside[k] and kinds[k] == "photo":
                fig.text(cx, cy + ch_ + 0.25 * band / H, lab, fontsize=fs, fontweight="bold", ha="left", va="bottom")
            elif outside[k]:                               # 圖表：格子左上角（圖表已經往下讓了）
                fig.text(cx, cy + ch_, lab, fontsize=fs, fontweight="bold", ha="left", va="top")
            else:
                col = "white"
                if ax.images:                              # 看標號底下亮不亮
                    a_ = np.asarray(ax.images[0].get_array())
                    hh, ww = a_.shape[:2]
                    patch = a_[: max(1, hh // 8), : max(1, ww // 8)]
                    col = "black" if float(np.mean(patch)) > (150 if patch.max() > 1.5 else 0.6) else "white"
                fig.text(cx + m_in, cy + ch_ - m_in * W / H, lab, fontsize=fs, fontweight="bold", ha="left", va="top", color=col,
                         path_effects=[pe.withStroke(linewidth=1.8, foreground=("black" if col == "white" else "white"), alpha=0.65)])
    fig._pearlite_subs = axes
    fig._pearlite_links = links
    return fig


def _zoom_links(o, refs, subs):
    """放大區域：哪一格的第幾個框，放大成哪一格。自己指定的（options["zooms"]：from、box、to 都是子圖的 ref）優先；
    沒指定時，框上寫的字剛好是別格的標號（b、(b)、B）也算"""
    n = len(refs)
    out = []
    for z in o.get("zooms") or []:
        try:
            f_, t_ = refs.index(z["from"]), refs.index(z["to"])
            if f_ != t_:
                out.append((f_, int(z.get("box") or 0), t_))
        except (KeyError, ValueError, TypeError):
            pass
    for k, sd in enumerate(subs):
        if not sd or sd.get("template") != "photo":
            continue
        boxes = [m for m in (sd["options"].get("marks") or []) if isinstance(m, dict) and m.get("t") == "box"]
        for bi, m in enumerate(boxes):
            if any(l_[0] == k and l_[1] == bi for l_ in out):
                continue
            lab = re.sub(r"[()\s]", "", str(m.get("s") or "")).lower()
            if len(lab) == 1 and "a" <= lab <= "z":
                tk = ord(lab) - 97
                if 0 <= tk < n and tk != k and subs[tk] and subs[tk].get("template") == "photo":
                    out.append((k, bi, tk))
    return out


def _zoom_lines(fig, axes, boxes_of, links, W, H, lwf=1.0):
    """放大區域的連線：從框的兩個角連到放大那一格靠近的兩個角（虛線、和框同色、加細邊）。
    兩格之間隔著別的格子（線會穿過別張圖）就不畫，只留框上的標號"""
    import matplotlib.patheffects as pe
    from matplotlib.lines import Line2D
    inv = fig.transFigure.inverted()
    for fk_, bi, tk in links:
        ent = next((b for b in boxes_of[fk_] if b[0] == bi), None)
        if ent is None:
            continue
        _, patch, col, halo = ent
        ax = axes[fk_]
        bb = patch.get_bbox()
        pts = inv.transform(ax.transData.transform([(bb.x0, bb.y0), (bb.x1, bb.y1)]))
        ap = ax.get_position()
        x0, x1 = sorted(np.clip(pts[:, 0], ap.x0, ap.x1))
        y0, y1 = sorted(np.clip(pts[:, 1], ap.y0, ap.y1))
        tp = axes[tk].get_position()
        dx = ((tp.x0 + tp.x1) / 2 - (x0 + x1) / 2) * W
        dy = ((tp.y0 + tp.y1) / 2 - (y0 + y1) / 2) * H
        if abs(dx) >= abs(dy):
            if dx > 0:
                segs = [((x1, y1), (tp.x0, tp.y1)), ((x1, y0), (tp.x0, tp.y0))]
            else:
                segs = [((x0, y1), (tp.x1, tp.y1)), ((x0, y0), (tp.x1, tp.y0))]
        elif dy < 0:
            segs = [((x0, y0), (tp.x0, tp.y1)), ((x1, y0), (tp.x1, tp.y1))]
        else:
            segs = [((x0, y1), (tp.x0, tp.y0)), ((x1, y1), (tp.x1, tp.y0))]
        others = [a.get_position() for j, a in enumerate(axes) if j not in (fk_, tk)]
        def crosses(a, b):
            for t in np.linspace(0.05, 0.95, 24):
                x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
                if any(p.x0 < x < p.x1 and p.y0 < y < p.y1 for p in others):
                    return True
            return False
        if any(crosses(a, b) for a, b in segs):
            continue
        for a, b in segs:
            fig.add_artist(Line2D([a[0], b[0]], [a[1], b[1]], transform=fig.transFigure, color=col, lw=0.8 * lwf,
                                  ls=(0, (3, 2)), zorder=30, clip_on=False,
                                  path_effects=[pe.Stroke(linewidth=1.9 * lwf, foreground=halo, alpha=0.45), pe.Normal()]))


MULTI = {
    "id": "multi", "file": "08_multipanel.py", "name": "拼版", "icon": "square.grid.2x2",
    "desc": "把幾張圖拼成一張 Figure，自動加 (a)(b)(c)",
    "figures": "panels",
    "modes": [{"id": "default", "name": "", "tables": [table("panels", "子圖", [col("fig", "圖", "figure")])]}],
    "options": [
        opt("layout", "版式", "mosaic", "版式", choices=[[a, b, c] for a, b, c in LAYOUTS],
            help="照片維持原比例，圖表填滿格子"),
        opt("cols", "每列幾張", "choice", "版式", choices=[["1", "1 張"], ["2", "2 張"], ["3", "3 張"], ["4", "4 張"]],
            showIf={"layout": ["grid"]}),
        opt("aspect", "圖表高寬比", "number", "版式", help="圖表格子的高寬比", placeholder="0.72"),
        # 子圖標號：樣式（跟著期刊…）、位置、大小擠在同一列（panel_style、label_pos、label_size 三個設定）
        opt("panel_label", "子圖標號", "panellabel", "子圖標號", choices=PANEL_STYLES),
        # 對齊：圖表的座標軸對齊（開關）、照片的標註和比例尺照多數（App 依圖表、照片張數顯示需要的部分）
        opt("unify", "對齊", "unify", "對齊",
            help="對齊圖表的座標軸，統一照片的標註和比例尺"),
        opt("zoom_lines", "放大區域連線", "toggle", "對齊",
            help="放大區域的框連到放大的那一格"),
        opt("journal", "期刊", "choice", "期刊與字體", choices=JOURNAL_CHOICES),
        opt("width", "寬度", "choice", "期刊與字體", choices=WIDTH_CHOICES),
        opt("typeface", "字體", "choice", "期刊與字體", choices=TYPEFACE_CHOICES),
        opt("font", "字級", "number", "期刊與字體"),
    ],
    "render": render_multi,
    "defaults": {
        "template": "multi", "name": "多子圖拼版", "mode": "default",
        "tables": {"default:panels": T(["fig"], [["tpl:xrd"], ["tpl:bar"], ["tpl:line"], ["tpl:compare"]])},
        "options": {"layout": "auto", "cols": "2", "aspect": 0.68, "panel_style": "auto", "label_pos": "auto",
                    "zoom_lines": True, "journal": "acs", "width": "double", "font": 7},
    },
}


# ════════════════════════════════════════════════════════════════════
# 差熱（DTA／DSC）：幾條熱分析曲線錯開疊在一起，箭頭標出相變、特徵溫度（T_g、T_x、T_p…）
# 論文常見畫法：y 是真的單位（mW mg⁻¹、μV），錯開時不標刻度數字；「Exo ↑」標出放熱方向；
# 曲線名稱（升溫速率、成分）寫在曲線旁；箭頭每條都畫、字常常只寫在最上面那條
# ════════════════════════════════════════════════════════════════════


def _dta_synthetic():
    """範例數據：金屬玻璃在 10–40 K/min 的 DSC（玻璃轉變的吸熱台階＋結晶放熱峰，峰溫隨升溫速率往高溫移）"""
    rng = np.random.default_rng(7)
    T = np.round(np.arange(760, 960.01, 0.5), 1)
    rows, events = [], []
    for k, (beta, tg, tx, tp) in enumerate([(10, 826, 864, 876), (20, 836, 873, 885), (30, 842, 880, 893), (40, 849, 888, 903)]):
        name = f"{beta} K/min"
        s = beta / 10
        step = -0.035 * s / (1 + np.exp(-(T - tg) / 3.0))                   # 玻璃轉變：吸熱台階（向下）
        peak = 0.16 * s ** 0.9 * np.exp(-0.5 * ((T - tp) / (5.5 + 0.6 * k)) ** 2) * (1 + 0.35 * np.tanh((tp - T) / 8))
        base = 0.02 * s - 0.00012 * (T - 760) * s
        y = base + step + peak + rng.normal(0, 0.0025 * s ** 0.5, T.size)
        rows += [[name, t, round(float(v), 5)] for t, v in zip(T, y)]
        if k == 3:                                                         # 範例只標最上面那條的 3 個特徵溫度
            events += [[name, tg, "$T_{\\mathrm{g}}$"], [name, tx, "$T_{\\mathrm{x}}$"], [name, tp, "$T_{\\mathrm{p}}$"]]
    return rows, events


_DTA_ROWS, _DTA_EVENTS = _dta_synthetic()


def _corner_text(fig, ax, text, keep_out):
    """把一小段字（例如 Exo ↑）放進沒有曲線、沒有其他字的角落"""
    fig.draw_without_rendering()
    r = fig.canvas.get_renderer()
    inv = ax.transAxes.inverted()
    P = np.concatenate([inv.transform(ln.get_transform().transform(np.c_[ln.get_xdata(), ln.get_ydata()]))
                        for ln in ax.get_lines() if len(ln.get_xdata())] or [np.empty((0, 2))])
    boxes = []
    for a in keep_out:
        bb = a.get_window_extent(r)
        (x0, y0), (x1, y1) = inv.transform([[bb.x0, bb.y0], [bb.x1, bb.y1]])
        boxes.append((x0, y0, x1, y1))
    t = ax.text(0, 0, text, transform=ax.transAxes)
    bb = t.get_window_extent(r)
    (x0, y0), (x1, y1) = inv.transform([[bb.x0, bb.y0], [bb.x1, bb.y1]])
    w, h = x1 - x0, y1 - y0
    t.remove()
    best = None
    for k, (cx, cy, ha, va) in enumerate([(0.03, 0.04, "left", "bottom"), (0.03, 0.96, "left", "top"),
                                          (0.97, 0.04, "right", "bottom"), (0.97, 0.96, "right", "top")]):
        bx0 = cx if ha == "left" else cx - w
        by0 = cy if va == "bottom" else cy - h
        cost = int(((P[:, 0] > bx0 - 0.01) & (P[:, 0] < bx0 + w + 0.01) & (P[:, 1] > by0 - 0.01) & (P[:, 1] < by0 + h + 0.01)).sum())
        cost += sum(1000 for X0, Y0, X1, Y1 in boxes if not (X1 < bx0 or X0 > bx0 + w or Y1 < by0 or Y0 > by0 + h))
        if best is None or cost < best[0]:
            best = (cost, cx, cy, ha, va)
    ax.text(best[1], best[2], text, transform=ax.transAxes, ha=best[3], va=best[4])


def _place_arrows(fig, ax, items, keep_out):
    """箭頭自動選位置和方向（參考 textalloc 的做法：在目標點四周列出候選位置、逐一打分、挑最好的）。
    items：[(T, y, 標籤, 形狀)]，形狀＝peak／dip／other。候選＝8 個方向 × 長短 2 種；
    分數＝標籤和箭桿壓到曲線、壓到別的字、超出軸框的懲罰，加上方向偏好（峰從上面指、谷從下面指、斜的和橫的稍微扣分）。
    回傳 [(annotation, 第幾個 item)]"""
    fig.draw_without_rendering()
    r = fig.canvas.get_renderer()
    px = fig.dpi / 72
    P = np.concatenate([ax.transData.transform(np.c_[ln.get_xdata()[::max(1, len(ln.get_xdata()) // 1500)],
                                                      ln.get_ydata()[::max(1, len(ln.get_xdata()) // 1500)]])
                        for ln in ax.get_lines() if len(ln.get_xdata())] or [np.empty((0, 2))])
    ab = ax.get_window_extent(r)
    boxes = [(b.x0, b.y0, b.x1, b.y1) for b in (a.get_window_extent(r) for a in keep_out)]

    def hit_box(x0, y0, x1, y1, m=1.5):
        return int(((P[:, 0] > x0 - m) & (P[:, 0] < x1 + m) & (P[:, 1] > y0 - m) & (P[:, 1] < y1 + m)).sum())

    def overlaps(x0, y0, x1, y1):
        return sum(1 for X0, Y0, X1, Y1 in boxes if not (X1 < x0 or X0 > x1 or Y1 < y0 or Y0 > y1))

    # 方向（角度）→ 標籤對齊方式
    dirs = {90: ("center", "bottom"), 270: ("center", "top"), 50: ("left", "bottom"), 130: ("right", "bottom"),
            230: ("right", "top"), 310: ("left", "top"), 0: ("left", "center"), 180: ("right", "center")}
    pref = {"peak": {90: 0, 270: 7}, "dip": {270: 0, 90: 7}, "other": {90: 0, 270: 1.5}}
    out = []
    for k, (T, yT, lab, shape) in enumerate(items):
        tip = ax.transData.transform((T, yT))
        if lab:
            t = ax.text(0, 0, lab)
            bb = t.get_window_extent(r)
            w, h = bb.width, bb.height
            t.remove()
        else:
            w = h = 0.0
        best = None
        for ang, (ha, va) in dirs.items():
            u = np.array([np.cos(np.radians(ang)), np.sin(np.radians(ang))])
            for Lpt in (14, 22):
                gap = 2.5 * px
                head, tail = tip + gap * u, tip + (gap + Lpt * px) * u
                bx0 = tail[0] - w / 2 if ha == "center" else (tail[0] + 1 if ha == "left" else tail[0] - w - 1)
                by0 = tail[1] + 1 if va == "bottom" else (tail[1] - h - 1 if va == "top" else tail[1] - h / 2)
                bx1, by1 = bx0 + w, by0 + h
                cost = 8 * hit_box(bx0, by0, bx1, by1) if lab else 0
                for f in np.linspace(0.2, 1.0, 7):                       # 箭桿（去掉靠近箭頭尖的那一小段）
                    q = head + f * (tail - head)
                    cost += 6 * int((np.hypot(P[:, 0] - q[0], P[:, 1] - q[1]) < 2.2 * px).sum())
                sx0, sx1 = min(head[0], tail[0]), max(head[0], tail[0])
                sy0, sy1 = min(head[1], tail[1]), max(head[1], tail[1])
                cost += 60 * (overlaps(bx0, by0, bx1, by1) + overlaps(sx0, sy0, sx1, sy1))
                if bx0 < ab.x0 + 2 or bx1 > ab.x1 - 2 or by0 < ab.y0 + 2 or by1 > ab.y1 - 2 or \
                        min(sx0, tail[0]) < ab.x0 or max(sx1, tail[0]) > ab.x1 or sy0 < ab.y0 or sy1 > ab.y1:
                    cost += 200
                cost += pref[shape].get(ang, 1.5 if ang in (50, 130, 230, 310) else 3) + (1 if Lpt > 14 else 0)
                if best is None or cost < best[0]:
                    best = (cost, u, Lpt, ha, va, (bx0, by0, bx1, by1), (sx0, sy0, sx1, sy1))
        _, u, Lpt, ha, va, lb, sb = best
        a = ax.annotate(lab, xy=(T, yT), xytext=tuple((2.5 + Lpt) * u), textcoords="offset points",
                        ha=ha, va=va, color="black",
                        arrowprops=dict(arrowstyle="-|>", lw=0.6, color="black", mutation_scale=5,
                                        shrinkA=1, shrinkB=2.5))
        if lab:
            boxes.append(lb)
        boxes.append(sb)
        out.append((a, k))
    return out


def render_dta(doc):
    if doc["options"].get("stack3d"):
        return _spectra_3d(doc, "dta")
    curves = _curves(doc, "curves", "sample")
    n0 = max(1, len(curves))
    fig, ax, o = setup(doc, aspect=min(1.1, max(0.62, 0.5 + 0.1 * n0)))
    fig._pearlite_twins = []
    if not curves:
        _empty(ax, tr("在右邊貼上或匯入 DTA／DSC 曲線"))
        return fig
    if o.get("flip"):                                       # 儀器輸出吸熱朝上時，上下翻轉
        curves = [(nm, x, -y) for nm, x, y in curves]
    if o.get("xlim"):
        lo_, hi_ = sorted(float(v) for v in o["xlim"])
        cut = [(nm, x[(x >= lo_) & (x <= hi_)], y[(x >= lo_) & (x <= hi_)]) for nm, x, y in curves]
        curves = [c for c in cut if len(c[1])] or curves   # 範圍裡什麼都沒有：照整條畫
    n = len(curves)
    H = max(float(np.nanmax(y) - np.nanmin(y)) for _, _, y in curves) or 1.0
    off = o.get("offset")
    off = (1.0 if off in (None, "") else float(off)) * H
    shifted = []
    for i, (nm, x, y) in enumerate(curves):                 # 每條的起點對齊到等距的高度（錯開 0＝原始數值疊在一起）
        anchor = float(np.nanmedian(y[: max(3, len(y) // 10)]))
        shifted.append((nm, x, (y - anchor + i * off) if off else y))
    colors = scheme_colors(o.get("colors", "palette"), n, light=(0.4, 0.95))
    side = o.get("label_side", "left")
    if not off and n > 1 and side != "legend":             # 疊在一起時名稱會擠成一團：改用圖例
        side = "legend"
    for (nm, x, y), c in zip(shifted, colors):
        ax.plot(x, y, color=c, label=(nm if side == "legend" else None))
    allx = np.concatenate([x for _, x, _ in shifted])
    ally = np.concatenate([y for _, _, y in shifted])
    R = float(np.nanmax(ally) - np.nanmin(ally)) or 1.0
    span = float(np.nanmax(allx) - np.nanmin(allx)) or 1.0
    # 要標的點：哪條曲線（空白＝最上面那條）、溫度、標籤，以及那裡是峰、谷還是其他（台階、側邊）
    ev = frame(doc, "events", numeric=("x",))
    items, rows = [], []
    if o.get("events_show", True) and "x" in ev:
        for c in ("sample", "label"):
            if c not in ev:
                ev[c] = np.nan
        names = [str(nm).strip().lower() for nm, _, _ in shifted]
        for idx, r_ in ev.dropna(subset=["x"]).iterrows():
            want = str(r_["sample"]).strip().lower() if pd.notna(r_["sample"]) else ""
            ci = names.index(want) if want in names else n - 1
            _, x, y = shifted[ci]
            T = float(r_["x"])
            if not (np.nanmin(x) <= T <= np.nanmax(x)):
                continue
            yT = float(np.interp(T, x, y))
            win = np.abs(x - T) < 0.015 * span
            tol = 0.02 * R
            shape = "other"
            if win.any():
                if yT >= float(np.nanmax(y[win])) - tol and yT > float(np.nanmedian(y)):
                    shape = "peak"
                elif yT <= float(np.nanmin(y[win])) + tol:
                    shape = "dip"
            items.append((T, yT, str(r_["label"]) if pd.notna(r_["label"]) else "", shape))
            rows.append(idx)
    has_dip = any(it[3] == "dip" for it in items)
    lo = float(np.nanmin(ally)) - 0.06 * R - (0.16 * R if has_dip else 0)
    hi = float(np.nanmax(ally)) + 0.06 * R + (0.2 * R if items else 0)
    if o.get("ylim"):
        lo, hi = o["ylim"]
    ax.set_ylim(lo, hi)
    xl = o.get("xlim") or [float(np.nanmin(allx)), float(np.nanmax(allx))]
    ax.set_xlim(*xl)
    ax.set_xlabel(o.get("xlabel", ""))
    ax.set_ylabel(o.get("ylabel", ""))
    ticks = o.get("yticks", "auto")
    if ticks == "hide" or (ticks == "auto" and off and n > 1):   # 錯開時 y 的數字沒有意義：不標
        ax.set_yticks([])
        from matplotlib.ticker import NullLocator
        ax.yaxis.set_minor_locator(NullLocator())
    keep = []
    if side in ("left", "right"):                           # 曲線名稱寫在曲線旁，和曲線同色
        for (nm, x, y), c in zip(shifted, colors):
            m = (x <= xl[0] + 0.2 * (xl[1] - xl[0])) if side == "left" else (x >= xl[1] - 0.2 * (xl[1] - xl[0]))
            if not m.any():
                continue
            tx = xl[0] + 0.015 * (xl[1] - xl[0]) if side == "left" else xl[1] - 0.015 * (xl[1] - xl[0])
            keep.append(ax.text(tx, float(np.nanmax(y[m])) + 0.03 * R, nm, color=c, ha=side, va="bottom"))
    elif side == "legend":
        keep.append(ax.legend(loc="best"))
    cells = []
    for a, k in _place_arrows(fig, ax, items, keep):        # 箭頭自己選位置和方向
        keep.append(a)
        if items[k][2]:
            cells.append((a, "events", rows[k], "label"))
    exo = o.get("exo", "up")
    if exo in ("up", "down"):
        _corner_text(fig, ax, "Exo $\\uparrow$" if exo == "up" else "Exo $\\downarrow$", keep)
    fig._pearlite_cells = cells
    return fig


DTA = {
    "id": "dta", "file": "", "name": "差熱", "icon": "flame",
    "desc": "DTA／DSC 熱分析曲線疊圖，用箭頭標出相變和特徵溫度",
    "modes": [{"id": "default", "name": "", "tables": [
        table("curves", "曲線", [col("sample", "曲線"), col("x", "X 軸", "number"), col("y", "Y 軸", "number")],
              group=group("sample", "曲線", copy=["x"]), bulk=True),
        table("events", "箭頭標記", [col("sample", "曲線", "pick", width=96, source="curves",
                                       help="標在哪一條曲線上；不選＝最上面那條"),
                                   col("x", "溫度", "number"),
                                   col("label", "標籤", "rich", width=112, fmt="sub,italic",
                                       help="例如 T 加下標 g、相的名稱；空白＝只畫箭頭")],
              toggle="events_show")]}],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸"), opt("ylim", "Y 軸範圍", "range", "座標軸"),
        opt("stack3d", "立體排列", "toggle", "曲線", help="關閉時曲線往上平面錯開；打開時每條曲線排在不同深度，從斜上方看"),
        opt("offset", "錯開距離", "number", "曲線", placeholder="自動",
            help="每條曲線往上移的距離", showIf={"stack3d": ["@empty"]}),
        opt("yticks", "Y 軸數字", "choice", "曲線", choices=[["auto", "自動（錯開時不標）"], ["show", "顯示"], ["hide", "不顯示"]],
            showIf={"stack3d": ["@empty"]}),
        opt("label_side", "曲線名稱", "choice", "曲線", choices=[["left", "寫在左邊"], ["right", "寫在右邊"], ["legend", "用圖例"]],
            showIf={"stack3d": ["@empty"]}),
        opt("fill3d", "曲線下填色", "toggle", "曲線", showIf={"stack3d": ["true"]}),
        opt("zside", "Z 軸位置", "choice", "曲線", choices=[["left", "左邊"], ["right", "右邊"]], showIf={"stack3d": ["true"]}),
        opt("elev", "仰角", "number", "曲線", placeholder="22", showIf={"stack3d": ["true"]}),
        opt("azim", "方位角", "number", "曲線", placeholder="-58", showIf={"stack3d": ["true"]}),
        opt("colors", "顏色", "colormode", "曲線", choices=SEQ_CMAPS),
        opt("exo", "放熱方向", "choice", "曲線", choices=[["up", "Exo ↑（放熱向上）"], ["down", "Exo ↓（放熱向下）"], ["none", "不標"]]),
        opt("flip", "上下翻轉", "toggle", "曲線", help="儀器輸出吸熱向上時使用"),
        opt("events_show", "箭頭標記", "toggle", "標註"),
    ] + common_look(),
    "render": render_dta,
    "defaults": {
        "template": "dta", "name": "差熱", "mode": "default",
        "tables": {"default:curves": T(["sample", "x", "y"], _DTA_ROWS),
                   "default:events": T(["sample", "x", "label"], _DTA_EVENTS)},
        "options": {"xlabel": "Temperature (K)", "ylabel": "Heat flow (mW mg$^{-1}$)", "yticks": "auto", "stack3d": False, "fill3d": True, "zside": "left",
                    "label_side": "left", "colors": "palette", "exo": "up", "flip": False, "events_show": True,
                    "palette": "okabe", "journal": "acs", "width": "single", "font": 7},
    },
}


# ════════════════════════════════════════════════════════════════════
# 線掃（EDS line scan）：橫截面上沿一條線，各元素的訊號隨距離變化。
# 儀器（AZtec、Esprit、TEAM）匯出的是寬表：第一欄距離、每個元素一欄計數，直接貼上就行。
# 論文常見畫法：各元素疊在一起（或每個元素一格、共用 x 軸），用淡色帶標出各層（氧化層、塗層、擴散區、基材）
# ════════════════════════════════════════════════════════════════════
SMOOTH_CHOICES = [["0", "不平滑"], ["3", "輕（3 點）"], ["7", "中（7 點）"], ["15", "重（15 點）"]]


def _smooth(y, k):
    if k <= 1 or len(y) < k:
        return y
    pad = k // 2
    yp = np.r_[np.full(pad, y[0]), y, np.full(pad, y[-1])]          # 兩端用端點值補，不會往下掉
    return np.convolve(yp, np.ones(k) / k, mode="valid")


def _linescan_synthetic():
    """範例數據：塗層橫截面（表面氧化層 → NiAl 塗層 → 擴散區 → 鎳基材）的 EDS 線掃，計數加了泊松雜訊"""
    from math import erf
    rng = np.random.default_rng(11)
    x = np.round(np.arange(0, 12.0001, 0.05), 2)
    E = np.vectorize(erf)
    step = lambda x0, w: 0.5 * (1 + E((x - x0) / w))   # noqa: E731
    O = 900 * (1 - step(1.0, 0.25)) + 60
    Al = 1100 * step(1.0, 0.25) * (1 - step(4.7, 0.45)) + 250 * (1 - step(1.0, 0.25)) + 80
    Ni = 300 * step(1.0, 0.3) + 900 * step(5.4, 0.6) + 50
    Cr = 120 + 380 * np.exp(-0.5 * ((x - 5.3) / 0.55) ** 2) + 160 * step(6.0, 0.5)
    rows = []
    cols = {"O": O, "Al": Al, "Cr": Cr, "Ni": Ni}
    noisy = {k: rng.poisson(v).astype(float) for k, v in cols.items()}
    for i, xv in enumerate(x):
        rows.append([xv] + [noisy[k][i] for k in cols])
    return list(cols), rows


_LS_ELEMS, _LS_ROWS = _linescan_synthetic()


SCAN_COLORS = {"yellow": "#FFD400", "white": "#FFFFFF"}
STRIP_RATIO = 1 / 15          # 照片條在圖上的高÷掃描範圍在 X 軸上的寬（固定；App 鎖定比例時框選也用這個比例）
STRIP_CHOICES = [["top", "放在上面"], ["bottom", "放在下面"]]


def _photo_path(v):
    if not v:
        return None
    p = Path(str(v))
    if not p.is_absolute():                    # 先找資料夾（匯入的照片 images/…），再找 App 附的範例（data/…）
        p = DATA_ROOT / p if (DATA_ROOT / p).exists() else ROOT / p
    return p if p.exists() else None


def _load_photo(v):
    """SEM 照片，一律轉成 8 位元（灰階或 RGB）；16 位元 TIFF 先拉到 0–255"""
    p = _photo_path(v)
    if p is None:
        return None
    from PIL import Image
    im = Image.open(p)
    if im.mode in ("I;16", "I;16B", "I;16L", "I", "F"):
        a = np.asarray(im).astype(float)
        return ((a - a.min()) / ((a.max() - a.min()) or 1) * 255).astype(np.uint8)
    if im.mode not in ("L", "RGB"):
        im = im.convert("RGB") if ("A" in im.mode or im.mode == "P") else im.convert("L")
    a = np.asarray(im)
    if a.ndim == 3 and (a[..., 0] == a[..., 1]).all() and (a[..., 1] == a[..., 2]).all():
        a = a[..., 0]                                   # 灰階照片存成 RGB 的，當灰階
    return a


def _scan_px(o, img):
    """掃描線兩端（照片像素，左上角為原點）。存在 options.scan＝[x0, y0, x1, y1]，是照片寬、高的比例；
    起點＝線掃數據的第一個距離、終點＝最後一個。n＝掃描方向的左手邊（往右掃時＝往上）"""
    ih, iw = img.shape[:2]
    sc = o.get("scan")
    if not (isinstance(sc, (list, tuple)) and len(sc) >= 4):
        sc = [0.1, 0.5, 0.9, 0.5]
    p0 = np.array([float(sc[0]) * iw, float(sc[1]) * ih])
    p1 = np.array([float(sc[2]) * iw, float(sc[3]) * ih])
    if float(np.hypot(*(p1 - p0))) < 2:
        p1 = p0 + [0.8 * iw, 0.0]
    L = float(np.hypot(*(p1 - p0)))
    u = (p1 - p0) / L
    return p0, p1, L, u, np.array([u[1], -u[0]])


def _room(pt, d, iw, ih):
    """從 pt 沿 d 走到照片邊緣有多遠（像素）"""
    ts = []
    for k, lim in ((0, iw), (1, ih)):
        if d[k] > 1e-9:
            ts.append((lim - pt[k]) / d[k])
        elif d[k] < -1e-9:
            ts.append(-pt[k] / d[k])
    return max(0.0, min(ts)) if ts else 0.0


def auto_curve_h(p0, p1, n, iw, ih):
    """曲線畫在掃描線哪一邊、多高（照片高的比例，正＝n 那一邊）：哪邊空間大就畫哪邊"""
    mid = (p0 + p1) / 2
    up, dn = _room(mid, n, iw, ih), _room(mid, -n, iw, ih)
    h = min(0.45 * ih, 0.7 * max(up, dn)) / ih
    return h if up >= dn else -h


def _photo_strip(img, p0, u, L, d0, d1, xl, hfrac):
    """照片條：把照片轉到掃描線水平，截掃描線上下各一半的高度；左右照 X 軸範圍，超出照片的地方透明"""
    from PIL import Image
    ih = img.shape[0]
    s = L / ((d1 - d0) or 1)                                # 每單位幾個像素
    hs = max(4.0, abs(float(hfrac)) * ih)
    im = Image.fromarray(img).convert("RGBA")
    ang = float(np.degrees(np.arctan2(u[1], u[0])))
    if abs(ang) > 0.01:                                     # PIL 逆時針轉：往右下斜的線轉回水平
        im = im.rotate(ang, resample=Image.BICUBIC, center=(float(p0[0]), float(p0[1])), fillcolor=(0, 0, 0, 0))
    box = (int(round(p0[0] + (xl[0] - d0) * s)), int(round(p0[1] - hs / 2)),
           int(round(p0[0] + (xl[1] - d0) * s)), int(round(p0[1] + hs / 2)))
    return np.asarray(im.crop(box)), hs / s                 # 照片條、照片條的高（X 軸單位）


def fit_scan(doc, path):
    """照片有比例（儀器資訊）、數據有距離：掃描線該多長就知道了。回傳放在照片正中間、長度正確的一條橫線（比例），不知道就 None"""
    meta = photo_meta(path) if doc else None
    if not meta or not meta.get("nm"):
        return None
    df = frame(doc, "profile", numeric=("x",))
    nm = UNIT_NM.get(_unit_of(doc["options"].get("xlabel", "")).strip())
    if df.empty or "x" not in df or not nm:
        return None
    L = float(df["x"].max() - df["x"].min()) * nm / meta["nm"]     # 幾個像素
    x0, y0, x1, y1 = meta.get("content") or [0, 0, meta["w"], meta.get("scan_h") or meta["h"]]
    if not 0.03 * (x1 - x0) <= L <= 0.98 * (x1 - x0):      # 太短點不到、比照片還長：多半不是同一張
        return None
    cx, cy = (x0 + x1) / 2 / meta["w"], (y0 + y1) / 2 / meta["h"]
    return [cx - L / 2 / meta["w"], cy, cx + L / 2 / meta["w"], cy]


def _unit_of(label, default="μm"):
    m = re.search(r"\(([^()]*)\)\s*$", label or "")
    return m.group(1) if m else default


def _scale_bar_px(ax, iw, ih, s, unit):
    """照片右下角的比例尺（白色）：長度取不超過照片寬 25% 的整數；s＝每單位幾個像素"""
    W = iw / s
    nice = [v * 10 ** e for e in range(-3, 5) for v in (1, 2, 5)]
    Lu = max([v for v in nice if v <= 0.25 * W] or [W / 5])
    x1, y = 0.96 * iw, 0.93 * ih
    ax.plot([x1 - Lu * s, x1], [y, y], color="white", lw=2.2, solid_capstyle="butt")
    ax.text(x1 - Lu * s / 2, y - 0.025 * ih, f"{Lu:g} {unit}", color="white", ha="center", va="bottom")


def guess_scan(path):
    """照片上已經畫了彩色掃描線（EDS 軟體匯出時常見）就找出來：在飽和度高的像素裡用 RANSAC 找一條直線，
    取最長的連續一段。找不到就回傳 None（App 改用照片中間一條橫線）"""
    p = _photo_path(path)
    if p is None:
        return None
    from PIL import Image
    a = np.asarray(Image.open(p).convert("RGB")).astype(np.int16)
    ih, iw = a.shape[:2]
    mask = (a.max(2) - a.min(2) > 90) & (a.max(2) > 120)
    yy, xx = np.nonzero(mask)
    short = min(iw, ih)
    if len(xx) < 0.1 * short:
        return None
    pts = np.c_[xx, yy].astype(float)
    rng = np.random.default_rng(0)
    keep = 1.0
    if len(pts) > 30000:
        keep = 30000 / len(pts)
        pts = pts[rng.choice(len(pts), 30000, replace=False)]
    best = None
    for _ in range(400):
        i, j = rng.integers(len(pts), size=2)
        d = pts[j] - pts[i]
        Ld = float(np.hypot(*d))
        if Ld < 0.05 * short:
            continue
        nrm = np.array([-d[1], d[0]]) / Ld
        inl = np.abs((pts - pts[i]) @ nrm) < 1.8
        c = int(inl.sum())
        if best is None or c > best[0]:
            best = (c, inl)
    if best is None:
        return None
    q = pts[best[1]]
    ctr = q.mean(0)
    w, v = np.linalg.eigh(np.cov((q - ctr).T))
    uu = v[:, np.argmax(w)]
    t = np.sort((q - ctr) @ uu)
    cuts = np.where(np.diff(t) > 0.03 * max(iw, ih))[0]
    segs = np.split(t, cuts + 1)
    seg = max(segs, key=lambda z: z[-1] - z[0])
    length = float(seg[-1] - seg[0])
    if length < 0.15 * short or len(seg) / keep < 0.6 * length:      # 太短、太稀疏（不是一條實線）
        return None
    a0, a1 = ctr + seg[0] * uu, ctr + seg[-1] * uu
    if (a1[0], a1[1]) < (a0[0], a0[1]):                     # 沒辦法知道掃描方向：先當作從左（上）往右（下）
        a0, a1 = a1, a0
    return [round(float(v), 5) for v in (a0[0] / iw, a0[1] / ih, a1[0] / iw, a1[1] / ih)]


def _direct_labels(ax, items, xl):
    """元素名稱直接寫在線的右端（Rougier 的 legend alternatives）：太近時上下推開"""
    if not items:
        return
    yr = ax.get_ylim()
    gap = 0.06 * (yr[1] - yr[0])
    items = sorted(items, key=lambda t: t[1])
    ys = [it[1] for it in items]
    for i in range(1, len(ys)):
        ys[i] = max(ys[i], ys[i - 1] + gap)
    for (name, _, c), y in zip(items, ys):
        ax.text(xl[1] + 0.01 * (xl[1] - xl[0]), y, name, color=c, ha="left", va="center",
                fontweight="bold", clip_on=False)


def _ls_style(o):
    fk.setup(o.get("journal", "acs"), font_size=(float(o["font"]) if o.get("font") else None),
             palette=o.get("palette", "okabe"))
    apply_typeface(o)


def _regions(o, frame_):
    rg = frame_
    if not (o.get("regions_show", True) and "x0" in rg and "x1" in rg):
        return []
    if "label" not in rg:
        rg["label"] = np.nan
    rg = rg.dropna(subset=["x0", "x1"]).sort_values("x0")
    return [(min(float(r["x0"]), float(r["x1"])), max(float(r["x0"]), float(r["x1"])),
             str(r["label"]) if pd.notna(r["label"]) and str(r["label"]).strip() else "", int(i))
            for i, r in rg.iterrows()]


def _ls_profile(doc):
    """線掃數據：距離、各元素（原始計數）；沒有數據回傳 None"""
    df = frame(doc, "profile", numeric=("x",))
    if df.empty or "x" not in df:
        return None
    elems = [c for c in df.columns if c != "x"]
    for c in elems:
        df[c] = pd.to_numeric(df[c], errors="coerce")
    elems = [c for c in elems if df[c].notna().any()]
    df = df.dropna(subset=["x"]).sort_values("x")
    if df.empty or not elems:
        return None
    return df["x"].to_numpy(float), {el: df[el].to_numpy(float) for el in elems}, elems


def auto_regions(x, raw, elems):
    """從線掃數據自動分區：每個元素先平滑、拉到 0–1（雜訊大、變化小的元素權重低），
    看每一點左右兩小段的平均成分差多少，差最多的地方當交界（彼此至少隔 5% 的範圍）。
    名稱＝那一區相對最多的元素（X-rich），之後自己改。"""
    x = np.asarray(x, float)
    n = len(x)
    if n < 12:
        return []
    d0, d1 = float(x.min()), float(x.max())
    span = (d1 - d0) or 1.0
    k = max(3, (n // 80) | 1)
    Z, S, names = [], [], []
    for el in elems:
        y = np.asarray(raw[el], float)
        y = np.where(np.isfinite(y), y, np.nanmedian(y))
        sm = _smooth(y, k)
        lo, hi = np.percentile(sm, [2, 98])
        if hi - lo <= 0:
            continue
        noise = np.median(np.abs(np.diff(y))) / 0.6745 / np.sqrt(2) + 1e-9
        Z.append(np.clip((sm - lo) / (hi - lo), -0.2, 1.2))
        S.append(noise / (hi - lo))                 # 雜訊（拉到 0–1 之後）
        names.append(el)
    if not Z:
        return []
    Z, S = np.array(Z), np.array(S)
    score = np.zeros(n)
    top_k = min(3, len(Z))                          # 只看變化最大的幾個元素（計數很低、只有雜訊的元素不要把分數拉低）
    for frac in (0.025, 0.045, 0.08):               # 三種寬度：陡的交界看窄的、慢慢變的（擴散區、計數低）看寬的
        win = max(2, int(frac * n))
        se = S * np.sqrt(2 * k / win)               # 兩段平均的差，光是雜訊會有多大
        for i in range(win, n - win + 1):
            dz = Z[:, i - win:i].mean(1) - Z[:, i:i + win].mean(1)
            sig = np.clip((np.abs(dz) / se - 3) / 2, 0, 1)    # 比雜訊大 5 倍以上才算數（3–5 倍之間打折）
            v = np.sort((dz * sig) ** 2)[::-1][:top_k]
            score[i] = max(score[i], float(np.sqrt(np.mean(v))))
    W = 1 / (1 + S * 10)                            # 取名字時，雜訊大的元素少算一點
    cand = [i for i in range(1, n - 1) if score[i] >= score[i - 1] and score[i] >= score[i + 1] and score[i] > 0.15]
    picked = []
    for i in sorted(cand, key=lambda i: -score[i]):
        if all(abs(x[i] - x[j]) > 0.05 * span for j in picked):
            picked.append(i)
    if not picked:                                  # 沒有明顯的成分變化：不分區
        return []
    step = float(np.median(np.diff(x))) if n > 1 else 1.0
    dec = max(0, int(-np.floor(np.log10(step))) if step > 0 else 2)
    edges = [d0] + sorted(round(float((x[i - 1] + x[i]) / 2), dec) for i in picked) + [d1]
    out = []
    for a, b in zip(edges[:-1], edges[1:]):
        m = (x >= a) & (x <= b)
        top = names[int(np.argmax((Z[:, m].mean(1) if m.any() else Z.mean(1)) * W))]
        if out and out[-1][2] == f"{top}-rich":        # 隔壁同一種：併成一區
            out[-1] = (out[-1][0], b, out[-1][2])
        else:
            out.append((a, b, f"{top}-rich"))
    return out


def scan_bounds(doc):
    """吸附用：數據裡各區的交界（有區域表就用它，沒有就自動判斷）和掃描範圍"""
    pr = _ls_profile(doc)
    if pr is None:
        return {"bounds": [], "range": None}
    x, raw, elems = pr
    d0, d1 = float(x.min()), float(x.max())
    # 區域表有內容就用它（就算圖上不顯示區域，例如疊在照片上）；沒有就自動判斷，連同那張表一起回傳（拖刻度時先填進去）
    regs = _regions({**doc["options"], "regions_show": True}, frame(doc, "regions", numeric=("x0", "x1")))
    if regs:
        edges = sorted({v for lo, hi, *_ in regs for v in (lo, hi) if d0 + 1e-9 < v < d1 - 1e-9})
        return {"bounds": [float(v) for v in edges], "range": [d0, d1], "rows": None}
    rows = [[_fmt(a), _fmt(b), lab] for a, b, lab in auto_regions(x, raw, elems)]
    return {"bounds": [float(r[0]) for r in rows[1:]], "range": [d0, d1], "rows": rows}


def autofill(doc, key):
    """「自動判斷」：照數據自動填一張表（目前只有線掃的區域）"""
    pr = _ls_profile(doc)
    if key != "regions" or pr is None:
        return {"columns": [], "rows": []}
    return {"columns": ["x0", "x1", "label"],
            "rows": [[_fmt(a), _fmt(b), lab] for a, b, lab in auto_regions(*pr)]}


def _spread_labels(fig, ax, texts, gap=3.0):
    """窄區域的名稱比區域還寬：左右推開到不重疊（差距平分），不超出圖的兩側太多；整排真的放不下就維持原位"""
    if len(texts) < 2:
        return
    rr, inv = fig.canvas.get_renderer(), ax.transData.inverted()
    b = sorted(([*t.get_window_extent(rr).intervalx, t] for t in texts), key=lambda v: v[0])
    g = gap * fig.dpi / 72
    box, w = ax.get_window_extent(rr), [v[1] - v[0] for v in b]
    lo, hi = min(box.x0, b[0][0]), max(box.x1, b[-1][1])
    if sum(w) + g * (len(b) - 1) > hi - lo or all(p[1] + g * 0.5 <= q[0] for p, q in zip(b, b[1:])):
        return
    x = [v[0] for v in b]
    for _ in range(60):
        for i in range(len(x) - 1):
            d = x[i] + w[i] + g - x[i + 1]
            if d > 0:
                x[i] -= d / 2; x[i + 1] += d / 2
        x[0] = max(x[0], lo); x[-1] = min(x[-1], hi - w[-1])
    for xi, wi, v in zip(x, w, b):
        v[2].set_ha("center")
        v[2].set_x(inv.transform((xi + wi / 2, box.y1))[0])


def render_linescan(doc):
    o = doc["options"]
    df = frame(doc, "profile", numeric=("x",))
    elems = [c for c in df.columns if c != "x"] if not df.empty else []
    for c in elems:
        df[c] = pd.to_numeric(df[c], errors="coerce")
    elems = [c for c in elems if df[c].notna().any()]
    if df.empty or "x" not in df or not elems:
        fig, ax, o = setup(doc, aspect=0.72)
        _empty(ax, tr("在右邊貼上或匯入線掃數據"))
        return fig
    df = df.dropna(subset=["x"]).sort_values("x")
    x = df["x"].to_numpy(float)
    hidden = set(o.get("hide_elems") or [])
    if [e for e in elems if e not in hidden]:
        elems = [e for e in elems if e not in hidden]     # 不畫的元素（數據還在表格裡）
    k = int(float(o.get("smooth") or 0))
    norm = bool(o.get("normalize"))
    ys = {el: _smooth(df[el].to_numpy(float), k) for el in elems}
    img = _load_photo(o.get("photo"))
    layout = o.get("layout", "overlay")
    if layout == "photo":                                  # 舊的「照片上」＝疊加＋照片
        layout = "overlay"
    xl = sorted(o.get("xlim") or [float(x.min()), float(x.max())])   # 線掃的距離不會倒過來
    if xl[1] - xl[0] <= 0:                                 # 只有一個點：前後各留一點
        xl = [xl[0] - 0.5, xl[1] + 0.5]
    regions = _regions(o, frame(doc, "regions", numeric=("x0", "x1")))
    if layout == "overlay" and img is not None and not in_panel():      # 疊加＋照片＝曲線直接畫在照片上
        return _linescan_on_photo(o, x, ys, elems, img)
    stack = layout == "stack" and len(elems) > 1 and not in_panel()
    rows = len(elems) if stack else 1
    strip_pos = o.get("strip_pos", "top") if img is not None and float(np.nanmax(x)) > float(np.nanmin(x)) else "none"
    strip = None
    if strip_pos != "none":                                # 照片條：沿掃描線截一段，寬度和 X 軸對齊
        p0, p1, L, u, n = _scan_px(o, img)
        xs0, xs1 = float(np.nanmin(x)), float(np.nanmax(x))
        strip, _ = _photo_strip(img, p0, u, L, xs0, xs1, xl, o.get("strip_h") or 0.12)
        strip_wh = STRIP_RATIO * (xs1 - xs0) / (xl[1] - xl[0])       # 照片條的高÷寬（固定）
    if in_panel():                                         # 拼版：畫進那一格，曲線疊在一起，照片條貼在上緣
        fig, ax, o = setup(doc, aspect=0.72)
        axes, strip_ax = [ax], None
        if strip is not None:
            strip_pos = "top"
            from matplotlib.transforms import Bbox
            strip_ax = ax.inset_axes([0, 1, 1, 0.1])       # 掛在這一格的座標軸上：格子怎麼縮放、對齊都跟著

            def above(_, __, ax=ax, wh=strip_wh):
                q, (fw, fh) = ax.get_position(), ax.figure.get_size_inches()
                return Bbox.from_bounds(q.x0, q.y1, q.width, q.width * fw * wh / fh)
            strip_ax.set_axes_locator(above)
            strip_ax.set_xlim(*xl); strip_ax.set_xticks([])
            ax.tick_params(which="both", top=False)
    else:
        _ls_style(o)
        Wmm = fk.width_mm(o.get("width", "single"))
        ph = Wmm * (0.2 if stack else 0.62)               # 每一格的高（mm）
        ratios = [ph] * rows
        if strip is not None:
            hs = Wmm * 0.8 * strip_wh
            ratios = [hs] + ratios if strip_pos == "top" else ratios + [hs]
        total = sum(ratios) + 13
        H = Wmm * float(o["aspect"]) if o.get("aspect") else total
        fig, axs = fk.figure(o.get("width", "single"), height=H, nrows=len(ratios), sharex=True,
                             gridspec_kw=dict(height_ratios=ratios, hspace=0))
        axs = list(np.atleast_1d(axs))
        strip_ax = None
        if strip is not None:
            strip_ax = axs[0] if strip_pos == "top" else axs[-1]
            axes = axs[1:] if strip_pos == "top" else axs[:-1]
        else:
            axes = axs
    colors = fk.colors(len(elems))
    direct = []
    for i, (el, c) in enumerate(zip(elems, colors)):
        y = ys[el] / (np.nanmax(ys[el]) or 1) if norm else ys[el]
        a_ = axes[i] if stack else axes[0]
        a_.plot(x, y, color=c, lw=1.0, label=el)
        direct.append((el, float(y[-1]), c))
        if stack:                                          # 元素名寫在每一格上方比較空的那個角，和線同色
            yr = (np.nanmin(y), np.nanmax(y))
            hi_part = y > yr[0] + 0.7 * (yr[1] - yr[0])
            span_x = xl[1] - xl[0]
            right = int((hi_part & (x > xl[1] - 0.15 * span_x)).sum()) < int((hi_part & (x < xl[0] + 0.15 * span_x)).sum())
            a_.text(0.985 if right else 0.015, 0.92, el, color=c, transform=a_.transAxes,
                    ha=("right" if right else "left"), va="top", fontweight="bold")
            from matplotlib.ticker import MaxNLocator
            a_.yaxis.set_major_locator(MaxNLocator(nbins=3, prune="both"))   # 相鄰兩格的刻度數字不會撞在一起
            a_.tick_params(axis="y", labelsize=fk._state["font"] - 1)
    # 區域：淡色帶交替＋交界虛線；名稱寫在最上面（有照片條就寫在照片條上方，正好對著照片裡的各層）
    edges, names = set(), []
    top = strip_ax if (strip_ax is not None and strip_pos == "top") else axes[0]
    fig._pearlite_regions = []
    for j, (lo_, hi_, lab, row) in enumerate(regions):
        for a_ in axes:
            if j % 2 == 0:
                a_.axvspan(lo_, hi_, color=fk.GRAY, alpha=0.10, lw=0, zorder=0)
        edges.update([lo_, hi_])
        t_ = None
        if lab:
            t_ = top.text((max(lo_, xl[0]) + min(hi_, xl[1])) / 2, 1.0, lab, transform=top.get_xaxis_transform(),
                          ha="center", va="bottom", fontsize=fk._state["font"] - 0.5, clip_on=False)
            names.append(t_)
        plain = re.sub(r"\$_\{([^}]*)\}\$", r"\1", lab).replace("$", "")
        fig._pearlite_regions.append((top, max(lo_, xl[0]), min(hi_, xl[1]), row, t_, tr("區域：{0}", plain) if plain else tr("區域")))
    if o.get("boundaries", True):
        for e in edges:
            if xl[0] < e < xl[1]:
                for a_ in axes:
                    a_.axvline(e, color=fk.GRAY, lw=0.5, ls="--", zorder=0)
    if not in_panel():                                     # 交界（灰白交界、虛線）在圖上可以直接拖
        fig._pearlite_bounds = (axes, sorted(e for e in edges if xl[0] < e < xl[1]), list(xl))
    bottom_ax = (strip_ax if strip_pos == "bottom" and strip_ax is not None else axes[-1])
    bottom_ax.set_xlim(*xl)
    bottom_ax.set_xlabel(o.get("xlabel", ""))
    if strip_ax is not None:
        strip_ax.imshow(strip, extent=[xl[0], xl[1], 0, 1], aspect="auto", interpolation="antialiased")
        strip_ax.set_ylim(0, 1)
        strip_ax.set_yticks([])
        strip_ax.tick_params(which="both", length=0)
        strip_ax.plot([xs0, xs1], [0.5, 0.5], color=SCAN_COLORS.get(o.get("scan_color"), SCAN_COLORS["yellow"]),
                      lw=1.0 * MARK_LW.get(_mark_eff(o, "mark_lw"), 1.0), solid_capstyle="butt")
        fig._pearlite_photo = (strip_ax, "照片條", {"strip": [float(xl[0]), float(xl[1]), xs0, xs1]})   # App 微調時自己先畫照片條
    if stack:
        fig.supylabel(o.get("ylabel", ""), fontsize=fk._state["font"])
    else:
        ax = axes[0]
        ax.set_ylabel(o.get("ylabel", ""))
        if o.get("ylim"):
            ax.set_ylim(*o["ylim"])
        else:
            ax.set_ylim(0, ax.get_ylim()[1] * 1.08)
        if o.get("names", "legend") == "direct":
            _direct_labels(ax, direct, xl)
        elif o.get("legend", "best") != "none":
            ax.legend(loc=o.get("legend", "best"), ncol=(2 if len(elems) > 4 else 1))
    fig._pearlite_twins = []
    fig._pearlite_main = axes[0]
    fig._pearlite_xaxis = bottom_ax
    if names:                                              # 名稱比色帶寬、超出軸框時，往裡面挪
        fig.draw_without_rendering()
        r_ = fig.canvas.get_renderer()
        ab = top.get_window_extent(r_)
        for t in names:
            bb = t.get_window_extent(r_)
            if bb.x0 < ab.x0:
                t.set_x(xl[0]); t.set_ha("left")
            elif bb.x1 > ab.x1:
                t.set_x(xl[1]); t.set_ha("right")
    if strip_ax is not None and not o.get("aspect") and not in_panel():     # 照片條固定大小：照實際軸寬重算高度（排版後再修一次）
        for _ in range(2):
            fig.draw_without_rendering()
            bb = strip_ax.get_window_extent(fig.canvas.get_renderer())
            want = bb.width * strip_wh
            if abs(want - bb.height) < 0.5:
                break
            w_in, h_in = fig.get_size_inches()
            fig.set_size_inches(w_in, h_in + (want - bb.height) / fig.dpi)
            gs = strip_ax.get_gridspec()
            rs = list(gs.get_height_ratios())
            si = 0 if strip_pos == "top" else len(rs) - 1
            others = sum(rs) - rs[si]
            other_px = sum(a_.get_window_extent(fig.canvas.get_renderer()).height for a_ in axes)
            rs[si] = others * want / (other_px or 1)
            gs.set_height_ratios(rs)
    if names:
        fig._pearlite_names = getattr(fig, "_pearlite_names", []) + [(top, names)]       # 拼版縮放完還要再推一次
        _spread_labels(fig, top, names)
    return fig


def _linescan_on_photo(o, x, ys, elems, img):
    """曲線直接疊在 SEM 照片上：照片保持原比例；曲線沿著掃描線畫（掃描線可以斜），右下角比例尺"""
    import matplotlib.patheffects as pe
    _ls_style(o)
    ih, iw = img.shape[:2]
    p0, p1, L, u, n = _scan_px(o, img)
    d0, d1 = float(np.nanmin(x)), float(np.nanmax(x))
    s = L / ((d1 - d0) or 1)
    Wmm = fk.width_mm(o.get("width", "single"))
    fig, ax = fk.figure(o.get("width", "single"), height=Wmm * ih / iw + 3)
    ax.imshow(img, cmap=("gray" if img.ndim == 2 else None), vmin=0, vmax=255, extent=[0, iw, ih, 0],
              aspect="equal", interpolation="antialiased")
    ch = o.get("curve_h")
    ch = float(ch) if ch not in (None, "") else auto_curve_h(p0, p1, n, iw, ih)
    sign, amp = (1 if ch >= 0 else -1), max(abs(ch) * ih, 4.0)
    gap = 0.08 * amp
    colors = fk.colors(len(elems))
    halo = [pe.Stroke(linewidth=2.2, foreground="black", alpha=0.45), pe.Normal()]
    ends = []
    t = (x - d0) * s
    for el, c in zip(elems, colors):
        y = ys[el]
        yn = (y - np.nanmin(y)) / ((np.nanmax(y) - np.nanmin(y)) or 1)
        off = sign * (gap + yn * (amp - gap))
        pts = p0[None, :] + t[:, None] * u[None, :] + off[:, None] * n[None, :]
        ax.plot(pts[:, 0], pts[:, 1], color=c, lw=1.0, label=el, path_effects=halo)
        ends.append([el, float(off[-1]), c])
    ax.plot([p0[0], p1[0]], [p0[1], p1[1]], color=SCAN_COLORS.get(o.get("scan_color"), SCAN_COLORS["yellow"]),
            lw=1.0 * MARK_LW.get(_mark_eff(o, "mark_lw"), 1.0), solid_capstyle="butt")
    _scale_bar_px(ax, iw, ih, s, _unit_of(o.get("xlabel", "")))
    ax.set_xlim(0, iw)
    ax.set_ylim(ih, 0)
    ax.set_axis_off()
    if o.get("names", "legend") == "direct":              # 名稱寫在線的尾端，太近就沿 n 推開
        ends.sort(key=lambda e: e[1])
        for k in range(1, len(ends)):
            ends[k][1] = max(ends[k][1], ends[k - 1][1] + 0.06 * ih)
        for el, off, c in ends:
            q = p1 + u * 0.012 * iw + n * off
            ax.text(q[0], q[1], el, color=c, ha=("left" if u[0] >= 0 else "right"), va="center", fontweight="bold",
                    path_effects=[pe.withStroke(linewidth=1.6, foreground="black", alpha=0.5)])
    else:
        loc = o.get("legend", "best")
        if loc in ("best", "none"):                        # 圖例放在沒有曲線的那一半
            band = (p0 + p1) / 2 + n * sign * amp / 2
            loc = "lower left" if band[1] < ih / 2 else "upper left"
        lg = ax.legend(loc=loc, frameon=True, facecolor="black", edgecolor="none", framealpha=0.45, labelcolor="white")
        if o.get("legend") == "none":
            lg.remove()
    fig._pearlite_twins = []
    fig._pearlite_photo = (ax, "照片")
    return fig


LINESCAN = {
    "id": "linescan", "file": "", "name": "線掃", "icon": "line.diagonal",
    "modeSwitch": "layout",
    "desc": "EDS 線掃：橫截面上各元素隨距離的分布，可以標出各層區域",
    "modes": [{"id": "default", "name": "", "tables": [
        table("profile", "線掃數據", [col("x", "Distance", "number")],
              {"kind": "number", "prefix": "Element ", "addTitle": "＋ 新增元素", "editableHeader": True}, bulk=True,
              hide_option="hide_elems"),
        table("regions", "區域", [col("x0", "起", "number"), col("x1", "訖", "number"),
                                 col("label", "名稱", "rich", width=120, fmt="sub")], toggle="regions_show",
              hideIf={"layout": ["overlay"], "photo": ["@set"]}, auto=True, options=["boundaries"])]}],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸", hideIf={"layout": ["overlay"], "photo": ["@set"]}),
        opt("xlim", "X 軸範圍", "range", "座標軸", hideIf={"layout": ["overlay"], "photo": ["@set"]}),
        opt("ylim", "Y 軸範圍", "range", "座標軸", hideIf={"layout": ["overlay"], "photo": ["@set"]}),
        # 排列放在「數據」最上面當切換鈕；照片從「加入」加（和區域並列），掃描線在畫布上直接拖
        opt("layout", "排列", "choice", "曲線", choices=[["overlay", "疊加"], ["stack", "分格"]],
            help="疊加：畫在同一格；分格：每個元素一格"),
        opt("smooth", "平滑", "choice", "曲線", choices=SMOOTH_CHOICES, help="移動平均；計數雜訊大時用"),
        opt("normalize", "各自歸一化", "toggle", "曲線", help="每個元素各自歸一化"),
        opt("names", "元素名稱", "choice", "曲線", choices=[["legend", "圖例"], ["direct", "寫在線的尾端"]],
            showIf={"layout": ["overlay"]}),
        opt("legend", "圖例位置", "choice", "曲線", choices=LEGEND_CHOICES,
            showIf={"layout": ["overlay"], "names": ["legend"]}),
        opt("regions_show", "區域", "toggle", "區域"),
        opt("boundaries", "交界虛線", "toggle", "區域", requires="regions_show", hideIf={"layout": ["overlay"], "photo": ["@set"]}),
        opt("mark_style", "掃描線粗細", "marks", "區域", placeholder="lw", help="照片上掃描線的粗細"),
    ] + common_look(),
    "photo": {"key": "photo", "title": "照片", "stripRatio": STRIP_RATIO},
    "render": render_linescan,
    "defaults": {
        "template": "linescan", "name": "線掃", "mode": "default",
        "tables": {"default:profile": T(["x"] + _LS_ELEMS, _LS_ROWS),
                   "default:regions": T(["x0", "x1", "label"], [[0, 1.0, "Al$_{2}$O$_{3}$"], [1.0, 4.7, "Coating"],
                                                                [4.7, 6.2, "IDZ"], [6.2, 12, "Substrate"]])},
        "options": {"xlabel": "Distance (μm)", "ylabel": "Intensity (counts)", "layout": "stack", "smooth": "3",
                    "names": "legend", "photo": "data/12_linescan_sem.png", "strip_pos": "top",
                    "scan": [0.125, 0.5, 0.875, 0.5], "strip_h": 0.125, "strip_lock": True, "scan_color": "yellow",
                    "normalize": False, "legend": "best", "regions_show": True, "boundaries": True,
                    "palette": "okabe", "journal": "acs", "width": "single", "font": 7},
    },
}


# ════════════════════════════════════════════════════════════════════
# 照片＋比例尺（SEM／TEM／光學照片）
#   比例：先讀照片裡的資訊（FEI／Thermo、Zeiss、Tescan 的 TIFF 標籤；Hitachi、JEOL 同名 .txt），
#   讀不到就找照片下方資訊列裡原本的比例尺（App 用 macOS 內建的文字辨識讀數字），再不行就自己量。
#   資訊列：有資訊就照掃描範圍的高度切掉，沒有就看「整列幾乎同一個顏色」從下往上找。
#   比例尺照 Nature 等期刊的做法：用比例尺不用放大倍率、向量畫（不燒進照片）、長度取 1／2／5 的整數、約寬的 1/5。
# ════════════════════════════════════════════════════════════════════
UNIT_NM = {"pm": 1e-3, "nm": 1.0, "um": 1e3, "µm": 1e3, "μm": 1e3, "mm": 1e6, "m": 1e9}
# 「原始 」多一個空格：英文是 Original，和分峰數據的「原始」（Raw）分開翻
ASPECT_CHOICES = [["orig", "原始 "], ["1:1", "1:1"], ["5:4", "5:4"], ["4:3", "4:3"], ["3:2", "3:2"], ["16:9", "16:9"],
                  ["4:5", "4:5（直）"], ["3:4", "3:4（直）"], ["2:3", "2:3（直）"]]
SB_STYLES = [["classic", "經典"], ["side", "字在旁邊"], ["box", "底框"], ["ticks", "端點刻度"], ["outline", "描邊"]]
SEM_REF_MM = 127.0          # 放大倍率的基準：1× 時的視野寬（4×5 吋拍立得照片寬 127 mm，SEM 的傳統定義）
SB_POS = ["lower right", "lower left", "upper right", "upper left"]


def _len_nm(text):
    """「5.00 µm」「500nm」「2 um」→ nm；讀不懂回傳 None"""
    m = re.search(r"([\d]+(?:[.,]\d+)?)\s*(pm|nm|µm|μm|um|mm)\b", str(text or ""))
    return float(m.group(1).replace(",", ".")) * UNIT_NM[m.group(2)] if m else None


def _ini(text):
    out, sec = {}, ""
    for ln in str(text).splitlines():
        ln = ln.strip()
        if ln.startswith("[") and ln.endswith("]"):
            sec = ln[1:-1]; out.setdefault(sec, {})
        elif "=" in ln:
            k, v = ln.split("=", 1); out.setdefault(sec, {})[k.strip()] = v.strip()
    return out


def photo_meta(path):
    """照片的大小、每像素幾 nm、從哪裡讀到、資訊列從第幾列開始、原本的比例尺在哪"""
    p = _photo_path(path)
    if p is None:
        return None
    from PIL import Image
    im = Image.open(p)
    W, H = im.size
    tags = dict(getattr(im, "tag_v2", {}) or {})
    txt = lambda v: v.decode("latin-1", "ignore") if isinstance(v, bytes) else str(v)   # noqa: E731
    nm, src, scan_h, mag = None, None, None, None
    if 34682 in tags:                                   # FEI／Thermo Fisher：INI 文字
        ini = _ini(txt(tags[34682]))
        try:
            nm = float(ini.get("Scan", {}).get("PixelWidth")) * 1e9
        except (TypeError, ValueError):
            try:
                nm = float(ini["EBeam"]["HFW"]) / float(ini["Image"]["ResolutionX"]) * 1e9
            except (KeyError, TypeError, ValueError, ZeroDivisionError):
                nm = None
        try:
            ry = int(float(ini.get("Image", {}).get("ResolutionY")))
            scan_h = ry if 0 < ry < H else None
        except (TypeError, ValueError):
            pass
        try:                                            # 倍率＝螢幕上的寬 ÷ 視野寬（FEI 自己顯示的倍率就是這樣算的）
            hfw = float(ini.get("EBeam", {}).get("HFW") or ini.get("Scan", {}).get("HorFieldsize"))
            mag = float(ini["Image"]["MagCanvasRealWidth"]) / hfw
        except (KeyError, TypeError, ValueError, ZeroDivisionError):
            mag = None
        src = tr("FEI／Thermo 資訊")
    elif 34118 in tags:                                 # Zeiss：「Image Pixel Size = 2.4 nm」
        t = txt(tags[34118])
        m = re.search(r"Image Pixel Size\s*=\s*([\d.]+\s*(?:pm|nm|µm|μm|um|mm))", t)
        if m:
            nm = _len_nm(m.group(1))
        else:
            m = re.search(r"Pixel Size\s*=\s*([\d.]+\s*(?:pm|nm|µm|μm|um|mm))", t)
            nm = _len_nm(m.group(1)) * 1024 / W if m else None
        mz = re.search(r"\bMag\s*=\s*([\d.]+)\s*(K?)\s*X", t)     # Zeiss：「Mag = 10.00 K X」
        if mz:
            mag = float(mz.group(1)) * (1000 if mz.group(2) else 1)
        src = tr("Zeiss 資訊")
    elif 50431 in tags:                                 # Tescan：PixelSizeX=（公尺）
        m = re.search(r"PixelSizeX\s*=\s*([0-9.eE+-]+)", txt(tags[50431]))
        nm, src = (float(m.group(1)) * 1e9, tr("Tescan 資訊")) if m else (None, None)
    if nm is None:                                      # Hitachi、JEOL：同名 .txt
        for side in (p.with_suffix(".txt"), p.with_suffix(".TXT")):
            if not side.exists():
                continue
            t = side.read_text(errors="ignore")
            mm_ = (re.search(r"^Magnification\s*=\s*([\d.]+)", t, re.M) or re.search(r"\$CM_MAG\s+([\d.]+)", t)
                   or re.search(r"^_Mag\s+([\d.]+)", t, re.M))
            if mm_ and float(mm_.group(1)) > 0:
                mag = float(mm_.group(1))                   # Hitachi Magnification=、JEOL $CM_MAG
            m = re.search(r"^PixelSize\s*=\s*([\d.]+)", t, re.M)
            if m:
                nm, src = float(m.group(1)), tr("Hitachi 資訊")
                m2 = re.search(r"^DataSize\s*=\s*(\d+)\s*x\s*(\d+)", t, re.M)
                if m2 and int(m2.group(2)) < H:
                    scan_h = int(m2.group(2))
            m3 = re.search(r"^_MicronsPerPixX\s+([\d.]+)", t, re.M)       # EDAX（Genesis）匯出照片的 .txt
            if nm is None and m3 and float(m3.group(1)) > 0:
                nm, src = float(m3.group(1)) * 1000, tr("EDAX 資訊")
            mb, mk = re.search(r"\$\$SM_MICRON_BAR\s+(\d+)", t), re.search(r"\$\$SM_MICRON_MARKER\s+(\S+)", t)
            if nm is None and mb and mk and _len_nm(mk.group(1)):
                nm, src = _len_nm(mk.group(1)) / int(mb.group(1)), tr("JEOL 資訊")
                m2 = re.search(r"\$CM_FULL_SIZE\s+(\d+)\s+(\d+)", t)
                if m2 and int(m2.group(2)) < H:
                    scan_h = int(m2.group(2))
            break
    a = _load_photo(path)
    g = a if a.ndim == 2 else a.mean(2)
    if scan_h is None:
        scan_h = find_databar(g)
    bar = find_old_bar(g, scan_h, strict=not scan_h)
    m_ = re.search(r"(?<![\d.])(\d{2,6})\s*[xX×](?![a-zA-Z])", p.stem)   # 檔名裡的倍率（例如 10-1000X-1）
    mag_name = int(m_.group(1)) if m_ else None
    content = find_borders(g, scan_h or H)
    ov = None if scan_h else find_overlay(g)
    if ov and ov < content[3]:
        content[3] = ov
    return {"w": W, "h": H, "nm": nm, "source": src, "scan_h": scan_h, "bar": bar,
            "content": content, "overlay": ov, "mag_name": mag_name, "mag": mag, "path": str(p)}




# ── 自動找交界（分界線）──────────────────────────────────────────────
# 參考：Mortensen & Barrett 1995 Intelligent Scissors（最佳路徑＋照點的那裡「學」交界長什麼樣）、
# Martin, Fowlkes & Malik 2004 Pb（兩側半窗的亮度、紋理差）、Haeker/Garvin 2007–09 OCT 分層的 graph search
# （除了邊緣，還看「兩側的區域像不像」：in-region cost）。
# 做法：照片縮到約 640 寬，算三種特徵（細的亮度、平滑的亮度、粗糙度）；在點的那裡取上下兩側的樣子；
# 把整張照片分成「像下面那側」「像上面那側」，只留和點的那裡連在一起的那一塊（例如整片基材），
# 線就沿著「橫跨最寬的那一塊」的邊走（基材的頂、焊料的底），不會被中間的小顆粒、孔洞帶走；
# 再加上兩側半窗的差（和點的那裡同一種變化）定準位置，最後用動態規劃找一條平順的路。
# 點好幾個點（錨點）：線一定經過每個點，每個點學到的樣子只管它附近。

def _box1(a, r, axis):
    if r < 1:
        return a
    n = a.shape[axis]
    pad = [(0, 0)] * a.ndim
    pad[axis] = (r + 1, r)
    c = np.cumsum(np.pad(a, pad, mode="edge"), axis=axis)
    return (np.take(c, np.arange(2 * r + 1, 2 * r + 1 + n), axis=axis) - np.take(c, np.arange(n), axis=axis)) / (2 * r + 1)


def _fblur(a, r):
    """快的方框模糊兩次（≈高斯），累加和做的"""
    for _ in range(2):
        a = _box1(_box1(a, r, 0), r, 1)
    return a


def _colmean(a, lo, hi):
    """每一列 y：a[y+lo : y+hi] 的平均（直的方向），超出邊界用邊緣值"""
    h = a.shape[0]
    pad = max(abs(lo), abs(hi)) + 1
    c = np.vstack([np.zeros((1, a.shape[1])), np.cumsum(np.pad(a, ((pad, pad), (0, 0)), mode="edge"), 0)])
    ys = np.arange(h) + pad
    return (c[ys + hi] - c[ys + lo]) / (hi - lo)


def _mad(v):
    return float(np.median(np.abs(v - np.median(v))) * 1.4826 + 1e-6)


_TRACE_CACHE = {}
_TRACE_RR, _TRACE_HW, _TRACE_DP = 6, 4, 0.06


def _trace_feats(path, area):
    """縮小的灰階、細亮度、[平滑亮度, 粗糙度]（都標準化）；同一張照片重複點不用重算"""
    p = _photo_path(path)
    key = (str(p), tuple(area or ()), p.stat().st_mtime if p else 0)
    if key in _TRACE_CACHE:
        return _TRACE_CACHE[key]
    a = _load_photo(path)
    if a is None:
        return None
    g = a.astype(float) if a.ndim == 2 else a[..., :3].astype(float).mean(2)
    H0, W0 = g.shape
    ax0, ay0, ax1, ay1 = area or (0, 0, 1, 1)
    X0, Y0, X1, Y1 = int(ax0 * W0), int(ay0 * H0), int(np.ceil(ax1 * W0)), int(np.ceil(ay1 * H0))
    g = g[Y0:Y1, X0:X1]
    f = max(1, int(np.ceil(max(g.shape) / 640)))
    if f > 1:
        hh, ww = g.shape[0] // f * f, g.shape[1] // f * f
        g = g[:hh, :ww].reshape(hh // f, f, ww // f, f).mean((1, 3))
    I1 = _fblur(g, 1)
    I3 = _fblur(g, 3)
    T = _fblur(np.abs(g - _fblur(g, 2)), 3)
    sI, sT = _mad(I3), _mad(T)
    out = dict(W0=W0, H0=H0, X0=X0, Y0=Y0, f=f, h=g.shape[0], w=g.shape[1],
               I1=(I1 - np.median(I3)) / sI, F=np.stack([(I3 - np.median(I3)) / sI, (T - np.median(T)) / sT]))
    if len(_TRACE_CACHE) > 6:
        _TRACE_CACHE.pop(next(iter(_TRACE_CACHE)))
    _TRACE_CACHE[key] = out
    return out


def _fill_runs(mask, seed, axis):
    """沿著 axis 每一段連續的 mask：段裡有 seed 就整段填滿（找連在一起的區域用；橫直交替幾次就收斂）"""
    m = mask if axis == 1 else mask.T
    s = seed if axis == 1 else seed.T
    h, w = m.shape
    start = m & ~np.pad(m, ((0, 0), (1, 0)))[:, :-1]
    rid = np.cumsum(start.ravel()).reshape(h, w) * m
    hit = np.bincount(rid.ravel(), weights=(s & m).ravel().astype(float), minlength=int(rid.max()) + 1) > 0
    hit[0] = False
    out = hit[rid]
    return out if axis == 1 else out.T


def _component(mask, seed, iters=40):
    cur = seed & mask
    for _ in range(iters):
        nxt = _fill_runs(mask, _fill_runs(mask, cur, 1), 0)
        if (nxt == cur).all():
            break
        cur = nxt
    return cur


def _trace_score(F, I1, anc, seed=None):
    """每個錨點：學上下兩側的樣子，算「交界在這裡」的分數；好幾個錨點時，各管各的附近、中間平滑過渡。
    seed＝第一次點的錨點：它學到的樣子整條線都還有一點份量（後來的修正點只改它附近，不會把遠處也換成別的交界）"""
    K, h, w = F.shape
    he = 4
    Fe = np.concatenate([I1[None], F[1:]])
    D = np.stack([_colmean(Fe[k], 1, he + 1) - _colmean(Fe[k], -he, 0) for k in range(Fe.shape[0])])
    Ss = []
    for x, y in anc:
        xa, xb = max(0, x - 8), min(w, x + 9)
        A = F[:, max(0, y - 12):max(1, y - 2), xa:xb].reshape(K, -1)
        B = F[:, min(h - 1, y + 2):min(h, y + 12), xa:xb].reshape(K, -1)
        mA, sa = A.mean(1), np.maximum(A.std(1), 0.25)
        mB, sb = B.mean(1), np.maximum(B.std(1), 0.25)
        dA = (((F - mA[:, None, None]) / sa[:, None, None]) ** 2).mean(0)
        dB = (((F - mB[:, None, None]) / sb[:, None, None]) ** 2).mean(0)
        # 1. 兩側像不像（區域）
        simA, simB = 1 / (1 + dA / 2), 1 / (1 + dB / 2)
        RB = _colmean(simB, 1, 11) - _colmean(simB, -11, -1)
        RA = _colmean(simA, -11, -1) - _colmean(simA, 1, 11)
        # 2. 和點的那裡連在一起的整塊區域：沿著橫跨最寬的那一塊的邊走
        Bm = _fblur(((dB < dA) & (dB < 6)).astype(float), 2) > 0.5
        Am = _fblur(((dA < dB) & (dA < 6)).astype(float), 2) > 0.5
        sB = np.zeros((h, w), bool); sA = np.zeros((h, w), bool)
        sB[min(h - 1, y + 2):min(h, y + 12), max(0, x - 6):x + 7] = True
        sA[max(0, y - 12):max(1, y - 2), max(0, x - 6):x + 7] = True
        CB, CA = _component(Bm, sB).astype(float), _component(Am, sA).astype(float)
        eA, eB = CA.any(0).mean(), CB.any(0).mean()
        RBc = _colmean(CB, 1, 13) - _colmean(CB, -13, -1)
        RAc = _colmean(CA, -13, -1) - _colmean(CA, 1, 13)
        C = (eA ** 2 * RAc + eB ** 2 * RBc) / (eA ** 2 + eB ** 2 + 1e-9)
        # 3. 和點的那裡同一種亮暗、粗糙度變化（定準位置）
        delta = np.concatenate([[float(I1[min(h - 1, y + 2):y + 7, xa:xb].mean() - I1[max(0, y - 6):max(1, y - 1), xa:xb].mean())],
                                (mB - mA)[1:]])
        tol = np.maximum(np.abs(delta) * 0.6, 0.35)
        E = np.exp(-0.5 * (((D - delta[:, None, None]) / tol[:, None, None]) ** 2).mean(0))
        Ss.append(0.5 * (RA + RB) / 2 + C + 0.5 * E)
    if len(Ss) == 1:
        S = Ss[0]
    else:
        X = np.arange(w)
        Wt = np.array([np.exp(-0.5 * ((X - x) / (0.12 * w)) ** 2) + (0.25 if (x, y) == seed else 0.0) for x, y in anc]) + 1e-12
        Wt /= Wt.sum(0)
        S = sum(Wt[j][None, :] * Ss[j] for j in range(len(Ss)))
    return _box1(S, 1, 1)


def _trace_dp(S, anc, extend):
    """動態規劃：每往旁邊一格，最多上下移 4 格（移越多扣越多），找總分最高、經過每個錨點的路"""
    h, w = S.shape
    m, l1, l2 = 4, 0.06, 0.02
    idx = np.arange(h)

    def walk(xa, ya, xb, yb=None):
        step = 1 if xb >= xa else -1
        xs = list(range(xa, xb + step, step))
        cost = np.full(h, -np.inf)
        cost[ya] = S[ya, xa]
        back = []
        for x in xs[1:]:
            best = np.full(h, -np.inf)
            arg = np.zeros(h, dtype=int)
            for d in range(-m, m + 1):
                sh = np.full(h, -np.inf)
                if d > 0:
                    sh[d:] = cost[:h - d]
                elif d < 0:
                    sh[:d] = cost[-d:]
                else:
                    sh = cost.copy()
                c = sh - l1 * abs(d) - l2 * d * d
                upd = c > best
                best[upd] = c[upd]
                arg[upd] = (idx - d)[upd]
            cost = best + S[:, x]
            back.append(arg)
        y = int(np.argmax(cost)) if yb is None else int(yb)
        out = [y]
        for arg in reversed(back):
            y = int(arg[y])
            out.append(y)
        out.reverse()
        return xs, out

    XS, YS = [], []
    if extend:
        xl, yl = walk(anc[0][0], anc[0][1], 0)
        XS += xl[::-1][:-1]; YS += yl[::-1][:-1]
    for (xa, ya), (xb, yb) in zip(anc[:-1], anc[1:]):
        if xb != xa:
            xs, ys = walk(xa, ya, xb, yb)
            XS += xs[:-1]; YS += ys[:-1]
    XS.append(anc[-1][0]); YS.append(anc[-1][1])
    if extend:
        xr, yr = walk(anc[-1][0], anc[-1][1], w - 1)
        XS += xr[1:]; YS += yr[1:]
    return np.array(XS), np.array(YS)


def trace_edge(path, pts, area=None, extend=True):
    """沿著照片上的交界畫分界線。pts＝錨點（原圖寬高的比例，一個以上）：線一定經過每個點；
    extend＝從最左（上）的錨點一路畫到照片邊、最右（下）的也是（點一下）；False＝只畫錨點之間（拖一段）。
    area＝只在這個範圍裡找（裁切範圍）。回傳折線（原圖寬高的比例）"""
    if not pts:
        return None
    if isinstance(pts[0], (int, float)):
        pts = [pts]
    ft = _trace_feats(path, area)
    if ft is None:
        return None
    f, X0, Y0, W0, H0 = ft["f"], ft["X0"], ft["Y0"], ft["W0"], ft["H0"]
    anc = [((x * W0 - X0) / f - 0.5, (y * H0 - Y0) / f - 0.5) for x, y in pts]
    if len(anc) >= 2:
        a = np.array(anc)
        cands = [bool(np.ptp(a[:, 0]) >= np.ptp(a[:, 1]))]
    else:
        cands = [True, False]                            # 只點一下：橫的、直的都試，取比較像交界的（偏好橫的）
    best = None
    for horiz in cands:
        F, I1 = (ft["F"], ft["I1"]) if horiz else (ft["F"].transpose(0, 2, 1), ft["I1"].T)
        h, w = I1.shape
        aa = anc if horiz else [(y, x) for x, y in anc]
        aa0 = [(int(np.clip(round(x), 0, w - 1)), int(np.clip(round(y), 0, h - 1))) for x, y in aa]   # 點的順序（第一個＝最先點的）
        aa = sorted(aa0)
        ref = []                                         # 錨點在 ±3 格內對準變化最大的地方（只動一點點：照他點的）
        RR, HW, DP = _TRACE_RR, _TRACE_HW, _TRACE_DP     # 點偏一點（交界本來就有寬度、會模糊）：在 ±RR 格內對準變化最大、離點的地方近的
        for x, y in aa:
            lo, hi = max(HW, y - RR), min(h - HW - 1, y + RR)
            if hi < lo:
                ref.append((x, y)); continue
            xa, xb = max(0, x - 3), min(w, x + 4)
            v = [(abs(I1[yy + 1:yy + HW + 1, xa:xb].mean() - I1[yy - HW:yy, xa:xb].mean())
                  + abs(F[1, yy + 1:yy + HW + 1, xa:xb].mean() - F[1, yy - HW:yy, xa:xb].mean())) * (1 - DP * abs(yy - y))
                 for yy in range(lo, hi + 1)]
            ref.append((x, lo + int(np.argmax(v))))
        seed = ref[aa.index(aa0[0])] if aa0 else None
        aa = []
        for x, y in ref:                                 # 同一欄只留一個
            if not aa or aa[-1][0] != x:
                aa.append((x, y))
        S = _trace_score(F, I1, aa, seed)
        xs, ys = _trace_dp(S, aa, extend)
        q = float(np.mean(S[ys, xs])) * (1.0 if horiz else 0.75)
        if best is None or q > best[0]:
            best = (q, horiz, xs, ys)
    _, horiz, xs, ys = best
    P = np.c_[xs, ys].astype(float)
    k = 5                                                # 稍微平滑（交界本身有雜訊）
    if len(P) > 2 * k:
        P[:, 1] = np.convolve(np.pad(P[:, 1], k // 2, mode="edge"), np.ones(k) / k, mode="valid")
    P = _rdp(P, 0.7)
    if not horiz:
        P = P[:, ::-1]
    return [[round((X0 + (x + 0.5) * f) / W0, 5), round((Y0 + (y + 0.5) * f) / H0, 5)] for x, y in P]


def locate_photo(big, small, ratio=None, area=None, small_area=None):
    """在低倍照片（big）裡找高倍照片（small）拍的位置（放大區域、面掃的範圍）：
    兩張都先去掉資訊列，小的照倍率縮到大的比例（不知道倍率就試一串大小），用正規化互相關（NCC）比對。
    ratio＝小照片的 1 像素等於大照片的幾像素（倍率比 × 寬度比）。回傳 {box: [x0, y0, x1, y1]（大照片寬高的比例）, score}；
    比對分數太低（不是同一個地方）回傳 None"""
    A, B = _load_photo(big), _load_photo(small)
    if A is None or B is None:
        return None
    if ratio is None or area is None or small_area is None:     # 照片資訊：去掉資訊列、照每像素大小（或倍率）算縮放
        mb, ms = photo_meta(big) or {}, photo_meta(small) or {}

        def carea(m):
            c = m.get("content")
            return [c[0] / m["w"], c[1] / m["h"], c[2] / m["w"], c[3] / m["h"]] if c and m.get("w") else None
        area = area or carea(mb)
        small_area = small_area or carea(ms)
        if ratio is None:
            if mb.get("nm") and ms.get("nm"):
                ratio = float(ms["nm"]) / float(mb["nm"])
            elif mb.get("mag") and ms.get("mag"):
                ratio = float(mb["mag"]) * mb["w"] / (float(ms["mag"]) * ms["w"])
    A = A.astype(float) if A.ndim == 2 else A[..., :3].astype(float).mean(2)
    B = B.astype(float) if B.ndim == 2 else B[..., :3].astype(float).mean(2)
    H0, W0 = A.shape
    ax0, ay0, ax1, ay1 = area or (0, 0, 1, 1)
    X0, Y0 = int(ax0 * W0), int(ay0 * H0)
    A = A[Y0:int(np.ceil(ay1 * H0)), X0:int(np.ceil(ax1 * W0))]
    if small_area:
        bh, bw = B.shape
        B = B[int(small_area[1] * bh):int(np.ceil(small_area[3] * bh)), int(small_area[0] * bw):int(np.ceil(small_area[2] * bw))]
    s = min(1.0, 700 / max(A.shape))                     # 大照片縮到約 700 寬（快）
    from PIL import Image

    def rs(a, k):
        return np.asarray(Image.fromarray(a.astype(np.float32)).resize((max(8, int(a.shape[1] * k)), max(8, int(a.shape[0] * k))),
                                                                        Image.BILINEAR), dtype=float)
    As = rs(A, s)
    c1 = np.cumsum(np.cumsum(np.pad(As, ((1, 0), (1, 0))), 0), 1)
    c2 = np.cumsum(np.cumsum(np.pad(As * As, ((1, 0), (1, 0))), 0), 1)
    FA = None

    def ncc(P):
        nonlocal FA
        h, w = P.shape
        H, W = As.shape
        if h >= H - 2 or w >= W - 2 or h < 12 or w < 12:
            return None
        P = (P - P.mean()) / (P.std() + 1e-9)
        if FA is None:
            FA = np.fft.rfft2(As)
        num = np.fft.irfft2(FA * np.fft.rfft2(P[::-1, ::-1], s=(H, W)), s=(H, W))[h - 1:, w - 1:]
        box = lambda c: c[h:, w:] - c[:-h, w:] - c[h:, :-w] + c[:-h, :-w]   # noqa: E731
        s1, s2 = box(c1), box(c2)
        var = np.maximum(s2 - s1 * s1 / (h * w), 1e-6 * h * w)
        m = num[:var.shape[0], :var.shape[1]] / np.sqrt(var) / np.sqrt(h * w)
        i = np.unravel_index(int(np.argmax(m)), m.shape)
        mm = m.copy()                                    # 第二好的位置（離最好的半個框以外）：差不多好＝照片太均勻、找不準
        mm[max(0, i[0] - h // 2):i[0] + h // 2 + 1, max(0, i[1] - w // 2):i[1] + w // 2 + 1] = -1
        return float(m[i]), int(i[1]), int(i[0]), float(mm.max())

    ks = list(ratio * np.array([0.92, 0.96, 1.0, 1.04, 1.08])) if ratio else list(np.geomspace(0.12, 0.7, 20))
    best = None
    for k in ks:
        r = ncc(rs(B, k * s))
        if r and (best is None or r[0] > best[0]):
            best = (r[0], k, r[1], r[2], r[3])
    if best and not ratio:                               # 沒有倍率：在最好的附近再細找一次
        for k in best[1] * np.array([0.95, 0.975, 1.025, 1.05]):
            r = ncc(rs(B, k * s))
            if r and r[0] > best[0]:
                best = (r[0], k, r[1], r[2], r[3])
    # 要夠像，也要夠「獨特」（第二好的位置明顯比較差）；不知道倍率時要求更高（大小也是猜的）
    if best is None or best[0] < (0.4 if ratio else 0.6) or best[0] - best[4] < 0.1:
        return None
    sc, k, x, y, _ = best
    bw, bh = B.shape[1] * k, B.shape[0] * k              # 大照片（裁過）的像素
    x0, y0 = X0 + x / s, Y0 + y / s
    cl = lambda v: round(float(min(1.0, max(0.0, v))), 5)   # noqa: E731
    return {"box": [cl(x0 / W0), cl(y0 / H0), cl((x0 + bw) / W0), cl((y0 + bh) / H0)], "score": round(float(sc), 3)}


def _rdp(pts, eps):
    """把折線簡化成少一點的點（Ramer–Douglas–Peucker）"""
    if len(pts) < 3:
        return pts
    a, b = pts[0], pts[-1]
    d = b - a
    L = np.hypot(*d) or 1e-9
    dist = np.abs(d[0] * (pts[:, 1] - a[1]) - d[1] * (pts[:, 0] - a[0])) / L
    i = int(np.argmax(dist))
    if dist[i] > eps:
        return np.vstack([_rdp(pts[:i + 1], eps)[:-1], _rdp(pts[i:], eps)])
    return np.vstack([a, b])


def find_overlay(g):
    """畫在照片裡的資訊（例如 Hitachi 把「x500 SE」和虛線比例尺直接疊在照片下方）：純白的像素只出現在下方一小段。
    回傳要裁到哪一列（那段字的上面再留一點）；找不到＝None"""
    q = np.round(g).astype(np.int32)
    H, W = q.shape
    cnt = (q >= 254).sum(1)
    top = cnt[: int(0.8 * H)].sum()
    rows = np.where(cnt[int(0.8 * H):] > 0)[0] + int(0.8 * H)
    if top > 0.0002 * W * H or len(rows) < 6 or cnt[rows].sum() < 0.01 * W:
        return None
    return int(max(0, rows.min() - 0.012 * H))


def parse_edax_linescan(path, table=None):
    """EDAX（Genesis／TEAM）匯出的線掃 csv：前面一段資訊（Start、End＝掃描線在照片上的像素、ImageRes、FieldSize、Mag），
    後面是表格（Point, Distance, 各元素…, SE1）。TEAM 也會匯出成 .xls，內容一樣：先讀好的表從 table 傳進來。
    回傳 (欄名, 每列, 資訊)；不是這種檔案回傳 None"""
    if table is None:
        raw = Path(path).read_bytes().decode("latin-1", "ignore").replace("\r\n", "\n").replace("\r", "\n")
        lines = [[c.strip() for c in ln.split(",")] for ln in raw.split("\n") if ln.strip()]
    else:
        lines = [["" if v is None or v != v else f"{v:.10g}" if isinstance(v, float) else str(v).strip() for v in r] for r in table.values.tolist()]
        lines = [r for r in lines if any(r)]
    if not lines or not lines[0][0].startswith("LScanVer"):
        return None
    meta, head_i = {}, None
    for i, cells in enumerate(lines):
        if cells[0] == "Point":
            head_i = i; break
        vals = [c for c in cells[1:] if c]
        meta[cells[0]] = vals
    if head_i is None:
        return None
    head = lines[head_i]
    di = next((j for j, h in enumerate(head) if h.startswith("Distance")), 1)
    stop = next((j for j, h in enumerate(head) if j > di and h in ("", "Image")), len(head))      # 再右邊是自己加的計算欄，不是儀器的
    keep = [j for j, h in enumerate(head[:stop]) if j != di and h not in ("Point", "") and not re.fullmatch(r"(SE|BSE|BS)\d*", h)]
    names = []
    for j in keep:                                      # NbL、W L、FeK → Nb、W、Fe
        m = re.fullmatch(r"([A-Z][a-z]?)\s*([KLM]\w*)?", head[j])
        names.append(m.group(1) if m else head[j])
    rows = []
    for c in lines[head_i + 1:]:
        if len(c) <= max(keep + [di]) or not c[di]:
            continue
        rows.append([c[di]] + [c[j] for j in keep])
    info = {}
    kind = "".join(meta.get("Data Type", [])[:1]).lower()      # ZafAt、ZafWt…：已經換算成成分
    info["unit"] = "at%" if kind.endswith("at") else "wt%" if kind.endswith("wt") else None
    try:
        info["start"] = [float(v) for v in meta["Start"][:2]]
        info["end"] = [float(v) for v in meta["End"][:2]]
        info["res"] = [float(v) for v in meta["ImageRes"][:2]]
        info["field_mm"] = [float(v) for v in meta.get("FieldSize", [])[:2]]
        info["mag"] = float(meta["Mag"][0]) if meta.get("Mag") else None
    except (KeyError, ValueError, IndexError):
        pass
    img = None                                          # 同名的照片（1.csv → 1.bmp），找不到就 X_1.bmp
    pp = Path(path)
    for stem in (pp.stem, pp.stem.split("_")[0]):
        for ext in (".bmp", ".tif", ".tiff", ".png", ".jpg"):
            c_ = pp.with_name(stem + ext)
            if c_.exists():
                img = str(c_); break
        if img:
            break
    info["image"] = img
    return ["Distance (μm)"] + names, rows, info


def find_borders(g, bottom):
    """照片四邊的黑邊（或白邊）：整列／整欄幾乎同一個顏色、又很暗或很亮。回傳照片內容的範圍 [x0, y0, x1, y1]"""
    q = np.round(g[:bottom]).astype(np.int32)
    H, W = q.shape

    def flat(line):
        c = np.bincount(line, minlength=256)
        v = int(c.argmax())
        return c[v] / len(line) >= 0.9 and (v <= 30 or v >= 225)

    x0 = 0
    while x0 < W * 0.3 and flat(q[:, x0]):
        x0 += 1
    x1 = W
    while x1 > W * 0.7 and flat(q[:, x1 - 1]):
        x1 -= 1
    y0 = 0
    while y0 < H * 0.3 and flat(q[y0, x0:x1]):
        y0 += 1
    y1 = H
    while y1 > H * 0.7 and flat(q[y1 - 1, x0:x1]):
        y1 -= 1
    ok = lambda k, n: k >= max(3, 0.01 * n)            # noqa: E731  太細的不算（雜訊）
    return [x0 if ok(x0, W) else 0, y0 if ok(y0, H) else 0,
            x1 if ok(W - x1, W) else W, y1 if ok(H - y1, H) else H]


def photo_scale(o, meta):
    """每像素幾 nm：看選的來源——照片資訊、放大倍率（照 1× 視野寬換算）、視野寬（HFW）、自己量的"""
    W = meta["w"]
    src = o.get("scale_src") or ("meta" if meta.get("nm") else "measure")
    try:
        if src == "mag" and float(o.get("mag") or 0) > 0:
            return float(o.get("ref_mm") or SEM_REF_MM) * 1e6 / (float(o["mag"]) * W)
        if src == "hfw" and float(o.get("hfw_um") or 0) > 0:
            return float(o["hfw_um"]) * 1e3 / W
        if src == "measure" and float(o.get("nm") or 0) > 0:
            return float(o["nm"])
    except (TypeError, ValueError):
        pass
    return float(meta.get("nm") or 0) if src == "meta" else 0.0


def find_databar(g):
    """下方的資訊列：從最底下往上，整列大部分是同一個顏色（純黑、純白、平的灰）就算資訊列。
    SEM 影像有雜訊，幾乎不會整列同一個值。回傳資訊列從第幾列開始（找不到＝None）"""
    H, W = g.shape
    q = np.round(g).astype(np.int32)
    flat = np.array([np.bincount(q[r], minlength=256).max() / W for r in range(H)])
    r = H
    while r > 0 and r > H * 0.65 and (flat[r - 1] >= 0.35 or (r < H and flat[max(0, r - 3):r].mean() >= 0.35)):
        r -= 1
    k = H - r
    if k < max(8, 0.025 * H):
        return None
    while r < H and flat[r] >= 0.9 and r + 1 < H and abs(q[r].mean() - q[r + 1].mean()) > 60:   # 分隔線算資訊列
        r += 1
    return int(r)


def find_old_bar(g, scan_h, strict=False):
    """照片上原本的比例尺（一條實心的橫線）：先在資訊列裡找，沒有資訊列就找下方 1/4。回傳 [x0, y, x1, 粗細]。
    strict（沒有資訊列時）：只認幾乎純白／純黑、上下邊很清楚的線（照片裡的暗帶、晶界、縫隙不算）"""
    H, W = g.shape
    y0 = scan_h if scan_h else int(H * 0.75)
    reg = np.round(g[y0:]).astype(np.int32)
    if reg.size == 0:
        return None
    bg = np.bincount(reg.ravel(), minlength=256).argmax()
    on = (reg >= 245) | (reg <= 8) if strict else np.abs(reg - bg) > 90
    best = None
    for r in range(on.shape[0]):
        row = np.r_[False, on[r], False]
        d = np.diff(row.astype(np.int8))
        st, en = np.where(d == 1)[0], np.where(d == -1)[0]
        for a_, b_ in zip(st, en):
            if a_ == 0 or b_ >= W:                       # 碰到照片左右邊：是一塊區域，不是比例尺
                continue
            if 0.04 * W <= b_ - a_ <= 0.6 * W and (best is None or b_ - a_ > best[2] - best[0] + 2):
                best = [int(a_), r, int(b_)]
    if best is None:
        return None
    a_, r, b_ = best                                    # 粗細：上下幾列都是同一段
    t = 1
    while r + t < on.shape[0] and on[r + t, a_ + 1:b_ - 1].mean() > 0.9:
        t += 1
    if t > 0.05 * H or r + t >= on.shape[0]:            # 太粗（是一塊）、或一直延伸到最底下：不是線
        return None
    if strict:                                          # 線的上下一列要和線差很多（畫上去的線邊很清楚）
        seg = reg[r:r + t, a_:b_].mean()
        above = reg[r - 1, a_:b_].mean() if r > 0 else None
        below = reg[r + t, a_:b_].mean()
        if above is None or abs(seg - above) < 80 or abs(seg - below) < 80:
            return None
    return [a_, y0 + r, b_, t]


def photo_mag(o, meta):
    """這張照片自己的倍率（整張寬）：打的倍率 → 儀器記的 → 檔名寫的；都沒有＝None"""
    try:
        if (o.get("scale_src") or "") == "mag" and float(o.get("mag") or 0) > 0:
            return float(o["mag"])
    except (TypeError, ValueError):
        pass
    return float(meta.get("mag") or meta.get("mag_name") or 0) or None


def _crop_px(o, meta, nm=0.0):
    """要用的範圍（原圖像素）：自己裁過就用它；沒有就是去掉資訊列和黑邊，再照比例從中間裁；
    打了視野寬（crop_fw，μm）就裁成那麼寬（不拉伸，只是裁小）"""
    W, H = meta["w"], meta["h"]
    c = o.get("crop")
    if isinstance(c, (list, tuple)) and len(c) == 4:
        x0, y0, x1, y1 = [float(v) for v in c]
        x0, x1 = sorted((max(0, x0 * W), min(W, x1 * W)))
        y0, y1 = sorted((max(0, y0 * H), min(H, y1 * H)))
        if x1 - x0 > 8 and y1 - y0 > 8:
            return int(x0), int(y0), int(x1), int(y1)
    x0, y0, x1, y1 = meta.get("content") or [0, 0, W, meta.get("scan_h") or H]
    asp = o.get("aspect_ratio", "orig")
    if asp and asp != "orig" and ":" in str(asp):
        a, b = [float(v) for v in str(asp).split(":")]
        want = b / a                                    # 高÷寬
        w, h = x1 - x0, y1 - y0
        if h / w > want:
            nh = w * want; y0 += (h - nh) / 2; y1 = y0 + nh
        else:
            nw = h / want; x0 += (w - nw) / 2; x1 = x0 + nw
    fw = float(o.get("crop_fw") or 0)
    cm = float(o.get("crop_mag") or 0)                  # 目標倍率：框寬＝原寬 × 原倍率 ÷ 目標倍率（和儀器自己的倍率一致）
    want_px = fw * 1e3 / nm if fw > 0 and nm > 0 else 0
    if cm > 0:
        own = photo_mag(o, meta)
        if own:
            want_px = W * own / cm
        elif nm > 0:                                    # 不知道原倍率：照 1× 視野寬換算
            want_px = float(o.get("ref_mm") or SEM_REF_MM) * 1e6 / (cm * nm)
    if want_px > 0:
        w, h = x1 - x0, y1 - y0
        nw = min(w, want_px)
        nh = min(h, nw * h / w)
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        x0, x1, y0, y1 = cx - nw / 2, cx + nw / 2, cy - nh / 2, cy + nh / 2
    return int(round(x0)), int(round(y0)), int(round(x1)), int(round(y1))


def _sb_value(nm_len):
    """比例尺上寫的字：1–999 的數字配 nm／μm／mm"""
    if nm_len >= 1e6:
        return nm_len / 1e6, "mm"
    if nm_len >= 1e3:
        return nm_len / 1e3, "μm"
    return nm_len, "nm"


def render_photo(doc):
    o = doc["options"]
    meta = photo_meta(o.get("photo"))
    if meta is None:
        fig, ax, o = setup(doc, aspect=0.75)
        _empty(ax, tr("按「＋照片」選一張顯微照片"))
        return fig
    img = _load_photo(o.get("photo"))
    nm = photo_scale(o, meta)
    x0, y0, x1, y1 = _crop_px(o, meta, nm)
    import matplotlib.pyplot as plt
    if in_panel():                                      # 拼版：照格子的長寬比從中間再裁一點（不拉伸、不留白邊）
        fig, ax, o = setup(doc, aspect=(y1 - y0) / max(1, x1 - x0))
        fw_in, fh_in = fig.get_size_inches()
        pos = ax.get_position()
        cell = (pos.height * fh_in) / max(1e-6, pos.width * fw_in)
        w, h = x1 - x0, y1 - y0
        if h / w > cell * 1.002:
            nh = w * cell; y0 = int(round(y0 + (h - nh) / 2)); y1 = int(round(y0 + nh))
        elif h / w < cell / 1.002:
            nw = h / cell; x0 = int(round(x0 + (w - nw) / 2)); x1 = int(round(x0 + nw))
    sub = img[y0:y1, x0:x1]
    w, h = x1 - x0, y1 - y0
    if in_panel():
        pass
    else:
        _ls_style(o)
        Wmm = fk.width_mm(o.get("width", "single"))
        fig = plt.figure(figsize=(Wmm / 25.4, Wmm * h / w / 25.4), layout="none")
        ax = fig.add_axes([0, 0, 1, 1])
    ax.imshow(sub, cmap=("gray" if sub.ndim == 2 else None), vmin=0, vmax=255, extent=[0, w, h, 0],
              aspect="equal", interpolation="antialiased")
    ax.set_xlim(0, w); ax.set_ylim(h, 0)
    ax.set_axis_off()
    fig._pearlite_photo = (ax, "照片")
    sl = o.get("scanline")                              # 掃描線（線掃的位置）：存成原圖寬高的比例（舊格式；有標註時併進標註）
    if isinstance(sl, (list, tuple)) and len(sl) == 4 and not o.get("marks"):
        W0, H0 = meta["w"], meta["h"]
        xs = [float(sl[0]) * W0 - x0, float(sl[2]) * W0 - x0]
        ys = [float(sl[1]) * H0 - y0, float(sl[3]) * H0 - y0]
        lc = SCAN_COLORS.get(o.get("scanline_color"), SCAN_COLORS["yellow"])
        if o.get("scanline_arrow"):
            ax.annotate("", xy=(xs[1], ys[1]), xytext=(xs[0], ys[0]),
                        arrowprops=dict(arrowstyle="-|>", color=lc, lw=1.2, mutation_scale=8, shrinkA=0, shrinkB=0), zorder=6)
        else:
            ax.plot(xs, ys, color=lc, lw=1.2, solid_capstyle="butt", zorder=6)
    if o.get("marks"):                                   # 標註：點、線、框、圈、箭頭、文字、分界線、量長度
        _draw_marks(fig, ax, sub, w, h, o, meta, x0, y0, nm)
    if o.get("tag"):                                     # 角落的標註（面掃的元素名、HAADF…）
        _photo_tag(fig, ax, sub, w, h, o)
    if nm > 0 and o.get("scalebar", True):
        _micro_bar(fig, ax, sub, w, h, nm, o)
        if in_panel():
            fig.__dict__.setdefault("_pearlite_bars", []).append(
                {"ax": ax, "sub": sub, "w": w, "h": h, "nm": nm, "o": o, "arts": list(fig._pearlite_scalebar)})
    p_ = _photo_path(o.get("photo"))
    if p_ is not None:
        fig.__dict__.setdefault("_pearlite_uses", []).append(
            {"path": str(p_.resolve()), "box": (int(x0), int(y0), int(x1), int(y1)), "nm": float(nm or 0),
             "k": (_PANEL or {}).get("k"), "ax": ax})
    fig._pearlite_twins = []
    return fig


MARK_LW = {"thin": 0.6, "normal": 1.0, "bold": 1.5}          # 標註的粗細（pt）：細、中、粗
_LW_LV = {"thin": 0, "normal": 1, "bold": 2}
_SZ_LV = {"small": 0, "normal": 1, "large": 2}


def _lv_factor(i, table):
    """檔位 → 倍數；超出三檔也可以（單個標註比全部大一檔、全部又是大＝再大一檔）"""
    i = max(-2, min(4, int(i)))
    return table[i + 2]


_LW_F = [0.35, 0.45, 0.6, 1.0, 1.5, 2.0, 2.6]          # 檔位 −2…4 的線寬倍數（0＝細、1＝中、2＝粗）
_SZ_F = [0.55, 0.65, 0.8, 1.0, 1.3, 1.6, 1.9]          # 準星、箭頭頭
_SZ_T = [-2.6, -1.8, -1.0, 0.0, 1.5, 3.0, 4.5]         # 字級加減


def _mark_rel(v, base, levels):
    """單個標註自己調的：「+1」「-1」＝比這張圖的全部粗（大）、細（小）幾檔，全部變了它跟著移；
    舊的寫法（bold 這種）＝相對這張圖原本的全部"""
    if v in (None, ""):
        return 0
    if v in levels:
        return levels[v] - levels.get(base or "normal", 1)
    try:
        return int(v)
    except (TypeError, ValueError):
        return 0
MARK_SIZE = {"small": 0.8, "normal": 1.0, "large": 1.3}       # 大小：準星、箭頭頭、字（小＝字級 −1、大＝字級 +1.5）


def _mark_eff(o, key):
    """標註的粗細（mark_lw）／大小（mark_size）：這張圖自己設的 → 拼版、專案帶下來的（*_inh）→ 中。
    一組圖平常跟著拼版／專案，某張圖自己調過就照它的（像 Figma 的樣式和覆寫）"""
    return (o or {}).get(key) or (o or {}).get(key + "_inh") or "normal"
MARK_COLORS = {"white": "#FFFFFF", "black": "#000000", "yellow": "#FFD400", "cyan": "#3DDCFF",
               "magenta": "#FF4FD8", "red": "#FF3B30"}
_ELEMENTS = set("""H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn Ga Ge As Se Br Kr Rb Sr Y Zr
Nb Mo Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg Tl Pb Bi
Po At Rn Fr Ra Ac Th Pa U Np Pu Am""".split())


def formula_text(t):
    """標註裡的化學式自動下標：Cu6Sn5 → Cu₆Sn₅、Al2O3、(Cu,Ni)6Sn5。每一段都要是元素符號、至少兩個元素、有數字才改；
    已經用 $…$ 自己寫的不動。SE、BSE、IDZ、P1 這種不會被改"""
    t = str(t or "")
    if "$" in t:
        return t
    def fix(m):
        w = m.group(0)
        syms = re.findall(r"[A-Z][a-z]?", w)
        if len(syms) < 2 or not re.search(r"\d", w) or any(x not in _ELEMENTS for x in syms):
            return w
        return re.sub(r"(?<=[A-Za-z)\]])(\d+(?:\.\d+)?)", r"$_{\1}$", w)
    return re.sub(r"(?:[(\[]?[A-Z][a-z]?(?:,[A-Z][a-z]?)*[)\]]?\d*(?:\.\d+)?)+", fix, t)


def _mark_list(o):
    """標註表：[{t, p（原圖寬高的比例，平的 x,y,x,y…）, s 文字, c 顏色, a 箭頭, d 虛線, z 閉合}]。舊的「掃描線」也算一條"""
    out = [m for m in (o.get("marks") or []) if isinstance(m, dict) and m.get("t") and isinstance(m.get("p"), list)]
    sl = o.get("scanline")
    if isinstance(sl, (list, tuple)) and len(sl) == 4 and not any(m["t"] == "line" for m in out):
        out.append({"t": "line", "p": list(sl), "a": bool(o.get("scanline_arrow")), "c": o.get("scanline_color") or "yellow"})
    return out


def _draw_marks(fig, ax, sub, w, h, o, meta, x0, y0, nm):
    """在照片上畫標註（參考 Jambor 等 2021 PLoS Biol 的圖片規範、OMERO.figure 的 ROI 種類、材料論文常見畫法）：
    只標幾個重點、顏色一張圖一致、高對比（白或黑，必要時黃／青／洋紅），每個標註加一圈對比色細邊，
    靠形狀區分（實線／虛線、有沒有箭頭），不只靠顏色；字和整張圖同一個字級、無襯線。
    點＝EDS 點掃（＋字準星＋編號）；線＝線掃（可加箭頭表示方向）；框＝面掃範圍、放大區域；圈＝特殊位置（裂紋萌生處）；
    箭頭＝指向顆粒、裂紋，尾端寫物相；文字＝層的名稱；分界線＝反應層、物相交界（虛線折線，可閉合成區域）；
    量長度＝兩端箭頭＋自動長度（層厚）"""
    import matplotlib.patheffects as pe
    from matplotlib.patches import Rectangle, Ellipse, FancyArrowPatch
    W0, H0 = meta["w"], meta["h"]
    figw_in = fig.get_size_inches()[0] * ax.get_position().width
    ppt = w / (figw_in * 72)                             # 1 pt 是幾個像素
    fs = fk._state["font"]
    auto = o.get("mark_color") or "auto"
    if auto == "auto":
        g = sub if sub.ndim == 2 else sub[..., :3].mean(2)
        auto = "black" if float(np.mean(g)) > 165 else "white"
    lw_o = _LW_LV.get(_mark_eff(o, "mark_lw"), 1)        # 這張圖現在的全部（在拼版裡＝拼版的）
    sz_o = _SZ_LV.get(_mark_eff(o, "mark_size"), 1)
    lw_b = o.get("mark_lw_base") or o.get("mark_lw") or "normal"      # 這張圖原本的全部（舊寫法的單個標註用）
    sz_b = o.get("mark_size_base") or o.get("mark_size") or "normal"
    gap = 2.2 * ppt
    marks = _mark_list(o)
    fig._pearlite_marks = []
    npt = 0
    for i, m in enumerate(marks):
        try:
            p = [float(v) for v in m["p"]]
        except (TypeError, ValueError):
            continue
        xy = [(p[k] * W0 - x0, p[k + 1] * H0 - y0) for k in range(0, len(p) - 1, 2)]
        if not xy:
            continue
        cid = m.get("c") or auto
        col = MARK_COLORS.get(cid, MARK_COLORS["white"])
        lw = _lv_factor(lw_o + _mark_rel(m.get("lw"), lw_b, _LW_LV), _LW_F)
        szl = sz_o + _mark_rel(m.get("sz"), sz_b, _SZ_LV)
        sc = _lv_factor(szl, _SZ_F)
        tfs = fs + _lv_factor(szl, _SZ_T)
        halo = "white" if cid == "black" else "black"
        hl = [pe.Stroke(linewidth=lw + 1.3, foreground=halo, alpha=0.55), pe.Normal()]
        th = [pe.withStroke(linewidth=1.6, foreground=halo, alpha=0.6)]
        ls = (0, (4, 2.5)) if m.get("d") else "solid"
        label = formula_text(m.get("s") or "")
        arts = []
        t = m["t"]

        def text(x, y, s_, ha="left", va="bottom", **kw):
            a_ = ax.text(x, y, s_, color=col, fontsize=tfs, ha=ha, va=va, zorder=9, path_effects=th, clip_on=True, **kw)
            arts.append(a_)
            return a_
        if t == "point":                                  # EDS 點掃：＋字準星＋編號（沒寫就照順序 1、2、3）
            npt += 1
            (x, y), r = xy[0], 3.2 * ppt * sc
            arts += ax.plot([x - r, x + r], [y, y], color=col, lw=lw, zorder=8, path_effects=hl, solid_capstyle="butt")
            arts += ax.plot([x, x], [y - r, y + r], color=col, lw=lw, zorder=8, path_effects=hl, solid_capstyle="butt")
            text(x + r + 0.8 * ppt, y - r * 0.4, label or str(npt), va="bottom")
        elif t in ("line", "measure") and len(xy) >= 2:
            (xa, ya), (xb, yb) = xy[0], xy[1]
            if t == "measure":                            # 量長度：兩端箭頭＋長度（沒寫字就照比例自動算）
                arts.append(ax.add_patch(FancyArrowPatch((xa, ya), (xb, yb), arrowstyle="<|-|>", mutation_scale=6.5 * sc,
                                                         color=col, lw=lw, zorder=8, path_effects=hl, shrinkA=0, shrinkB=0)))
                if not label and nm > 0:
                    v, u = _sb_value(np.hypot(xb - xa, yb - ya) * nm)
                    label = f"{v:.3g} {u}"
                dx, dy = xb - xa, yb - ya
                L = max(np.hypot(dx, dy), 1e-6)
                nx, ny = dy / L, -dx / L                  # 垂直方向：選往右、往上的那一邊
                if nx < 0 or (abs(nx) < 1e-3 and ny > 0):
                    nx, ny = -nx, -ny
                mx, my = (xa + xb) / 2 + nx * gap, (ya + yb) / 2 + ny * gap
                text(mx, my, label, ha=("left" if nx > 0.3 else "center"), va=("center" if abs(nx) > 0.3 else "bottom"))
            else:                                         # 線掃的掃描線：預設加箭頭（掃描方向）
                if m.get("a", True):
                    arts.append(ax.add_patch(FancyArrowPatch((xa, ya), (xb, yb), arrowstyle="-|>", mutation_scale=7 * sc,
                                                             color=col, lw=lw * 1.2, zorder=8, path_effects=hl, shrinkA=0, shrinkB=0,
                                                             linestyle=ls)))
                else:
                    arts += ax.plot([xa, xb], [ya, yb], color=col, lw=lw * 1.2, ls=ls, zorder=8, path_effects=hl,
                                    solid_capstyle="butt")
                if label:
                    text(xa, ya - gap, label, ha="center", va="bottom")
        elif t in ("box", "ellipse") and len(xy) >= 2:
            (xa, ya), (xb, yb) = xy[0], xy[1]
            bx0, bx1, by0, by1 = min(xa, xb), max(xa, xb), min(ya, yb), max(ya, yb)
            ls2 = ls if t == "box" else ((0, (4, 2.5)) if m.get("d", True) else "solid")
            if t == "box":
                arts.append(ax.add_patch(Rectangle((bx0, by0), bx1 - bx0, by1 - by0, fill=False, ec=col, lw=lw, ls=ls2,
                                                   zorder=8, path_effects=hl)))
                nbox = sum(1 for m2 in marks[:i] if m2.get("t") == "box")
                if not hasattr(fig, "_pearlite_boxes"):
                    fig._pearlite_boxes = []
                fig._pearlite_boxes.append((nbox, arts[-1], col, halo))
            else:
                arts.append(ax.add_patch(Ellipse(((bx0 + bx1) / 2, (by0 + by1) / 2), bx1 - bx0, by1 - by0, fill=False, ec=col,
                                                 lw=lw, ls=ls2, zorder=8, path_effects=hl)))
            if label:                                     # 框：字在左上角外面（貼頂就放裡面）；圈：字在右上方
                if t == "box":
                    inside = by0 < fs * ppt * 1.6
                    text(bx0 + (0.8 * ppt if inside else 0), by0 + (0.8 * ppt if inside else -0.8 * ppt), label,
                         va=("top" if inside else "bottom"))
                else:
                    cx, cy, rx, ry = (bx0 + bx1) / 2, (by0 + by1) / 2, (bx1 - bx0) / 2, (by1 - by0) / 2
                    ex, ey = cx + rx * 0.72, cy - ry * 0.72
                    right = ex + 0.5 * w * 0.3 < w
                    text(ex + (gap if right else -gap), ey - gap, label, ha=("left" if right else "right"), va="bottom")
        elif t == "arrow" and len(xy) >= 2:              # 箭頭：p＝尖端、尾端；字寫在尾端外側
            (xt, yt), (xs_, ys_) = xy[0], xy[1]
            arts.append(ax.add_patch(FancyArrowPatch((xs_, ys_), (xt, yt), arrowstyle="-|>", mutation_scale=8 * sc,
                                                     color=col, lw=lw * 1.1, zorder=8, path_effects=hl, shrinkA=0, shrinkB=1.5)))
            if label:
                dx, dy = xs_ - xt, ys_ - yt
                ha = "left" if dx > abs(dy) * 0.4 else ("right" if -dx > abs(dy) * 0.4 else "center")
                va = "top" if dy > abs(dx) * 0.4 else ("bottom" if -dy > abs(dx) * 0.4 else "center")
                L = max(np.hypot(dx, dy), 1e-6)
                text(xs_ + dx / L * 0.8 * ppt, ys_ + dy / L * 0.8 * ppt, label, ha=ha, va=va)
        elif t == "text":
            if label:
                text(xy[0][0], xy[0][1], label, ha="center", va="center")
        elif t == "trace" and len(xy) >= 2:              # 分界線：預設虛線；閉合＝圈出一塊區域
            pts = xy + ([xy[0]] if m.get("z") else [])
            xs2, ys2 = zip(*pts)
            arts += ax.plot(xs2, ys2, color=col, lw=lw, ls=((0, (4, 2.5)) if m.get("d", True) else "solid"), zorder=8,
                            path_effects=hl, solid_joinstyle="round", dash_joinstyle="round")
            if label:
                text(xy[-1][0] + gap, xy[-1][1], label, va="center")
        if arts:
            fig._pearlite_marks.append((i, arts, {"point": "點", "line": "掃描線", "box": "框", "ellipse": "圈", "arrow": "箭頭",
                                               "text": "文字", "trace": "分界線", "measure": "量長度"}.get(t, "標註")))


def _photo_tag(fig, ax, sub, w, h, o):
    """照片角落的字（例如面掃的「Ni」）：顏色自動＝照片裡最鮮豔的顏色（面掃圖的元素色），灰階照片就用白色"""
    import matplotlib.patheffects as pe
    col = o.get("tag_color", "auto")
    if col == "auto":
        col = "white"
        if sub.ndim == 3:
            a = sub.reshape(-1, 3).astype(float)
            sat = a.max(1) - a.min(1)
            m = sat > 60
            if m.sum() > 0.002 * len(a):
                c = a[m].mean(0) / 255
                col = tuple(np.clip(c / max(c.max(), 1e-6), 0, 1))     # 拉到最亮，深底上看得清楚
    pos = o.get("tag_pos", "upper right")
    m = 0.04 * w
    fs = fk._state["font"] + 1
    t = ax.text(w - m if "right" in pos else m, m if "upper" in pos else h - m, o["tag"], color=col, fontsize=fs,
                fontweight="bold", ha=("right" if "right" in pos else "left"), va=("top" if "upper" in pos else "bottom"), zorder=7,
                path_effects=[pe.withStroke(linewidth=1.2, foreground="black", alpha=0.5)])
    fig._pearlite_tag = t


_NICE = [v * 10 ** e for e in range(-2, 8) for v in (1, 2, 5)]


def _auto_bar_nm(w, nm):
    """比例尺自動長度：1／2／5 的整數、不超過照片寬的 22%"""
    return max([v for v in _NICE if v <= 0.22 * w * nm] or [_NICE[0]])


SB_KEYS = {"sb_style": "classic", "sb_pos": "lower right", "sb_color": "auto", "sb_label": True, "sb_box": False}


def _has_bar(sd):
    so = (sd or {}).get("options", {})
    return (sd or {}).get("template") == "photo" and so.get("scalebar", True) and so.get("photo")


def multi_bar_style(o, subs):
    """拼版的比例尺樣式（樣式、位置、顏色、數字、底框）：拼版自己選了照選的；沒選＝照有比例尺的照片裡最多的（平手照預設）"""
    from collections import Counter
    bars = [sd["options"] for sd in subs if _has_bar(sd)]
    out = {}
    for key, dv in SB_KEYS.items():
        if o.get(key) not in (None, ""):
            out[key] = o[key]; continue
        c = Counter(json_key(b.get(key, dv)) for b in bars)
        if not c:
            out[key] = dv; continue
        top = max(c.values())
        pick = json_key(dv) if c.get(json_key(dv)) == top else next(v for v, n in c.items() if n == top)
        out[key] = next((b.get(key, dv) for b in bars if json_key(b.get(key, dv)) == pick), dv)
    return out


def json_key(v):
    return repr(v)


def _match_bars(fig):
    """拼版裡倍率一樣的照片用同一個比例尺：倍率＝印在紙上的倍率（每 mm 紙上是幾 nm，差不到 5%；
    裁切用一樣的倍率、格子一樣大就是同一組），取各自自動長度裡最短的那個，比例尺數字一樣、在紙上也一樣長
    （參考 OMERO.figure 的同步倍率）。自己定了長度、或選了「維持原本」的照片不動；換了以後太短（不到照片寬的 8%）也不動。"""
    W_mm = fig.get_size_inches()[0] * 25.4
    bars = []
    for b in getattr(fig, "_pearlite_bars", []):
        if b["o"].get("sb_nm") or b["o"].get("_keep"):
            continue
        b["scale"] = b["w"] * b["nm"] / max(1e-6, b["ax"].get_position().width * W_mm)   # nm／紙上 mm
        bars.append(b)
    bars.sort(key=lambda b: b["scale"])
    groups, cur = [], []
    for b in bars:
        if cur and b["scale"] > cur[0]["scale"] * 1.05:
            groups.append(cur); cur = []
        cur.append(b)
    if cur:
        groups.append(cur)
    for g in groups:
        if len(g) < 2:
            continue
        L = min(_auto_bar_nm(b["w"], b["nm"]) for b in g)
        for b in g:
            if abs(_auto_bar_nm(b["w"], b["nm"]) - L) < 1e-9 or L / (b["w"] * b["nm"]) < 0.08:
                continue
            for a in b["arts"]:
                a.remove()
            _micro_bar(fig, b["ax"], b["sub"], b["w"], b["h"], b["nm"], {**b["o"], "sb_nm": L})


def _micro_bar(fig, ax, sub, w, h, nm, o):
    """比例尺：長度自動取 1／2／5 的整數、約寬的 1/5（也可以自己定）；顏色看底下亮暗自動黑白；
    線粗 2 pt、字和整張圖同一個字級、離邊 4%。樣式（參考 matplotlib-scalebar、ImageJ 和期刊上常見的）：
    經典＝字在線上方（上面兩角在下方）；字在旁邊＝字在線的內側、置中對齊；底框＝半透明圓角底；
    端點刻度＝線兩端有短豎線；描邊＝白線白字加細黑邊（照片很花也看得清楚）"""
    import matplotlib.patheffects as pe
    from matplotlib.patches import Rectangle, FancyBboxPatch
    L = float(o.get("sb_nm") or 0)
    if L <= 0:
        L = _auto_bar_nm(w, nm)
    Lpx = L / nm
    val, unit = _sb_value(L)
    label = f"{val:g} {unit}"
    style = o.get("sb_style", "classic")
    pos = o.get("sb_pos", "lower right")
    right, lower = "right" in pos, "lower" in pos
    figw_in = fig.get_size_inches()[0] * ax.get_position().width
    ppt = w / (figw_in * 72)                             # 這張照片 1 pt 是幾個像素
    th = (2.4 if style == "outline" else 2.0) * ppt
    fs = fk._state["font"]
    show = o.get("sb_label", True)
    gap = 1.5 * ppt
    th_txt = fs * 1.15 * ppt if show else 0
    tw = (len(label) * 0.55 * fs + 2) * ppt if show else 0   # 估字寬（「字在旁邊」排版用）
    m = 0.04 * w
    side = style == "side" and show
    grp_w = Lpx + (gap * 2 + tw if side else 0)
    gx = w - m - grp_w if right else m                   # 整組（線＋字）的左緣
    xa = gx + (tw + 2 * gap if side and right else 0)    # 字在旁邊：右邊的角字在線左邊、左邊的角字在線右邊
    if side:
        yb = (h - m - max(th, th_txt) / 2 - th / 2) if lower else (m + max(th, th_txt) / 2 - th / 2)
    else:
        yb = h - m - th if lower else m
    # 自動顏色：線和字底下那一塊的亮度
    ty0 = int(max(0, yb - gap - th_txt)); ty1 = int(min(h, yb + th + gap + th_txt))
    reg = sub[ty0:ty1, int(max(0, gx)):int(min(w, gx + grp_w))]
    bright = float(np.mean(reg)) if reg.size else 0
    col = o.get("sb_color", "auto")
    c = "white" if style == "outline" and col == "auto" else (("black" if bright > 150 else "white") if col == "auto" else col)
    other = "black" if c == "white" else "white"
    boxed = style == "box" or o.get("sb_box")
    busy = reg.size and float(np.std(reg)) > 40 and not boxed
    stroke = ([pe.withStroke(linewidth=1.2 if style == "outline" else 1.0, foreground=other, alpha=0.85 if style == "outline" else 0.6)]
              if (style == "outline" or busy) else None)
    arts = []
    if side:
        ty = yb + th / 2
        tx = (xa - gap) if right else (xa + Lpx + gap)
        t_kw = dict(x=tx, y=ty, ha=("right" if right else "left"), va="center")
        top, bot = min(yb, ty - th_txt / 2), max(yb + th, ty + th_txt / 2)
    else:
        t_kw = dict(x=xa + Lpx / 2, y=(yb - gap) if lower else (yb + th + gap), ha="center", va=("bottom" if lower else "top"))
        top = (yb - gap - th_txt) if lower else yb
        bot = (yb + th) if lower else (yb + th + gap + th_txt)
    if boxed:                                            # 底框：照片太花時襯一塊半透明
        pad = 2.0 * ppt
        bx0 = min(gx, xa) - pad
        box = FancyBboxPatch((bx0, top - pad), grp_w + 2 * pad, bot - top + 2 * pad,
                             boxstyle="round,pad=0,rounding_size=%g" % (1.4 * ppt),
                             fc=other, ec="none", alpha=0.6, zorder=4)
        ax.add_patch(box); arts.append(box)
    bar = Rectangle((xa, yb), Lpx, th, fc=c, ec=(other if style == "outline" else "none"),
                    lw=(0.6 if style == "outline" else 0), zorder=5)
    ax.add_patch(bar); arts.append(bar)
    if style == "ticks":                                 # 端點刻度：兩端短豎線
        tk = 2.2 * ppt
        for x in (xa, xa + Lpx - 0.6 * ppt):
            t_ = Rectangle((x, yb - tk), 0.6 * ppt, th + 2 * tk, fc=c, ec="none", zorder=5)
            ax.add_patch(t_); arts.append(t_)
    if show:
        t = ax.text(s=label, color=c, fontsize=fs, zorder=6, path_effects=stroke,
                    fontweight=("bold" if style == "outline" else "normal"), **t_kw)
        arts.append(t)
    fig._pearlite_scalebar = arts


PHOTO = {
    "id": "photo", "file": "", "name": "照片", "icon": "photo",
    "desc": "SEM／TEM／光學照片加比例尺：自動讀照片資訊、切掉下方資訊列、裁成標準比例",
    "modes": [{"id": "default", "name": "", "tables": []}],
    "photo": {"key": "photo", "title": "照片", "role": "micrograph", "refMM": SEM_REF_MM},
    "options": [
        opt("aspect_ratio", "比例", "choice", "照片", choices=ASPECT_CHOICES,
            help="原始比例或從中間裁成指定比例"),
        opt("scalebar", "比例尺", "toggle", "照片"),
        opt("sb_style", "樣式", "sbstyle", "照片", choices=SB_STYLES, requires="scalebar"),
        opt("journal", "期刊", "choice", "版面", choices=JOURNAL_CHOICES),
        opt("width", "寬度", "choice", "版面", choices=WIDTH_CHOICES),
        opt("typeface", "字體", "choice", "版面", choices=TYPEFACE_CHOICES),
        opt("font", "字級", "number", "版面"),
    ],
    "render": render_photo,
    "defaults": {
        "template": "photo", "name": "照片", "mode": "default", "tables": {},
        "options": {"photo": "data/14_sem_fei.tif", "aspect_ratio": "orig", "scalebar": True, "sb_pos": "lower right",
                    "sb_style": "classic", "scale_src": "meta", "ref_mm": SEM_REF_MM,
                    "sb_color": "auto", "sb_label": True, "sb_box": False,
                    "journal": "acs", "width": "single", "font": 7},
    },
}


# ════════════════════════════════════════════════════════════════════
# 曲面（3D）：兩個變數對一個結果。參考 Origin 的 Surface／Wireframe、SigmaPlot 的 3D Mesh、
# matplotlib 的 surface＋底面等高線。數據是 X、Y、Z 三欄：預設用二次多項式擬合（響應曲面法常用），也可以照網格數據直接畫
# ════════════════════════════════════════════════════════════════════
SURF_CMAPS = [["sigma", "藍綠黃（SigmaPlot 風格）"], ["viridis", "Viridis"], ["plasma", "Plasma"], ["magma", "Magma"],
              ["cividis", "Cividis（色盲友善）"], ["turbo", "彩虹（Turbo）"], ["coolwarm", "冷暖"], ["RdYlBu_r", "藍黃紅"],
              ["Spectral_r", "光譜"], ["gray", "灰階"]]
SURF_FITS = [["smooth", "照數據畫（平滑）"], ["quad", "二次擬合"], ["cubic", "三次擬合"]]


def _spline1d(xk, yk, xq):
    """自然三次樣條（只用 numpy）：曲線穿過每個點，點和點之間平滑；兩個點時就是直線"""
    xk, yk, xq = np.asarray(xk, float), np.asarray(yk, float), np.asarray(xq, float)
    n = len(xk)
    if n < 3:
        return np.interp(xq, xk, yk)
    h = np.diff(xk)
    A = np.zeros((n, n)); r = np.zeros(n)
    A[0, 0] = A[-1, -1] = 1.0
    for i in range(1, n - 1):
        A[i, i - 1], A[i, i], A[i, i + 1] = h[i - 1], 2 * (h[i - 1] + h[i]), h[i]
        r[i] = 6 * ((yk[i + 1] - yk[i]) / h[i] - (yk[i] - yk[i - 1]) / h[i - 1])
    M = np.linalg.solve(A, r)
    j = np.clip(np.searchsorted(xk, xq) - 1, 0, n - 2)
    x0, x1, hh = xk[j], xk[j + 1], h[j]
    a, b = x1 - xq, xq - x0
    return (M[j] * a ** 3 + M[j + 1] * b ** 3) / (6 * hh) + (yk[j] / hh - M[j] * hh / 6) * a + (yk[j + 1] / hh - M[j + 1] * hh / 6) * b


def _surface_points(doc):
    """曲面的數據：網格（第一欄 Y、其他每一欄是一個 X 值、格子是 Z）或三欄（X、Y、Z）。回傳 (X, Y, Z 點, 網格或 None)"""
    if doc.get("mode") == "xyz":
        df = frame(doc, "data", numeric=("x", "y", "z")).dropna(subset=["x", "y", "z"])
        X, Y, Z = (df[c].to_numpy(float) for c in ("x", "y", "z"))
        ux, uy = np.unique(X), np.unique(Y)
        grid = None
        if len(ux) * len(uy) == len(df) and len(ux) > 1 and len(uy) > 1:
            Zg = np.full((len(uy), len(ux)), np.nan)
            Zg[np.searchsorted(uy, Y), np.searchsorted(ux, X)] = Z
            if not np.isnan(Zg).any():
                grid = (ux, uy, Zg)
        return X, Y, Z, grid
    df = frame(doc, "grid", numeric=("y",)).dropna(subset=["y"])
    xs, cols = [], []
    for c in df.columns:
        if c == "y":
            continue
        try:
            xs.append(float(str(c).replace(",", "."))); cols.append(c)
        except ValueError:
            continue
    if not cols or df.empty:
        return np.array([]), np.array([]), np.array([]), None
    Zm = df[cols].apply(pd.to_numeric, errors="coerce").to_numpy(float)
    yv = df["y"].to_numpy(float)
    ox, oy = np.argsort(xs), np.argsort(yv)
    ux, uy, Zm = np.asarray(xs)[ox], yv[oy], Zm[oy][:, ox]
    Xg, Yg = np.meshgrid(ux, uy)
    ok = ~np.isnan(Zm)
    grid = (ux, uy, Zm) if ok.all() and len(ux) > 1 and len(uy) > 1 else None
    return Xg[ok], Yg[ok], Zm[ok], grid


def _surf_cmap(name):
    from matplotlib.colors import LinearSegmentedColormap
    import matplotlib
    if name == "sigma":                                    # 深藍 → 藍 → 綠 → 黃 → 橙（SigmaPlot、Origin 常見的那種）
        return LinearSegmentedColormap.from_list("sigma", ["#15157a", "#1e3cff", "#1f9e2c", "#d8e21a", "#f2a43a"])
    return matplotlib.colormaps.get(name, matplotlib.colormaps["viridis"])


def _poly_terms(x, y, deg):
    t = [np.ones_like(x), x, y, x * x, x * y, y * y]
    if deg >= 3:
        t += [x ** 3, x * x * y, x * y * y, y ** 3]
    return np.stack(t, axis=-1)


def render_surface(doc):
    o = doc["options"]
    fig, ax, o = setup(doc, aspect=0.85)
    X, Y, Z, grid = _surface_points(doc)
    if len(Z) < 3:
        _empty(ax, tr("在右邊輸入數據：第一欄是 Y，其他每一欄是一個 X 值") if doc.get("mode") != "xyz" else tr("在右邊輸入 X、Y、Z 三欄數據"))
        return fig
    fit = o.get("fit", "quad")
    if fit == "grid":                                     # 舊的寫法
        fit = "smooth"
    xr = sorted(float(v) for v in o["xlim"]) if o.get("xlim") else [float(X.min()), float(X.max())]
    yr = sorted(float(v) for v in o["ylim"]) if o.get("ylim") else [float(Y.min()), float(Y.max())]
    note = None
    n = 41 if o.get("mesh", True) or _PREVIEW else 81     # 不畫網格線時切細一點，顏色過渡才平順（拖動預覽時不用）
    if fit == "smooth" and grid is not None:               # 照數據畫：先沿 X、再沿 Y 用三次樣條補到細網格，穿過每個點
        ux, uy, Zm = grid
        gx, gy = np.linspace(ux[0], ux[-1], n), np.linspace(uy[0], uy[-1], n)
        tmp = np.array([_spline1d(ux, row, gx) for row in Zm])            # (len(uy), n)
        Zg = np.array([_spline1d(uy, tmp[:, j], gy) for j in range(len(gx))]).T
        Xg, Yg = np.meshgrid(gx, gy)
    else:
        if fit == "smooth":
            note = tr("數據不是完整的網格，改用二次擬合")
        deg = 3 if fit == "cubic" else 2
        need = 10 if deg == 3 else 6
        if len(Z) < need:
            deg, need = 1, 3
        sx, sy = (xr[1] - xr[0]) or 1, (yr[1] - yr[0]) or 1          # 先縮放到 0–1 再擬合，數值比較穩
        A = _poly_terms((X - xr[0]) / sx, (Y - yr[0]) / sy, deg)[:, : (3 if deg == 1 else None)]
        coef, *_ = np.linalg.lstsq(A, Z, rcond=None)
        gx, gy = np.linspace(xr[0], xr[1], n), np.linspace(yr[0], yr[1], n)
        Xg, Yg = np.meshgrid(gx, gy)
        Ag = _poly_terms((Xg - xr[0]) / sx, (Yg - yr[0]) / sy, deg)[..., : (3 if deg == 1 else None)]
        Zg = Ag @ coef
    cmap = _surf_cmap(o.get("cmap", "sigma"))
    ax3 = _to_3d(fig, ax, zoom=0.86)
    fig._pearlite_main = ax3
    zr = sorted(float(v) for v in o["zlim"]) if o.get("zlim") else None
    zlo = zr[0] if zr else float(np.nanmin(Zg))
    mesh = o.get("mesh", True)
    # 不畫網格線時，每一小塊的邊用它自己的顏色描一圈：不然反鋸齒會在相鄰小塊之間留下一條條白縫（看起來像白色網格線）
    surf = ax3.plot_surface(Xg, Yg, Zg, cmap=cmap, rstride=1, cstride=1, linewidth=(0.18 if mesh else 0.35),
                            edgecolor=("#202020" if mesh else "none"), antialiased=True, shade=False,
                            vmin=float(np.nanmin(Zg)), vmax=float(np.nanmax(Zg)))
    if not mesh:
        surf.set_edgecolor(surf.to_rgba(surf.get_array()))
    if o.get("contour"):                                   # 底面的等高線（matplotlib 的 projecting contour profiles）
        zfloor = zr[0] if zr else zlo - 0.25 * (float(np.nanmax(Zg)) - zlo)
        ax3.contourf(Xg, Yg, Zg, zdir="z", offset=zfloor, cmap=cmap, levels=10, alpha=0.75)
        ax3.contour(Xg, Yg, Zg, zdir="z", offset=zfloor, colors="#333333", linewidths=0.4, levels=10)
        if not zr:
            ax3.set_zlim(zfloor, float(np.nanmax(Zg)))
    if o.get("points", False):
        ax3.scatter(X, Y, Z, color="black", s=7, depthshade=False, zorder=10)
    if zr:
        ax3.set_zlim(*zr)
    ax3.set_xlim(*xr); ax3.set_ylim(*yr)
    ax3.set_xlabel(o.get("xlabel") or "", labelpad=3)
    ax3.set_ylabel(o.get("ylabel") or "", labelpad=3)
    ax3.set_zlabel(o.get("zlabel") or "", labelpad=4)
    from matplotlib.ticker import MaxNLocator
    for a in (ax3.xaxis, ax3.yaxis, ax3.zaxis):
        a.set_major_locator(MaxNLocator(5, steps=[1, 2, 2.5, 5, 10]))
    _view3d(ax3, o, elev=24, azim=-132)
    _zside(fig, ax3, o.get("zside", "left"))
    if o.get("colorbar"):                                  # 色條放右邊：先讓出位置再縮放立體圖
        tx, ty, tw, th = ax3._pearlite_target
        cax = fig.add_axes([tx + tw * 0.86, ty + th * 0.27, tw * 0.025, th * 0.46])
        cb = fig.colorbar(surf, cax=cax)
        cb.outline.set_linewidth(0.6)
        cb.ax.tick_params(labelsize=fk._state["font"] - 1, width=0.6, length=2)
        ax3._pearlite_target = (tx, ty, tw * 0.83, th)
    _fit_3d(fig, ax3, (1, 1, 0.85))
    if note:
        fig._pearlite_notes = [note]
    return fig


def _surface_example():
    """範例：鈦、鎳含量對溫度（響應曲面常見的那種），5 × 5 的實驗點"""
    rows = []
    noise = [0.8, -1.1, 0.4, 1.3, -0.6, -0.9, 0.7, -0.3, 1.0, -1.2, 0.5, 0.9, -0.7, 0.2, -1.0,
             1.1, -0.4, 0.6, -0.8, 0.3, -0.5, 1.2, -0.2, 0.7, -0.9]
    k = 0
    for ti in (1, 3, 5, 7, 9):
        for ni in (1, 2, 3, 4, 5):
            t = 986 + 34 * (ni - 1) - 4.1 * (ni - 1) ** 2 + 3.2 * (ti - 1) - 0.42 * (ti - 1) ** 2 + 0.35 * (ni - 1) * (ti - 1)
            rows.append([str(ni), str(ti), f"{t + noise[k]:.1f}"])
            k += 1
    return rows


def _surface_grid_example():
    """同一組範例排成網格：每一列一個 Ti，欄名是 Ni"""
    rows = {}
    for x, y, z in _surface_example():
        rows.setdefault(y, {})[x] = z
    return [[y] + [rows[y][x] for x in ("1", "2", "3", "4", "5")] for y in rows]


SURFACE = {
    "id": "surface", "file": "", "name": "曲面", "icon": "cube",
    "desc": "立體曲面：兩個變數對一個結果（響應曲面、成分對溫度）",
    "modes": [
        {"id": "grid", "name": "網格", "tables": [
            table("grid", "數據", [col("y", "Y＼X", "number", help="第一欄是 Y；其他每一欄的欄名是 X 值，格子裡是 Z")],
                  {"kind": "number", "prefix": "", "addTitle": "＋ 新增一欄", "editableHeader": True})]},
        {"id": "xyz", "name": "三欄", "tables": [
            table("data", "數據", [col("x", "X", "number"), col("y", "Y", "number"), col("z", "Z", "number")])]},
    ],
    "options": [
        opt("xlabel", "X 軸", "text", "座標軸"), opt("ylabel", "Y 軸", "text", "座標軸"), opt("zlabel", "Z 軸", "text", "座標軸"),
        opt("xlim", "X 軸範圍", "range", "座標軸"), opt("ylim", "Y 軸範圍", "range", "座標軸"), opt("zlim", "Z 軸範圍", "range", "座標軸"),
        opt("fit", "曲面", "choice", "曲面", choices=SURF_FITS, help="二次擬合就是常見的響應曲面"),
        opt("cmap", "配色", "cmap", "曲面", choices=SURF_CMAPS),
        opt("show3d", "顯示", "chips", "曲面",
            choices=[["mesh", "網格線"], ["points", "數據點"], ["contour", "等高線"], ["colorbar", "色條"]]),
        opt("zside", "Z 軸位置", "choice", "曲面", choices=[["left", "左邊"], ["right", "右邊"]]),
        opt("elev", "仰角", "number", "曲面", placeholder="24", help="也可以在圖上拖動旋轉"),
        opt("azim", "方位角", "number", "曲面", placeholder="-132", help="也可以在圖上拖動旋轉"),
        opt("journal", "期刊", "choice", "版面", choices=JOURNAL_CHOICES),
        opt("width", "寬度", "choice", "版面", choices=WIDTH_CHOICES),
        opt("aspect", "高寬比", "number", "版面", help="空白時自動", placeholder="自動"),
        opt("typeface", "字體", "choice", "版面", choices=TYPEFACE_CHOICES),
        opt("font", "字級", "number", "版面"),
    ],
    "render": render_surface,
    "defaults": {
        "template": "surface", "name": "曲面", "mode": "grid",
        "tables": {"grid:grid": T(["y", "1", "2", "3", "4", "5"], _surface_grid_example()),
                   "xyz:data": T(["x", "y", "z"], _surface_example())},
        "options": {"xlabel": "Ni content (wt%)", "ylabel": "Ti content (wt%)", "zlabel": "Temperature (°C)",
                    "fit": "quad", "cmap": "sigma", "mesh": True, "points": False, "contour": False, "colorbar": False,
                    "zside": "left",
                    "journal": "acs", "width": "single", "font": 7},
    },
}


SPECS = [LINE, SCATTER, BAR, COMBO, RADAR, COMPARE, SERIES, XRD, XPS, DTA, SURFACE, LINESCAN, PHOTO, MULTI]
BY_ID = {s["id"]: s for s in SPECS}
BY_ID["grouped"] = BAR          # 舊的「分組柱狀圖」併進柱狀圖了
DATA_KEYS = {"xlabel", "ylabel", "xlim", "ylim", "ylabel_right", "ylim_right", "kind_left", "kind_right",
             "this_label", "xlog", "ylog"}


def public_specs():
    """給 App 的規格（不含 render 函式）；附上配色清單。"""
    out = []
    for s in SPECS:
        d = {k: v for k, v in s.items() if k != "render"}
        if "examples" not in d:      # 「換回範例數據」用：預設的數據＋和數據有關的軸設定
            d["examples"] = [{"name": "範例數據", "tables": s["defaults"]["tables"],
                              "options": {k: v for k, v in s["defaults"]["options"].items() if k in DATA_KEYS}}]
        out.append(copy.deepcopy(d))
    palettes = [{"id": k, "name": v[1], "colors": v[0]} for k, v in fk.PALETTES.items()]
    return {"specs": out, "palettes": palettes, "cmaps": _cmap_swatches()}


def _cmap_swatches():
    """色帶按鈕上畫的漸層：每個色帶取 9 個顏色"""
    from matplotlib.colors import to_hex
    ids = dict.fromkeys(c[0] for c in SURF_CMAPS + CMAP_CHOICES + SEQ_CMAPS if c[0] != "palette")
    out = []
    for k in ids:
        cm = _surf_cmap(k)
        names = dict(SURF_CMAPS + CMAP_CHOICES + SEQ_CMAPS)
        out.append({"id": k, "name": names.get(k, k), "colors": [to_hex(cm(i / 8)) for i in range(9)]})
    return out


# ── 換輸入方式時把數據帶過去 ─────────────────────────────────────────────
def _fmt(v):
    return "" if v is None or not np.isfinite(v) else f"{v:.4g}"


def _surface_convert(doc, to):
    """曲面換輸入方式：網格 → 三欄（每一格一列）；三欄 → 網格（剛好排成完整網格時）"""
    def num(v):
        return f"{v:g}"
    if to == "xyz":
        X, Y, Z, _ = _surface_points({**doc, "mode": "grid"})
        if not len(Z):
            return {}
        rows = [[num(x), num(y), num(z)] for x, y, z in sorted(zip(X, Y, Z), key=lambda r: (r[0], r[1]))]
        return {"xyz:data": {"columns": ["x", "y", "z"], "rows": rows}}
    X, Y, Z, grid = _surface_points({**doc, "mode": "xyz"})
    if grid is None:
        return {}
    ux, uy, Zm = grid
    return {"grid:grid": {"columns": ["y"] + [num(x) for x in ux],
                          "rows": [[num(y)] + [num(z) for z in row] for y, row in zip(uy, Zm)]}}


def convert(doc, to):
    """從目前的輸入方式換到 to：重複值 → 平均值＋SD；平均值 → 第一次量測。
    回傳 {"<store>:<表名>": 表格}。App 只在目標表格還是範本預設值（沒動過）時才用。"""
    spec = BY_ID[doc["template"]]
    if doc["template"] == "surface":
        return _surface_convert(doc, to)
    tgt = next(m for m in spec["modes"] if m["id"] == to)
    tgt_store = tgt.get("store", tgt["id"])
    out = {}
    for t in tgt["tables"]:
        keys, vals = t.get("keys"), t.get("values")
        src = doc["tables"].get(f"{store_of(doc)}:{t['key']}")
        if not keys or not vals or not src or not src["rows"]:
            continue
        cols = src["columns"]
        df = pd.DataFrame([[str(v) for v in r] + [""] * (len(cols) - len(r)) for r in src["rows"]], columns=cols)
        df = df[(df[[k for k in keys if k in df.columns]] != "").any(axis=1)]
        reps = [c for c in cols if re.fullmatch(r"r\d+", c)]
        if reps:                                   # 重複值（只有一個數值欄）攤成每列一次量測
            obs = df.melt(id_vars=keys, value_vars=reps, value_name=vals[0]).drop(columns="variable")
            obs = obs[obs[vals[0]].str.strip() != ""]
        else:
            obs = df
        tgt_cols = spec["defaults"]["tables"][f"{tgt_store}:{t['key']}"]["columns"]
        rows = []
        if any(re.fullmatch(r"r\d+", c) for c in tgt_cols):          # → 重複值
            groups = obs.groupby(keys, sort=False)[vals[0]].apply(list)
            width = max([3] + [len(g) for g in groups])
            for k, lst in groups.items():
                k = k if isinstance(k, tuple) else (k,)
                rows.append(list(k) + lst + [""] * (width - len(lst)))
            columns = keys + [f"r{i + 1}" for i in range(width)]
        elif tgt_store == "raw":                                      # → 一列一個試樣（雙 Y 軸）
            columns = tgt_cols
            rows = [[str(r.get(c, "")) for c in tgt_cols] for _, r in obs.iterrows()]
        else:                                                         # → 平均值＋誤差
            columns = tgt_cols
            for k, sub in obs.groupby(keys, sort=False):
                k = k if isinstance(k, tuple) else (k,)
                rec = dict(zip(keys, k))
                for v in vals:
                    x = pd.to_numeric(sub[v], errors="coerce").dropna()
                    ecol = "error" if v == "value" else f"{v}_error"
                    rec[v] = _fmt(x.mean()) if len(x) else ""
                    rec[ecol] = (sub[ecol].iloc[0] if ecol in sub.columns and len(sub) == 1
                                 else _fmt(x.std(ddof=1)) if len(x) > 1 else "")
                rows.append([str(rec.get(c, "")) for c in tgt_cols])
        out[f"{tgt_store}:{t['key']}"] = {"columns": columns, "rows": rows}
    return out
