"""
讀舊版 Excel（.xls，Excel 97–2003）：只取儲存格的值，不管格式。
pandas 讀 .xls 要另外裝套件；EDAX 等儀器軟體匯出的表格還是這種檔案，所以自己讀。
.xls 是一個小檔案系統（OLE2），活頁簿在裡面的「Workbook」，內容是一筆一筆的紀錄（BIFF8，舊的 BIFF5 也讀得到）。
"""
import struct

END = 0xFFFFFFFA                                         # 這個值以上：鏈結結束、沒用到
MAX_ROWS, MAX_COLS = 65536, 256


class NotXls(ValueError):
    pass


def _stream(b):
    """從 OLE2 取出活頁簿那一串資料"""
    if b[:8] != b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1":
        if b[:1] == b"\x09" and b[1:2] in (b"\x08", b"\x04", b"\x02", b"\x00"):
            return b                                     # 很舊的 .xls：沒有外面那層
        raise NotXls
    ssz, mssz = 1 << struct.unpack_from("<H", b, 30)[0], 1 << struct.unpack_from("<H", b, 32)[0]
    nfat, dirs, cutoff, mini, _, difat, ndif = struct.unpack_from("<I", b, 44)[0], *struct.unpack_from("<I", b, 48), *struct.unpack_from("<5I", b, 56)
    sec = lambda i: b[512 + i * ssz:512 + (i + 1) * ssz] if ssz == 512 else b[(i + 1) * ssz:(i + 2) * ssz]
    fats = [x for x in struct.unpack_from("<109I", b, 76) if x < END]
    for _ in range(ndif):
        if difat >= END:
            break
        s = struct.unpack(f"<{ssz // 4}I", sec(difat)); fats += [x for x in s[:-1] if x < END]; difat = s[-1]
    fat = []
    for i in fats[:nfat]:
        fat += struct.unpack(f"<{ssz // 4}I", sec(i).ljust(ssz, b"\xff"))

    def chain(i, table, get):
        out, seen = [], 0
        while i < END and i < len(table) and seen <= len(table):
            out.append(get(i)); i = table[i]; seen += 1
        return b"".join(out)
    d = chain(dirs, fat, sec)
    ent = []
    for k in range(0, len(d) - 127, 128):
        n = struct.unpack_from("<H", d, k + 64)[0]
        ent.append((d[k:k + max(0, n - 2)].decode("utf-16-le", "replace"), d[k + 66], *struct.unpack_from("<II", d, k + 116)))
    book = next((e for name in ("workbook", "book") for e in ent if e[1] == 2 and e[0].lower() == name), None)
    if book is None:
        raise NotXls
    _, _, start, size = book
    if size >= cutoff:
        return chain(start, fat, sec)[:size]
    small = chain(next(e for e in ent if e[1] == 5)[2], fat, sec)
    mf = chain(mini, fat, sec); mfat = struct.unpack(f"<{len(mf) // 4}I", mf)
    return chain(start, mfat, lambda i: small[i * mssz:(i + 1) * mssz])[:size]


def _records(s):
    p = 0
    while p + 4 <= len(s):
        t, n = struct.unpack_from("<HH", s, p)
        yield p, t, s[p + 4:p + 4 + n]
        p += 4 + n


def _rk(v):
    x = float(v >> 2 if v < 0x80000000 else (v >> 2) - (1 << 30)) if v & 2 else struct.unpack("<d", struct.pack("<II", 0, v & 0xFFFFFFFC))[0]
    return x / 100 if v & 1 else x


def _strings(parts):
    """共用字串表：一個字串可能被切到下一筆紀錄，續接時會重新寫一次編碼"""
    n = struct.unpack_from("<I", parts[0], 4)[0]
    k, p, out = 0, 8, []

    def need():
        nonlocal k, p
        while p >= len(parts[k]):
            p -= len(parts[k]); k += 1

    def take(m):
        nonlocal p
        r = b""
        while len(r) < m:
            need(); c = parts[k][p:p + m - len(r)]; r += c; p += len(c)
        return r
    for _ in range(n):
        try:
            need()
            cch, flag = struct.unpack("<HB", take(3))
            runs = struct.unpack("<H", take(2))[0] if flag & 8 else 0
            ext = struct.unpack("<I", take(4))[0] if flag & 4 else 0
            wide, text = flag & 1, ""
            while cch:
                if p >= len(parts[k]):
                    k, p = k + 1, 0; wide = parts[k][p] & 1; p += 1
                m = min(cch, (len(parts[k]) - p) // (1 + wide))
                if m == 0:
                    break
                text += parts[k][p:p + m * (1 + wide)].decode("utf-16-le" if wide else "latin-1", "replace"); p += m * (1 + wide); cch -= m
            out.append(text); p += runs * 4 + ext
        except (IndexError, struct.error):
            break
    return out


def sheets(path):
    """[(工作表名稱, [[值…], …]), …]；數字是 float，空格是 None"""
    with open(path, "rb") as f:
        s = _stream(f.read())
    names, sst, biff8 = [], [], True
    it = list(_records(s))
    for i, (p, t, d) in enumerate(it):
        if t == 0x0809 and p == 0:
            biff8 = struct.unpack_from("<H", d)[0] >= 0x0600
        elif t == 0x002F:
            raise ValueError("encrypted")
        elif t == 0x0085 and len(d) > 7 and d[5] == 0:    # 工作表（圖表頁、巨集頁不要）
            at, n = struct.unpack_from("<I", d)[0], d[6]
            names.append((at, (d[8:8 + 2 * n].decode("utf-16-le", "replace") if d[7] & 1 else d[8:8 + n].decode("latin-1")) if biff8 else d[7:7 + n].decode("latin-1")))
        elif t == 0x00FC and len(d) >= 8:
            parts, j = [d], i + 1
            while j < len(it) and it[j][1] == 0x003C:
                parts.append(it[j][2]); j += 1
            sst = _strings(parts)
        elif t == 0x000A:
            break
    out = []
    for at, name in names or [(0, "Sheet1")]:
        cells, want, depth = {}, None, 0

        def put(r, c, v):
            if r < MAX_ROWS and c < MAX_COLS:
                cells[r, c] = v
        for p, t, d in it:
            if p < at:
                continue
            if t in (0x0809, 0x0409, 0x0209, 0x0009):
                depth += 1                               # 工作表裡嵌的圖表也有自己的開頭和結尾
            elif t == 0x000A:
                depth -= 1
                if depth <= 0:
                    break
            if depth != 1 or len(d) < 6:
                continue
            r, c = struct.unpack_from("<HH", d)
            if t == 0x0203 and len(d) >= 14:
                put(r, c, struct.unpack_from("<d", d, 6)[0])
            elif t == 0x027E:
                put(r, c, _rk(struct.unpack_from("<I", d, 6)[0]))
            elif t == 0x00BD:
                for k in range((len(d) - 6) // 6):
                    put(r, c + k, _rk(struct.unpack_from("<I", d, 6 + k * 6)[0]))
            elif t == 0x00FD:
                k = struct.unpack_from("<I", d, 6)[0]; put(r, c, sst[k] if k < len(sst) else None)
            elif t in (0x0204, 0x00D6):
                n = struct.unpack_from("<H", d, 6)[0]
                put(r, c, (d[9:9 + 2 * n].decode("utf-16-le", "replace") if d[8] & 1 else d[9:9 + n].decode("latin-1")) if biff8 else d[8:8 + n].decode("latin-1"))
            elif t == 0x0205 and d[7] == 0:
                put(r, c, "TRUE" if d[6] else "FALSE")
            elif t == 0x0006 and len(d) >= 14:            # 公式：取存好的結果；結果是文字時在下一筆
                if d[12:14] != b"\xff\xff":
                    put(r, c, struct.unpack_from("<d", d, 6)[0])
                elif d[6] == 0:
                    want = (r, c)
            elif t == 0x0207 and want:
                n = struct.unpack_from("<H", d)[0]
                put(*want, (d[3:3 + 2 * n].decode("utf-16-le", "replace") if d[2] & 1 else d[3:3 + n].decode("latin-1")) if biff8 else d[2:2 + n].decode("latin-1")); want = None
        nr, nc = 1 + max((r for r, _ in cells), default=-1), 1 + max((c for _, c in cells), default=-1)
        out.append((name, [[cells.get((r, c)) for c in range(nc)] for r in range(nr)]))
    return out
