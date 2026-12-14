"""Cross-process POSIX flock transactions, symlink-resolving paths, corrupt-store quarantine,
and 18-field SHA-256 AuditEvent chain verification for Corridor v1.3.
"""

from __future__ import annotations

import base64
import contextlib
import errno
import fcntl
import hashlib
import hmac
import json
import os
import stat
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Dict, Iterator, List, Optional, Tuple

AUDIT_GENESIS_HASH = "0" * 64
VALID_AUDIT_EVENT_TYPES = {"tool.requested", "tool.approved", "tool.completed", "tool.failed"}

_META_LOCK = threading.Lock()
_PROCESS_LOCKS: Dict[str, threading.RLock] = {}


def ensure_secure_dir(d: Path) -> None:
    d.mkdir(parents=True, exist_ok=True, mode=0o700)
    st = d.lstat()
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid():
        raise ValueError("ERR_GRANT_SIGNATURE_INVALID: Config directory failed symlink or UID check.")
    os.chmod(d, 0o700)


def expand_user_path(raw: str) -> str:
    trimmed = (raw or "").strip()
    home = os.environ.get("HOME") or str(Path.home())
    if trimmed == "~":
        return home.rstrip("/") or "/"
    if trimmed.startswith("~/") or trimmed.startswith("~\\"):
        return (home.rstrip("/") + "/" + trimmed[2:]).rstrip("/") or "/"
    return trimmed.rstrip("/") if len(trimmed) > 1 else trimmed


def canonical_user_path(raw: str) -> str:
    expanded = expand_user_path(raw)
    if not expanded:
        return ""
    resolved = os.path.realpath(expanded)
    return resolved.rstrip("/") if len(resolved) > 1 else resolved


def _thread_lock_for(key: str) -> threading.RLock:
    with _META_LOCK:
        lk = _PROCESS_LOCKS.get(key)
        if lk is None:
            lk = threading.RLock()
            _PROCESS_LOCKS[key] = lk
        return lk


@contextlib.contextmanager
def exclusive_file_lock(lock_file: Path) -> Iterator[None]:
    ensure_secure_dir(lock_file.parent)
    canon_lock = os.path.realpath(str(lock_file.parent)) + "/" + lock_file.name
    tlk = _thread_lock_for(canon_lock)
    with tlk:
        flags = os.O_CREAT | os.O_RDWR | getattr(os, "O_NOFOLLOW", 0)
        fd = os.open(str(lock_file), flags, 0o600)
        try:
            os.fchmod(fd, 0o600)
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
                raise ValueError("ERR_GRANT_SIGNATURE_INVALID: Lock file failed regular-file or UID check.")
            while True:
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX)
                    break
                except OSError as exc:
                    if exc.errno == errno.EINTR:
                        continue
                    raise
            yield
        finally:
            try:
                fcntl.flock(fd, fcntl.LOCK_UN)
            finally:
                os.close(fd)


def atomic_write_0600(target: Path, data: bytes) -> None:
    ensure_secure_dir(target.parent)
    if target.is_symlink():
        raise ValueError("ERR_GRANT_SIGNATURE_INVALID: Refusing symlink target.")
    fd, tmp_name = tempfile.mkstemp(prefix=f".{target.name}.tmp.", dir=str(target.parent))
    try:
        os.fchmod(fd, 0o600)
        os.write(fd, data)
        os.fsync(fd)
        os.close(fd)
        fd = -1
        os.replace(tmp_name, target)
    finally:
        if fd >= 0:
            os.close(fd)
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)


def _preserve_corrupt_memory(mf: Path, raw_bytes: bytes) -> str:
    parent = mf.parent
    for existing in sorted(parent.glob("workspace-memory.corrupt-*.bak")):
        try:
            if not existing.is_symlink() and existing.read_bytes() == raw_bytes:
                return existing.name
        except OSError:
            continue
    bak_name = f"workspace-memory.corrupt-{int(time.time() * 1000)}.bak"
    atomic_write_0600(parent / bak_name, raw_bytes)
    return bak_name


def load_verified_memory_envelope(mf: Path, schema_version: str) -> Dict[str, Any]:
    if not mf.exists() and not mf.is_symlink():
        return {"schemaVersion": schema_version, "updatedAt": 0.0, "entriesByScope": {}}
    st = mf.lstat()
    if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
        raise ValueError("ERR_MEMORY_CORRUPT_STORE: workspace-memory.json failed regular-file or UID check.")
    raw_bytes = mf.read_bytes()
    try:
        env = json.loads(raw_bytes.decode("utf-8"))
        if (
            isinstance(env, dict)
            and env.get("schemaVersion") == schema_version
            and isinstance(env.get("entriesByScope"), dict)
            and all(isinstance(v, list) for v in env["entriesByScope"].values())
        ):
            return env
    except Exception:
        pass
    bak_name = _preserve_corrupt_memory(mf, raw_bytes)
    raise ValueError(
        f"ERR_MEMORY_CORRUPT_STORE: Malformed workspace-memory.json preserved cleanly at '{bak_name}' without overwriting; inspect or repair before modifying notes."
    )


def compute_audit_event_hash(ev: Dict[str, Any]) -> str:
    canonical = "|".join([
        str(ev["eventId"]),
        str(ev["sequenceNumber"]),
        str(ev["eventType"]),
        str(ev["timestampIso"]),
        str(ev["tenantId"]),
        str(ev["spaceId"]),
        str(ev["conversationId"]),
        str(ev["turnId"]),
        str(ev["runId"]),
        str(ev["agentId"]),
        str(ev["correlationId"]),
        str(ev["toolName"]),
        str(ev["action"]),
        str(ev.get("targetDigest") or ""),
        str(ev.get("argumentsDigest") or ""),
        str(ev["outcome"]),
        str(ev.get("errorCode") or ""),
        str(ev["previousEventHash"]),
    ])
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def verify_audit_log(audit_file: Path, tail_limit: int = 50) -> Tuple[List[Dict[str, Any]], Dict[str, Any]]:
    if not audit_file.exists() and not audit_file.is_symlink():
        return ([], {"verified": True, "eventCount": 0, "firstBrokenLine": None, "error": None})
    if audit_file.is_symlink() or not audit_file.is_file():
        return ([], {"verified": False, "eventCount": 0, "firstBrokenLine": 0, "error": "Audit log path is not a regular file."})
    try:
        content = audit_file.read_bytes().decode("utf-8")
    except UnicodeDecodeError:
        return ([], {"verified": False, "eventCount": 0, "firstBrokenLine": 0, "error": "Audit log file is not valid UTF-8."})

    non_empty_lines = [ln for ln in content.split("\n") if ln.strip()]
    if not non_empty_lines:
        return ([], {"verified": True, "eventCount": 0, "firstBrokenLine": None, "error": None})

    expected_prev = AUDIT_GENESIS_HASH
    chain_valid = True
    first_broken: Optional[int] = None
    first_error: Optional[str] = None
    parsed_rows: List[Dict[str, Any]] = []

    req_str_fields = (
        "eventId", "eventType", "timestampIso", "tenantId", "spaceId", "conversationId",
        "turnId", "runId", "agentId", "correlationId", "toolName", "action", "outcome",
        "previousEventHash", "eventHash",
    )

    for idx, line in enumerate(non_empty_lines):
        try:
            ev = json.loads(line)
            if not isinstance(ev, dict):
                raise ValueError("not_object")
        except Exception:
            if chain_valid:
                chain_valid, first_broken, first_error = False, idx, f"Malformed JSON at line {idx}"
            parsed_rows.append({
                "sequenceNumber": idx, "eventType": "audit.tampered", "toolName": "audit.jsonl",
                "action": "corrupt_json", "outcome": "tamper_detected", "eventHash": "INVALID_JSON",
                "verified": False, "verificationError": f"Malformed JSON at line {idx}",
            })
            continue

        row = dict(ev)
        seq = ev.get("sequenceNumber")
        row_err: Optional[str] = None
        if not chain_valid:
            row_err = f"Preceding audit chain broken at line {first_broken}"
        elif isinstance(seq, bool) or not isinstance(seq, int) or seq != idx:
            row_err = f"Sequence gap at line {idx}: expected {idx}, got {seq!r}"
        elif any(not isinstance(ev.get(f), str) for f in req_str_fields) or ev.get("eventType") not in VALID_AUDIT_EVENT_TYPES:
            row_err = f"Missing or invalid canonical audit fields at line {idx}"
        elif ev["previousEventHash"] != expected_prev:
            row_err = f"Hash chain broken at line {idx}: previousEventHash mismatch"
        else:
            recomputed = compute_audit_event_hash(ev)
            if not hmac.compare_digest(recomputed, ev["eventHash"].lower()):
                row_err = f"Tampered eventHash at line {idx}: digest mismatch"

        if row_err is not None:
            if chain_valid:
                chain_valid, first_broken, first_error = False, idx, row_err
            row["verified"] = False
            row["verificationError"] = row_err
        else:
            row["verified"] = True
            expected_prev = ev["eventHash"]
        parsed_rows.append(row)

    tail = parsed_rows[-tail_limit:] if tail_limit > 0 else parsed_rows
    return (tail, {
        "verified": chain_valid,
        "eventCount": len(non_empty_lines),
        "firstBrokenLine": first_broken,
        "error": first_error,
    })
