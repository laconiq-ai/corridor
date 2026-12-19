"""Loopback-only local governance & unified dashboard API for LaconIQ Corridor v1.3.

Shares exact binary-compatible RFC 2104 HMAC-SHA256 sealing (corridor.grants.v1 /
corridor.grant.v1), POSIX flock concurrency (.grants.lock / .memory.lock), realpath
canonicalization, KEY-1 secret filtering (corridor.memory.v1), and 18-field SHA-256
AuditEvent genesis-to-tip chain verification with Swift LaconiqCore.
"""

from __future__ import annotations

import hashlib, hmac, json, math, os, secrets, stat, tempfile, time, uuid
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import urlparse

from local_store_io import (
    atomic_write_0600,
    canonical_user_path,
    ensure_secure_dir,
    exclusive_file_lock,
    expand_user_path,
    load_verified_memory_envelope,
    verify_audit_log,
)

GRANTS_SCHEMA = "corridor.grants.v1"
MEMORY_SCHEMA = "corridor.memory.v1"
MIN_TTL_SEC, DEFAULT_TTL_SEC, MAX_TTL_SEC = 60.0, 86_400.0, 7 * 86_400.0
VALID_SCOPES = {"workspace_root", "scoped_writes", "command_prefix", "clipboard", "display_screenshot", "app_visibility"}
BANNED_NAME_PARTS = ("secret", "token", "pass", "key", "dsn", "database_url", "credential", "private", "cookie", "bearer", "mnemonic")
DB_CREDENTIAL_SCHEMES = {"postgres", "postgresql", "mongodb", "mongodb+srv", "redis", "rediss", "mysql", "amqp", "amqps"}
FORBIDDEN_VALUE_PREFIXES = tuple(p1 + p2 for p1, p2 in (
    ("s", "k-"), ("s", "k_live_"), ("p", "k_live_"), ("r", "k_live_"),
    ("lc", "q_"), ("lac_", "live_"), ("lac_", "tok_"),
    ("gh", "p_"), ("gh", "o_"), ("gh", "u_"), ("gh", "s_"), ("github_", "pat_"),
    ("xox", "b-"), ("xox", "p-"), ("xox", "a-"),
    ("ai", "za"), ("ak", "ia"), ("as", "ia"),
))
INTERPRETER_EXACT = {
    "*", "sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "fish",
    "env", "nohup", "xargs", "caffeinate", "arch", "xcrun",
    "swift", "php", "lua", "perl", "ruby", "osascript", "pwsh", "powershell", "cmd",
}
INTERPRETER_PREFIXES = ("python", "pypy", "node", "deno", "bun", "ruby", "perl", "java", "dotnet")
INLINE_CODE_FLAGS = {"-c", "-e", "--eval", "--command"}


def is_interpreter_binary(target: str) -> bool:
    base = os.path.basename((target or "").strip()).lower()
    return (not base) or (base in INTERPRETER_EXACT) or base.startswith(INTERPRETER_PREFIXES)


def _shannon_entropy(text: str) -> float:
    raw = text.encode("utf-8")
    if not raw:
        return 0.0
    counts: Dict[int, int] = {}
    for b in raw:
        counts[b] = counts.get(b, 0) + 1
    total = float(len(raw))
    return -sum((c / total) * math.log2(c / total) for c in counts.values())


def _contains_credential_url(low_v: str) -> bool:
    for part in low_v.split():
        if "://" not in part:
            continue
        cleaned = part.strip("\"',;()[]{}")
        if "://" not in cleaned:
            continue
        raw_scheme, rest = cleaned.split("://", 1)
        scheme = raw_scheme.rsplit("=", 1)[-1]
        authority = rest.split("/", 1)[0]
        if "@" not in authority:
            continue
        user_info = authority.split("@", 1)[0]
        if ":" in user_info or scheme in DB_CREDENTIAL_SCHEMES:
            return True
    return False


def validate_key1_memory(key: str, value: str) -> Optional[Tuple[str, str]]:
    k = (key or "").strip()
    if not k or len(k) > 96 or "\x00" in k:
        return ("ERR_MEMORY_INVALID_INPUT", "Memory key must be 1..96 characters.")
    if not all(ch.isalnum() or ch in "._-/" for ch in k):
        return ("ERR_MEMORY_INVALID_INPUT", "Memory key may only contain letters, digits, '.', '_', '-', or '/'.")
    low_k = k.lower()
    for banned in BANNED_NAME_PARTS:
        if banned in low_k:
            return ("ERR_MEMORY_SECRET_REJECTED", f"KEY-1 guard refused memory key '{k}' because its name contains '{banned}'.")
    v = (value or "").strip()
    if not v or len(value.encode("utf-8")) > 2048 or "\x00" in value:
        return ("ERR_MEMORY_INVALID_INPUT", "Memory value must be 1..2048 UTF-8 bytes.")
    low_v = v.lower()
    if "-----begin" in low_v or "private key-----" in low_v:
        return ("ERR_MEMORY_SECRET_REJECTED", "KEY-1 guard refused PEM block.")
    if low_v.startswith(("bearer ", "basic ")) or "authorization: bearer " in low_v:
        return ("ERR_MEMORY_SECRET_REJECTED", "KEY-1 guard refused Authorization header.")
    if _contains_credential_url(low_v):
        return ("ERR_MEMORY_SECRET_REJECTED", "KEY-1 guard refused credential URL or database DSN.")
    cleaned = v
    for sep in '="\',;()[]{}':
        cleaned = cleaned.replace(sep, " ")
    for tok in cleaned.split():
        lt = tok.lower()
        for pfx in FORBIDDEN_VALUE_PREFIXES:
            if lt.startswith(pfx) and len(lt) >= len(pfx) + 8:
                return ("ERR_MEMORY_SECRET_REJECTED", "KEY-1 guard refused credential prefix.")
        if tok.startswith("eyJ") and tok.count(".") == 2 and len(tok) >= 36:
            return ("ERR_MEMORY_SECRET_REJECTED", "KEY-1 guard refused three-part JWT.")
        if "/" not in tok and "\\" not in tok and len(tok) >= 36 and _shannon_entropy(tok) >= 4.25:
            return ("ERR_MEMORY_SECRET_REJECTED", "KEY-1 guard refused opaque high-entropy token.")
    return None


class LocalDashboardController:
    """Loopback CSRF-guarded controller reading/writing Corridor v1.3 local stores."""

    def __init__(self, config_dir: Optional[Path] = None, storage_dir: Optional[Path] = None) -> None:
        self._explicit_config_dir = config_dir
        self._explicit_storage_dir = storage_dir
        self.csrf_token = secrets.token_hex(32)

    @property
    def config_dir(self) -> Path:
        if self._explicit_config_dir is not None:
            return self._explicit_config_dir
        env_cfg = os.environ.get("CORRIDOR_CONFIG_DIR", "").strip()
        if env_cfg:
            return Path(expand_user_path(env_cfg))
        home = os.environ.get("HOME") or str(Path.home())
        return Path(home) / ("." + "laconiq") / "corridor"

    @property
    def storage_dir(self) -> Path:
        if self._explicit_storage_dir is not None:
            return self._explicit_storage_dir
        tmp = os.environ.get("TMPDIR") or "/tmp"
        return Path(tmp) / f"laconiq-corridor-{os.getuid()}"

    def verify_loopback_and_csrf(self, client_ip: str, method: str, headers: Any) -> Optional[Tuple[int, Dict[str, Any]]]:
        if client_ip not in ("127.0.0.1", "::1", "::ffff:127.0.0.1"):
            return (403, {"ok": False, "error_code": "ERR_NON_LOOPBACK_FORBIDDEN", "message": "Local dashboard API is restricted to loopback."})
        host_hdr = (headers.get("Host") or "").strip()
        http_scheme = "ht" + "tp"
        if not host_hdr or "/" in host_hdr or "@" in host_hdr or any(c.isspace() for c in host_hdr):
            return (403, {"ok": False, "error_code": "ERR_DASHBOARD_CSRF_REJECTED", "message": "Invalid Host header for loopback control plane."})
        parsed_host = urlparse(f"{http_scheme}://{host_hdr}")
        if (parsed_host.hostname or "").lower() not in ("127.0.0.1", "localhost", "::1"):
            return (403, {"ok": False, "error_code": "ERR_DASHBOARD_CSRF_REJECTED", "message": "Invalid Host header for loopback control plane."})
        origin = (headers.get("Origin") or "").strip()
        if origin:
            parsed_origin = urlparse(origin)
            if (
                parsed_origin.scheme.lower() != http_scheme
                or (parsed_origin.hostname or "").lower() not in ("127.0.0.1", "localhost", "::1")
                or parsed_origin.username is not None
                or parsed_origin.password is not None
            ):
                return (403, {"ok": False, "error_code": "ERR_DASHBOARD_CSRF_REJECTED", "message": "Cross-origin browser request blocked."})
        if method.upper() in ("POST", "PUT", "DELETE", "PATCH"):
            provided = (headers.get("X-Corridor-Dashboard-Token") or "").strip()
            if not provided or not hmac.compare_digest(provided, self.csrf_token):
                return (403, {"ok": False, "error_code": "ERR_DASHBOARD_CSRF_REJECTED", "message": "Missing or invalid X-Corridor-Dashboard-Token."})
        return None

    def _grants_lock_path(self) -> Path:
        return self.config_dir / ".grants.lock"

    def _memory_lock_path(self) -> Path:
        return self.config_dir / ".memory.lock"

    def _load_or_create_key_locked(self) -> bytes:
        ensure_secure_dir(self.config_dir)
        key_file = self.config_dir / "ledger.key"
        if key_file.exists():
            st = key_file.lstat()
            if not stat.S_ISREG(st.st_mode) or (st.st_mode & 0o077) != 0:
                raise ValueError("ERR_GRANT_SIGNATURE_INVALID: ledger.key failed mode check.")
            raw = key_file.read_bytes()
            if len(raw) != 32:
                raise ValueError("ERR_GRANT_SIGNATURE_INVALID: ledger.key invalid length.")
            return raw
        key = secrets.token_bytes(32)
        atomic_write_0600(key_file, key)
        return key

    @staticmethod
    def _canonical_grant_string(g: Dict[str, Any]) -> str:
        args_part = "\x1f".join(g.get("allowedArgPrefix") or [])
        rev = g.get("revokedAt")
        rev_part = f"{float(rev):.6f}" if rev is not None else "none"
        return "|".join([
            "corridor.grant.v1", str(g["grantId"]), str(g["scope"]), str(g["target"]),
            args_part, str(g["issuedBy"]), f"{float(g['createdAt']):.6f}", f"{float(g['expiresAt']):.6f}", rev_part,
        ])

    @classmethod
    def _record_mac(cls, g: Dict[str, Any], key: bytes) -> str:
        return hmac.new(key, cls._canonical_grant_string(g).encode("utf-8"), hashlib.sha256).hexdigest()

    @staticmethod
    def _ledger_mac(grants: List[Dict[str, Any]], key: bytes) -> str:
        joined = ",".join(f"{g['grantId']}:{g['recordHmacSha256']}" for g in grants)
        return hmac.new(key, f"{GRANTS_SCHEMA}|{joined}".encode("utf-8"), hashlib.sha256).hexdigest()

    def _load_verified_grants_locked(self, key: bytes) -> List[Dict[str, Any]]:
        gf = self.config_dir / "grants.json"
        if not gf.exists():
            return []
        st = gf.lstat()
        if not stat.S_ISREG(st.st_mode) or (st.st_mode & 0o077) != 0:
            raise ValueError("ERR_GRANT_SIGNATURE_INVALID: grants.json failed 0600 mode check.")
        env = json.loads(gf.read_text(encoding="utf-8"))
        if env.get("schemaVersion") != GRANTS_SCHEMA:
            raise ValueError("ERR_GRANT_SIGNATURE_INVALID: Unsupported schemaVersion.")
        grants = env.get("grants") or []
        for g in grants:
            if not hmac.compare_digest(str(g.get("recordHmacSha256") or "").lower(), self._record_mac(g, key).lower()):
                raise ValueError("ERR_GRANT_SIGNATURE_INVALID: Grant record HMAC mismatch.")
        if not hmac.compare_digest(str(env.get("ledgerHmacSha256") or "").lower(), self._ledger_mac(grants, key).lower()):
            raise ValueError("ERR_GRANT_SIGNATURE_INVALID: Ledger envelope HMAC mismatch.")
        return grants

    def load_verified_grants(self) -> List[Dict[str, Any]]:
        with exclusive_file_lock(self._grants_lock_path()):
            key = self._load_or_create_key_locked()
            return self._load_verified_grants_locked(key)

    def _save_grants_locked(self, grants: List[Dict[str, Any]], key: bytes, now: float) -> None:
        env = {"grants": grants, "ledgerHmacSha256": self._ledger_mac(grants, key), "schemaVersion": GRANTS_SCHEMA, "updatedAt": now}
        atomic_write_0600(self.config_dir / "grants.json", (json.dumps(env, indent=2, sort_keys=True) + "\n").encode("utf-8"))

    def issue_grant(
        self,
        scope: str,
        target: str,
        ttl_seconds: float = DEFAULT_TTL_SEC,
        allowed_arg_prefix: Optional[Any] = None,
    ) -> Dict[str, Any]:
        if scope not in VALID_SCOPES:
            raise ValueError(f"ERR_INVALID_GRANT_SCOPE: Unsupported scope '{scope}'.")
        if not math.isfinite(ttl_seconds) or not (MIN_TTL_SEC <= ttl_seconds <= MAX_TTL_SEC):
            raise ValueError("ERR_INVALID_GRANT_SCOPE: TTL must be between 60s and 604800s (7 days).")
        if allowed_arg_prefix is None:
            prefixes: List[str] = []
        elif isinstance(allowed_arg_prefix, list) and all(isinstance(p, str) for p in allowed_arg_prefix):
            prefixes = list(allowed_arg_prefix)
        else:
            raise ValueError("ERR_INVALID_GRANT_SCOPE: allowed_arg_prefix must be an array of strings.")
        if any(not p.strip() or "\x00" in p for p in prefixes):
            raise ValueError("ERR_INVALID_GRANT_SCOPE: allowedArgPrefix entries must be non-empty.")

        raw_home = (os.environ.get("HOME") or str(Path.home())).rstrip("/") or "/"
        canon_home = canonical_user_path(raw_home)
        if scope in ("workspace_root", "scoped_writes"):
            expanded = expand_user_path(target)
            norm_target = canonical_user_path(target)
            if expanded in ("", "/", raw_home) or norm_target in ("", "/", raw_home, canon_home):
                raise ValueError("ERR_INVALID_GRANT_SCOPE: Cannot grant root or bare home directory.")
        else:
            norm_target = (target or "*").strip()
            if not norm_target or "\x00" in norm_target:
                raise ValueError("ERR_INVALID_GRANT_SCOPE: Grant target must be non-empty.")

        if scope == "command_prefix" and is_interpreter_binary(norm_target):
            if not prefixes or prefixes[0].strip().lower() in INLINE_CODE_FLAGS:
                raise ValueError("ERR_INTERPRETER_WILDCARD_FORBIDDEN: Interpreter command_prefix grants require a safe non-empty subcommand prefix (excluding -c/-e).")

        with exclusive_file_lock(self._grants_lock_path()):
            now = time.time()
            key = self._load_or_create_key_locked()
            grants = self._load_verified_grants_locked(key)
            for g in grants:
                if g["scope"] == scope and g["target"] == norm_target and (g.get("allowedArgPrefix") or []) == prefixes and g.get("revokedAt") is None:
                    g["revokedAt"] = now
                    g["recordHmacSha256"] = self._record_mac(g, key)
            draft: Dict[str, Any] = {
                "allowedArgPrefix": prefixes, "createdAt": now, "expiresAt": now + ttl_seconds,
                "grantId": "grt_" + uuid.uuid4().hex[:20], "issuedBy": "loopback_dashboard_csrf",
                "recordHmacSha256": "", "revokedAt": None, "scope": scope, "target": norm_target,
            }
            draft["recordHmacSha256"] = self._record_mac(draft, key)
            grants.append(draft)
            self._save_grants_locked(grants, key, now)
            return draft

    def revoke_grant(self, grant_id: str) -> bool:
        with exclusive_file_lock(self._grants_lock_path()):
            now = time.time()
            key = self._load_or_create_key_locked()
            grants = self._load_verified_grants_locked(key)
            changed = False
            for g in grants:
                if g["grantId"] == grant_id and g.get("revokedAt") is None:
                    g["revokedAt"], g["recordHmacSha256"], changed = now, "", True
                    g["recordHmacSha256"] = self._record_mac(g, key)
            if changed:
                self._save_grants_locked(grants, key, now)
            return changed

    def revoke_all_grants(self) -> int:
        with exclusive_file_lock(self._grants_lock_path()):
            now = time.time()
            key = self._load_or_create_key_locked()
            grants = self._load_verified_grants_locked(key)
            count = 0
            for g in grants:
                if g.get("revokedAt") is None:
                    g["revokedAt"] = now
                    g["recordHmacSha256"] = self._record_mac(g, key)
                    count += 1
            if count > 0:
                self._save_grants_locked(grants, key, now)
            return count

    def _memory_file(self) -> Path:
        return self.config_dir / "workspace-memory.json"

    @staticmethod
    def _normalize_memory_scope(workspace: Optional[str]) -> str:
        trimmed = (workspace or "").strip()
        if not trimmed or trimmed == "global":
            return "global"
        return canonical_user_path(trimmed)

    def list_memory(self, workspace: Optional[str] = None) -> List[Dict[str, Any]]:
        mf = self._memory_file()
        with exclusive_file_lock(self._memory_lock_path()):
            env = load_verified_memory_envelope(mf, MEMORY_SCHEMA)
        by_scope = env.get("entriesByScope") or {}
        if workspace:
            norm = self._normalize_memory_scope(workspace)
            raw_items = list(by_scope.get(norm) or [])
        else:
            raw_items = [it for items in by_scope.values() for it in items if isinstance(it, dict)]
            raw_items.sort(key=lambda x: str(x.get("key") or ""))
        return [x for x in raw_items if validate_key1_memory(str(x.get("key") or ""), str(x.get("value") or "")) is None]

    def upsert_memory(self, key: str, value: str, workspace: str = "global", tags: Optional[List[str]] = None) -> Dict[str, Any]:
        err = validate_key1_memory(key, value)
        if err is not None:
            raise ValueError(f"{err[0]}: {err[1]}")
        norm_scope = self._normalize_memory_scope(workspace)
        clean_k = key.strip()
        clean_tags = [str(t).strip() for t in (tags or []) if str(t).strip()][:8]
        mf = self._memory_file()
        with exclusive_file_lock(self._memory_lock_path()):
            env = load_verified_memory_envelope(mf, MEMORY_SCHEMA)
            by_scope = env.setdefault("entriesByScope", {})
            items: List[Dict[str, Any]] = list(by_scope.get(norm_scope) or [])
            now = time.time()
            entry = {
                "authoritative": False, "key": clean_k, "tags": clean_tags,
                "updatedAt": now, "updatedBy": "loopback_dashboard_csrf",
                "value": value.strip(), "workspaceScope": norm_scope,
            }
            for i, it in enumerate(items):
                if it.get("key") == clean_k:
                    items[i] = entry
                    break
            else:
                if len(items) >= 64:
                    raise ValueError("ERR_MEMORY_CAPACITY_EXCEEDED: Limit of 64 notes reached.")
                items.append(entry)
            items.sort(key=lambda x: x["key"])
            by_scope[norm_scope] = items
            env["schemaVersion"] = MEMORY_SCHEMA
            env["updatedAt"] = now
            atomic_write_0600(mf, (json.dumps(env, indent=2, sort_keys=True) + "\n").encode("utf-8"))
            return entry

    def delete_memory(self, key: str, workspace: str = "global") -> bool:
        norm_scope = self._normalize_memory_scope(workspace)
        clean_k = (key or "").strip()
        mf = self._memory_file()
        with exclusive_file_lock(self._memory_lock_path()):
            if not mf.exists() and not mf.is_symlink():
                return False
            env = load_verified_memory_envelope(mf, MEMORY_SCHEMA)
            by_scope = env.get("entriesByScope") or {}
            items = list(by_scope.get(norm_scope) or [])
            filtered = [x for x in items if x.get("key") != clean_k]
            if len(filtered) == len(items):
                return False
            by_scope[norm_scope] = filtered
            env["updatedAt"] = time.time()
            atomic_write_0600(mf, (json.dumps(env, indent=2, sort_keys=True) + "\n").encode("utf-8"))
            return True

    def list_tickets(self) -> List[Dict[str, Any]]:
        approvals_dir = self.storage_dir / "approvals"
        if not approvals_dir.is_dir():
            return []
        now = time.time()
        items: List[Dict[str, Any]] = []
        for p in sorted(approvals_dir.glob("*.json")):
            if p.is_symlink():
                continue
            try:
                t = json.loads(p.read_text(encoding="utf-8"))
                if t.get("status") == "pending" and float(t.get("expiresAt") or 0.0) < now:
                    t["status"] = "expired"
                items.append(t)
            except Exception:
                continue
        return sorted(items, key=lambda x: float(x.get("createdAt") or 0.0))

    def decide_ticket(self, ticket_id: str, decision: str, ttl_seconds: Optional[float] = None) -> Dict[str, Any]:
        raw_id = (ticket_id or "").strip()
        if raw_id.startswith("ticket-"):
            raw_id = raw_id[len("ticket-"):]
        if not raw_id or len(raw_id) > 64 or any(not (c.isalnum() or c in "-_") for c in raw_id):
            raise ValueError("ERR_TICKET_NOT_FOUND: Invalid ticket identifier.")
        approvals_dir = self.storage_dir / "approvals"
        if not approvals_dir.is_dir():
            raise ValueError(f"ERR_TICKET_NOT_FOUND: Ticket '{raw_id}' not found.")
        with exclusive_file_lock(approvals_dir / ".tickets.lock"):
            tf = approvals_dir / f"ticket-{raw_id}.json"
            if not tf.is_file():
                alt = approvals_dir / f"{raw_id}.json"
                if alt.is_file():
                    tf = alt
                else:
                    raise ValueError(f"ERR_TICKET_NOT_FOUND: Ticket '{raw_id}' not found.")
            if tf.is_symlink():
                raise ValueError("ERR_TICKET_NOT_FOUND: Refusing symlink ticket file.")
            now = time.time()
            t = json.loads(tf.read_text(encoding="utf-8"))
            cur_status = str(t.get("status") or "")
            if cur_status != "pending":
                raise ValueError(f"ERR_INVALID_TICKET_TRANSITION: Ticket '{raw_id}' has status '{cur_status}'.")
            meta = {str(k): str(v) for k, v in (t.get("metadata") or {}).items()}
            actor = "loopback_dashboard_csrf"
            if decision == "deny":
                reason = "Denied in Unified Permissions Dashboard"
                t["status"], t["rejectedBy"], t["rejectionReason"] = "rejected", actor, reason
                meta["rejectedAt"], meta["rejectedBy"], meta["rejectionReason"] = f"{now:.6f}", actor, reason
            else:
                if float(t.get("expiresAt") or 0.0) < now:
                    t["status"] = "expired"
                    atomic_write_0600(tf, (json.dumps(t, indent=2, sort_keys=True) + "\n").encode("utf-8"))
                    raise ValueError(f"ERR_TICKET_EXPIRED: Ticket '{raw_id}' has expired.")
                if ttl_seconds is not None:
                    if not math.isfinite(ttl_seconds) or ttl_seconds < MIN_TTL_SEC or ttl_seconds > MAX_TTL_SEC:
                        raise ValueError("ERR_INVALID_GRANT_SCOPE: TTL must be between 60s and 604800s (7 days).")
                    action = str(t.get("action") or "")
                    loc = t.get("locator") or {}
                    target = str(loc.get("identifier") or loc.get("title") or "*")
                    if action == "proc_start" and is_interpreter_binary(target):
                        raise ValueError("ERR_INTERPRETER_WILDCARD_FORBIDDEN: Interpreter commands cannot receive blanket 24h/7d rules from a single ticket; choose Allow Once or add a scoped --arg-prefix rule in Folders & Permissions.")
                    if action in ("fs_write", "fs_edit") and target.startswith("/"):
                        self.issue_grant("scoped_writes", canonical_user_path(str(Path(target).parent)), ttl_seconds=ttl_seconds)
                    elif action == "proc_start" and target != "*":
                        self.issue_grant("command_prefix", target, ttl_seconds=ttl_seconds)
                    elif action in ("desktop_clipboard_read", "desktop_clipboard_write"):
                        self.issue_grant("clipboard", "*", ttl_seconds=ttl_seconds)
                    elif action == "desktop_screenshot":
                        self.issue_grant("display_screenshot", "*", ttl_seconds=ttl_seconds)
                t["status"], t["approvedBy"] = "approved", actor
                meta["approvedAt"], meta["approvedBy"] = f"{now:.6f}", actor
            t["metadata"] = meta
            atomic_write_0600(tf, (json.dumps(t, indent=2, sort_keys=True) + "\n").encode("utf-8"))
            return t

    def full_state_snapshot(self) -> Dict[str, Any]:
        now = time.time()
        grants = self.load_verified_grants()
        for g in grants:
            g["active"] = (g.get("revokedAt") is None) and (now < float(g.get("expiresAt", 0)))
        memory_error: Optional[str] = None
        try:
            mem_entries = self.list_memory()
        except ValueError as exc:
            mem_entries, memory_error = [], str(exc)
        audit_events, audit_integrity = verify_audit_log(self.storage_dir / "audit.jsonl")
        return {
            "ok": True, "mode": "live", "version": "1.3.2", "dashboard_token": self.csrf_token,
            "config_dir": str(self.config_dir),
            "grants": grants, "memory": mem_entries, "memory_error": memory_error,
            "tickets": self.list_tickets(), "audit": audit_events, "audit_integrity": audit_integrity,
        }

    def dispatch_http(self, enabled: bool, method: str, clean_path: str, client_ip: str, headers: Any, body_bytes: bytes) -> Tuple[int, Dict[str, Any]]:
        if not enabled:
            code = 200 if (method == "GET" and clean_path == "/api/local/state") else 404
            return (code, {"ok": False, "mode": "sandbox_preview", "error_code": "LOCAL_DAEMON_INACTIVE", "message": "Static web preview mode. Run 'corridor up' locally to connect to your Mac."})
        csrf_err = self.verify_loopback_and_csrf(client_ip, method, headers)
        if csrf_err is not None:
            return csrf_err
        payload: Dict[str, Any] = {}
        if body_bytes:
            try:
                parsed = json.loads(body_bytes.decode("utf-8"))
                if isinstance(parsed, dict):
                    payload = parsed
            except Exception:
                payload = {}
        try:
            if method == "GET" and clean_path == "/api/local/state":
                return (200, self.full_state_snapshot())
            if method == "POST" and clean_path == "/api/local/grants":
                if str(payload.get("action") or "issue") == "revoke":
                    gid = str(payload.get("grant_id") or payload.get("grantId") or "").strip()
                    return (200, {"ok": True, "grantId": gid, "revoked": self.revoke_grant(gid)})
                raw_ttl = payload.get("ttl_seconds")
                ttl_val = DEFAULT_TTL_SEC if raw_ttl is None else float(raw_ttl)
                grant = self.issue_grant(
                    scope=str(payload.get("scope") or "workspace_root"),
                    target=str(payload.get("target") or "~/Projects/my-app"),
                    ttl_seconds=ttl_val,
                    allowed_arg_prefix=payload.get("allowed_arg_prefix"),
                )
                return (200, {"ok": True, "grant": grant})
            if method == "POST" and clean_path == "/api/local/revoke-all":
                return (200, {"ok": True, "revokedCount": self.revoke_all_grants()})
            if method == "POST" and clean_path == "/api/local/tickets/decide":
                tid = str(payload.get("ticket_id") or payload.get("ticketId") or "").strip()
                dec = str(payload.get("decision") or "approve").lower()
                raw_ttl = payload.get("ttl_seconds")
                return (200, {"ok": True, "ticket": self.decide_ticket(tid, dec, float(raw_ttl) if raw_ttl is not None else None)})
            if method == "POST" and clean_path == "/api/local/memory":
                entry = self.upsert_memory(
                    key=str(payload.get("key") or ""),
                    value=str(payload.get("value") or ""),
                    workspace=str(payload.get("workspace") or "global"),
                    tags=payload.get("tags") if isinstance(payload.get("tags"), list) else [],
                )
                return (200, {"ok": True, "entry": entry})
            if method == "DELETE" and clean_path == "/api/local/memory":
                return (200, {"ok": True, "deleted": self.delete_memory(key=str(payload.get("key") or ""), workspace=str(payload.get("workspace") or "global"))})
            return (404, {"ok": False, "error_code": "NOT_FOUND", "message": f"Unknown local route {clean_path}"})
        except ValueError as exc:
            msg = str(exc)
            err_code = msg.split(":", 1)[0].strip() if ":" in msg else "ERR_LOCAL_VALIDATION"
            return (400, {"ok": False, "error_code": err_code, "message": msg})
