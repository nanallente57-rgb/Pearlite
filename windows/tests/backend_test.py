"""後端在 Windows 上才有的事：帳號加密、資源回收筒、識圖的字排成表格、範本程式、通行碼。
用打包好的 python 跑：python.exe backend_test.py <App 資料夾> <全新的資料夾>"""
import json
import os
import subprocess
import sys
import threading
import urllib.error
import urllib.request
from pathlib import Path

app, data = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
data.mkdir(parents=True, exist_ok=True)
os.environ.update(PEARLITE_DATA=str(data / "資料"), PEARLITE_CACHE=str(data / "快取"))
bad = []


def check(name, good, note=""):
    print("✓" if good else "✗", name, note, flush=True)
    if not good:
        bad.append(name)


shell = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(600)"])          # 假裝是外殼
p = subprocess.Popen([str(app / "python" / "python.exe"), "-X", "utf8", "-u", str(app / "backend" / "main.py"), "--parent", str(shell.pid)],
                     stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8")
threading.Thread(target=lambda: print(p.stderr.read()), daemon=True).start()
url = p.stdout.readline().split(" ", 1)[1].strip()
base, token = url.split("/?t=")


def call(cmd, cookie=True, **q):
    r = urllib.request.Request(base + "/api", json.dumps({"cmd": cmd, **q}).encode(), {"Content-Type": "application/json"})
    if cookie:
        r.add_header("Cookie", jar)
    return json.loads(urllib.request.urlopen(r, timeout=180).read())


class Stay(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a):
        return None


try:
    r = urllib.request.build_opener(Stay).open(url)
    head = r.headers
except urllib.error.HTTPError as e:
    head = e.headers
jar = (head.get("Set-Cookie") or "").split(";")[0]
check("第一次打開拿到通行碼", bool(jar))
try:
    call("specs", cookie=False)
    check("沒有通行碼就拒絕", False)
except urllib.error.HTTPError as e:
    check("沒有通行碼就拒絕", e.code == 403)

sys.path.insert(0, str(app / "backend"))
import library as lb  # noqa: E402
import ocr  # noqa: E402

if sys.platform == "win32":
    ocr.set_key("claude", "test-key-only")
    raw = (data / "資料" / "settings.json").read_text(encoding="utf-8")
    check("金鑰加密後才存", ocr.key("claude") == "test-key-only" and "test-key-only" not in raw)
f = data / "資料" / "Library" / "測試 (1).json"
f.write_text("{}", encoding="utf-8")
lb.trash(f)
check("移到資源回收筒", not f.exists())
words = [["T", 10, 10, 20, 20], ["(K)", 34, 10, 40, 20], ["Value", 200, 10, 60, 20], ["300", 10, 50, 40, 20], ["8.95", 200, 50, 50, 20], ["400", 10, 90, 40, 20], ["12.13", 200, 90, 60, 20]]
t = ocr.table_from_words(words)
check("文字位置排成表格", t == [["T (K)", "Value"], ["300", "8.95"], ["400", "12.13"]], str(t))
r = call("templates")
s = call("specs")
check("引擎載入", len(s.get("specs") or []) == 14, str(s)[:200] if not s.get("ok") else "")
one = sorted(Path(r["path"]).glob("*.py"))[0]
r = call("run_script", path=str(one))
check("執行範本程式", not r.get("failed") and r.get("file") and Path(r["file"]).exists(), str(r)[:300])
shell.kill()
try:
    p.wait(10)
    check("外殼關掉後跟著結束", True)
except subprocess.TimeoutExpired:
    p.kill()
    check("外殼關掉後跟著結束", False)
sys.exit(bool(bad))
