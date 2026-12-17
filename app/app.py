import hashlib
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer

SECRET_FILE = os.environ.get("SECRET_FILE", "/secrets/db_password")


def load_secret_version() -> str:
    with open(SECRET_FILE, "rb") as f:
        data = f.read().strip()
    return hashlib.sha256(data).hexdigest()[:8]


SECRET_VERSION = load_secret_version()


class Handler(BaseHTTPRequestHandler):
    def _send(self, code: int, payload: dict):
        body = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self._send(200, {"status": "ok"})
        elif self.path == "/whoami":
            self._send(200, {"secret_version": SECRET_VERSION})
        else:
            self._send(404, {"error": "not found"})

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    HTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
