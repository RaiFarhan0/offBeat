#!/usr/bin/env python3
"""
Local static + CORS reverse-proxy server for Offbeat Web on Laptop.
Serves build/web on http://localhost:8094 and proxies external HTTP/HTTPS requests
(YouTube, YT Music, Spotify embed, Deezer, LRCLIB, Wikipedia, GoogleVideo audio)
at /proxy?url=... with full CORS and Range header support.
"""

import http.server
import os
import socketserver
import sys
import urllib.error
import urllib.parse
import urllib.request

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8094
WEB_DIR = os.path.abspath(
    sys.argv[2]
    if len(sys.argv) > 2
    else os.path.join(os.path.dirname(__file__), "..", "build", "web")
)

SKIP_REQ_HEADERS = {
    "host",
    "origin",
    "referer",
    "connection",
    "accept-encoding",
    "content-length",
    "x-offbeat-ua",
}

SKIP_RESP_HEADERS = {
    "transfer-encoding",
    "connection",
    "access-control-allow-origin",
    "access-control-allow-methods",
    "access-control-allow-headers",
    "access-control-expose-headers",
    "content-security-policy",
    "x-frame-options",
}


class OffbeatHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=WEB_DIR, **kwargs)

    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, HEAD, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header(
            "Access-Control-Expose-Headers",
            "Content-Length, Content-Range, Accept-Ranges, Content-Type",
        )
        super().end_headers()

    def do_OPTIONS(self):
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        if self.path.startswith("/proxy?"):
            self._handle_proxy("GET")
            return
        super().do_GET()

    def do_HEAD(self):
        if self.path.startswith("/proxy?"):
            self._handle_proxy("HEAD")
            return
        super().do_HEAD()

    def do_POST(self):
        if self.path.startswith("/proxy?"):
            self._handle_proxy("POST")
            return
        self.send_error(405, "Method Not Allowed")

    def _handle_proxy(self, method: str):
        parsed = urllib.parse.urlparse(self.path)
        params = urllib.parse.parse_qs(parsed.query)
        target_list = params.get("url", [])
        if not target_list:
            self.send_error(400, "Missing url parameter")
            return

        target_url = target_list[0]
        if not (target_url.startswith("http://") or target_url.startswith("https://")):
            self.send_error(400, "Only http/https URLs allowed")
            return

        out_headers = {}
        for k, v in self.headers.items():
            kl = k.lower()
            if kl in SKIP_REQ_HEADERS or kl.startswith("sec-"):
                continue
            out_headers[k] = v

        ua_override = self.headers.get("X-Offbeat-UA") or (params.get("ua", [None])[0])
        if ua_override:
            out_headers["User-Agent"] = ua_override
        elif "User-Agent" not in out_headers:
            out_headers["User-Agent"] = (
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
            )

        body = None
        if method == "POST":
            length = int(self.headers.get("Content-Length", "0") or "0")
            body = self.rfile.read(length) if length > 0 else b""

        req = urllib.request.Request(
            target_url, data=body, headers=out_headers, method=method
        )
        headers_sent = False
        try:
            with urllib.request.urlopen(req, timeout=25) as resp:
                self.send_response(resp.status)
                for hk, hv in resp.headers.items():
                    if hk.lower() in SKIP_RESP_HEADERS:
                        continue
                    self.send_header(hk, hv)
                self.end_headers()
                headers_sent = True
                if method != "HEAD":
                    while True:
                        chunk = resp.read(65536)
                        if not chunk:
                            break
                        self.wfile.write(chunk)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            # Browser/player closed stream early (normal during range probing/seeking).
            return
        except urllib.error.HTTPError as err:
            if headers_sent:
                return
            self.send_response(err.code)
            for hk, hv in err.headers.items():
                if hk.lower() in SKIP_RESP_HEADERS:
                    continue
                self.send_header(hk, hv)
            self.end_headers()
            if method != "HEAD":
                try:
                    self.wfile.write(err.read())
                except Exception:
                    pass
        except Exception as exc:
            if headers_sent:
                return
            self.send_response(502)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            if method != "HEAD":
                try:
                    self.wfile.write(f"Proxy error: {exc}".encode("utf-8"))
                except Exception:
                    pass

    def log_message(self, format, *args):
        # Quiet console logging for smooth daemon execution.
        pass


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), OffbeatHandler)
    print(f"Offbeat Laptop server running at http://localhost:{PORT} serving {WEB_DIR}", flush=True)
    server.serve_forever()
