"""假的模型服務：只聽這台電腦，檢查 Pearlite 送來的格式對不對，回一張固定的表格"""
import base64
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

ROWS = {"rows": [["T (K)", "Value"], ["300", "8.95"], ["400", "12.13"]]}


class H(BaseHTTPRequestHandler):
    def say(self, code, d):
        b = json.dumps(d).encode()
        self.send_response(code); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)

    def key_ok(self, claude):
        return self.headers.get("x-api-key") == "test-key" and self.headers.get("anthropic-version") == "2026-10-21" if claude else self.headers.get("Authorization") == "Bearer test-key"

    def do_GET(self):
        claude = self.path.startswith("/claude")
        self.say(200 if self.key_ok(claude) else 401, {"data": [{"id": "test-model"}, {"id": "models/other"}]} if self.key_ok(claude) else {"error": {"message": "bad key"}})

    def do_POST(self):
        claude = self.path == "/claude/messages"
        b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if not self.key_ok(claude):
            return self.say(401, {"error": {"message": "bad key"}})
        parts = b["messages"][0]["content"]
        if claude:
            img = next(p["source"] for p in parts if p["type"] == "image")
            assert img["type"] == "base64" and img["media_type"] == "image/png" and b["max_tokens"] > 0 and b["output_config"]["format"]["type"] == "json_schema", b.keys()
            data = img["data"]
        else:
            assert self.path.endswith("/chat/completions")
            url = next(p["image_url"]["url"] for p in parts if p["type"] == "image_url")
            assert url.startswith("data:image/png;base64,")
            data = url.split(",", 1)[1]
        assert base64.b64decode(data, validate=True)[:4] == b"\x89PNG"
        print("OK", self.path, b["model"], len(data), flush=True)
        text = json.dumps(ROWS)
        if self.path.startswith("/gemini"):
            text = "```json\n" + text + "\n```"
        if self.path.startswith("/other"):
            text = "| T (K) | Value |\n|---|---|\n| 300 | 8.95 |\n| 400 | 12.13 |"
        self.say(200, {"content": [{"type": "thinking", "thinking": ""}, {"type": "text", "text": text}], "stop_reason": "end_turn"} if claude
                 else {"choices": [{"message": {"content": text}, "finish_reason": "stop"}]})

    def log_message(self, *a):
        pass


HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
