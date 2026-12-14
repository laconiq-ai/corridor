"""Shared HTTP plumbing for the local dashboard server: security headers, JSON/byte responses, Range
file serving, request-body reading and the threaded server class. Standard library only.
"""

from __future__ import annotations

import json
import zlib
from http.server import ThreadingHTTPServer
from pathlib import Path
from typing import Any, Optional

PORTAL_CSP = (
    "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
    "img-src 'self' data:; media-src 'self'; connect-src 'self'; "
    "object-src 'none'; base-uri 'self'; frame-ancestors 'none'"
)
MAX_HTTP_BODY_BYTES = 96 * 1024 * 1024


def read_http_request_body(headers: Any, rfile: Any, max_body: int = MAX_HTTP_BODY_BYTES) -> bytes:
    te = (headers.get("Transfer-Encoding") or "").lower()
    if "chunked" in te:
        chunks = bytearray()
        while True:
            line = rfile.readline(65536)
            if not line:
                break
            size_hex = line.split(b";", 1)[0].strip()
            if not size_hex:
                continue
            chunk_len = int(size_hex, 16)
            if chunk_len == 0:
                while rfile.readline(65536) not in (b"", b"\r\n", b"\n"):
                    pass
                break
            if len(chunks) + chunk_len > max_body:
                raise ValueError("HTTP chunked body exceeds 64 MiB limit.")
            rem = chunk_len
            while rem > 0:
                part = rfile.read(rem)
                if not part:
                    break
                chunks.extend(part)
                rem -= len(part)
            rfile.read(2)
        raw = bytes(chunks)
    else:
        raw_len = headers.get("Content-Length")
        if not raw_len:
            return b""
        length = max(0, min(max_body, int(raw_len)))
        buf = bytearray()
        while len(buf) < length:
            part = rfile.read(length - len(buf))
            if not part:
                break
            buf.extend(part)
        raw = bytes(buf)
    if raw and "gzip" in (headers.get("Content-Encoding") or "").lower():
        decomp = zlib.decompressobj(16 + zlib.MAX_WBITS)
        raw = decomp.decompress(raw, max_body + 1)
        if decomp.unconsumed_tail or len(raw) > max_body:
            raise ValueError("Decompressed HTTP body exceeds frame limit.")
    return raw


class PortalResponseMixin:
    """Mixed into a SimpleHTTPRequestHandler subclass: CSP and nosniff on every response, quiet logs."""

    def end_headers(self) -> None:
        self.send_header("Content-Security-Policy", PORTAL_CSP)
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()  # type: ignore[misc]

    def log_message(self, fmt: str, *args) -> None:
        return

    def _read_body(self) -> bytes:
        return read_http_request_body(self.headers, self.rfile)  # type: ignore[attr-defined]

    @staticmethod
    def _parse_json_dict(raw: bytes) -> dict:
        if not raw:
            return {}
        try:
            parsed = json.loads(raw.decode("utf-8"))
            return parsed if isinstance(parsed, dict) else {}
        except Exception:
            return {}

    def _write_json(self, status_code: int, obj: dict, head_only: bool = False, extra_headers: Optional[dict] = None) -> None:
        raw = json.dumps(obj, indent=2).encode("utf-8")
        self._write_raw_bytes(status_code, raw, content_type="application/json; charset=utf-8", head_only=head_only, extra_headers=extra_headers)

    def _write_raw_bytes(self, status_code: int, raw: bytes, content_type: str = "application/json; charset=utf-8", head_only: bool = False, extra_headers: Optional[dict] = None) -> None:
        self.send_response(status_code)  # type: ignore[attr-defined]
        if status_code not in (204, 302):
            self.send_header("Content-Type", content_type)  # type: ignore[attr-defined]
            self.send_header("Content-Length", str(len(raw)))  # type: ignore[attr-defined]
        elif status_code == 302:
            self.send_header("Content-Length", "0")  # type: ignore[attr-defined]
        if extra_headers:
            for k, v in extra_headers.items():
                self.send_header(k, v)  # type: ignore[attr-defined]
        self.end_headers()
        if not head_only and status_code not in (204, 302) and raw:
            self.wfile.write(raw)  # type: ignore[attr-defined]
            self.wfile.flush()  # type: ignore[attr-defined]

    def _serve_range_file(self, file_path: Path, content_type: str, head_only: bool = False) -> None:
        size = file_path.stat().st_size
        range_header = self.headers.get("Range")  # type: ignore[attr-defined]
        if not range_header or not range_header.startswith("bytes="):
            self.send_response(200)  # type: ignore[attr-defined]
            self.send_header("Content-Type", content_type)  # type: ignore[attr-defined]
            self.send_header("Accept-Ranges", "bytes")  # type: ignore[attr-defined]
            self.send_header("Content-Length", str(size))  # type: ignore[attr-defined]
            self.end_headers()
            if not head_only:
                with file_path.open("rb") as fh:
                    self.wfile.write(fh.read())  # type: ignore[attr-defined]
            return

        spec = range_header.replace("bytes=", "", 1).split(",", 1)[0].strip()
        start_s, end_s = spec.split("-", 1)
        start = int(start_s) if start_s else 0
        end = min(int(end_s) if end_s else size - 1, size - 1)
        length = max(0, end - start + 1)

        self.send_response(206)  # type: ignore[attr-defined]
        self.send_header("Content-Type", content_type)  # type: ignore[attr-defined]
        self.send_header("Accept-Ranges", "bytes")  # type: ignore[attr-defined]
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")  # type: ignore[attr-defined]
        self.send_header("Content-Length", str(length))  # type: ignore[attr-defined]
        self.end_headers()
        if not head_only:
            with file_path.open("rb") as fh:
                fh.seek(start)
                self.wfile.write(fh.read(length))  # type: ignore[attr-defined]


class CorridorHTTPServer(ThreadingHTTPServer):
    request_queue_size = 128
    allow_reuse_address = True
