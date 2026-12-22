"""
Pearlite 2 的繪圖服務：App 啟動時開一個，之後一直留著（matplotlib 只要載入一次，重畫才快）。

協定：每一行一個 JSON 請求，從 stdin 讀；每一行一個 JSON 回應，寫到 stdout。
  {"cmd": "specs"}                                   → 範本規格＋配色
  {"cmd": "render", "doc": {...}, "dpi": 220}        → {"ok": true, "png": 路徑, "mm": [寬, 高], "hits": [...]}
      hits＝圖上每個可以點的東西（軸標題、刻度、圖例、繪圖區…）在圖片上的位置，App 用來「點哪改哪」
  {"cmd": "export", "doc": {...}, "name": "圖2b", "formats": ["pdf", "png"]}
                                                     → {"ok": true, "files": [...]}
  {"cmd": "import", "path": "/…/hardness.xlsx"}      → {"ok": true, "columns": [...], "rows": [[...]]}
  {"cmd": "parse", "text": "從剪貼簿貼上的文字"}       → 同上
  {"cmd": "convert", "doc": {...}, "to": "raw"}      → {"ok": true, "tables": {...}}（換輸入方式時把數據帶過去）
  {"cmd": "ocr", "path": "/…/截圖.png"}              → 同 import（用 Gleaner 的 PaddleOCR-VL 辨識截圖裡的表格）
  {"cmd": "ocr_rows", "rows": [[…]]}／{"cmd": "ocr_text", "text": "…"} → 同 import（App 內建或自己的模型讀好的，只做整理）
  {"cmd": "scan_guess", "path": "images/…png"}       → {"ok": true, "scan": [x0, y0, x1, y1] 或 null}（找照片上畫好的掃描線）
  {"cmd": "trace_edge", "path": …, "pts": [[x, y], …], "extend": true, "area": [x0, y0, x1, y1]} → {"ok": true, "points": [[x, y], …]}
  {"cmd": "locate_photo", "big": …, "small": …, "ratio": 小照片 1 像素＝大照片幾像素} → {"ok": true, "found": {"box": […], "score": …} 或 null}
  {"cmd": "scan_bounds", "doc": {...}}               → {"ok": true, "bounds": [...], "range": [起, 訖]}（吸附用的分區交界）
  {"cmd": "autofill", "doc": {...}, "table": "regions"} → {"ok": true, "columns": [...], "rows": [...]}（自動判斷區域）
出錯時回 {"ok": false, "error": "一句話說明", "detail": "完整訊息"}。
"""
import contextlib
import json
import numpy as np
import os
import re
import subprocess
import sys
import tempfile
import traceback
import unicodedata
from pathlib import Path

os.environ.setdefault("MPLBACKEND", "Agg")
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import matplotlib.pyplot as plt  # noqa: E402
import pandas as pd  # noqa: E402
from matplotlib.legend import Legend  # noqa: E402
from matplotlib.transforms import Bbox  # noqa: E402

import specs  # noqa: E402
import xls  # noqa: E402
import figkit as fk  # noqa: E402
from i18n import tr  # noqa: E402


class Say(Exception):
    """要直接給使用者看的錯誤（不加程式的錯誤名稱）"""


# 引擎的暫存：固定放在 ~/Library/Caches（以前每次啟動開一個新的暫存資料夾、從來不清，會越積越多）。
# 預覽圖啟動時清掉；縮圖留著（下次打開專案頁不用重畫），超過 30 天沒更新的才清
# Windows 版（和其他系統）由 App 用 PEARLITE_CACHE 告訴引擎放哪裡
CACHE = Path(os.environ.get("PEARLITE_CACHE") or Path.home() / "Library" / "Caches" / "app.pearlite.Pearlite")
TMP = CACHE / "engine"
(TMP / "thumbs").mkdir(parents=True, exist_ok=True)


def _tidy_cache():
    import time
    for p in TMP.glob("preview-*.png"):
        p.unlink(missing_ok=True)
    cutoff = time.time() - 30 * 86400
    for p in (TMP / "thumbs").glob("*.png"):
        try:
            if p.stat().st_mtime < cutoff:
                p.unlink()
        except OSError:
            pass


_tidy_cache()
_counter = [0]


def _read_xls(path, sheet=None):
    """舊版 Excel（.xls）的一張工作表；沒指定就用第一張有內容的"""
    try:
        book = xls.sheets(path)
    except xls.NotXls:                                   # 副檔名是 .xls、其實是文字表格（有些儀器軟體這樣存）
        return pd.read_csv(path, header=None, sep=None, engine="python", encoding="latin-1")
    except ValueError as e:
        raise Say(tr("這個 Excel 檔有密碼，請先在 Excel 裡取消密碼")) from e
    except Exception as e:  # noqa: BLE001
        raise Say(tr("這個 Excel 檔打不開，可能已經損壞；可以在 Excel 裡另存成 .xlsx 再試")) from e
    rows = next((r for n, r in book if n == sheet), None) or next((r for _, r in book if r), [])
    return pd.DataFrame(rows)


def _strings(df: pd.DataFrame, limit=5000):
    cols = [str(c) for c in df.columns]
    rows = []
    for r in df.head(limit).itertuples(index=False):
        rows.append(["" if (isinstance(v, float) and v != v) or v is None else
                     (f"{v:g}" if isinstance(v, float) else str(v)) for v in r])
    return {"columns": cols, "rows": rows, "total": int(len(df))}


def _bb(a, r):
    """元素在圖片上的範圍（像素）；看不到或沒有字的回 None"""
    try:
        if not a.get_visible():
            return None
        if hasattr(a, "get_text") and not str(a.get_text()).strip():
            return None
        b = a.get_window_extent(r)
    except Exception:  # noqa: BLE001
        return None
    return b if b.width > 0 and b.height > 0 else None


def _ticks(axis, r):
    """只算畫得出來的刻度數字（matplotlib 會在範圍外多留幾個看不到的刻度）。
    對數軸範圍不到一個數量級時，數字寫在次刻度上（主刻度一個都不在範圍內），就改用次刻度；
    連次刻度都沒字時用軸旁邊的一條，刻度小卡一定點得到（才能把對數關掉、改範圍）"""
    lo, hi = sorted(axis.get_view_interval())
    tol = (hi - lo) * 1e-6

    def labels(ticks, locs):
        return _union([_bb(lab, r) for tick, loc in zip(ticks, locs)
                       if lo - tol <= loc <= hi + tol for lab in (tick.label1, tick.label2)])
    bb = labels(axis.get_major_ticks(), axis.get_majorticklocs())
    if bb is None:
        bb = labels(axis.get_minor_ticks(), axis.get_minorticklocs())
    if bb is None and axis.get_visible():
        ab = axis.axes.get_window_extent(r)
        band = 14 * r.dpi / 72 if hasattr(r, "dpi") else 14
        if axis.axis_name == "x":
            bb = Bbox.from_extents(ab.x0, ab.y0 - band, ab.x1, ab.y0)
        elif axis.axis_name == "y":
            bb = Bbox.from_extents(ab.x0 - band * 1.6, ab.y0, ab.x0, ab.y1)
    return bb


def _union(items):
    items = [b for b in items if b is not None]
    return Bbox.union(items) if items else None


def _prune(prefix, keep):
    """快取裡同一種的預覽圖只留最新的幾張（編號和別種共用，不能只刪「前第幾張」）"""
    files = sorted(TMP.glob(f"{prefix}-*.png"), key=lambda p: int(p.stem.split("-")[-1]) if p.stem.split("-")[-1].isdigit() else -1)
    for p in files[:-keep]:
        try:
            p.unlink()
        except OSError:
            pass


def hits(fig, doc):
    """圖上可以點的區域。rect 是 [左, 上, 右, 下]，用圖片寬高的比例（0–1、左上角為原點）。
    清單後面的優先（蓋在上面）：整張圖 → 繪圖區 → 刻度 → 軸標題 → 圖例 → 文字 → 表格格子。"""
    spec = specs.BY_ID[doc["template"]]
    titles = {o["key"]: o["title"] for o in spec["options"]}
    opts = doc.get("options", {})
    have = lambda *ks: [k for k in ks if k in titles]  # noqa: E731
    r = fig.canvas.get_renderer()
    W, H = fig.bbox.width, fig.bbox.height
    out = []

    def add(id_, kind, bb, keys, title, pad=3.0, **extra):
        if bb is None or (kind not in ("cell", "sub", "photo", "region", "boundary", "scalebar", "mark") and not keys
                          and "rot" not in extra):
            return
        rect = [max(0.0, (bb.x0 - pad) / W), max(0.0, 1 - (bb.y1 + pad) / H),
                min(1.0, (bb.x1 + pad) / W), min(1.0, 1 - (bb.y0 - pad) / H)]
        out.append({"id": id_, "kind": kind, "keys": list(keys), "title": title,
                    "rect": [round(v, 4) for v in rect], **extra})

    subs = getattr(fig, "_pearlite_subs", None)
    if subs is not None:                  # 拼版：整張圖＝版面設定；每一格點了可以換圖、打開來改
        add("figure", "panel", fig.bbox, have("layout", "cols", "aspect", "panel_label", "journal", "width", "typeface", "font"),
            "整張圖", pad=0)
        for i, a in enumerate(subs):
            add(f"sub:{i}", "sub", a.get_tightbbox(r), [], tr("子圖 ({0})", chr(97 + i)), row=i)
        return out

    add("figure", "panel", fig.bbox, have("journal", "width", "aspect", "typeface", "font"), "整張圖", pad=0)
    axes = [a for a in fig.axes if a.get_visible()]
    if not axes:
        return out
    main = getattr(fig, "_pearlite_main", None) or axes[0]       # 範本可以指定主圖（線掃上面是照片條時）
    look = [o["key"] for o in spec["options"] if o["section"] in ("外觀", "擬合", "曲線", "曲面") and o["kind"] in ("toggle", "choice", "chips", "cmap", "colormode")
            and o["key"] not in ("legend", "journal", "width")]
    rot = {}
    if getattr(main, "name", "") == "3d":                  # 立體圖：拖動繪圖區就旋轉
        rot = {"rot": [round(float(main.elev), 1), round(float(main.azim), 1)]}
    add("plot", "panel", main.bbox, have("palette") + look, "繪圖區", pad=0, data=True, **rot)
    ph = getattr(fig, "_pearlite_photo", None)               # 照片、照片條：點了可以換掃描線顏色、方向鍵微調
    if ph is not None:
        add("photo", "photo", ph[0].bbox, [], ph[1], pad=0, **(ph[2] if len(ph) > 2 else {}))
    for i, arts, title in getattr(fig, "_pearlite_marks", []):    # 照片上的標註：點了打開標註畫面、選好那一個
        add(f"mark:{i}", "mark", _union([_bb(a, r) for a in arts]), [], title, pad=11, row=int(i))
    sb = getattr(fig, "_pearlite_scalebar", None)             # 照片的比例尺：點了改長度、顏色；拖到四個角
    if sb:
        add("scalebar", "scalebar", _union([_bb(a, r) for a in sb]), [], "比例尺", pad=2)
    fs = plt.rcParams["font.size"] * fig.dpi / 72                 # 區域：名稱那一排（點了改名稱、範圍）
    for ax_, lo, hi, row, txt, title in getattr(fig, "_pearlite_regions", []):
        xs = ax_.transData.transform([(lo, 0), (hi, 0)])[:, 0]
        y0 = ax_.bbox.y1
        tb = _bb(txt, r) if txt is not None else None
        y1 = max(tb.y1 if tb is not None else 0, y0 + 1.3 * fs)
        add(f"region:{row}", "region", Bbox([[min(xs), y0], [max(xs), y1]]), [], title, pad=0, table="regions", row=int(row))
    pb = getattr(fig, "_pearlite_bounds", None)               # 區域的交界：可以左右拖（xmap＝圖片寬度比例↔X 軸數值）
    if pb and pb[1]:
        axs, edges, xl = pb
        ax0 = axs[0]
        yb, yt = min(a.bbox.y0 for a in axs), max(a.bbox.y1 for a in axs)
        fx = lambda v: float(ax0.transData.transform((v, 0))[0]) / W  # noqa: E731
        xmap = [round(fx(xl[0]), 6), float(xl[0]), round(fx(xl[1]), 6), float(xl[1])]
        half = 0.012 * W
        for i, e in enumerate(edges):
            xd = fx(e) * W
            add(f"bound:{i}", "boundary", Bbox([[xd - half, yb], [xd + half, yt]]), [], tr("交界 {0}", f"{e:g}"),
                pad=0, value=float(e), xmap=xmap)

    labels = []
    # x 軸在哪一格（XRD 在下面的標準卡片）、哪些是右 Y 軸：範本可以自己說；沒說就是第二個軸＝右 Y 軸
    xax = getattr(fig, "_pearlite_xaxis", main)
    twins = getattr(fig, "_pearlite_twins", None)
    if twins is None:
        twins = [a for a in axes[1:] if a is not xax]
    for ax in axes:
        if not ax.axison:
            continue
        twin = ax in twins
        if ax is not main and not twin and ax is not xax:
            continue
        sides = []
        if ax is main or twin:
            sides.append(("y", ax.yaxis, "ylabel_right" if twin else "ylabel",
                          "ylim_right" if twin else "ylim", None if twin else "ylog",
                          "右 Y 軸刻度" if twin else ("左 Y 軸刻度" if twins else "Y 軸刻度")))
        if ax is xax:
            sides.insert(0, ("x", ax.xaxis, "xlabel", "xlim", "xlog", "X 軸刻度"))
        for which, axis, lab, lim, log, name in sides:
            label = _bb(axis.label, r)
            keys = have(lim, *( [log] if log else []))
            if log and log not in titles and "logscale" in titles:   # 對數刻度合成一排按鈕的範本
                keys.append("logscale")
            if label is None:
                keys += have(lab)                  # 還沒有標題：點刻度也能加
            add(f"ticks:{lab}", "panel", _ticks(axis, r), keys, name)
            if label is not None and lab in titles:
                labels.append((f"text:{lab}", label, lab))
    for id_, bb, key in labels:
        add(id_, "text", bb, [key], titles[key])

    legs = [c for a in axes for c in a.get_children() if isinstance(c, Legend)] + list(fig.legends)
    for i, lg in enumerate(legs):        # 範本可以替每個圖例指定它自己的設定（雙軸的兩個圖例各改各的）
        keys = getattr(lg, "_pearlite_keys", None) or ["legend", "legend_title", "kind_left", "kind_right"]
        add(f"legend:{i}", "panel", _bb(lg, r), have(*keys), getattr(lg, "_pearlite_title", "圖例"))

    for o in spec["options"]:            # 其他畫在圖上的文字（例如「This work」）
        k = o["key"]
        if o["kind"] != "text" or k in ("xlabel", "ylabel", "ylabel_right") or not opts.get(k):
            continue
        for a in axes:
            for t in a.texts:
                if t.get_text() != opts[k]:
                    continue
                extra = {}
                tb = _bb(t, r)
                if o.get("drag") and hasattr(t, "xy"):     # 可以拖的文字：現在離錨點幾 pt（文字中心）、整張圖幾 pt
                    from matplotlib.text import Text as _T
                    bb, s = _T.get_window_extent(t, r), 72 / fig.dpi   # 只算字（標註的引線不算）
                    tb = bb
                    ax_ = t.axes or a
                    anc = ax_.transData.transform(t.xy)
                    if bb is not None:
                        extra = {"drag": o["drag"], "base": [round(float((bb.x0 + bb.x1) / 2 - anc[0]) * s, 2),
                                                            round(float((bb.y0 + bb.y1) / 2 - anc[1]) * s, 2)],
                                 "figpt": [round(W * s, 2), round(H * s, 2)]}
                add(f"text:{k}", "text", tb, [k], o["title"], **extra)

    for i, (t, keys, title) in enumerate(getattr(fig, "_pearlite_hits", [])):   # 範本自己登記的（例如擬合方程式）
        add(f"extra:{i}", "panel", _bb(t, r), have(*keys), title)

    for t, key, row, colname in getattr(fig, "_pearlite_cells", []):   # 圖上直接改表格裡的字（雷達圖的維度、差熱的箭頭標籤）
        cols = doc["tables"].get(f'{doc["mode"]}:{key}', {}).get("columns", [])
        if colname in cols:
            tspec = next((tb for m in spec["modes"] for tb in m["tables"] if tb["key"] == key), {})
            ctitle = next((c["title"] for c in tspec.get("columns", []) if c.get("key") == colname), "文字")
            title = "維度名稱" if spec["id"] == "radar" else ctitle
            add(f"cell:{key}:{row}", "cell", _bb(t, r), [], title,
                table=key, row=int(row), col=cols.index(colname))
    return out


# ── 表格整理（貼上、匯入、識圖共用）────────────────────────────────────
_NUM = re.compile(r"^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?%?$")
_PM = re.compile(r"^\s*([-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)\s*(?:±|\+/-|\+-)\s*((?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)\s*$")


_TEX = [(r"\\pm", "±"), (r"\\times", "×"), (r"\\cdot", "·"), (r"\\mu\b", "μ"), (r"\\%", "%"),
        (r"\^\{?\\circ\}?", "°"), (r"\\circ", "°"), (r"\\AA", "Å"), (r"\\,", " ")]


def _norm(v):
    """全形數字、各種減號 → 一般寫法（只動看起來是數字的格子，欄名裡的 ² 之類不動）；
    辨識結果裡的 LaTeX（\\(\\pm\\)、\\(^{-1}\\)）→ ± 或 Pearlite 的上下標寫法"""
    v = "" if v is None or (isinstance(v, float) and v != v) else str(v).strip()
    v = v.replace("\\(", "$").replace("\\)", "$")
    for pat, rep in _TEX:
        v = re.sub(r"\$\s*" + pat + r"\s*\$", rep, v)      # 整段只有一個符號：$\pm$ → ±
    plain = v
    for pat, rep in _TEX:
        plain = re.sub(pat, rep, plain)
    t = unicodedata.normalize("NFKC", plain.replace("$", "")).replace("−", "-").replace("–", "-").replace("—", "-").replace(" ", "")
    return t if (_NUM.match(t) or _PM.match(t)) else v


def _letters(rows):
    """第一列是不是 Excel 的欄名（A、B、C…）：字母和位置對得上（漏讀幾個也算），而且從 A 開始，或左上角是空的、左邊有列號。
    數據自己的欄名「x、y」不算"""
    cells = [(i, c.upper()) for i, c in enumerate(rows[0]) if c]
    numbered = not rows[0][0] and len(rows) > 2 and _numbered([r[0] for r in rows[1:]])
    if len(cells) < (1 if numbered else 2) or not all(re.fullmatch(r"[A-Z]{1,2}", c) for _, c in cells):
        return False
    first = {sum((ord(ch) - 64) * 26 ** k for k, ch in enumerate(reversed(c))) - i for i, c in cells}
    return len(first) == 1 and (first <= {0, 1} or numbered)


def _numbered(col):
    """列號（1、2、3…）：數字和位置對得上；漏讀、認錯幾個也算"""
    cells = [int(c) - i for i, c in enumerate(col) if c.isdigit()]
    if not cells or len(cells) < sum(bool(c) for c in col):
        return False
    return cells.count(max(set(cells), key=cells.count)) >= max(2 if len(col) > 1 else 1, 0.7 * len(cells))


def clean_rows(rows, ocr=False):
    rows = [[_norm(c) for c in r] for r in rows]
    w = max((len(r) for r in rows), default=0)
    rows = [r + [""] * (w - len(r)) for r in rows]
    # 截圖連 Excel 的欄名（A B C）和列號（1 2 3）一起截到 → 拿掉
    if ocr and rows and _letters(rows):
        corner, rows = rows[0][0], rows[1:]
        if not corner and _numbered([r[0] for r in rows]):
            rows = [r[1:] for r in rows]
    # 「8.18 ± 0.39」→ 拆成數值、誤差兩欄
    w = max((len(r) for r in rows), default=0)
    c = 0
    while c < w:
        cells = [r[c] for r in rows[1:] if r[c]] or [r[c] for r in rows if r[c]]
        hits = [x for x in cells if _PM.match(x)]
        if cells and len(hits) >= 0.6 * len(cells):
            new = []
            for r in rows:
                m = _PM.match(r[c])
                head = r[c] if (not m and r is rows[0]) else None
                a, b = (m.group(1), m.group(2)) if m else ((r[c], "") if head is None else (head, tr("{0} 誤差", head)))
                new.append(r[:c] + [a, b] + r[c + 1:])
            rows, w = new, w + 1
            c += 1
        c += 1
    # 整列、整欄都空的拿掉
    rows = [r for r in rows if any(x for x in r)]
    keep = [i for i in range(w) if any(r[i] for r in rows)]
    return [[r[i] for i in keep] for r in rows]


def parse_text(text):
    """從 Excel、Origin 複製的文字：有 Tab 就照 Tab 切（保留空白格，欄位才不會錯位）"""
    lines = [ln.rstrip("\r") for ln in text.split("\n")]
    if any("\t" in ln for ln in lines):
        return [ln.split("\t") for ln in lines if ln.strip()]
    df = fk.table("\n" + text + "\n", header=None)
    return df.astype(object).where(df.notna(), "").astype(str).values.tolist()


def _rows_reply(rows):
    return {"ok": True, "columns": [str(i) for i in range(len(rows[0]) if rows else 0)], "rows": rows, "total": len(rows)}


# ── 識圖（選 Gleaner 時）：借用 Gleaner 裝好的 PaddleOCR-VL（不改 Gleaner 的任何東西）──────────────
GLEANER = Path.home() / "Library/Application Support/Gleaner"
_ocr = [None]


def _ocr_engine():
    p = _ocr[0]
    if p is not None and p.poll() is None:
        return p
    py = GLEANER / "venv/bin/python"
    models = sorted((GLEANER / "models").glob("PaddleOCR-VL*")) if (GLEANER / "models").exists() else []
    if not py.exists() or not models:
        raise Say(tr("找不到 Gleaner 的本機辨識引擎（PaddleOCR-VL），請先在 Gleaner 裡安裝"))
    cache = CACHE
    cache.mkdir(parents=True, exist_ok=True)
    # 不帶 Pearlite 自己的 PYTHON… 設定（那是給 App 內建的 Python 用的）
    env = {**{k: v for k, v in os.environ.items() if not k.startswith("PYTHON")}, "HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1", "HF_HOME": str(cache),
           "PYTHONIOENCODING": "utf-8"}
    p = subprocess.Popen([str(py), "-I", "-u", str(HERE / "table_ocr.py"), str(models[-1])],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                         text=True, env=env)
    if p.stdout.readline().strip() != "READY":
        raise Say(tr("辨識引擎啟動失敗"))
    _ocr[0] = p
    return p


def _ocr_text(path):
    for attempt in (0, 1):                 # 引擎剛好閒置結束時重開一次
        p = _ocr_engine()
        try:
            p.stdin.write(json.dumps({"image": str(path)}) + "\n"); p.stdin.flush()
            line = p.stdout.readline()
            if line:
                r = json.loads(line)
                if "error" in r:
                    raise RuntimeError(r["error"])
                return r["text"]
        except BrokenPipeError:
            pass
        _ocr[0] = None
    raise Say(tr("辨識引擎沒有回應"))


def otsl_rows(text):
    """PaddleOCR-VL 的表格標記（OTSL）→ 列；萬一回的是 HTML 表格或純文字也能讀"""
    if "<fcel>" in text or "<ecel>" in text:
        rows = []
        for line in text.split("<nl>"):
            cells = re.findall(r"<(fcel|ecel|lcel|ucel|xcel|ched|rhed|srow)>([^<]*)", line)
            if cells:
                rows.append([t.strip() if k in ("fcel", "ched", "rhed", "srow") else "" for k, t in cells])
        return rows
    if "<td" in text or "<th" in text:
        return [[re.sub(r"<[^>]+>", "", c).strip() for c in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", row, re.S)]
                for row in re.findall(r"<tr[^>]*>(.*?)</tr>", text, re.S)]
    return [re.split(r"\s{2,}|\t", ln.strip()) for ln in text.splitlines() if ln.strip()]


def table_text_rows(text):
    """模型寫的表格 → 列：JSON（{"rows": [[…]]}）、Markdown 表格、OTSL、HTML、純文字都讀"""
    t = re.sub(r"^\s*```\w*\s*|\s*```\s*$", "", text or "").strip()
    i, j = t.find("{"), t.rfind("}")
    for part in (t, t[i:j + 1] if 0 <= i < j else ""):
        try:
            d = json.loads(part)
        except ValueError:
            continue
        rows = d.get("rows") if isinstance(d, dict) else d
        if isinstance(rows, list):
            return [["" if c is None else str(c) for c in r] for r in rows if isinstance(r, list)]
    lines = [ln.strip() for ln in t.splitlines() if ln.strip().startswith("|")]
    if len(lines) > 1:
        cells = [[c.strip() for c in ln.strip("|").split("|")] for ln in lines]
        return [r for r in cells if not all(re.fullmatch(r":?-{2,}:?", c) for c in r)]
    return otsl_rows(t)


def build(doc):
    spec = specs.BY_ID[doc["template"]]
    return spec["render"](specs.sanitize(doc))


def handle(req):
    cmd = req.get("cmd")
    if cmd == "ping":
        return {"ok": True}
    if cmd == "specs":
        return {"ok": True, **specs.public_specs()}
    if cmd == "render" and req.get("preview"):        # 拖動旋轉立體圖：快速預覽（沿用版面、不算點擊區域）
        specs._PREVIEW = True
        try:
            fig = build(req["doc"])
            _counter[0] += 1
            path = TMP / f"rotate-{_counter[0]}.png"
            fig.savefig(path, dpi=int(req.get("dpi", 150)))
            plt.close(fig)
        finally:
            specs._PREVIEW = False
        _prune("rotate", 4)
        return {"ok": True, "png": str(path)}
    if cmd == "render":
        fig = build(req["doc"])
        _counter[0] += 1
        path = TMP / f"preview-{_counter[0]}.png"
        dpi = int(req.get("dpi", 220))
        fig.set_dpi(dpi)            # 先設成同一個 dpi，存檔時排好的位置才能直接拿來算 hits
        fig.savefig(path, dpi=dpi)
        hs = hits(fig, req["doc"])
        w, h = fig.get_size_inches() * 25.4
        plt.close(fig)
        _prune("preview", 3)                                # 只留最近幾張
        notes = list(getattr(fig, "_pearlite_notes", []))
        return {"ok": True, "png": str(path), "mm": [round(w, 1), round(h, 1)], "hits": hs, "notes": notes}
    if cmd == "thumb":                                  # 專案清單的小縮圖：同一個 key（圖的編號＋修改時間＋樣式）只畫一次
        th = TMP / "thumbs"
        th.mkdir(exist_ok=True)
        path = th / (re.sub(r"[^\w.-]", "_", str(req["key"])) + ".png")
        if not path.exists():
            fig = build(req["doc"])
            fig.savefig(path, dpi=int(req.get("dpi", 60)))
            plt.close(fig)
        return {"ok": True, "png": str(path)}
    if cmd == "export":
        fig = build(req["doc"])
        paths = fk.save(fig, req.get("name") or "figure", formats=tuple(req.get("formats") or ("pdf", "png")),
                        folder=req.get("folder") or (specs.DATA_ROOT / "Exports" if specs.DATA_ROOT != specs.ROOT else None))
        plt.close(fig)
        return {"ok": True, "files": [str(p) for p in paths]}
    if cmd == "check":                                  # 投稿前檢查：專案裡編了號的圖
        import check
        found, uses = [], []
        for f in req.get("figs") or []:
            doc = f["doc"]
            try:
                fig = build(doc)
            except Exception as e:  # noqa: BLE001
                found.append({"level": "error", "key": f"build|{f['ref']}", "where": f["label"], "text": tr("畫不出來：{0}", e)})
                continue
            found += check.inspect(fig, doc, f["label"], f["ref"])
            found += check.example_issues(doc, f["label"], f["ref"])
            links = set(getattr(fig, "_pearlite_zoom_pairs", []))
            for u in getattr(fig, "_pearlite_uses", []):
                uses.append({"fig": f["label"], "ref": f["ref"], "k": u["k"], "path": u["path"], "box": u["box"],
                             "nm": u["nm"], "links": links})
            plt.close(fig)
        found += check.duplicates(uses)
        return {"ok": True, "findings": found, "photos": len(uses)}
    if cmd == "import":
        p = Path(req["path"])
        suf = p.suffix.lower()
        if suf == ".xls":
            df = _read_xls(p, req.get("sheet"))          # 舊版 Excel：自己讀（pandas 要另外裝套件）
        elif suf == ".xlsx":
            df = pd.read_excel(p, sheet_name=req.get("sheet") or 0, header=None)
        if suf in (".csv", ".xls"):
            ed = specs.parse_edax_linescan(p, df if suf == ".xls" else None)     # EDAX 的線掃：表格＋掃描線在照片上的位置
            if ed:
                head, rows, info = ed
                return {**_rows_reply([head] + rows), "linescan": info}
        if suf in (".xls", ".xlsx"):
            pass
        elif suf == ".csv":
            df = pd.read_csv(p, header=None, sep=None, engine="python")
        else:   # .xy、.txt、.dat：空白或 Tab 分隔
            df = pd.read_csv(p, header=None, sep=r"\s+|\t|,", engine="python", comment="#")
        return _rows_reply(clean_rows(_strings(df)["rows"]))
    if cmd in ("ocr", "ocr_rows", "ocr_text"):          # Gleaner 的模型／App 內建辨識好的格子／自己的模型寫的文字
        raw = req["rows"] if cmd == "ocr_rows" else table_text_rows(_ocr_text(req["path"]) if cmd == "ocr" else req["text"])
        rows = clean_rows(raw, ocr=True)
        if not rows:
            raise Say(tr("截圖裡沒有辨識到表格"))
        return _rows_reply(rows)
    if cmd == "photo_meta":
        m = specs.photo_meta(req.get("path"))
        return {"ok": True, **(m or {})}
    if cmd == "trace_edge":
        pts = req.get("pts") or [q for q in (req.get("pt"), req.get("pt2")) if q]
        extend = req.get("extend", req.get("pt2") is None)
        return {"ok": True, "points": specs.trace_edge(req.get("path"), pts, req.get("area"), extend)}
    if cmd == "locate_photo":
        return {"ok": True, "found": specs.locate_photo(req.get("big"), req.get("small"), req.get("ratio"),
                                                        req.get("area"), req.get("small_area"))}
    if cmd == "scan_bounds":
        return {"ok": True, **specs.scan_bounds(req["doc"])}
    if cmd == "autofill":
        return {"ok": True, **specs.autofill(req["doc"], req.get("table", ""))}
    if cmd == "scan_guess":
        found = specs.guess_scan(req.get("path"))
        return {"ok": True, "scan": found, "fit": None if found else specs.fit_scan(req.get("doc"), req.get("path"))}
    if cmd == "convert":
        return {"ok": True, "tables": specs.convert(req["doc"], req["to"])}
    if cmd == "parse":
        return _rows_reply(clean_rows(parse_text(req["text"])))
    return {"ok": False, "error": f"不認得的指令 {cmd!r}"}


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            # 繪圖函式（例如 fk.save）會 print 提示文字；全部改印到 stderr，
            # stdout 只留給一行一個的 JSON 回應，App 才不會讀錯。
            with contextlib.redirect_stdout(sys.stderr):
                resp = handle(json.loads(line))
        except Exception as e:  # noqa: BLE001
            plt.close("all")
            resp = {"ok": False, "error": str(e) if isinstance(e, Say) else f"{type(e).__name__}: {e}",
                    "detail": traceback.format_exc()}
        try:
            out = json.dumps(_plain(resp), ensure_ascii=False, allow_nan=False)
        except Exception as e:  # noqa: BLE001
            out = json.dumps({"ok": False, "error": tr("回應格式錯誤：{0}", e)}, ensure_ascii=False)
        sys.__stdout__.write(out + "\n")
        sys.__stdout__.flush()


def _plain(o):
    """回應裡的 numpy 數字轉成一般數字、NaN／無限大轉成 null（App 讀不懂 NaN，會一直等不到回應）"""
    import math
    if isinstance(o, dict):
        return {str(k): _plain(v) for k, v in o.items()}
    if isinstance(o, (list, tuple)):
        return [_plain(v) for v in o]
    if isinstance(o, np.generic):
        o = o.item()
    if isinstance(o, float) and not math.isfinite(o):
        return None
    if isinstance(o, Path):
        return str(o)
    return o


if __name__ == "__main__":
    main()
