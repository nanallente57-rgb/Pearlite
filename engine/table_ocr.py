"""
Pearlite 的表格辨識：用 Gleaner 裝好的 PaddleOCR-VL（本機、離線）。
由 server.py 用 Gleaner 的 Python 環境啟動；一行一個 JSON：
    {"image": "/路徑/截圖.png"}  →  {"text": "<fcel>…<nl>…"}（OTSL 表格標記）
閒置 10 分鐘自己結束（釋放記憶體），下次要用時 server.py 會再啟動。
"""
import json
import os
import sys
import threading
import time

out = sys.stdout
sys.stdout = sys.stderr          # 模型載入時的訊息不要混進回應

from mlx_vlm import generate, load  # noqa: E402
from mlx_vlm.prompt_utils import apply_chat_template  # noqa: E402

model, processor = load(sys.argv[1])
prompt = apply_chat_template(processor, model.config, "Table Recognition:", num_images=1)
last = time.time()


def idle_exit():
    while True:
        time.sleep(30)
        if time.time() - last > 600:
            os._exit(0)


threading.Thread(target=idle_exit, daemon=True).start()
out.write("READY\n"); out.flush()
for line in sys.stdin:
    if not line.strip():
        continue
    try:
        req = json.loads(line)
        r = generate(model, processor, prompt, image=[req["image"]], max_tokens=2048, temperature=0.0, verbose=False)
        resp = {"text": (r.text if hasattr(r, "text") else str(r)).strip()}
    except Exception as e:  # noqa: BLE001
        resp = {"error": f"{type(e).__name__}: {e}"}
    last = time.time()
    out.write(json.dumps(resp, ensure_ascii=False) + "\n"); out.flush()
