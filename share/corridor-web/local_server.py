"""Local-only LaconIQ Corridor Permissions Dashboard, started by `corridor up`.

Serves the static files in ./public (with /dashboard, /up and /devices routed to index.html; nothing
outside public/ is ever served, symlinks included) and the loopback, Host/Origin- and CSRF-guarded
/api/local/* endpoints through local_dashboard_api. Every response carries the portal CSP and nosniff headers.
Standard library only. Binds to loopback only.

Flags match what `corridor up` passes to the dashboard: --host 127.0.0.1 --port <n> --local-daemon.
"""

from __future__ import annotations

import argparse
import ipaddress
import mimetypes
import os
import sys
from http.server import SimpleHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

from local_dashboard_api import LocalDashboardController
from portal_http import CorridorHTTPServer, PortalResponseMixin

ROOT_DIR = Path(__file__).resolve().parent
PUBLIC_DIR = ROOT_DIR / "public"
SPA_ROUTES = ("/devices", "/devices/", "/dashboard", "/dashboard/", "/up", "/up/")


class LocalDashboardHandler(PortalResponseMixin, SimpleHTTPRequestHandler):
    local_controller: LocalDashboardController = LocalDashboardController()
    # This server exists only to run the local dashboard, so the API is live; loopback, Host/Origin
    # and CSRF checks in local_dashboard_api still apply to every request.
    local_daemon_enabled: bool = True

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(PUBLIC_DIR), **kwargs)

    def _handle_local_api(self, method: str, clean_path: str, body_bytes: bytes, head_only: bool = False) -> None:
        ip = str(self.client_address[0]) if self.client_address else ""
        code, obj = self.local_controller.dispatch_http(self.local_daemon_enabled, method, clean_path, ip, self.headers, body_bytes)
        self._write_json(code, obj, head_only=head_only)

    def _not_found(self, clean_path: str, head_only: bool = False) -> None:
        self._write_json(404, {"ok": False, "error_code": "NOT_FOUND", "message": f"Unknown route {clean_path}"}, head_only=head_only)

    def _body_or_413(self):
        try:
            return self._read_body()
        except ValueError:
            self._write_json(413, {"ok": False, "error_code": "PAYLOAD_TOO_LARGE"})
            return None

    def do_HEAD(self) -> None:
        self._dispatch(head_only=True)

    def do_GET(self) -> None:
        self._dispatch(head_only=False)

    def do_POST(self) -> None:
        clean_path = urlparse(self.path).path
        body = self._body_or_413()
        if body is None:
            return
        if clean_path.startswith("/api/local/"):
            self._handle_local_api("POST", clean_path, body)
            return
        self._not_found(clean_path)

    def do_DELETE(self) -> None:
        clean_path = urlparse(self.path).path
        body = self._body_or_413()
        if body is None:
            return
        if clean_path.startswith("/api/local/"):
            self._handle_local_api("DELETE", clean_path, body)
            return
        self._not_found(clean_path)

    def _dispatch(self, head_only: bool) -> None:
        clean_path = urlparse(self.path).path
        if clean_path.startswith("/api/local/"):
            self._handle_local_api("GET", clean_path, b"", head_only=head_only)
            return
        if clean_path.startswith("/api/"):
            self._not_found(clean_path, head_only=head_only)  # unknown API routes are 404
            return
        if clean_path in SPA_ROUTES:
            self.path = "/index.html"
        return super().do_HEAD() if head_only else super().do_GET()

    def translate_path(self, path: str) -> str:
        # The standard handler drops '..' segments; also resolve symlinks and refuse anything that
        # lands outside public/ (a missing path makes the handler answer 404).
        mapped = Path(super().translate_path(path)).resolve()
        public_root = PUBLIC_DIR.resolve()
        if mapped != public_root and public_root not in mapped.parents:
            return str(public_root / ".corridor-outside-public-refused")
        return str(mapped)


def _is_loopback(host: str) -> bool:
    if host == "localhost":
        return True
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return False


def main(argv=None) -> int:
    mimetypes.add_type("image/svg+xml", ".svg")
    parser = argparse.ArgumentParser(description="Serve the LaconIQ Corridor local Permissions Dashboard (loopback only)")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8788)
    parser.add_argument("--local-daemon", action="store_true", help="Accepted for compatibility; the local API is always on here")
    args = parser.parse_args(argv)
    if not _is_loopback(args.host):
        print(f"local_server.py serves the local dashboard on loopback only; refusing --host {args.host}", file=sys.stderr)
        return 2
    os.chdir(PUBLIC_DIR)
    httpd = CorridorHTTPServer((args.host, args.port), LocalDashboardHandler)
    print(f"LaconIQ Corridor v1.3 local dashboard listening on {args.host}:{args.port}", flush=True)
    httpd.serve_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main())
