"""A fake Dropbox for testing Afterword's inbox end to end, on 127.0.0.1 over plain HTTP.

It checks what the real Dropbox would: the PKCE challenge, bearer tokens, and that the
Dropbox-API-Arg header is plain ASCII. It also makes the first file listing fail with 401,
so the client's token refresh is exercised.

    python3 tools/mock_dropbox.py --port-file /tmp/port   # prints nothing, serves forever
"""
import argparse
import base64
import hashlib
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

FILES = [
    {"name": "Project Hail Mary.epub", "id": "id:AAA1", "rev": "r1", "body": b"PK fake epub one"},
    {"name": "Ba người lính ngự lâm.epub", "id": "id:AAA2", "rev": "r1", "body": b"PK fake epub two"},
    {"name": "shopping list.md", "id": "id:AAA3", "rev": "r1", "body": b"not a book"},
]
STATE = {"challenge": None, "list_calls": 0, "log": []}
LOCK = threading.Lock()


def b64url(raw):
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, payload=None, raw=None):
        body = raw if raw is not None else json.dumps(payload or {}).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n else b""

    def bearer_ok(self):
        return self.headers.get("Authorization", "") in ("Bearer AT1", "Bearer AT2")

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/oauth2/authorize":
            # Stands in for the reader approving on their phone: remember the challenge, hand out a code.
            q = parse_qs(url.query)
            ok = q.get("code_challenge_method") == ["S256"] and q.get("token_access_type") == ["offline"]
            with LOCK:
                STATE["challenge"] = q.get("code_challenge", [None])[0]
                STATE["log"].append("authorize")
            return self.reply(200 if ok else 400, {"code": "CODE123"})
        if url.path == "/state":
            with LOCK:
                return self.reply(200, STATE["log"])
        self.reply(404)

    def do_POST(self):
        url = urlparse(self.path)
        data = self.body()
        if url.path == "/oauth2/token":
            form = {k: v[0] for k, v in parse_qs(data.decode()).items()}
            if form.get("grant_type") == "authorization_code":
                verifier = form.get("code_verifier", "")
                good = (form.get("code") == "CODE123"
                        and b64url(hashlib.sha256(verifier.encode()).digest()) == STATE["challenge"])
                with LOCK:
                    STATE["log"].append("token:code:" + ("ok" if good else "bad-pkce"))
                if not good:
                    return self.reply(400, {"error": "invalid_grant"})
                return self.reply(200, {"access_token": "AT1", "expires_in": 14400, "refresh_token": "RT1"})
            if form.get("grant_type") == "refresh_token":
                good = form.get("refresh_token") == "RT1"
                with LOCK:
                    STATE["log"].append("token:refresh:" + ("ok" if good else "bad"))
                if not good:
                    return self.reply(400, {"error": "invalid_grant"})
                return self.reply(200, {"access_token": "AT2", "expires_in": 14400})
            return self.reply(400, {"error": "unsupported_grant_type"})
        if not self.bearer_ok():
            return self.reply(401, {"error": "invalid_access_token"})
        if url.path == "/2/files/list_folder":
            with LOCK:
                STATE["list_calls"] += 1
                first = STATE["list_calls"] == 1
                STATE["log"].append("list")
            if first:
                return self.reply(401, {"error": "expired_access_token"})   # forces a refresh
            entries = [{".tag": "folder", "name": "old", "id": "id:F1"}]
            entries += [{".tag": "file", "name": f["name"], "id": f["id"], "rev": f["rev"], "size": len(f["body"])} for f in FILES[:1]]
            return self.reply(200, {"entries": entries, "cursor": "C1", "has_more": True})
        if url.path == "/2/files/list_folder/continue":
            if json.loads(data or b"{}").get("cursor") != "C1":
                return self.reply(400, {"error": "bad_cursor"})
            entries = [{".tag": "file", "name": f["name"], "id": f["id"], "rev": f["rev"], "size": len(f["body"])} for f in FILES[1:]]
            with LOCK:
                STATE["log"].append("continue")
            return self.reply(200, {"entries": entries, "cursor": "C2", "has_more": False})
        if url.path == "/2/files/download":
            raw_arg = self.headers.get("Dropbox-API-Arg", "")
            if any(ord(ch) > 127 for ch in raw_arg):
                return self.reply(400, {"error": "Dropbox-API-Arg must be ASCII"})
            wanted = json.loads(raw_arg).get("path")
            for f in FILES:
                if f["id"] == wanted:
                    with LOCK:
                        STATE["log"].append("download:" + f["id"])
                    return self.reply(200, raw=f["body"])
            return self.reply(409, {"error": "path/not_found"})
        self.reply(404)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port-file", required=True)
    args = ap.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    with open(args.port_file, "w") as fh:
        fh.write(str(server.server_address[1]))
    server.serve_forever()


if __name__ == "__main__":
    main()
