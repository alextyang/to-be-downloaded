#!/usr/bin/env python3
"""Minimal IFTTT webhook relay for TBD on mini.

Binds 127.0.0.1:$PORT (managed behind ops-site doorbell), authenticates incoming
IFTTT webhook calls against ~/Runtime/to-be-downloaded/state/webhook-token, and
forwards tweet/media URLs to local TBD at http://127.0.0.1:8787/api/webhook/tweet.
"""

from __future__ import annotations

import hmac
import json
import os
import re
import signal
import sys
import urllib.error
import urllib.parse
import urllib.request
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Optional

TOKEN_PATH = Path(
    os.environ.get(
        "TBD_WEBHOOK_TOKEN_FILE",
        str(Path.home() / "Runtime/to-be-downloaded/state/webhook-token"),
    )
)
TBD_ENDPOINT = os.environ.get(
    "TBD_LOCAL_WEBHOOK_URL",
    "http://127.0.0.1:8787/api/webhook/tweet",
)
URL_RE = re.compile(r"https?://[^\s\"<>]+")


def load_secret() -> str:
    try:
        return TOKEN_PATH.read_text(encoding="utf-8").strip()
    except OSError:
        return ""


def extract_candidate(payload: Any, query: dict[str, list[str]], raw_body: str) -> Optional[str]:
    if isinstance(payload, dict):
        for key in ("url", "tweet_url", "link", "LinkToTweet", "tweet", "text", "Text"):
            val = payload.get(key)
            if isinstance(val, str) and val.strip():
                match = URL_RE.search(val.strip())
                return match.group(0).rstrip(".,)]\"'") if match else val.strip()
    if "url" in query and query["url"]:
        val = query["url"][0].strip()
        if val:
            return val
    if raw_body:
        match = URL_RE.search(raw_body)
        return match.group(0).rstrip(".,)]\"'") if match else raw_body
    return None


class WebhookHandler(BaseHTTPRequestHandler):
    server_version = "tbd-webhook/1.0"

    def log_message(self, fmt: str, *args: Any) -> None:
        sys.stderr.write(f"[tbd-webhook] {self.address_string()} - {fmt % args}\n")

    def _send_json(self, code: int, obj: dict[str, Any], head_only: bool = False) -> None:
        data = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if not head_only:
            self.wfile.write(data)

    def do_HEAD(self) -> None:
        parsed = urllib.parse.urlsplit(self.path)
        if parsed.path in ("/", "/health"):
            self._send_json(HTTPStatus.OK, {"ok": True, "service": "tbd-webhook"}, head_only=True)
            return
        self.send_response(HTTPStatus.NOT_FOUND)
        self.end_headers()

    def do_GET(self) -> None:
        parsed = urllib.parse.urlsplit(self.path)
        if parsed.path in ("/", "/health"):
            self._send_json(HTTPStatus.OK, {"ok": True, "service": "tbd-webhook"})
            return
        if parsed.path == "/ifttt":
            self._handle_webhook(parsed, b"")
            return
        self._send_json(HTTPStatus.NOT_FOUND, {"error": "not_found"})

    def do_POST(self) -> None:
        parsed = urllib.parse.urlsplit(self.path)
        if parsed.path not in ("/ifttt", "/webhook", "/"):
            self._send_json(HTTPStatus.NOT_FOUND, {"error": "not_found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length < 0 or length > 262144:
            self._send_json(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, {"error": "payload_too_large"})
            return
        body = self.rfile.read(length) if length > 0 else b""
        self._handle_webhook(parsed, body)

    def _handle_webhook(self, parsed: urllib.parse.SplitResult, body: bytes) -> None:
        secret = load_secret()
        if not secret:
            self._send_json(HTTPStatus.SERVICE_UNAVAILABLE, {"error": "webhook_token_unconfigured"})
            return

        query = urllib.parse.parse_qs(parsed.query)
        raw_body = body.decode("utf-8", errors="replace").strip()
        ctype = (self.headers.get("Content-Type") or "").split(";", 1)[0].strip().lower()
        payload: Any = None
        if raw_body and ctype == "application/json":
            try:
                payload = json.loads(raw_body)
            except json.JSONDecodeError:
                payload = None
        elif raw_body and ctype == "application/x-www-form-urlencoded":
            form = urllib.parse.parse_qs(raw_body)
            payload = {k: v[0] for k, v in form.items() if v}
        elif raw_body.startswith("{"):
            try:
                payload = json.loads(raw_body)
            except json.JSONDecodeError:
                payload = None

        provided = (
            (query.get("token") or [""])[0]
            or self.headers.get("X-Webhook-Token", "")
            or (
                self.headers.get("Authorization", "")[7:].strip()
                if self.headers.get("Authorization", "").lower().startswith("bearer ")
                else ""
            )
            or (str(payload.get("token", "")) if isinstance(payload, dict) else "")
        ).strip()

        if not provided or not hmac.compare_digest(provided, secret):
            self._send_json(HTTPStatus.UNAUTHORIZED, {"error": "unauthorized"})
            return

        candidate = extract_candidate(payload, query, raw_body)
        if not candidate:
            self._send_json(HTTPStatus.BAD_REQUEST, {"error": "missing_url"})
            return

        req_body = json.dumps({"url": candidate}).encode("utf-8")
        req = urllib.request.Request(
            TBD_ENDPOINT,
            data=req_body,
            method="POST",
            headers={"Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=20) as resp:
                resp_data = resp.read().decode("utf-8", errors="replace")
                parsed_resp = json.loads(resp_data) if resp_data else {"ok": True}
                self._send_json(HTTPStatus.ACCEPTED, {
                    "ok": True,
                    "status": "accepted",
                    "url": parsed_resp.get("url", candidate),
                })
        except urllib.error.HTTPError as exc:
            err_body = exc.read().decode("utf-8", errors="replace")
            try:
                err_json = json.loads(err_body)
            except json.JSONDecodeError:
                err_json = {"error": err_body or f"upstream_http_{exc.code}"}
            self._send_json(exc.code, err_json)
        except Exception as exc:
            self._send_json(HTTPStatus.BAD_GATEWAY, {"error": f"tbd_unreachable: {exc}"})


class ReusableHTTPServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


def main() -> int:
    port = int(os.environ.get("PORT", "8788"))
    server = ReusableHTTPServer(("127.0.0.1", port), WebhookHandler)

    def _stop(*_args: Any) -> None:
        raise KeyboardInterrupt()

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
