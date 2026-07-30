FROM python:3.13-alpine

WORKDIR /app

RUN cat > /app/server.py <<'PY'
import json
import os
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ALLOWED_PATHS = {"/api/v1/models", "/api/v1/chat/completions"}
PROXY_TOKEN = os.environ.get("PROXY_TOKEN", "")
OPENROUTER_API_KEY = os.environ.get("OPENROUTER_API_KEY", "")


class Handler(BaseHTTPRequestHandler):
    server_version = "BB1Proxy/1.0"

    def send_json(self, status, payload):
        body = json.dumps(payload, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def handle_request(self):
        path = self.path.split("?", 1)[0]

        if self.command == "GET" and path == "/health":
            self.send_json(200, {"ok": True, "version": "3"})
            return

        if self.command == "GET" and path == "/test-openrouter":
            if not OPENROUTER_API_KEY:
                self.send_json(503, {"ok": False, "error": "OpenRouter is not configured"})
                return
            request = urllib.request.Request(
                "https://openrouter.ai/api/v1/models",
                headers={
                    "Authorization": f"Bearer {OPENROUTER_API_KEY}",
                    "Accept": "application/json",
                    "HTTP-Referer": "https://t.me/BB_N_1",
                    "X-OpenRouter-Title": "BB1 Telegram Bot",
                },
                method="GET",
            )
            try:
                with urllib.request.urlopen(request, timeout=30) as response:
                    self.send_json(200, {"ok": True, "openrouter_status": response.status})
            except urllib.error.HTTPError as error:
                self.send_json(
                    200,
                    {"ok": False, "openrouter_status": error.code},
                )
            except Exception:
                self.send_json(200, {"ok": False, "error": "OpenRouter is unreachable"})
            return

        if not PROXY_TOKEN or not OPENROUTER_API_KEY:
            self.send_json(503, {"error": "Proxy is not configured"})
            return

        if self.headers.get("X-BB1-Proxy-Token") != PROXY_TOKEN:
            self.send_json(403, {"error": "Forbidden"})
            return

        if path not in ALLOWED_PATHS:
            self.send_json(404, {"error": "Not found"})
            return

        content_length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(content_length) if content_length else None
        target = "https://openrouter.ai" + self.path
        headers = {
            "Authorization": f"Bearer {OPENROUTER_API_KEY}",
            "Accept": "application/json",
            "HTTP-Referer": "https://t.me/BB_N_1",
            "X-OpenRouter-Title": "BB1 Telegram Bot",
        }
        if body:
            headers["Content-Type"] = "application/json"

        request = urllib.request.Request(
            target,
            data=None if self.command in ("GET", "HEAD") else body,
            headers=headers,
            method=self.command,
        )

        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                response_body = response.read()
                self.send_response(response.status)
                self.send_header(
                    "Content-Type",
                    response.headers.get("Content-Type", "application/json"),
                )
                self.send_header("Content-Length", str(len(response_body)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(response_body)
        except urllib.error.HTTPError as error:
            response_body = error.read()
            self.send_response(error.code)
            self.send_header(
                "Content-Type",
                error.headers.get("Content-Type", "application/json"),
            )
            self.send_header("Content-Length", str(len(response_body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(response_body)
        except Exception:
            self.send_json(502, {"error": "OpenRouter upstream unavailable"})

    do_GET = handle_request
    do_POST = handle_request
    do_HEAD = handle_request

    def log_message(self, fmt, *args):
        print(f"{self.address_string()} - {fmt % args}", flush=True)


port = int(os.environ.get("PORT", "10000"))
ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
PY

EXPOSE 10000

CMD ["python", "/app/server.py"]
