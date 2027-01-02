#!/usr/bin/env python3
"""
Local static + CORS reverse-proxy server for Offbeat Web on Laptop.
Serves build/web on http://localhost:8094 and proxies external HTTP/HTTPS requests
(YouTube, YT Music, Spotify embed, Deezer, LRCLIB, Wikipedia, GoogleVideo audio)
at /proxy?url=... with full CORS and Range header support.
"""

import http.server
import ipaddress
import os
import socket
import socketserver
import sys
import urllib.error
import urllib.parse
import urllib.request

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8094
MAX_POST_BYTES = 2 * 1024 * 1024  # 2 MB cap
MAX_ERROR_BYTES = 64 * 1024
MAX_REDIRECTS = 5
WEB_DIR = os.path.abspath(
    sys.argv[2]
    if len(sys.argv) > 2
    else os.path.join(os.path.dirname(__file__), "..", "build", "web")
)

SKIP_REQ_HEADERS = {
    "host",
    "cookie",
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailer",
    "transfer-encoding",
    "upgrade",
    "accept-encoding",
    "content-length",
    "x-offbeat-ua",
}

SKIP_RESP_HEADERS = {
    "transfer-encoding",
    "connection",
    "set-cookie",
    "server",
    "access-control-allow-origin",
    "access-control-allow-methods",
    "access-control-allow-headers",
    "access-control-expose-headers",
}

ALLOWED_LOCAL_ORIGINS = {
    f"http://localhost:{PORT}",
    f"http://127.0.0.1:{PORT}",
}


def _is_blocked_ip(ip_obj) -> bool:
    return (
        ip_obj.is_private
        or ip_obj.is_loopback
        or ip_obj.is_link_local
        or ip_obj.is_multicast
        or ip_obj.is_reserved
        or ip_obj.is_unspecified
    )


def _validate_target_url(target_url: str) -> tuple[bool, str]:
    parsed = urllib.parse.urlparse(target_url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        return False, "Only valid http/https URLs allowed"
    host = parsed.hostname.lower().strip("[]")
    if host in ("localhost", "localhost.localdomain"):
        return False, "Loopback targets are blocked"
    try:
        ip_obj = ipaddress.ip_address(host)
        if _is_blocked_ip(ip_obj):
            return False, "Private/loopback IP targets are blocked"
        return True, ""
    except ValueError:
        pass
    try:
        infos = socket.getaddrinfo(host, parsed.port or (443 if parsed.scheme == "https" else 80))
    except socket.gaierror:
        return False, "Could not resolve target hostname"
    if not infos:
        return False, "Could not resolve target hostname"
    for info in infos:
        addr = info[4][0]
        try:
            ip_obj = ipaddress.ip_address(addr)
            if _is_blocked_ip(ip_obj):
                return False, "Private/loopback IP targets are blocked"
        except ValueError:
            return False, "Invalid resolved IP address"
    return True, ""


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


_OPENER = urllib.request.build_opener(_NoRedirectHandler)


class OffbeatHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=WEB_DIR, **kwargs)

    def _cors_origin(self):
        origin = self.headers.get("Origin")
        if not origin:
            return None
        if origin in ALLOWED_LOCAL_ORIGINS:
            return origin
        # Also allow dynamically chosen ephemeral local ports for testing/dev.
        parsed = urllib.parse.urlparse(origin)
        if parsed.scheme == "http" and parsed.hostname in ("localhost", "127.0.0.1"):
            if parsed.port == self.server.server_port:
                return origin
        return None

    def end_headers(self):
        allowed = self._cors_origin()
        if allowed:
            self.send_header("Access-Control-Allow-Origin", allowed)
            self.send_header("Vary", "Origin")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, HEAD, OPTIONS")
            self.send_header(
                "Access-Control-Allow-Headers",
                "Content-Type, Range, Authorization, client-token, X-Offbeat-UA",
            )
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

    def _send_proxied_headers(self, headers):
        for hk, hv in headers.items():
            hkl = hk.lower()
            if hkl in SKIP_RESP_HEADERS:
                continue
            self.send_header(hk, hv)
        # Never allow proxied active HTML to execute scripts on the localhost app origin.
        ctype = (headers.get("Content-Type") or "").lower()
        if "text/html" in ctype or "application/xhtml" in ctype:
            self.send_header(
                "Content-Security-Policy",
                "default-src 'none'; sandbox",
            )
            self.send_header("X-Frame-Options", "DENY")
        self.send_header("X-Content-Type-Options", "nosniff")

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
        ok, err_msg = _validate_target_url(target_url)
        if not ok:
            self.send_error(403, err_msg)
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
            raw_len = (self.headers.get("Content-Length") or "0").strip()
            try:
                length = int(raw_len)
            except ValueError:
                self.send_error(400, "Invalid Content-Length header")
                return
            if length < 0 or length > MAX_POST_BYTES:
                self.send_error(413, "Request body too large")
                return
            body = self.rfile.read(length) if length > 0 else b""

        current_url = target_url
        current_method = method
        current_body = body
        headers_sent = False
        try:
            resp = None
            for _ in range(MAX_REDIRECTS + 1):
                req = urllib.request.Request(
                    current_url,
                    data=current_body,
                    headers=out_headers,
                    method=current_method,
                )
                try:
                    resp = _OPENER.open(req, timeout=25)
                    break
                except urllib.error.HTTPError as err:
                    if err.code in (301, 302, 303, 307, 308):
                        loc = err.headers.get("Location")
                        if not loc:
                            resp = err
                            break
                        next_url = urllib.parse.urljoin(current_url, loc)
                        ok, err_msg = _validate_target_url(next_url)
                        if not ok:
                            self.send_error(403, f"Redirect blocked: {err_msg}")
                            return
                        current_url = next_url
                        if err.code == 303 or (err.code in (301, 302) and current_method == "POST"):
                            current_method = "GET"
                            current_body = None
                        continue
                    resp = err
                    break

            if resp is None:
                self.send_error(502, "Too many redirects")
                return

            with resp:
                self.send_response(resp.code)
                self._send_proxied_headers(resp.headers)
                self.end_headers()
                headers_sent = True
                if method != "HEAD":
                    if isinstance(resp, urllib.error.HTTPError):
                        data = resp.read(MAX_ERROR_BYTES)
                        if data:
                            self.wfile.write(data)
                    else:
                        while True:
                            chunk = resp.read(65536)
                            if not chunk:
                                break
                            self.wfile.write(chunk)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            return
        except Exception:
            if headers_sent:
                return
            self.send_response(502)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            if method != "HEAD":
                try:
                    self.wfile.write(b"Proxy upstream request failed")
                except Exception:
                    pass

    def log_message(self, format, *args):
        pass


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), OffbeatHandler)
    print(f"Offbeat Laptop server running at http://localhost:{PORT} serving {WEB_DIR}", flush=True)
    server.serve_forever()
