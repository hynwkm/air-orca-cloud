#!/usr/bin/env python3
"""Minimal HTTP API + status page wrapping infra/onprem/toggle-aws.sh."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import subprocess
from pathlib import Path

BIND = os.environ.get("TOGGLE_API_BIND", "0.0.0.0")
PORT = int(os.environ.get("TOGGLE_API_PORT", "9999"))
DEFAULT_SCRIPT = Path(__file__).resolve().parents[2] / "toggle-aws.sh"
SCRIPT_PATH = Path(os.environ.get("TOGGLE_SCRIPT_PATH", str(DEFAULT_SCRIPT)))

HTML_PAGE = """<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Air Orca AWS 연결 제어</title>
<style>
  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    background: #111217;
    color: #f4f5f7;
    display: flex;
    align-items: center;
    justify-content: center;
    min-height: 100vh;
  }
  .card {
    background: #181b1f;
    border: 1px solid #2c3235;
    border-radius: 14px;
    padding: 36px 40px;
    width: min(440px, 90vw);
    text-align: center;
    box-shadow: 0 12px 32px rgba(0, 0, 0, 0.4);
  }
  h1 { margin: 0 0 24px; font-size: 20px; font-weight: 600; color: #d8d9da; }
  .badge {
    font-size: 40px;
    font-weight: 800;
    padding: 24px 16px;
    border-radius: 12px;
    margin-bottom: 24px;
    transition: background 0.15s ease;
  }
  .ok { background: #299c46; color: #fff; }
  .cut { background: #e02f44; color: #fff; }
  button {
    width: 100%;
    padding: 16px;
    font-size: 18px;
    font-weight: 700;
    border: 0;
    border-radius: 10px;
    cursor: pointer;
    background: #3274d9;
    color: #fff;
    transition: opacity 0.15s ease;
  }
  button:disabled { opacity: 0.6; cursor: wait; }
  button:hover:not(:disabled) { opacity: 0.92; }
  .msg { margin-top: 16px; font-size: 13px; color: #9fa7b3; min-height: 18px; }
</style>
</head>
<body>
  <div class="card">
    <h1>Air Orca AWS 연결 제어</h1>
    <div id="badge" class="badge ok">확인 중...</div>
    <button id="toggleBtn" onclick="toggleAws()">AWS 연결 차단 / 복구</button>
    <div id="msg" class="msg"></div>
  </div>
<script>
  const badge = document.getElementById("badge");
  const btn = document.getElementById("toggleBtn");
  const msg = document.getElementById("msg");

  function render(data) {
    if (data.cut) {
      badge.className = "badge cut";
      badge.textContent = "연결 차단";
      btn.textContent = "AWS 연결 복구";
    } else {
      badge.className = "badge ok";
      badge.textContent = "연결 정상";
      btn.textContent = "AWS 연결 차단";
    }
  }

  async function refresh() {
    try {
      const res = await fetch("/demo/status", { cache: "no-store" });
      if (res.ok) render(await res.json());
    } catch (_) {}
  }

  async function toggleAws() {
    btn.disabled = true;
    msg.textContent = "toggle-aws.sh 실행 중...";
    try {
      const res = await fetch("/demo/toggle", { method: "POST" });
      const data = await res.json();
      render(data);
      msg.textContent = data.output || "";
    } catch (e) {
      msg.textContent = "요청 실패: " + e;
    } finally {
      btn.disabled = false;
    }
  }

  refresh();
  setInterval(refresh, 1000);
</script>
</body>
</html>
"""


def run_toggle(mode: str) -> tuple[int, str]:
    proc = subprocess.run(
        ["bash", str(SCRIPT_PATH), mode],
        capture_output=True,
        text=True,
        timeout=15,
        check=False,
    )
    output = (proc.stdout or proc.stderr or "").strip()
    return proc.returncode, output


def current_status() -> tuple[bool, str]:
    _, out = run_toggle("status")
    is_cut = "차단 상태" in out
    return is_cut, out


class ToggleHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        return

    def _send(self, code: int, body: bytes, content_type: str):
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path in ("/demo", "/demo/"):
            self._send(200, HTML_PAGE.encode("utf-8"), "text/html; charset=utf-8")
            return
        if path == "/demo/status":
            is_cut, out = current_status()
            payload = {
                "cut": is_cut,
                "status": "CUT" if is_cut else "OK",
                "output": out,
            }
            self._send(
                200,
                json.dumps(payload, ensure_ascii=False).encode("utf-8"),
                "application/json; charset=utf-8",
            )
            return
        if path == "/demo/metrics":
            is_cut, _ = current_status()
            val = 0 if is_cut else 1
            body = (
                "# HELP airorca_aws_link_status AWS link status (1=connected, 0=cut)\n"
                "# TYPE airorca_aws_link_status gauge\n"
                f"airorca_aws_link_status {val}\n"
            ).encode("utf-8")
            self._send(200, body, "text/plain; version=0.0.4; charset=utf-8")
            return
        self._send(404, b"Not Found", "text/plain; charset=utf-8")

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path != "/demo/toggle":
            self._send(404, b"Not Found", "text/plain; charset=utf-8")
            return
        code, toggle_out = run_toggle("toggle")
        is_cut, _ = current_status()
        payload = {
            "ok": code == 0,
            "cut": is_cut,
            "status": "CUT" if is_cut else "OK",
            "output": toggle_out,
        }
        self._send(
            200 if code == 0 else 500,
            json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            "application/json; charset=utf-8",
        )


def main():
    if not SCRIPT_PATH.exists():
        raise SystemExit(f"toggle-aws.sh not found: {SCRIPT_PATH}")
    server = ThreadingHTTPServer((BIND, PORT), ToggleHandler)
    print(
        f"toggle-api listening on http://{BIND}:{PORT}/demo/ "
        f"(script={SCRIPT_PATH})",
        flush=True,
    )
    server.serve_forever()


if __name__ == "__main__":
    main()
