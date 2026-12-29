#!/usr/bin/env python3
"""A stand-in for the HeyGen v3 API, for offline tests (SWM-193).

    HEYGEN_API_KEY=anything python3 postman/mock-heygen.py [port, default 8091]

Start heygen-service with HEYGEN_BASE_URL=http://localhost:8091 and the same
HEYGEN_API_KEY. The mock covers the calls the service makes, answers with the
shapes in https://developers.heygen.com, and keeps a log of what it was sent:

    GET    /__mock/calls   the call log: method, path, key ok or bad, body, status
    DELETE /__mock/calls   clear the log
    POST   /__mock/next    {"status", "code", "message"}: the next call fails so

It listens on this computer only, and never logs the key itself.
"""
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = os.environ.get("HEYGEN_API_KEY", "")
ASSETS = {"mock-asset-1"}
AVATAR_FIELDS = {"type", "name", "prompt", "aspect_ratio", "avatar_group_id", "avatar_id", "reference_images"}
ASPECT_RATIOS = {"auto", "16:9", "9:16", "1:1", "4:5", "5:4"}
calls = []
next_errors = []


def error(status, code, message):
    return status, {"error": {"code": code, "message": message, "param": None, "doc_url": None}}


def create_avatar(body):
    if not isinstance(body, dict):
        return error(400, "invalid_parameter", "The body must be a JSON object.")
    unknown = sorted(set(body) - AVATAR_FIELDS)
    if unknown:
        return error(400, "invalid_parameter", f"Unknown fields: {', '.join(unknown)}")
    if body.get("type") != "prompt" or not body.get("name") or not body.get("prompt"):
        return error(400, "invalid_parameter", "type 'prompt', name and prompt are required.")
    if len(body["prompt"]) > 1000 or body.get("aspect_ratio", "auto") not in ASPECT_RATIOS:
        return error(400, "invalid_parameter", "prompt is too long, or aspect_ratio is not allowed.")
    return 200, {"data": {"avatar_item": {"id": "mock-look-1"}, "avatar_group": {"id": "mock-group-1"}}}


def heygen(method, path, key_ok, body):
    if not key_ok:
        return error(401, "unauthorized", "Invalid or expired API key.")
    if next_errors:
        planned = next_errors.pop(0)
        return error(planned["status"], planned["code"], planned["message"])
    if (method, path) == ("POST", "/avatars"):
        return create_avatar(body)
    if method == "DELETE" and path.startswith("/assets/"):
        asset = path[len("/assets/"):]
        if asset in ASSETS:
            return 200, {"data": {"id": asset}}
        return error(404, "asset_not_found", "Asset not found.")
    return error(404, "not_found", f"The mock has no {method} {path}.")


class Handler(BaseHTTPRequestHandler):
    def handle_any(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        try:
            body = json.loads(raw) if raw else None
        except ValueError:
            body = raw.decode("utf-8", "replace")

        if self.path == "/__mock/calls":
            if self.command == "DELETE":
                calls.clear()
                next_errors.clear()
            status, answer = 200, {"calls": calls}
        elif self.path == "/__mock/next" and self.command == "POST":
            next_errors.append(body)
            status, answer = 200, {"next": body}
        else:
            key_ok = bool(KEY) and self.headers.get("x-api-key") == KEY
            status, answer = heygen(self.command, self.path, key_ok, body)
            calls.append({"method": self.command, "path": self.path, "key": "ok" if key_ok else "bad",
                          "body": body, "status": status})
            print(f"{self.command} {self.path} -> {status}, key {calls[-1]['key']}", flush=True)

        payload = json.dumps(answer).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    do_GET = do_POST = do_PUT = do_DELETE = handle_any

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8091
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
