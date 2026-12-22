"""Pearlite（Windows 版）的後端：引擎＋圖庫，給介面（ui/）用的本機伺服器。
外殼程式（host/）啟動它，從第一行輸出拿到網址；只聽 127.0.0.1，而且要帶每次啟動都不同的通行碼。
開發：python windows/backend/main.py --dev 8321（在瀏覽器打開，不用通行碼）"""
import contextlib
import ctypes
import hmac
import json
import mimetypes
import os
import re
import secrets
import subprocess
import sys
import threading
import traceback
import urllib.parse
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import base  # noqa: E402
import library as lb  # noqa: E402
import ocr  # noqa: E402
from base import Fail, settings, tr  # noqa: E402

sys.path[:0] = [str(base.BASE / "engine"), str(base.BASE)]
DEV = "--dev" in sys.argv
TOKEN = secrets.token_urlsafe(24)
engine_lock = threading.Lock()                        # matplotlib 一次只能畫一張
file_lock = threading.Lock()
_engine = []


def engine():
    if not _engine:
        import server
        _engine.append(server)
    return _engine[0]


ENGINE = {"ping", "render", "thumb", "export", "check", "import", "parse", "ocr_rows", "ocr_text", "photo_meta", "trace_edge",
          "locate_photo", "scan_bounds", "scan_guess", "autofill", "convert"}
PUBLIC = ("language", "theme", "newFigureColumns", "titleBoxStyle", "figurePickerMode", "libOpen", "activeProject", "markAutoTrace",
          "markBoxRatio", "ocrSource", "ocrService", "ocrURL", "lastExportDir", "lastRefMM", "instruments", "collapsed", "showPanel", "sideWidth",
          "ocrModel.claude", "ocrModel.openai", "ocrModel.gemini", "ocrModel.other")


def boot(_):
    lib = lb.lib()
    return {"lang": base.LANG, "settings": {k: v for k, v in settings.d.items() if k in PUBLIC or k.startswith("lastCmap.")}, "version": base.VERSION,
            "windows": base.WIN, "root": str(base.ROOT), "exports": str(base.EXPORTS), "sep": os.sep, "table": base.TABLE, **lib}


def specs(_):
    """範本規格：第一次要載入繪圖程式（第一次啟動還要整理字體清單），比較久"""
    with engine_lock:
        s = engine()
        r = s.handle({"cmd": "specs"})
        base.register_defaults([x["name"] for x in r["specs"]] + ["新論文", "新彙整", "未命名"])
        if base.WIN:                                  # 電腦上沒有的字體不列出來
            from matplotlib import font_manager as fm
            have = {f.name for f in fm.fontManager.ttflist} | {"default"}
            for x in r["specs"]:
                for o in x["options"]:
                    if o["key"] == "typeface":
                        o["choices"] = [c for c in o["choices"] if {"Palatino": "Palatino Linotype"}.get(c[0], c[0]) in have]
        return {**base.translate(s._plain(r)), **lb.lib()}


def set_settings(q):
    settings.update({k: v for k, v in q["kv"].items() if k in PUBLIC or k.startswith("lastCmap.")})
    return {}


def ocr_words(q):
    with engine_lock:
        return engine().handle({"cmd": "ocr_rows", "rows": ocr.table_from_words(q["words"])})


def ocr_model(q):
    text = ocr.ask_model(q["path"])
    with engine_lock:
        return engine().handle({"cmd": "ocr_text", "text": text})


def ocr_test(_):
    r = ocr_model({"path": ocr.sample(str(base.UPLOADS / "ocr-test.png"))})
    return {"good": any("12.13" in c for row in r["rows"] for c in row)}


def run_script(q):
    """進階：直接跑 Python 範本程式"""
    p = Path(q["path"])
    env = {**os.environ, "PYTHONPATH": str(base.BASE), "PEARLITE_OUTPUT": str(base.EXPORTS), "PYTHONUTF8": "1"}
    if base.WIN:                                      # 內附的 Python 不看環境變數：用一小段程式帶進去
        cmd = [sys.executable, "-X", "utf8", "-c", "import sys,runpy;sys.path[:0]=[sys.argv[2]];sys.argv=[sys.argv[1]];runpy.run_path(sys.argv[0],run_name='__main__')",
               str(p), str(base.BASE)]
    else:
        cmd = [sys.executable, str(p)]
    r = subprocess.run(cmd, cwd=p.parent, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8", errors="replace",
                       creationflags=0x08000000 if base.WIN else 0)
    out = (r.stdout + r.stderr).strip()
    if r.returncode:
        return {"failed": True, "out": out}
    m = [ln for ln in out.splitlines() if ln.startswith("已輸出 ")]
    name = m[-1][4:].split("（")[0] if m else None
    return {"file": str(base.EXPORTS / f"{name}.png") if name else None}


def shown(f):
    """圖的內容；預設名稱（New paper、XRD…）照介面語言顯示"""
    d = lb.read(lb.doc_path(f))
    return {**d, "name": base.display(d.get("name") or f)}


FILES = {
    "boot": boot, "lib": lambda q: lb.lib(),
    "doc_read": lambda q: {"doc": shown(q["f"])},
    "docs_read": lambda q: {"docs": {f: shown(f) for f in q["fs"] if lb.doc_path(f).exists()}},
    "doc_save": lambda q: {**lb.doc_save(q["doc"], q.get("f")), **lb.lib()},
    "doc_new": lambda q: {**lb.doc_new(q["doc"]), **lb.lib()},
    "doc_write": lambda q: {**lb.doc_write(q["f"], q["doc"], q.get("keep")), **lb.lib()},
    "doc_trash": lambda q: lb.trash(lb.doc_path(q["f"])) or lb.lib(),
    "project_new": lambda q: {**lb.project_new(q["kind"]), **lb.lib()},
    "project_write": lambda q: lb.project_write(q["f"], q["project"]),
    "project_rename": lambda q: {**lb.project_rename(q["f"], q["name"]), **lb.lib()},
    "project_trash": lambda q: lb.trash(lb.project_path(q["f"])) or lb.lib(),
    "export_folder": lambda q: {"folder": lb.export_folder(q["name"], q.get("dir"))},
    "export_finish": lambda q: lb.export_finish(q["folder"], q["made"], q["lines"]),
    "import_photo": lambda q: lb.import_photo(q["path"], q.get("name")),
    "scan_folder": lambda q: lb.scan_folder(q["path"]),
    "describe": lambda q: lb.describe(q["paths"]),
    "move_sources": lambda q: {**lb.move_sources(q["old"], q["new"]), **lb.lib()},
    "show": lambda q: lb.show(q["path"]) or {}, "open_folder": lambda q: lb.open_folder(q["which"]) or {},
    "templates": lambda q: {"path": str(lb.templates_folder())},
    "cache_size": lambda q: lb.cache_size(), "cache_clear": lambda q: lb.cache_clear(),
    "settings": set_settings,
}
SLOW = {"ocr_model": ocr_model, "ocr_test": ocr_test, "ocr_models": lambda q: ocr.models(q["service"]), "run_script": run_script,
        "ocr_words": ocr_words, "ocr_cells": lambda q: ocr.cells(q["path"], q["words"], q["first"], base.UPLOADS / f"cells-{uuid.uuid4().hex[:8]}.png", bool(q.get("again"))),
        "ocr_fill": lambda q: {"words": ocr.fill(q["words"], q["cells"], q["found"], bool(q.get("again")), q.get("english") or [])}, "ocr_merge": lambda q: {"words": ocr.merge(q["words"], q["first"], q.get("english") or [])}, "specs": specs, "ocr_key": lambda q: ocr.set_key(q["service"], q["key"]),
        "ocr_has_key": lambda q: {"has": bool(ocr.key(q["service"]))}}


def answer(q):
    cmd = q.get("cmd")
    try:
        if cmd in FILES:
            with file_lock:
                r = FILES[cmd](q)
        elif cmd in SLOW:
            r = SLOW[cmd](q)
        elif cmd in ENGINE:
            with engine_lock:
                s = engine()
                r = s.handle(q)
                if r.get("hits"):
                    r["hits"] = base.translate(s._plain(r["hits"]))
        else:
            raise Fail(f"unknown command {cmd!r}")
        return {"ok": True, **r}
    except Exception as e:  # noqa: BLE001
        said = isinstance(e, Fail) or type(e).__name__ == "Say"
        if not said:
            traceback.print_exc()
        with contextlib.suppress(Exception):
            if cmd in ENGINE:
                with engine_lock:
                    engine().plt.close("all")
        return {"ok": False, "error": str(e) if said else f"{type(e).__name__}: {e}", "detail": traceback.format_exc()}


def dump(o):
    s = _engine[0] if _engine else None
    return json.dumps(s._plain(o) if s else o, ensure_ascii=False, allow_nan=False, default=str).encode()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def reply(self, code, body=b"", kind="text/plain; charset=utf-8", **head):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        for k, v in {"Cache-Control": "no-store", **{k.replace("_", "-"): v for k, v in head.items()}}.items():
            self.send_header(k, v)
        self.end_headers()
        with contextlib.suppress(ConnectionError):
            self.wfile.write(body)

    def allowed(self):
        """只收這個視窗來的：主機名稱要是本機（擋掉別的網頁繞過來），通行碼要對"""
        port = self.server.server_port
        if self.headers.get("Host") not in (f"127.0.0.1:{port}", f"localhost:{port}"):
            return False
        origin = self.headers.get("Origin")
        if origin and origin not in (f"http://127.0.0.1:{port}", f"http://localhost:{port}"):
            return False
        m = re.search(r"(?:^|;\s*)pearlite=([\w-]+)", self.headers.get("Cookie") or "")
        return DEV or bool(m and hmac.compare_digest(m.group(1), TOKEN))

    def do_GET(self):
        u = urllib.parse.urlsplit(self.path)
        q = dict(urllib.parse.parse_qsl(u.query))
        if u.path == "/" and hmac.compare_digest(q.get("t", ""), TOKEN):
            return self.reply(302, Location="/", Set_Cookie=f"pearlite={TOKEN}; HttpOnly; SameSite=Strict; Path=/")
        if not self.allowed():
            return self.reply(403)
        try:
            if u.path == "/img":                      # 照片（轉成瀏覽器看得懂的）、縮圖
                p = lb.web_image(q["p"], int(q.get("w", 0)))
            elif u.path == "/out":                    # 引擎畫好的圖
                p = Path(q["p"]).resolve()
                p = p if p.is_relative_to(base.CACHE.resolve()) else None
            elif DEV and u.path.startswith("/tests/"):
                p = HERE.parent / "tests" / Path(u.path).name
            else:
                p = (base.UI / (u.path.lstrip("/") or "index.html")).resolve()
                p = p if p.is_relative_to(base.UI.resolve()) else None
            if not p or not p.is_file():
                return self.reply(404)
            kind = {".js": "text/javascript", ".json": "application/json", ".html": "text/html", ".css": "text/css"}.get(p.suffix)
            self.reply(200, p.read_bytes(), f"{kind}; charset=utf-8" if kind else mimetypes.guess_type(p.name)[0] or "application/octet-stream",
                       Cache_Control="private, max-age=3600" if u.path == "/img" else "no-store")
        except Exception:  # noqa: BLE001
            traceback.print_exc()
            self.reply(500)

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n)
        if not self.allowed():
            return self.reply(403)
        u = urllib.parse.urlsplit(self.path)
        if u.path == "/upload":                       # 貼上、拖進來拿不到路徑的檔案，先放暫存
            name = lb.safe_name(dict(urllib.parse.parse_qsl(u.query)).get("name", "")) or "file"
            d = base.UPLOADS / uuid.uuid4().hex[:8]
            d.mkdir()
            (d / name).write_bytes(body)
            return self.reply(200, dump({"ok": True, "path": str(d / name)}), "application/json")
        if u.path != "/api":
            return self.reply(404)
        try:
            out = dump(answer(json.loads(body)))
        except Exception as e:  # noqa: BLE001
            traceback.print_exc()
            out = dump({"ok": False, "error": tr("回應格式錯誤：{0}", e)})
        self.reply(200, out, "application/json; charset=utf-8")


def main():
    port = int(sys.argv[sys.argv.index("--dev") + 1]) if DEV else 0
    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    srv.daemon_threads = True
    print(f"PEARLITE http://127.0.0.1:{srv.server_port}/" + ("" if DEV else f"?t={TOKEN}"), flush=True)
    if not DEV:
        # 之後的文字都寫到紀錄檔（引擎會 print；沒人讀的輸出管線塞滿了會卡住）
        log = open(base.CACHE / "log.txt", "w", encoding="utf-8", buffering=1)
        sys.stdout = sys.stderr = log

        def watch():                                  # 外殼關掉（或當掉）就跟著結束，不留在背景
            # 不能用「讀輸入管道讀到斷」的做法：有執行緒停在讀取時，Windows 載入 numpy 的 DLL 會卡住
            k = ctypes.WinDLL("kernel32", use_last_error=True)
            k.OpenProcess.restype = ctypes.c_void_p
            k.WaitForSingleObject.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
            h = k.OpenProcess(0x100000, False, int(sys.argv[sys.argv.index("--parent") + 1]))
            if h:
                k.WaitForSingleObject(h, 0xFFFFFFFF)
            os._exit(0)
        if base.WIN:
            threading.Thread(target=watch, daemon=True).start()
    srv.serve_forever()


if __name__ == "__main__":
    main()
