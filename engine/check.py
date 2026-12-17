"""投稿前檢查：專案裡編了號（正文、補充資料）的圖才檢查——也就是匯出、放進論文的那些。

每張圖照最後印出來的大小看：最小字級、太細的線、照片解析度（ppi）、寬高合不合期刊、還是不是範例數據。
重複照片參考 Proofig、Imagetwin 的做法：只看論文裡真的用到的圖，把每一格照片拆開兩兩比對——
同一個檔案的同一塊（裁切範圍重疊）直接算；不同檔案用畫面比對，旋轉 90°、翻轉、裁切過的也找得到
（照片有比例時先換成一樣的 nm／像素再比）。找到的都只是「請看一下」，最後由人判斷；
同一張拼版裡用放大區域框連起來的兩格是故意的，不算。
"""
import hashlib
from pathlib import Path

import numpy as np

import figkit as fk
import specs
from i18n import tr

MIN_FONT = {"nature": 5.0, "acs": 4.5}     # 期刊作者須知寫的最小字；沒寫的照 5 pt 檢查、6 pt 以下提醒
MIN_LW = 0.25                              # pt
MIN_PPI = 300
MAX_H = 240.0                              # mm（大部分期刊一頁可用的高）
JNAME = {"nature": "Nature", "acs": "ACS", "elsevier": "Elsevier", "rsc": "RSC", "wiley": "Wiley"}


def _letter(k):
    return "abcdefghijklmnopqrstuvwxyz"[k] if k is not None and 0 <= k < 26 else None


def _where(label, k):
    l_ = _letter(k)
    return tr("{0}（{1}）", label, l_) if l_ else label


# ── 一張圖：字、線、照片、尺寸 ─────────────────────────────────────────
def inspect(fig, doc, label, ref):
    import matplotlib.text as mtext
    from matplotlib.lines import Line2D
    from matplotlib.patches import Patch
    from matplotlib.collections import LineCollection
    out = []
    fig.draw_without_rendering()
    panel_of = getattr(fig, "_pearlite_panel_of", {})
    o = doc.get("options", {})
    journal = o.get("journal", "acs")
    W, H = fig.get_size_inches() * 25.4

    def k_of(artist):
        ax = getattr(artist, "axes", None)
        return panel_of.get(ax) if ax is not None else None

    def shown(a):
        if not a.get_visible() or a.get_alpha() == 0:
            return False
        ax = getattr(a, "axes", None)
        return ax is None or ax.get_visible()

    # 字
    small = None
    for t in fig.findobj(mtext.Text):
        if not shown(t) or not t.get_text().strip():
            continue
        fs = float(t.get_fontsize())
        if small is None or fs < small[0]:
            small = (fs, t.get_text().strip(), k_of(t))
    lim = MIN_FONT.get(journal, 5.0)
    if small and small[0] < lim - 1e-6:
        out.append({"level": "error", "key": f"font|{ref}", "where": _where(label, small[2]),
                    "text": tr("最小的字只有 {0} pt（「{1}」），{2} 要求至少 {3} pt", f"{small[0]:.1f}", small[1][:16], JNAME.get(journal, journal), f"{lim:g}")})
    elif small and small[0] < 6 - 1e-6 and journal not in MIN_FONT:
        out.append({"level": "warn", "key": f"font|{ref}", "where": _where(label, small[2]),
                    "text": tr("最小的字 {0} pt（「{1}」），印出來偏小，多數期刊建議 6 pt 以上", f"{small[0]:.1f}", small[1][:16])})

    # 線
    thin = None
    tick_markers = {0, 1, 2, 3, "|", "_"}

    def consider(w, a):
        nonlocal thin
        if w and w > 0 and (thin is None or w < thin[0]):
            thin = (float(w), k_of(a))

    for ln in fig.findobj(Line2D):
        if not shown(ln):
            continue
        if ln.get_linestyle() not in ("None", "none", "", " ") and len(np.atleast_1d(ln.get_xdata())) > 1:
            consider(ln.get_linewidth(), ln)
        elif ln.get_marker() in tick_markers:                    # 刻度線：marker 的邊寬就是刻度的粗細
            consider(ln.get_markeredgewidth(), ln)
    for pt in fig.findobj(Patch):
        if not shown(pt) or pt is fig.patch or pt.get_linewidth() <= 0:
            continue
        ec = pt.get_edgecolor()
        if ec is None or len(ec) < 4 or ec[3] == 0:
            continue
        consider(pt.get_linewidth(), pt)
    for lc in fig.findobj(LineCollection):
        if shown(lc):
            for w in np.atleast_1d(lc.get_linewidths()):
                consider(w, lc)
    if thin and thin[0] < MIN_LW - 1e-6:
        out.append({"level": "warn", "key": f"lw|{ref}", "where": _where(label, thin[1]),
                    "text": tr("有線只有 {0} pt，印出來可能看不清楚（建議 ≥ {1} pt）", f"{thin[0]:.2f}", MIN_LW)})

    # 照片解析度：照片的像素 ÷ 印出來的寬
    low = {}
    for ax in fig.axes:
        if not ax.get_visible():
            continue
        for im in ax.images:
            a = im.get_array()
            if a is None or a.shape[0] < 50 or a.shape[1] < 50:
                continue
            l, r = sorted(im.get_extent()[:2])
            vl, vr = sorted(ax.get_xlim())
            vis = max(0.0, min(r, vr) - max(l, vl))
            if vis <= 0 or vr <= vl:
                continue
            px = a.shape[1] * vis / (r - l)
            w_in = ax.get_position().width * W / 25.4 * vis / (vr - vl)
            if w_in <= 0:
                continue
            ppi = px / w_in
            k = panel_of.get(ax)
            if ppi < MIN_PPI and (k not in low or ppi < low[k]):
                low[k] = ppi
    for k, ppi in low.items():
        out.append({"level": "warn", "key": f"ppi|{ref}#{k}", "where": _where(label, k),
                    "text": tr("照片印出來只有 {0} ppi（期刊要 ≥ {1}），換解析度高一點的原圖，或把這格縮小", f"{ppi:.0f}", MIN_PPI)})

    # 尺寸
    widths = fk.JOURNALS.get(journal, fk.JOURNALS["acs"])
    if W > widths["double"] + 0.5:
        out.append({"level": "error", "key": f"size|{ref}", "where": label,
                    "text": tr("寬 {0} mm，比 {1} 雙欄（{2} mm）還寬", f"{W:.0f}", JNAME.get(journal, journal), f"{widths['double']:g}")})
    if H > MAX_H:
        out.append({"level": "warn", "key": f"height|{ref}", "where": label,
                    "text": tr("高 {0} mm，一頁可能放不下（多數期刊約 {1} mm）", f"{H:.0f}", f"{MAX_H:.0f}")})
    return out


# ── 還是範例數據 ───────────────────────────────────────────────────────
def _norm(v):
    s = str(v if v is not None else "").strip()
    try:
        return repr(round(float(s), 9))
    except ValueError:
        return s


def _tables_key(tables):
    out = []
    for k in sorted(tables or {}):
        t = tables[k] or {}
        out.append((k, tuple(t.get("columns") or []), tuple(tuple(_norm(c) for c in r) for r in (t.get("rows") or []))))
    return tuple(out)


def is_example(d):
    if not d:
        return False
    s_ = specs.BY_ID.get(d.get("template"))
    if not s_ or d.get("template") == "multi":
        return False
    if d.get("template") == "photo":
        return str(d.get("options", {}).get("photo") or "") == str(s_["defaults"]["options"].get("photo"))
    return bool(d.get("tables")) and _tables_key(d.get("tables")) == _tables_key(s_["defaults"].get("tables"))


def _photo_missing(d):
    o = (d or {}).get("options", {})
    return (d or {}).get("template") in ("photo", "linescan") and o.get("photo") and specs._photo_path(o.get("photo")) is None


def example_issues(doc, label, ref):
    """還是範例數據、或照片檔不見了"""
    out = []
    if _photo_missing(doc):
        out.append({"level": "error", "key": f"nophoto|{ref}", "where": label, "text": tr("找不到照片檔（被移走或刪掉了）")})
    if doc.get("template") == "multi":
        t = (doc.get("tables") or {}).get("default:panels") or {}
        cols = t.get("columns") or []
        ci = cols.index("fig") if "fig" in cols else 0
        for k, row in enumerate(t.get("rows") or []):
            r = str(row[ci] if ci < len(row) else "").strip()
            if not r:
                continue
            sd = None if r.startswith("tpl:") else specs.load_ref(r)
            if r.startswith("tpl:") or is_example(sd):
                out.append({"level": "error", "key": f"example|{ref}#{k}", "where": _where(label, k),
                            "text": tr("這一格還是範例（換成自己的圖或數據）")})
            elif sd is None:
                out.append({"level": "error", "key": f"missing|{ref}#{k}", "where": _where(label, k),
                            "text": tr("這一格的圖找不到（被刪掉了）")})
            elif _photo_missing(sd):
                out.append({"level": "error", "key": f"nophoto|{ref}#{k}", "where": _where(label, k),
                            "text": tr("這一格的照片檔找不到（被移走或刪掉了）")})
    elif is_example(doc):
        out.append({"level": "error", "key": f"example|{ref}", "where": label, "text": tr("這張圖還是範例數據")})
    return out


# ── 重複照片 ───────────────────────────────────────────────────────────
_HASH = {}
_IMG = {}


def _file_hash(path):
    p = specs._photo_path(path) or Path(path)     # 圖裡存的是相對路徑（images/…）：照資料夾找到真正的檔
    try:
        st = p.stat()
    except OSError:
        return path
    key = (path, st.st_mtime, st.st_size)
    if key not in _HASH:
        h = hashlib.sha1()
        with open(p, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        _HASH[key] = h.hexdigest()
    return _HASH[key]


def _gray(path):
    if path not in _IMG:
        a = specs._load_photo(path)
        if a is not None and a.ndim == 3:
            a = a[..., :3].mean(axis=2)
        _IMG[path] = None if a is None else a.astype(np.float32)
    return _IMG[path]


def _resize(a, f):
    """縮小 f 倍（面積平均，f ≥ 1；f < 1 時最近鄰放大）"""
    from PIL import Image
    h, w = a.shape
    nw, nh = max(1, int(round(w / f))), max(1, int(round(h / f)))
    return np.asarray(Image.fromarray(a).resize((nw, nh), Image.BILINEAR if f < 1 else Image.BOX), dtype=np.float32)


def _ncc_max(L, T):
    """T 在 L 裡最像的位置（零平均正規化互相關，T 整個在 L 裡面）"""
    th, tw = T.shape
    Lh, Lw = L.shape
    if th > Lh or tw > Lw:
        return -1.0, None
    T0 = T - T.mean()
    tn = float(np.sqrt((T0 ** 2).sum()))
    if tn < 1e-3 * T0.size:
        return -1.0, None
    sh = (Lh + th - 1, Lw + tw - 1)
    corr = np.fft.irfft2(np.fft.rfft2(L, sh) * np.fft.rfft2(T0[::-1, ::-1], sh), sh)[th - 1:Lh, tw - 1:Lw]
    ii = np.pad(L, ((1, 0), (1, 0))).cumsum(0).cumsum(1)
    i2 = np.pad(L * L, ((1, 0), (1, 0))).cumsum(0).cumsum(1)
    def win(c):
        return c[th:, tw:] - c[:-th, tw:] - c[th:, :-tw] + c[:-th, :-tw]
    n = th * tw
    s1, s2 = win(ii), win(i2)
    var = np.maximum(s2 - s1 * s1 / n, 0)
    ok = var > (2.0 ** 2) * n                          # 平平的地方不算
    ncc = np.where(ok, corr / (np.sqrt(np.maximum(var, 1e-9)) * tn), -1)
    i = int(np.argmax(ncc))
    return float(ncc.flat[i]), divmod(i, ncc.shape[1])


def _orients(a):
    for k in range(4):
        r = np.rot90(a, k)
        yield (k, False), r
        yield (k, True), r[:, ::-1]


def _same_region(A, B, coarse=160, fine=320):
    """A、B（不同檔案）有沒有拍到同一塊：先在小圖上找（8 種方向），找到再用大一點的圖確認"""
    ga, gb = _gray(A["path"]), _gray(B["path"])
    if ga is None or gb is None:
        return None
    ra = ga[A["box"][1]:A["box"][3], A["box"][0]:A["box"][2]]
    rb = gb[B["box"][1]:B["box"][3], B["box"][0]:B["box"][2]]
    if min(ra.shape) < 32 or min(rb.shape) < 32:
        return None
    sa = sb = 1.0                                       # 先換成一樣的 nm／像素（都有比例時）
    if A["nm"] > 0 and B["nm"] > 0:
        if A["nm"] < B["nm"]:
            sa = B["nm"] / A["nm"]
        else:
            sb = A["nm"] / B["nm"]
        if max(sa, sb) > 6:                              # 倍率差太多：縮完太小，比不出來
            return None
    best = None
    for size in (coarse, fine):
        f = max(ra.shape[0] / sa, ra.shape[1] / sa, rb.shape[0] / sb, rb.shape[1] / sb) / size
        f = max(f, 1.0)
        xa, xb = _resize(ra, sa * f), _resize(rb, sb * f)
        S, L, swap = (xa, xb, False) if xa.size <= xb.size else (xb, xa, True)
        h, w = S.shape
        T = S[int(h * 0.2):int(h * 0.8), int(w * 0.2):int(w * 0.8)]   # 中間 60%（部分重疊也找得到）
        if min(T.shape) < 20:
            return None
        if best is None:
            cand = []
            for ori, To in _orients(T):
                sc, _ = _ncc_max(L, To)
                cand.append((sc, ori))
            sc, ori = max(cand)
            if sc < 0.85:
                return None
            best = ori
        else:
            k, fl = best
            To = np.rot90(T, k)
            To = To[:, ::-1] if fl else To
            sc, _ = _ncc_max(L, To)
            if sc < 0.8:
                return None
            return sc
    return None


def duplicates(uses):
    """uses：[{fig, ref, k, path, box, nm, links}]（論文裡每一格照片）"""
    out = []
    for u in uses:
        u["hash"] = _file_hash(u["path"])
    for i in range(len(uses)):
        for j in range(i + 1, len(uses)):
            A, B = uses[i], uses[j]
            if A["ref"] == B["ref"] and ((A["k"], B["k"]) in A["links"] or (B["k"], A["k"]) in A["links"]):
                continue                                 # 放大區域框連起來的兩格：故意的
            if A["ref"] == B["ref"] and A["k"] == B["k"]:
                continue
            wa, wb = _where(A["fig"], A["k"]), _where(B["fig"], B["k"])
            key = "dup|" + "|".join(sorted([f"{A['ref']}#{A['k']}", f"{B['ref']}#{B['k']}"]))
            if A["hash"] == B["hash"]:
                ax0, ay0, ax1, ay1 = A["box"]; bx0, by0, bx1, by1 = B["box"]
                iw, ih = max(0, min(ax1, bx1) - max(ax0, bx0)), max(0, min(ay1, by1) - max(ay0, by0))
                small = min((ax1 - ax0) * (ay1 - ay0), (bx1 - bx0) * (by1 - by0)) or 1
                ov = iw * ih / small
                if ov > 0.25:
                    same = A["path"] == B["path"]
                    out.append({"level": "error", "key": key, "where": f"{wa} ↔ {wb}",
                                "text": (tr("用了同一張照片（{0}）", Path(A["path"]).name) if same else
                                         tr("是同一張照片的兩個檔案（{0}、{1}）", Path(A["path"]).name, Path(B["path"]).name))
                                + (tr("，畫面重疊 {0}", f"{ov:.0%}") if ov < 0.97 else "")})
                continue
            sc = _same_region(A, B)
            if sc is not None:
                out.append({"level": "warn", "key": key, "where": f"{wa} ↔ {wb}",
                            "text": tr("不同的檔案，但畫面很像同一塊（相似度 {0}，可能裁切、翻轉或旋轉過）", f"{sc:.2f}")})
    return out
