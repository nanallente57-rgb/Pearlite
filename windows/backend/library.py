"""圖庫、專案、照片、素材資料夾、匯出的檔案（Mac 版寫在 Store.swift、Project.swift、Folder.swift 的那些）。
圖和專案都是資料夾裡的 .json，和 Mac 版的格式一樣，兩邊可以互相複製。"""
import ctypes
import json
import os
import re
import shutil
import subprocess
import time
import uuid
from pathlib import Path

from base import (BASE, CACHE, EXPORTS, IMAGES, LIBRARY, PROJECTS, LANG, ROOT, TEMPLATES, UPLOADS, WIN, Fail, canonical, display,
                  tr, write_json)

PHOTO = {".tif", ".tiff", ".png", ".jpg", ".jpeg", ".bmp"}
DATA = {".csv", ".xlsx", ".xls", ".txt", ".dat"}


# ── 檔案 ────────────────────────────────────────────────────────────
def natural(s):
    return [(0, int(t), "") if t.isdigit() else (1, 0, t.casefold()) for t in re.split(r"(\d+)", s) if t]


def safe_name(s):
    """檔名不能用的字換成全形的（Windows 不能用的比 Mac 多）"""
    s = s.strip().translate(str.maketrans('/\\:*?"<>|', "／＼：＊？＂＜＞｜"))
    s = re.sub(r"[\x00-\x1f]", "", s).rstrip(". ")
    if re.fullmatch(r"(?i)(con|prn|aux|nul|com\d|lpt\d)", s):
        s += "_"
    return s[:120].rstrip(". ")


def unique(folder, name):
    p, i = folder / f"{name}.json", 2
    while p.exists():
        p, i = folder / f"{name} {i}.json", i + 1
    return p


def mtime(p):
    try:
        return Path(p).stat().st_mtime
    except OSError:
        return 0


def trash(path):
    """丟到資源回收筒，不直接刪"""
    path = Path(path)
    if not path.exists():
        return
    if not WIN:
        subprocess.run(["/usr/bin/trash", str(path)], check=True)
        return
    from ctypes import wintypes

    class Op(ctypes.Structure):
        _fields_ = [("hwnd", wintypes.HWND), ("wFunc", wintypes.UINT), ("pFrom", ctypes.c_void_p), ("pTo", ctypes.c_void_p),
                    ("fFlags", ctypes.c_ushort), ("aborted", wintypes.BOOL), ("maps", ctypes.c_void_p), ("title", ctypes.c_void_p)]
    buf = ctypes.create_unicode_buffer(str(path) + "\0")          # 清單以兩個結尾字元結束
    op = Op(None, 3, ctypes.cast(buf, ctypes.c_void_p), None, 0x40 | 0x10 | 0x4 | 0x400, False, None, None)
    if ctypes.windll.shell32.SHFileOperationW(ctypes.byref(op)):
        raise Fail(tr("無法移到資源回收筒"))


def show(path):
    """在檔案總管裡顯示：檔案就選取它，資料夾就打開"""
    p = Path(path)
    if not WIN:
        return
    if p.is_dir():
        os.startfile(p)
    elif p.exists():
        subprocess.Popen(f'explorer /select,"{p}"')


def open_folder(which):
    if which == "manual":
        m = BASE / f"manual-{LANG}.html"
        if WIN and m.exists():
            os.startfile(m)
        return
    d = {"data": ROOT, "exports": EXPORTS, "templates": templates_folder()}[which]
    d.mkdir(parents=True, exist_ok=True)
    show(d)


def templates_folder():
    if not TEMPLATES.exists():
        TEMPLATES.mkdir(parents=True)
        for f in (BASE / "templates").glob("[0-9][0-9]_*.py"):
            shutil.copy2(f, TEMPLATES / f.name)
    return TEMPLATES


# ── 圖庫 ────────────────────────────────────────────────────────────
_heads = {}


def read(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise Fail(tr("打不開這個檔案")) from e


def edit(path, change, keep_date=False):
    """讀 → 改 → 寫回；change 回傳 False＝沒改，不寫。keep_date＝修改時間照舊（「最近」的順序不動）"""
    d = read(path)
    if change(d) is False:
        return False
    st = path.stat()
    write_json(path, d)
    if keep_date:
        os.utime(path, (st.st_atime, st.st_mtime))
    return True


def docs():
    """圖庫的清單，新的在前。f＝檔名（不含 .json），name＝畫面上的名字"""
    out, seen = [], set()
    for p in LIBRARY.glob("*.json"):
        st = p.stat()
        sig = (st.st_mtime_ns, st.st_size)
        h = _heads.get(p.name)
        if not h or h[0] != sig:
            try:
                d = json.loads(p.read_text(encoding="utf-8"))
                o = d.get("options") or {}
                h = (sig, {"t": d["template"], "id": d.get("id") or "", "src": o.get("source"), "smt": o.get("source_mtime") or 0,
                           "photo": o.get("photo") if d["template"] == "photo" else None})
            except (OSError, ValueError, KeyError, TypeError, AttributeError):
                continue
        i = dict(h[1])
        if not i["id"] or i["id"] in seen:            # 複製出來編號重複的：補一個新編號
            i["id"] = str(uuid.uuid4()).upper()
            edit(p, lambda d, v=i["id"]: d.update(id=v), keep_date=True)
            s2 = p.stat()
            h = ((s2.st_mtime_ns, s2.st_size), i)
        seen.add(i["id"])
        _heads[p.name] = h
        out.append({"f": p.stem, "name": display(p.stem), "mt": st.st_mtime, **i})
    return sorted(out, key=lambda d: -d["mt"])


def projects():
    out = []
    for p in sorted(PROJECTS.glob("*.json"), key=lambda p: natural(p.stem)):
        try:
            d = json.loads(p.read_text(encoding="utf-8"))
            d["items"], d["id"], d["kind"]
        except (OSError, ValueError, KeyError, TypeError):
            continue
        out.append({"f": p.stem, "name": display(p.stem), "p": d})
    return out


def lib():
    return {"docs": docs(), "projects": projects()}


def doc_path(f):
    p = LIBRARY / f"{f}.json"
    if p.parent != LIBRARY:
        raise Fail(tr("打不開這個檔案"))
    return p


def rename(old, folder, stem):
    """改檔名；只改大小寫時直接改（不分大小寫的磁碟上會以為重複）"""
    new = folder / f"{stem}.json" if stem.casefold() == old.stem.casefold() else unique(folder, stem)
    os.replace(old, new)
    return new


def doc_save(doc, f=None):
    """存檔；還沒存過就用目前的名字建新檔，改過名字就檔名跟著改。內容沒變就不寫（「最近」的順序才不會亂跳）"""
    doc = dict(doc)
    doc["id"] = doc.get("id") or str(uuid.uuid4()).upper()
    stem = canonical(safe_name(doc["name"]) or tr("未命名"))
    doc["name"] = canonical(doc["name"])
    old = doc_path(f) if f else None
    path = old if old and old.exists() else unique(LIBRARY, stem)
    if path is old and old.stem != stem:
        path = rename(old, LIBRARY, stem)
    elif path is old and read(old) == doc:
        return {"f": path.stem, "id": doc["id"], "same": True}
    write_json(path, doc)
    return {"f": path.stem, "id": doc["id"], "new": old is None}


def doc_new(doc):
    """新的一張圖存進圖庫（名字重複就加編號）"""
    doc = {**doc, "id": str(uuid.uuid4()).upper()}
    p = unique(LIBRARY, safe_name(doc["name"]) or "Figure")
    write_json(p, doc)
    return {"f": p.stem, "id": doc["id"]}


def doc_write(f, doc, keep_date=False):
    edit(doc_path(f), lambda d: (d.clear(), d.update(doc)) and None, keep_date)
    return {}


# ── 專案 ────────────────────────────────────────────────────────────
def project_path(f):
    p = PROJECTS / f"{f}.json"
    if p.parent != PROJECTS:
        raise Fail(tr("打不開這個專案"))
    return p


def project_new(kind):
    p = unique(PROJECTS, canonical("新論文" if kind == "paper" else "新彙整"))
    d = {"id": str(uuid.uuid4()).upper(), "name": p.stem, "kind": kind, "items": []}
    if kind == "collection":
        d["numbering"] = "chapter"
    write_json(p, d)
    return {"f": p.stem}


def project_write(f, project):
    write_json(project_path(f), {k: v for k, v in project.items() if v is not None})
    return {}


def project_rename(f, name):
    stem, p = canonical(safe_name(name)), project_path(f)
    if stem and p.stem != stem:
        p = rename(p, PROJECTS, stem)
    d = read(p)
    if d.get("name") != p.stem:
        write_json(p, {**d, "name": p.stem})
    return {"f": p.stem}


_NUMBERED = re.compile(r"(Figure|Fig\.|圖|图) S?[\d.\-]+\.(pdf|png|tiff|svg)")


def export_folder(name, chosen=None):
    d = Path(chosen) if chosen else EXPORTS / safe_name(name)
    d.mkdir(parents=True, exist_ok=True)
    return str(d)


def export_finish(folder, made, lines):
    """這次沒有的舊編號移到資源回收筒（資料夾裡只留這次的），另外寫一份圖目錄"""
    folder, made = Path(folder), set(made)
    for p in folder.iterdir():
        if p.name not in made and _NUMBERED.fullmatch(p.name):
            trash(p)
    (folder / tr("圖目錄.txt")).write_text("\n".join(lines) + "\n", encoding="utf-8-sig" if WIN else "utf-8")
    return {}


# ── 照片 ────────────────────────────────────────────────────────────
def resolve(rel):
    """圖裡存的路徑（images/…）：先找資料夾，再找 App 附的範例（data/…）"""
    p = Path(rel)
    if p.is_absolute():
        return p
    return ROOT / p if (ROOT / p).exists() else BASE / p


def import_photo(path, name=None):
    """複製進 images（原檔搬走也不會壞），儀器的同名 .txt 一起帶，比例尺才讀得到。回傳存在圖裡的相對路徑"""
    src = Path(path)
    if src.suffix.lower() not in PHOTO:
        raise Fail(tr("讀不出這個檔案"))
    IMAGES.mkdir(exist_ok=True)
    dest = IMAGES / f"{uuid.uuid4().hex[:8].upper()}-{name or src.name}"
    try:
        shutil.copyfile(src, dest)
        for ext in (".txt", ".TXT"):
            if src.with_suffix(ext).exists():
                shutil.copyfile(src.with_suffix(ext), dest.with_suffix(ext))
                break
    except OSError as e:
        raise Fail(tr("照片複製失敗：{0}", e.strerror or e)) from e
    return {"rel": f"images/{dest.name}"}


def web_image(path, width=0):
    """給畫面看的圖：瀏覽器讀不了的（TIFF、16 位元）、方向標記的 JPG 轉成 PNG；width＝縮圖。像素大小和引擎用的一樣"""
    from PIL import Image
    p = resolve(path)
    if not p.exists():
        return None
    im = Image.open(p)
    direct = (im.format == "PNG" and im.mode in ("L", "RGB", "RGBA", "P", "1")) or (im.format == "JPEG" and im.getexif().get(274, 1) == 1)
    if direct and not width:
        return p
    out = CACHE / "photos" / f"{uuid.uuid5(uuid.NAMESPACE_URL, f'{p}|{p.stat().st_mtime_ns}|{width}').hex}.png"
    if not out.exists():
        import specs
        a = Image.fromarray(specs._load_photo(str(p)))
        if width:
            a.thumbnail((width, width))
        tmp = out.with_name(f"{out.stem}-{uuid.uuid4().hex[:6]}.tmp")
        a.save(tmp, format="PNG", compress_level=1)
        os.replace(tmp, out)
    return out


# ── 素材資料夾 ─────────────────────────────────────────────────────────
def is_edax(p):
    try:
        with open(p, "rb") as f:
            return b"LScanVer" in f.read(40)
    except OSError:
        return False


def file_kind(path):
    e = Path(path).suffix.lower()
    if e in PHOTO:
        return "photo"
    if e in (".pdf", ".svg"):
        return "vector"
    if e == ".csv" and is_edax(path):
        return "edax"
    return "data" if e in DATA or e == ".xy" else "other"


def scan_folder(root):
    """資料夾裡的照片、EDAX 線掃、其他數據（往下三層；隱藏檔、儀器的資訊檔不列）"""
    root = Path(root)
    files = []
    for d, sub, names in os.walk(root):
        depth = len(Path(d).relative_to(root).parts)
        sub[:] = [s for s in sub if not s.startswith((".", "$"))] if depth < 3 else []
        files += [Path(d) / n for n in names if not n.startswith((".", "~$"))]
    by_stem = {}
    for p in files:
        by_stem.setdefault(p.with_suffix(""), []).append(p)
    edax = {p for p in files if p.suffix.lower() == ".csv" and is_edax(p)}
    out, paired = [], set()

    def add(p, kind, image=None):
        out.append({"path": str(p), "rel": str(p.relative_to(root)), "name": p.stem, "kind": kind, "mt": mtime(p),
                    "image": str(image) if image else None})
    for p in edax:
        img = next((q for q in by_stem[p.with_suffix("")] if q.suffix.lower() in PHOTO), None)
        paired.add(img)
        add(p, "edax", img)
    for p in files:
        e = p.suffix.lower()
        if e in PHOTO and p not in paired:
            add(p, "photo")
        elif e in DATA and p not in edax:
            if e == ".txt" and any(q.suffix.lower() in PHOTO | {".csv"} for q in by_stem[p.with_suffix("")]):
                continue                              # 照片旁邊的同名 .txt 是儀器的資訊檔
            add(p, "data")
    return {"items": sorted(out, key=lambda i: natural(i["rel"]))}


def describe(paths):
    """拖進來、選進來的檔案是什麼"""
    return {"files": [{"path": str(p), "name": Path(p).stem, "file": Path(p).name, "stem": Path(p).stem, "parent": Path(p).parent.name, "kind": file_kind(p),
                       "mt": mtime(p), "rel": Path(p).name} for p in paths]}


def move_sources(old, new):
    """素材資料夾搬了地方：用它做的圖改記新位置"""
    old, new = str(old).rstrip("\\/"), str(new).rstrip("\\/")
    for d in docs():
        if (d["src"] or "").startswith(old + os.sep):
            edit(doc_path(d["f"]), lambda x, s=d["src"]: x["options"].update(source=new + s[len(old):]), keep_date=True)
    return {}


# ── 快取 ────────────────────────────────────────────────────────────
def cache_files():
    return [p for n in ("engine", "photos", "uploads") for p in (CACHE / n).rglob("*") if p.is_file()]


def cache_size():
    n = sum(p.stat().st_size for p in cache_files())
    return {"text": tr("沒有快取") if n == 0 else (f"{n / 1e6:.1f} MB" if n >= 1e6 else f"{max(1, n // 1000)} KB")}


def cache_clear():
    for p in cache_files():
        try:
            p.unlink()
        except OSError:
            pass
    return cache_size()


def tidy():
    """啟動時：超過一天的暫存上傳、超過 30 天沒用的照片縮圖清掉"""
    now = time.time()
    for folder, days in ((UPLOADS, 1), (CACHE / "photos", 30)):
        for p in folder.glob("*"):
            try:
                if p.is_file() and now - p.stat().st_mtime > days * 86400:
                    p.unlink()
            except OSError:
                pass


tidy()
