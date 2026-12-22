"""識圖：把圖片裡的表格變成列、欄。
・內建：Windows 的文字辨識（由外殼程式呼叫，回傳每個字的位置），這裡照位置排成表格
・自己的模型：Claude、OpenAI、Gemini，或任何相容 OpenAI 格式的服務（包括這台電腦上的 Ollama、LM Studio）。
  只有選了這一種才會把截圖送出去；金鑰用 Windows 的帳號加密後存在設定檔，其他帳號、其他電腦解不開"""
import base64
import ctypes
import io
import json
import re
import urllib.error
import urllib.parse
import urllib.request

from base import WIN, Fail, settings, tr

SERVICES = {"claude": "https://api.anthropic.com/v1", "openai": "https://api.openai.com/v1",
            "gemini": "https://generativelanguage.googleapis.com/v1beta/openai", "other": ""}
ASK = ("Read the table in this image. Copy every cell exactly as printed: keep signs, decimal points, units, superscripts and ± values. "
       "Use an empty string for an empty cell. Do not add, guess, round or convert anything. If there is no table, return an empty list of rows.")


# ── 內建：字的位置 → 表格 ────────────────────────────────────────────────
def table_from_words(words):
    """words＝[[文字, 左, 上, 寬, 高], …]（像素）"""
    ws = [(str(t), float(x), float(y), float(x) + float(w), float(y) + float(h)) for t, x, y, w, h in words if str(t).strip() and h > 0]
    if not ws:
        return []
    hs = sorted(w[4] - w[2] for w in ws)
    H = hs[len(hs) // 2]
    # 列：垂直中心差不多的一排
    rows = []
    for w in sorted(ws, key=lambda w: (w[2] + w[4]) / 2):
        c = (w[2] + w[4]) / 2
        if rows and c - rows[-1][0] < 0.6 * H:
            r = rows[-1]
            r[1].append(w)
            r[0] = sum((v[2] + v[4]) / 2 for v in r[1]) / len(r[1])
        else:
            rows.append([c, [w]])
    # 格：同一列裡靠得近的字是同一格
    cells = []
    for i, (_, r) in enumerate(rows):
        r.sort(key=lambda w: w[1])
        cur = [i, r[0][1], r[0][3], r[0][0]]
        for t, x0, _, x1, _ in r[1:]:
            if x0 - cur[2] < 0.75 * H:
                cur[3] += (" " if x0 - cur[2] > 0.12 * H else "") + t
                cur[2] = max(cur[2], x1)
            else:
                cells.append(cur)
                cur = [i, x0, x1, t]
        cells.append(cur)
    cells = _table_only(_rejoin(cells, H))
    at = sorted({c[0] for c in cells})                # 拿掉的列不留空白
    cells = [[at.index(c[0]), *c[1:]] for c in cells]
    # 欄：窄的格子先定位置；橫跨好幾欄的（合併的標題）不拿來定
    cols = []
    for _, x0, x1, _ in sorted(cells, key=lambda c: c[2] - c[1]):
        hit = [c for c in cols if min(x1, c[1]) - max(x0, c[0]) > 0]
        if not hit:
            cols.append([x0, x1])
        elif len(hit) == 1:
            hit[0][0], hit[0][1] = min(hit[0][0], x0), max(hit[0][1], x1)
    cols.sort()
    j = 0
    while j + 1 < len(cols):                          # 相鄰兩欄從來沒有同時有字，又有格子橫跨兩邊 → 其實是同一欄（靠左、靠右沒對齊）
        a, b = cols[j], cols[j + 1]
        on = [{c[0] for c in cells if min(c[2], k[1]) > max(c[1], k[0]) and not (c[1] < a[1] and c[2] > b[0])} for k in (a, b)]
        if not on[0] & on[1] and sum(c[1] < a[1] and c[2] > b[0] for c in cells) >= 1:
            cols[j:j + 2] = [[a[0], b[1]]]
        else:
            j += 1
    out = [[""] * len(cols) for _ in at]
    for i, x0, x1, t in cells:
        k = max(range(len(cols)), key=lambda j: (min(x1, cols[j][1]) - max(x0, cols[j][0]), -abs(x0 + x1 - cols[j][0] - cols[j][1])))
        out[i][k] = f"{out[i][k]} {t}".strip()
    return tidy(out)


def _rejoin(cells, H):
    """字距寬的字體，「Rate (C)」「Ref. 12」「8.18 ± 0.39」會斷開：中間不是真的欄界就接回去。
    欄界＝其他列在這個位置都是空的，而且兩邊都有數據"""
    rows = {}
    for c in cells:
        rows.setdefault(c[0], []).append(list(c))
    out = []
    for i, r in rows.items():
        cur = r[0]
        for c in r[1:]:
            a, b = cur[2], c[1]
            joined = False
            tail = c[3][0] in "(（" and cur[3][-1] not in ")）" or re.match(r"±|\+\s?\d", c[3])      # 單位、誤差值不會自己成一欄
            if b - a < (3 if tail else 1.5) * H:
                m = (a + b) / 2
                others = [o for k, o in rows.items() if k != i]
                joined = (tail or cur[3][-1] == "±" or any(x0 < m < x1 for o in others for _, x0, x1, _ in o)
                          or not any(x0 < cur[2] and x1 > cur[1] for o in others for _, x0, x1, _ in o)
                          or not any(x0 < c[2] and x1 > c[1] for o in others for _, x0, x1, _ in o))
            if joined:
                cur = [i, cur[1], max(cur[2], c[2]), re.sub(r"(?<=\d) \+ ?(?=\d)", " ± ", f"{cur[3]} {c[3]}")]
            else:
                out.append(cur)
                cur = c
        out.append(cur)
    return out


def _table_only(cells):
    """拿掉不是數據的：表格上下的標題、註解，還有 Excel 的欄名（A B C）和列號（1 2 3）。cells＝[第幾列, 左, 右, 文字]"""
    def lines(cs):
        by = {}
        for c in cs:
            by.setdefault(c[0], []).append(c)
        return [by[k] for k in sorted(by)]
    rows = lines(cells)
    for end in (0, -1):                               # 只有一格、又很寬的一列＝標題或註解
        while len(rows) > 2 and len(rows[end]) == 1 and sum(len(r) > 1 for r in rows) >= 2:
            (_, x0, x1, _), rest = rows[end][0], [c for r in rows if len(r) > 1 for c in r]
            if x1 - x0 < 0.45 * (max(c[2] for c in rest) - min(c[1] for c in rest)):
                break
            rows.pop(end)
    head = rows[0] if rows else []
    if len(rows) > 2 and head and sum(len(c[3]) == 1 for c in head) >= 0.6 * len(head):
        at = [ord(c[3][0].upper()) - 65 - i for i, c in enumerate(head)]
        k = max(set(at), key=at.count)
        if k >= 0 and at.count(k) >= max(min(2, len(at)), 0.6 * len(at)) and max(len(r) for r in rows[1:]) >= len(head):
            left, body = head[0][1], rows[1:]
            one = lambda t: re.sub(r"^[Il|]$", "1", t)  # noqa: E731
            nums = [(i, r[0]) for i, r in enumerate(body) if one(r[0][3]).isdigit() and r[0][2] < left]
            off = [int(one(c[3])) - i for i, c in nums]
            if off and off.count(max(set(off), key=off.count)) >= 0.6 * len(body):      # 兩樣都有才是 Excel（表頭本來就叫 x、y 的不動）
                edge = min(left, max(n[2] for _, n in nums) + 1)
                rows = [r for r in ([c for c in r if c[2] >= edge] for r in body) if r]
    return [c for r in rows for c in r]


# ── 內建：逐格再讀一次 ────────────────────────────────────────────────
def _ink(path):
    """每個像素和附近底色差多少（0～1；深色底也一樣）"""
    import numpy as np
    from PIL import Image
    a = np.asarray(Image.open(path).convert("L"), dtype=np.float32)
    n = 24
    H, W = a.shape
    pad = np.pad(a, ((0, -H % n), (0, -W % n)), mode="edge")
    r, c = pad.shape[0] // n, pad.shape[1] // n
    m = np.median(pad.reshape(r, n, c, n).swapaxes(1, 2).reshape(r, c, -1), axis=2)
    d = np.abs(a - np.kron(m, np.ones((n, n), np.float32))[:H, :W])
    return d / max(60.0, float(np.percentile(d, 99.8)))


def _runs(on, gap):
    """一排開關裡連續的段落；中間斷開不到 gap 的算同一段"""
    out = []
    for i in on.nonzero()[0].tolist():
        if out and i - out[-1][1] <= gap:
            out[-1][1] = i + 1
        else:
            out.append([i, i + 1])
    return out


def _lines_out(on, T):
    """拿掉表格線：很長的橫線、直線"""
    for m, L in ((on, 4 * T), (on.T, 2.5 * T)):
        for k in (m.sum(1) > L).nonzero()[0]:
            for a, b in _runs(m[k], 1):
                if b - a > L:
                    m[k, a:b] = False


def _height(on):
    """字高：先拿掉跨過半張圖的線，再看一行一行的高度"""
    on = on.copy()
    on[on.mean(1) > 0.5] = False
    on[:, on.mean(0) > 0.5] = False
    hs = sorted(b - a for a, b in _runs(on.any(1), 1) if b - a >= 6)
    return max(6.0, float(hs[len(hs) // 2])) if hs else 0


def _cells(on, T):
    """剩下的字分成一塊一塊：[左, 上, 寬, 高]"""
    out = []
    for y0, y1 in _runs(on.any(1), 1):
        if y1 - y0 < 0.4 * T:
            continue
        for x0, x1 in _runs(on[y0:y1].any(0), int(0.7 * T)):
            ys = on[y0:y1, x0:x1].any(1).nonzero()[0]
            a, b = y0 + int(ys[0]), y0 + int(ys[-1]) + 1
            if 0.45 * T <= b - a <= 2.2 * T and 0.08 * T <= x1 - x0:
                out.append([x0, a, x1 - x0, b - a])
    return out


def _sheet(ink, cells, T, path, copies, gap=22, line=84, size=34, anchor=""):
    """每一塊重複排成一行（白底黑字），太多就分成幾大欄"""
    import numpy as np
    from PIL import Image, ImageDraw, ImageFont
    k, rows = size / T, 28 if len(cells) <= 160 else 80
    word = None
    if anchor:
        from matplotlib import font_manager
        f = ImageFont.truetype(font_manager.findfont("DejaVu Sans"), int(size * 1.25))
        x0, y0, x1, y1 = f.getbbox(anchor)
        im = Image.new("L", (x1 - x0, y1 - y0))
        ImageDraw.Draw(im).text((-x0, -y0), anchor, 255, f)
        word = np.asarray(im, np.float32) / 255
    lead = word.shape[1] + gap if word is not None else 0
    block = int((max(c[2] for c in cells) * k + gap + 12) * copies + 2 * lead + 120)
    page = np.zeros((min(rows, len(cells)) * line + 60, block * (-(-len(cells) // rows))), np.float32)
    out, q = [], max(1, int(0.12 * T))
    for i, (x, y, w, h) in enumerate(cells):
        part = ink[max(0, y - q):y + h + q, max(0, x - q):x + w + q]
        im = Image.fromarray((np.clip(part, 0, 1) * 255).astype(np.uint8))
        t = np.asarray(im.resize((max(1, round(part.shape[1] * k)), max(1, round(part.shape[0] * k))), Image.LANCZOS), np.float32) / 255
        ox, oy, step = (i // rows) * block + 40 + lead, (i % rows) * line + 20, t.shape[1] + gap
        t = t[:page.shape[0] - oy]
        for c in range(copies):
            page[oy:oy + t.shape[0], ox + c * step:ox + c * step + t.shape[1]] = t
        if word is not None:
            for x2 in (ox - lead, ox + copies * step):
                page[oy + 4:oy + 4 + word.shape[0], x2:x2 + word.shape[1]] = word[:page.shape[0] - oy - 4]
        out.append({"at": [x, y, w, h], "x": ox, "y": oy, "step": step, "h": t.shape[0], "n": copies})
    Image.fromarray((255 - page * 255).astype(np.uint8)).save(path)
    return {"sheet": str(path), "cells": out}


ONE, MANY = {"copies": 1, "anchor": "Sample"}, {"copies": 4, "anchor": "Sample"}


def cells(path, words, first, sheet, again=False):
    """自己找出表格裡的每一格，排成一張乾淨的圖（sheet）再讀：單獨的短字 Windows 常當成雜點，兩旁放個字陪著就讀得到。
    again：只排還沒讀到的格子，每一格重複幾遍"""
    ink = _ink(path)
    on = ink > 0.35
    T = _height(on)
    if not T:
        return {}
    _lines_out(on, T)
    p = 0.25 * T
    for _, x, y, w, h in words:                       # 已經讀到的
        on[max(0, int(y - p)):int(y + h + p), max(0, int(x - p)):int(x + w + p)] = False
    found = _cells(on, T)
    if not found or len(found) > 400:
        return {}
    if not again:                                     # 格子要對得上整張讀到的字；對不上（翻拍、背景雜）就不用
        inside = sum(any(x - T < wx + ww / 2 < x + w + T and y - p < wy + wh / 2 < y + h + p for x, y, w, h in found) for _, wx, wy, ww, wh in first)
        if inside < 0.8 * len(first):
            return {}
    return _sheet(ink, found, T, sheet, **(MANY if again else ONE))


def fill(words, cells, found, last=False, english=()):
    """把逐格讀到的放回原來的位置。english：同一張再用英文辨識讀的（數字、單位以它為準，中文以原本的為準）。
    last：還是讀不到的，兩邊都是數字的小塊就是 ±"""
    out, left = list(words), []
    a, b = _per_cell(cells, found), _per_cell(cells, english)
    for c, t, e in zip(cells, a, b):
        t = _pick(t, e)
        out.append([t, *c["at"]]) if t else left.append(c["at"])
    for x, y, w, h in left if last else []:
        side = [t for t in out if abs(t[2] + t[4] / 2 - y - h / 2) < 0.6 * h and re.search(r"\d", t[0])]
        if w < 1.6 * h and any(0 < x - t[1] - t[3] < 1.6 * max(h, t[4]) for t in side) and any(0 < t[1] - x - w < 1.6 * max(h, t[4]) for t in side):
            out.append(["±", x, y, w, h])
    return out


_HAN = re.compile(r"[\u3400-\u9fff]")
_SHAPES = re.compile(r"[一十土士丿口囗丨丶卜工]")       # 數字和符號常被當成的中文字


def _pick(t, e):
    if not t or not e:
        return t or e
    if not _HAN.search(_SHAPES.sub("", t)):
        return e
    unit = re.search(r"\([^()]*\)$", e)              # 「溫度 (K)」：名稱用中文讀的，括號裡的單位用英文讀的
    return t[:t.index("(")] + unit.group() if unit and "(" in t else t


def _per_cell(cells, found):
    """每一格讀到什麼：同一格重複了幾遍，取最多次的"""
    out = []
    for c in cells:
        n0, got = c["n"], [[] for _ in range(c["n"])]
        for t, x, y, w, h in found:
            if not (c["y"] - 12 < y + h / 2 < c["y"] + c["h"] + 12 and c["x"] - 20 < x + w / 2 < c["x"] + c["step"] * n0 - 8):
                continue
            a = min(n0 - 1, max(0, int((x - c["x"] + 8) // c["step"])))
            b = min(n0 - 1, max(a, int((x + w - c["x"] - 8) // c["step"])))
            n = b - a + 1
            if n > 1 and len(t) % n == 0 and t == t[:len(t) // n] * n:      # 連在一起讀成一個字：A1A1A1
                for j in range(n):
                    got[a + j].append((x, x + w, t[:len(t) // n]))
            else:
                got[a].append((x, x + w, t))
        said = [_join(sorted(g)) for g in got if g]
        t, (_, _, w, h) = _tidy(max(said, key=lambda s: (said.count(s), -len(s)))) if said else "", c["at"]
        out.append("1" if w < 0.5 * h and re.fullmatch(r"[lIi1|\s]{2,}|[l|]", t) else t)      # 一個字寬的格子讀成「lill」，其實是 1
    return out


def _join(parts):
    """同一格的幾個字接起來，原本有空格的地方留空格（每一格排成 34 像素高）"""
    out, end = "", None
    for x0, x1, t in parts:
        out += (" " if end is not None and x0 - end > 5 else "") + t
        end = x1
    return out


def _tidy(t):
    """Windows 固定會認錯的寫法；數字只在改完確定是數字時才改"""
    t = re.sub(r"(?<=[\u3400-\u9fff])\s+(?=[\u3400-\u9fff])", "", "x" if t == ")(" else t.replace("丿", "J").replace("\\N", "W"))      # 中文辨識的習慣
    t = re.sub(r"^[十土士](?=\s?\d|$)|(?<=\d)\s*[十土士](?=\s?\d|$)", " ±", t).strip()
    t = re.sub(r"(?<=\d)一(?=\d)", "–", re.sub(r"(?:^|(?<=e))\s?一\s?(?=[\d.])", "-", t))
    t = re.sub(r"(?<=[A-Za-z])0(?=[a-z]{2})", "o", re.sub(r"(?<=[a-z])I(?=[a-z])", "l", re.sub(r"^AII(?=[a-z])", "All", t)))
    t = re.sub(r"^l(?=n[a-z])", "I", t)
    t = re.sub(r"\(\s*[oO0º'’°]\s*[cC]\s*\)", "(°C)", re.sub(r"\(\s*[oO0º]\s*\)", "(°)", t))
    t = re.sub(r"\(\s*(?:96|0/0|9/0|%)\s*\)", "(%)", re.sub(r"\(M.a\)", "(MPa)", re.sub(r"\((?:nn|rn|III|IIl|IIL)A\)", "(mA)", t)))
    if not re.search(r"radius|bond|lattice|mass|weight|半徑|半径|鍵|键|質量|质量", t, re.I):      # 沒有希臘字母的語言讀不出 μ
        t = re.sub(r"\((?:u|p|g|W|Yi|gu|pu|Li|IJ|IJ-)\s?[mn]\)", "(μm)", t)
    t = {"Sic": "SiC", "sic": "SiC", "SIC": "SiC"}.get(t, re.sub(r"\bA[1lI](\d)[0O](\d)", r"Al\1O\2", re.sub(r"\b(Ti|Zr|Si|Ce|Hf|Sn|Mn|Mo|Ge|Ru|Cr|W|V)0(?=\d)", r"\1O", t)))
    t = re.sub(r"^A1(?=-[a-z]|\s?\((?:at|wt|mol))", "Al", re.sub(r"^S[lI]$", "S1", t.replace("Ø", "0")))
    t = re.sub(r"(?<=\d)\s?[•·]\s?(?=\d)", ".", t)
    t = re.sub(r"^([-+]?\d+\.\d+)\s+(?:\+\s*)?(\d+\.\d+)$", r"\1 ± \2", t)      # 中間的 ± 沒讀到
    if re.fullmatch(r"[-+]?[\d.\sIl]*\d[\d.\sIl]*e[-+]?\d+", t):
        t = re.sub(r"[Il]", "1", re.sub(r"\s", "", t))
    t = re.sub(r"^[—–](?=\s?[\d.])\s?", "-", t)
    t = re.sub(r"^2[9e6]\s*\(°\)$", "2θ (°)", t)
    t = re.sub(r"(?<![\d.])(\d+)0/0(?!\d)", r"\1%", t)    # 1% → 10/0
    t = re.sub(r"(?<=\d)\s*[—–]\s*(?=\d)", "–", {"yl": "y1", "Yl": "y1", "xl": "x1"}.get(t, t))
    if re.search(r"\d", t) and "." in t and re.fullmatch(r"[-−–+]?[\deEoOlI.\s]+", t):
        n = re.sub(r"[eEoO]", "0", re.sub(r"[lI]", "1", re.sub(r"\s", "", t)))
        if not re.fullmatch(r"[-−–+]?\d*\.?\d+([eE]\d+)?", t) and re.fullmatch(r"[-−–+]?\d+\.\d+", n):
            return n
    return t


def merge(words, first, english=()):
    """逐格讀到的為準；格子以外的字用整張讀到的補上。
    兩次都是數字、但長短不同＝有一次漏了小數點或一個字，用長的"""
    num = re.compile(r"[-+−]?\d+(\.\d+)?([eE][-+]?\d+)?")
    fixed, whole = [], english or first
    for t, x, y, a, b in words:
        f = _tidy("".join(w[0] for w in sorted(whole, key=lambda w: w[1]) if x - 3 < w[1] + w[3] / 2 < x + a + 3 and y - 3 < w[2] + w[4] / 2 < y + b + 3))
        n = re.sub(r"\D", "", t) == re.sub(r"\D", "", f)      # 數字一樣、只有符號不同：用讀成正常數字的那一次
        fixed.append([f if num.fullmatch(f) and (len(f) > len(t) if num.fullmatch(t) else n) else t, x, y, a, b])
    words = fixed
    return words + [w for w in first if not any(x - 3 < w[1] + w[3] / 2 < x + a + 3 and y - 3 < w[2] + w[4] / 2 < y + b + 3 for _, x, y, a, b in words)]


_NUM = re.compile(r"[-+−–]?\d+(?:\.\d+)?(?:\s*±\s*\d+(?:\.\d+)?)?%?")
_LOOK = str.maketrans("OoQlI|", "000111")


def tidy(rows):
    """常見的認錯：小數點旁邊多了空格、± 認成 + 或「土」、數字欄裡的 O 和 l"""
    def fix(t):
        t = re.sub(r"(?<=\d)\s*([.])\s*(?=\d)", r"\1", t)
        return re.sub(r"(?<=\d)\s*[±十土士]\s*(?=\d)", " ± ", t)
    rows = [[fix(c) for c in r] for r in rows]
    # 有些字體的小數點會讀成「-」：看到一定不是範圍的寫法（9-55e-8、-4-54、19-38 ± 7-14），整張表都照這樣改
    sure = re.compile(r"-\d+-\d+|-?\d-\d+e[-+]?\d+|\d+-\d+ ± \d+[-.]\d+")
    if sum(bool(sure.fullmatch(c)) for r in rows for c in r) >= 1:
        rows = [[re.sub(r"(?<=\d)-(?=\d)", ".", c) if re.fullmatch(r"-?\d+-\d+(e[-+]?\d+)?( ± \d+[-.]\d+)?", c) else c for c in r] for r in rows]
    for k in range(len(rows[0])):
        body = [r[k] for r in rows[1:] if r[k]]
        plus = sum(bool(re.fullmatch(r"\d+(\.\d+)?\s*[±+]\s*\d+(\.\d+)?", c)) for c in body)
        if body and plus >= 0.6 * len(body):
            for r in rows[1:]:
                r[k] = re.sub(r"(?<=\d)\s*[+t]\s*(?=\d)", " ± ", r[k])
        if body and sum(bool(_NUM.fullmatch(c)) for c in body) >= 0.5 * len(body):
            for r in rows[1:]:
                v = r[k].translate(_LOOK).replace(" ", "")
                if not _NUM.fullmatch(r[k]) and _NUM.fullmatch(v):
                    r[k] = v
    return rows


# ── 自己的模型 ────────────────────────────────────────────────────────
class _Blob(ctypes.Structure):
    _fields_ = [("n", ctypes.c_uint32), ("p", ctypes.POINTER(ctypes.c_char))]


def _protect(data, undo=False):
    src, out = _Blob(len(data), ctypes.cast(ctypes.create_string_buffer(data, len(data)), ctypes.POINTER(ctypes.c_char))), _Blob()
    f = getattr(ctypes.windll.crypt32, "CryptUnprotectData" if undo else "CryptProtectData")
    if not f(ctypes.byref(src), None, None, None, None, 1, ctypes.byref(out)):
        return b""
    r = ctypes.string_at(out.p, out.n)
    ctypes.windll.kernel32.LocalFree(out.p)
    return r


_keys = {}                                            # 開發時（不是 Windows）只放在記憶體


def key(s):
    if not WIN:
        return _keys.get(s, "")
    v = settings.get(f"ocrKey.{s}")
    return _protect(base64.b64decode(v), undo=True).decode("utf-8", "ignore") if v else ""


def set_key(s, v):
    v = v.strip()
    if not WIN:
        _keys[s] = v
        return {}
    b = _protect(v.encode()) if v else b""
    if v and not b:
        raise Fail(tr("金鑰存不起來"))
    settings.update({f"ocrKey.{s}": base64.b64encode(b).decode() if b else None})
    return {}


def _model(s):
    return settings.get(f"ocrModel.{s}") or ("claude-opus-5-5" if s == "claude" else "")


def _send(path, s, body=None):
    base = (settings.get("ocrURL") or "" if s == "other" else SERVICES[s]).strip().rstrip("/")
    u = urllib.parse.urlsplit(base + path)
    host = u.hostname
    if not host:
        raise Fail(tr("網址不正確"))
    local = host in ("localhost", "127.0.0.1", "::1") or host.endswith(".local")
    if u.scheme != "https" and not (u.scheme == "http" and local):
        raise Fail(tr("網址要用 https 開頭（這台電腦上的服務除外）"))
    k = key(s)
    if not k and s != "other":
        raise Fail(tr("還沒有設定 API 金鑰（設定 › 識圖）"))
    head = {"User-Agent": "Pearlite"}
    if s == "claude":
        head.update({"x-api-key": k, "anthropic-version": "2026-10-21"})
    elif k:
        head["Authorization"] = f"Bearer {k}"
    if body is not None:
        head["Content-Type"] = "application/json"
    r = urllib.request.Request(base + path, data=json.dumps(body).encode() if body is not None else None, headers=head)
    try:
        with urllib.request.urlopen(r, timeout=120 if body else 20) as resp:
            return json.loads(resp.read())
    except urllib.error.HTTPError as e:
        try:
            j = json.loads(e.read())
            said = j["error"]["message"] if isinstance(j.get("error"), dict) else str(j.get("error") or f"HTTP {e.code}")
        except (ValueError, KeyError, AttributeError):
            said = f"HTTP {e.code}"
        word = {401: "金鑰不能用：{0}", 403: "金鑰不能用：{0}", 404: "找不到這個模型或網址：{0}", 429: "用量已達上限，請稍後再試：{0}"}
        raise Fail(tr(word.get(e.code, "服務回應錯誤：{0}"), said)) from e
    except (OSError, ValueError) as e:
        raise Fail(tr("連不到服務：{0}", getattr(e, "reason", e))) from e


def models(s):
    j = _send("/models?limit=100" if s == "claude" else "/models", s)
    return {"models": sorted(str(m["id"]).removeprefix("models/") for m in j.get("data") or [] if m.get("id"))}


def _png(path):
    """長邊超過 2400 像素的縮小，省流量也省費用"""
    from PIL import Image
    im = Image.open(path)
    im = im.convert("RGB")
    im.thumbnail((2400, 2400))
    b = io.BytesIO()
    im.save(b, "PNG")
    return base64.b64encode(b.getvalue()).decode()


def ask_model(path):
    """回傳模型寫的文字（JSON 或表格），由引擎整理成列、欄"""
    s = settings.get("ocrService") or "claude"
    m = _model(s)
    if not m:
        raise Fail(tr("還沒有選模型（設定 › 識圖）"))
    try:
        img = _png(path)
    except OSError as e:
        raise Fail(tr("讀不出這張圖片")) from e
    if s == "claude":
        schema = {"type": "object", "additionalProperties": False, "required": ["rows"],
                  "properties": {"rows": {"type": "array", "items": {"type": "array", "items": {"type": "string"}}}}}
        j = _send("/messages", s, {"model": m, "max_tokens": 16000, "output_config": {"format": {"type": "json_schema", "schema": schema}},
                                   "messages": [{"role": "user", "content": [
                                       {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": img}},
                                       {"type": "text", "text": ASK}]}]})
        if j.get("stop_reason") == "refusal":
            raise Fail(tr("模型沒有處理這張圖片"))
        if j.get("stop_reason") == "max_tokens":
            raise Fail(tr("表格太大，請分成幾塊再框選"))
        return "".join(b.get("text", "") for b in j.get("content") or [] if b.get("type") == "text")
    j = _send("/chat/completions", s, {"model": m, "messages": [{"role": "user", "content": [
        {"type": "text", "text": ASK + ' Reply with JSON only, in the form {"rows": [["…", "…"], …]}.'},
        {"type": "image_url", "image_url": {"url": "data:image/png;base64," + img}}]}]})
    c = (j.get("choices") or [{}])[0]
    if c.get("finish_reason") == "length":
        raise Fail(tr("表格太大，請分成幾塊再框選"))
    return (c.get("message") or {}).get("content") or ""


def sample(path):
    """測試用的小表格（設定裡的「測試」）"""
    from PIL import Image, ImageDraw, ImageFont
    im = Image.new("RGB", (520, 240), "white")
    d = ImageDraw.Draw(im)
    f = ImageFont.load_default(36)
    for i, row in enumerate([["T (K)", "Value"], ["300", "8.95"], ["400", "12.13"]]):
        for k, t in enumerate(row):
            d.text((48 + k * 240, 24 + i * 68), t, "black", font=f)
    im.save(path)
    return path
