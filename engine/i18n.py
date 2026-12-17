"""引擎送給 App 看的字（提示、錯誤、檢查結果、畫在空白圖上的說明）照介面語言翻。
對照表和 App 用同一份：App 啟動引擎時用環境變數告訴它語言（PEARLITE_LANG）和對照表的資料夾（PEARLITE_L10N）；
沒有對照表就維持原文。寫法：tr("照片印出來只有 {0} ppi", f"{ppi:.0f}")"""
import json
import os
import re
from pathlib import Path

LANG = os.environ.get("PEARLITE_LANG") or "zh-Hant"


def _load():
    d = os.environ.get("PEARLITE_L10N")
    if LANG == "zh-Hant" or not d:
        return {}
    try:
        return json.loads((Path(d) / f"{LANG}.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


_TABLE = _load()


def tr(key, *args):
    """{0}、{1}… 換成後面的內容；英文單複數寫成 {0|figure|figures}"""
    s = _TABLE.get(key, key)

    def sub(m):
        i = int(m.group(1))
        if i >= len(args):
            return m.group(0)
        if m.group(2) is not None:
            return m.group(2) if str(args[i]) == "1" else m.group(3)
        return str(args[i])
    return re.sub(r"\{(\d+)(?:\|([^|}]*)\|([^}]*))?\}", sub, s) if args else s
