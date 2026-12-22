"""Windows 版的共用設定：資料夾在哪裡、介面語言、使用者的設定檔。
（引擎 engine/ 和 Mac 版是同一份；這個資料夾只放 Mac 版寫在 Swift 裡的那些事：圖庫、專案、檔案、識圖。）"""
import ctypes
import json
import os
import re
import sys
import threading
from pathlib import Path

WIN = sys.platform == "win32"
VERSION = "1.0.1"
BASE = Path(__file__).resolve().parents[1]            # 打包後：engine、ui、data 都在這裡
if not (BASE / "engine").exists():
    BASE = BASE.parent                                # 在原始碼裡：windows/ 的上一層
UI = BASE / "ui" if (BASE / "ui").exists() else BASE / "windows" / "ui"
L10N = UI / "l10n"

if WIN:
    ROOT = Path(os.environ.get("PEARLITE_DATA") or Path(os.environ["APPDATA"]) / "Pearlite")
    CACHE = Path(os.environ.get("PEARLITE_CACHE") or Path(os.environ["LOCALAPPDATA"]) / "Pearlite" / "Cache")
else:                                                 # 開發時在 Mac 上跑：一定要指定，不碰 Mac 版的資料
    ROOT = Path(os.environ["PEARLITE_DATA"])
    CACHE = Path(os.environ["PEARLITE_CACHE"])
LIBRARY, PROJECTS, IMAGES, EXPORTS, TEMPLATES = (ROOT / n for n in ("Library", "Projects", "images", "Exports", "Templates"))
UPLOADS = CACHE / "uploads"
for d in (LIBRARY, PROJECTS, UPLOADS, CACHE / "engine", CACHE / "photos"):
    d.mkdir(parents=True, exist_ok=True)


# ── 設定檔 ──────────────────────────────────────────────────────────
class Settings:
    """介面的設定（語言、外觀、上次的資料夾…），存在資料夾的 settings.json"""
    path = ROOT / "settings.json"

    def __init__(self):
        self.lock = threading.Lock()
        try:
            self.d = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            self.d = {}

    def get(self, k, default=None):
        return self.d.get(k, default)

    def update(self, kv):
        with self.lock:
            for k, v in kv.items():
                if v is None:
                    self.d.pop(k, None)
                else:
                    self.d[k] = v
            write_json(self.path, self.d)


def write_json(path, obj):
    """先寫好再換上去，寫到一半斷電也不會壞檔"""
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True), encoding="utf-8")
    os.replace(tmp, path)


settings = Settings()


# ── 語言（原文是繁體；English、简体查對照表，和 Mac 版同一套）────────────────────
def system_language():
    if not WIN:
        return "zh-Hant"
    lid = ctypes.windll.kernel32.GetUserDefaultUILanguage()
    if lid & 0x3FF != 0x04:
        return "en"
    return "zh-Hant" if lid in (0x0404, 0x0C04, 0x1404, 0x7C04) else "zh-Hans"


LANG = os.environ.get("PEARLITE_LANG") or settings.get("language") or "system"
if LANG not in ("zh-Hant", "zh-Hans", "en"):
    LANG = system_language()


def _table(name):
    try:
        return json.loads((L10N / f"{name}.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


_EN, _HANS = _table("en"), _table("zh-Hans")
TABLE = {"en": _EN, "zh-Hans": _HANS}.get(LANG, {})
COMMA = ", " if LANG == "en" else "、"


def tr(s, *args):
    if s.startswith("$") and "|" in s:                # 「$ylabel|平均值」只翻後面的備用字
        a, b = s.split("|", 1)
        return a + "|" + tr(b)
    t = TABLE.get(s, s)

    def sub(m):
        i = int(m.group(1))
        if i >= len(args):
            return m.group(0)
        if m.group(2) is not None:
            return m.group(2) if str(args[i]) == "1" else m.group(3)
        return str(args[i])
    return re.sub(r"\{(\d+)(?:\|([^|}]*)\|([^}]*))?\}", sub, t) if args else t


# 預設名稱（範本名、新論文…）：任何語言的寫法都認得；檔案裡存英文，畫面照目前語言
_defaults = {}


def register_defaults(names):
    for h in names:
        for v in (h, _HANS.get(h), _EN.get(h)):
            if v:
                _defaults[v] = h


def _split(s):
    m = re.search(r" \d+$", s)
    return (s[:m.start()], m.group(0)) if m else (s, "")


def display(s):
    b, n = _split(s)
    return tr(_defaults[b]) + n if b in _defaults else s


def canonical(s):
    b, n = _split(s)
    return _EN.get(_defaults[b], _defaults[b]) + n if b in _defaults else s


_TEXT = {"name", "desc", "title", "section", "help", "placeholder", "addTitle"}


def translate(x):
    """引擎回覆（範本規格、點圖的區域）：只翻給人看的欄位；鍵、id、預設值、表格內容都不動"""
    if LANG == "zh-Hant":
        return x
    if isinstance(x, dict):
        out = {}
        for k, v in x.items():
            if k in ("defaults", "examples", "rows") or (k == "tables" and isinstance(v, dict)) or \
                    (k == "columns" and isinstance(v, list) and all(isinstance(c, str) for c in v)):
                out[k] = v
            elif k in _TEXT and isinstance(v, str):
                out[k] = tr(v)
            elif k == "choices" and isinstance(v, list):
                out[k] = [[tr(e) if i == 1 and isinstance(e, str) else e for i, e in enumerate(c)] for c in v]
            else:
                out[k] = translate(v)
        return out
    if isinstance(x, (list, tuple)):
        return [translate(v) for v in x]
    return x


class Fail(Exception):
    """要直接給使用者看的錯誤"""


# 給引擎的環境（要在 import server 之前設好）
os.environ.update({"PEARLITE_DATA": str(ROOT), "PEARLITE_CACHE": str(CACHE), "PEARLITE_LANG": LANG, "PEARLITE_L10N": str(L10N),
                   "MPLBACKEND": "Agg", "MPLCONFIGDIR": str(CACHE / "fonts")})
(CACHE / "fonts").mkdir(exist_ok=True)
