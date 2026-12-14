#!/usr/bin/env bash
# Check the committed mock fixtures under Fixtures/mock.
# Reads the git-tracked JSON, recomputes approval digests from each ticket,
# and checks the mock world against the index. Does not build corridor,
# launch a session, or drive the GUI.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

fail() {
  printf 'fixture-check: %s\n' "$*" >&2
  exit 1
}

need() {
  command -v "$1" >/dev/null 2>&1 || fail "required command not found: $1"
}

need git
need python3

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "not a git worktree"
git cat-file -e HEAD:Fixtures/mock/index.json 2>/dev/null || fail "committed Fixtures/mock/index.json is missing"

dirty="$(git status --porcelain --untracked-files=all -- Fixtures/mock)"
if [ -n "$dirty" ]; then
  printf 'fixture-check: Fixtures/mock has uncommitted changes\n' >&2
  printf '%s\n' "$dirty" >&2
  exit 1
fi

printf 'fixture-check: committed Fixtures/mock\n'
python3 - "$ROOT" <<'PY'
import hashlib, subprocess, sys, time
from datetime import datetime, timezone

root = sys.argv[1]
problems = []

def git_bytes(rel):
    proc = subprocess.run(
        ["git", "show", f"HEAD:{rel}"],
        cwd=root,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if proc.returncode != 0:
        err = proc.stderr.decode("utf-8", "replace").strip()
        problems.append(f"cannot read committed {rel}: {err or 'git show failed'}")
        return None
    return proc.stdout

def tracked_paths():
    proc = subprocess.run(
        ["git", "-c", "core.quotepath=false", "ls-files", "-z", "--", "Fixtures/mock"],
        cwd=root,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if proc.returncode != 0:
        problems.append("git ls-files Fixtures/mock failed")
        return []
    return [item.decode() for item in proc.stdout.split(b"\0") if item]

def sha256(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()

def djb2(title):
    value = 5381
    for byte in title.encode("utf-8"):
        value = ((value << 5) + value + byte) & 0xFFFFFFFFFFFFFFFF
    return f"{value:016x}"

def arguments_digest(args):
    if not args:
        return ""
    canonical = "&".join(f"{key}={args[key]}" for key in sorted(args))
    return sha256(canonical)

def target_digest(locator):
    indices = locator.get("pathIndices") or []
    path = "/".join(str(int(index)) for index in indices)
    canonical = "|".join([
        locator.get("bundleId") or "",
        locator.get("windowId") or "",
        path,
        locator.get("role") or "",
        locator.get("subrole") or "",
        locator.get("identifier") or "",
        locator.get("titleHash") or "",
    ])
    return sha256(canonical)

def utc_stamp(iso):
    if not isinstance(iso, str):
        return None
    try:
        parsed = datetime.strptime(iso, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError:
        return None
    return int(parsed.timestamp())

def load_json(rel):
    blob = git_bytes(rel)
    if blob is None:
        return None
    try:
        text = blob.decode("utf-8")
    except UnicodeDecodeError:
        problems.append(f"{rel} is not utf-8")
        return None
    # Build the path needles here so this script does not store them whole.
    users = "/" + "Users" + "/"
    home = "/" + "home" + "/"
    folders = "/" + "private" + "/" + "var" + "/" + "folders" + "/"
    win = "\\" + "Users" + "\\"
    for needle in (users, home, folders, win):
        if needle in text:
            problems.append(f"private machine path in {rel}")
            break
    try:
        import json
        doc = json.loads(text)
    except json.JSONDecodeError as err:
        problems.append(f"{rel} is not JSON: {err}")
        return None
    if not isinstance(doc, dict):
        problems.append(f"{rel} must be a JSON object")
        return None
    return doc

def inside_mock(path):
    if not isinstance(path, str) or not path or path.startswith("/") or path.startswith("\\"):
        return False
    parts = path.split("/")
    return ".." not in parts and "." not in parts and "" not in parts

def mock_piece(label, prefix):
    if not isinstance(label, str) or not label.startswith(prefix):
        return None
    piece = label[len(prefix):]
    if not piece or not piece.replace("-", "").isalnum():
        return None
    return piece.lower()

def count_nodes(node):
    total = 1
    children = node.get("children") or []
    if not isinstance(children, list):
        return None
    for child in children:
        if not isinstance(child, dict):
            return None
        nested = count_nodes(child)
        if nested is None:
            return None
        total += nested
    return total

def node_at(node, indices):
    current = node
    for index in indices:
        children = current.get("children") or []
        if not isinstance(children, list) or index < 0 or index >= len(children):
            return None
        current = children[index]
        if not isinstance(current, dict):
            return None
    return current

def collect_refs(node, found):
    ref = node.get("ref_id")
    if isinstance(ref, str):
        found.append(ref)
    for child in node.get("children") or []:
        if isinstance(child, dict):
            collect_refs(child, found)

prefix = "Fixtures/mock/"
tracked = tracked_paths()
tracked_set = set(tracked)
if len(tracked) != len(tracked_set):
    problems.append("Fixtures/mock lists a path more than once")

index_path = prefix + "index.json"
index = load_json(index_path)
if index is None:
    if problems:
        sys.stderr.write("fixture-check: failed\n")
        for item in problems:
            sys.stderr.write(f"  {item}\n")
    sys.exit(1)

required_index = (
    "approvals", "createdAt", "createdAtIso", "driver", "flag", "gui",
    "liveExpiresAt", "readBy", "refusal", "sessions", "world",
)
for key in required_index:
    if key not in index:
        problems.append(f"index missing {key}")

if index.get("driver") != "MockAccessibilityDriver":
    problems.append(f"driver={index.get('driver')!r} want MockAccessibilityDriver")
if index.get("flag") != "--mock":
    problems.append(f"flag={index.get('flag')!r} want --mock")
if index.get("gui") is not False:
    problems.append("index gui must be false")
read_by = index.get("readBy")
if not isinstance(read_by, str) or "--mock" not in read_by or "ticket" not in read_by.lower():
    problems.append("index readBy must describe corridor --mock ticket loading")

created_at = index.get("createdAt")
live_expires = index.get("liveExpiresAt")
now = time.time()
created_iso = index.get("createdAtIso")
if not isinstance(created_at, int) or isinstance(created_at, bool):
    problems.append("index createdAt must be an integer unix time")
    created_at = None
# The committed index repeats one unix time and one ISO label on every ticket.
# Those two fields are checked as a pair; the label is not re-derived.
if utc_stamp(created_iso) is None:
    problems.append("index createdAtIso must be a UTC timestamp")
    created_iso = None
if not isinstance(live_expires, int) or isinstance(live_expires, bool):
    problems.append("index liveExpiresAt must be an integer unix time")
    live_expires = None
elif created_at is not None and live_expires <= created_at:
    problems.append("index liveExpiresAt must be after createdAt")
elif live_expires <= now:
    problems.append("index liveExpiresAt is already in the past")

sessions = index.get("sessions")
if not isinstance(sessions, dict) or not sessions:
    problems.append("index sessions must be an object")
    sessions = {}
else:
    for key, value in sessions.items():
        if mock_piece(key, "mock-") is None or not isinstance(value, str) or not value:
            problems.append(f"index session {key!r} is not a mock session note")

approvals = index.get("approvals")
world = index.get("world")
refusal_rel = index.get("refusal")
if not isinstance(approvals, list) or not approvals:
    problems.append("index approvals must be a non-empty list")
    approvals = []
if not isinstance(world, list) or not world:
    problems.append("index world must be a non-empty list")
    world = []
if not isinstance(refusal_rel, str):
    problems.append("index refusal must be a relative path")
    refusal_rel = ""

expected = {index_path}
for entry in approvals:
    if isinstance(entry, dict) and isinstance(entry.get("file"), str):
        expected.add(prefix + entry["file"])
for rel in world:
    if isinstance(rel, str):
        expected.add(prefix + rel)
if refusal_rel:
    expected.add(prefix + refusal_rel)

if tracked_set != expected:
    missing = sorted(expected - tracked_set)
    extra = sorted(tracked_set - expected)
    for rel in missing:
        problems.append(f"index names {rel}, which is not committed")
    for rel in extra:
        problems.append(f"committed {rel} is not named by the index")

seen_ids = set()
seen_files = set()
actions = set()
statuses = set()
expired_reads = 0
apps_from_tickets = set()

world_docs = {}
for rel in world:
    if not inside_mock(rel):
        problems.append(f"world path escapes Fixtures/mock: {rel!r}")
        continue
    world_docs[rel] = load_json(prefix + rel)

apps = {}
windows = []
snapshots = {}
world_commands = []
for rel, doc in world_docs.items():
    if doc is None:
        continue
    command = doc.get("command")
    world_commands.append(command)
    if doc.get("ok") is not True:
        problems.append(f"{rel} ok must be true")
        continue
    data = doc.get("data")
    if not isinstance(data, dict):
        problems.append(f"{rel} is missing data")
        continue
    if command == "list-apps":
        for app in data.get("apps") or []:
            if not isinstance(app, dict):
                problems.append(f"{rel} has a non-object app")
                continue
            name = app.get("name")
            bundle = app.get("bundleId")
            pid = app.get("pid")
            piece = mock_piece(name, "Mock")
            bundle_piece = mock_piece(bundle, "com.laconiq.mock.")
            if piece is None or piece != bundle_piece:
                problems.append(f"{rel} app {name!r} is not a com.laconiq.mock bundle")
                continue
            if not isinstance(pid, int) or isinstance(pid, bool) or pid <= 0:
                problems.append(f"{rel} app {name} has no pid")
                continue
            if name in apps:
                problems.append(f"{rel} lists {name} more than once")
            apps[name] = {"bundle": bundle, "pid": pid, "key": piece}
    elif command == "list-windows":
        for window in data.get("windows") or []:
            if not isinstance(window, dict):
                problems.append(f"{rel} has a non-object window")
                continue
            title = window.get("title")
            if not isinstance(window.get("id"), str) or not window["id"]:
                problems.append(f"{rel} window is missing an id")
                continue
            if not isinstance(window.get("appName"), str) or not isinstance(title, str) or not title:
                problems.append(f"{rel} window {window.get('id')} is missing an app or title")
                continue
            if not isinstance(window.get("pid"), int) or isinstance(window.get("pid"), bool):
                problems.append(f"{rel} window {window['id']} is missing a pid")
                continue
            windows.append(window)
    elif command == "snapshot":
        app_name = data.get("app")
        tree = data.get("tree")
        if not isinstance(app_name, str) or not isinstance(tree, dict):
            problems.append(f"{rel} snapshot is missing an app tree")
            continue
        if app_name in snapshots:
            problems.append(f"more than one snapshot for {app_name}")
        snapshots[app_name] = {"file": rel, "doc": doc, "tree": tree}
    else:
        problems.append(f"{rel} command={command!r} is not list-apps, list-windows, or snapshot")

if world_commands.count("list-apps") != 1 or world_commands.count("list-windows") != 1:
    problems.append("world must contain one list-apps file and one list-windows file")

if set(snapshots) != set(apps):
    problems.append(
        f"snapshots {sorted(snapshots)} do not match list-apps {sorted(apps)}"
    )

window_apps = {}
for window in windows:
    window_apps.setdefault(window["appName"], []).append(window)
if set(window_apps) != set(apps):
    problems.append(
        f"windows {sorted(window_apps)} do not match list-apps {sorted(apps)}"
    )
for name, info in apps.items():
    for window in window_apps.get(name, []):
        if window["pid"] != info["pid"]:
            problems.append(f"window {window['id']} pid does not match {name}")

for name, snap in snapshots.items():
    info = apps.get(name)
    data = snap["doc"]["data"]
    tree = snap["tree"]
    if info is None:
        continue
    if data.get("pid") != info["pid"]:
        problems.append(f"{snap['file']} pid does not match {name}")
    if data.get("snapshot_id") != "s1":
        problems.append(f"{snap['file']} snapshot_id must be s1")
    counted = count_nodes(tree)
    if counted is None:
        problems.append(f"{snap['file']} tree is not a node")
    elif data.get("element_count") != counted:
        problems.append(
            f"{snap['file']} element_count={data.get('element_count')} want {counted}"
        )
    refs = []
    collect_refs(tree, refs)
    if len(refs) != len(set(refs)):
        problems.append(f"{snap['file']} repeats a ref_id")
    for ref in refs:
        if not ref.startswith("@s1:"):
            problems.append(f"{snap['file']} ref {ref} is outside snapshot s1")

def argument_map(ticket):
    action = ticket.get("action")
    meta = ticket.get("metadata") if isinstance(ticket.get("metadata"), dict) else {}
    ref = ticket.get("refId")
    if action == "click":
        return {"refId": ref, "headed": meta.get("headed")}
    if action == "set-value":
        return {"refId": ref, "value": meta.get("value")}
    if action == "focus":
        return {"refId": ref}
    if action == "type":
        return {
            "refId": ref,
            "text": meta.get("text"),
            "clearExisting": meta.get("clearExisting"),
        }
    if action == "press":
        return {
            "combo": meta.get("combo"),
            "app": meta.get("app"),
            "windowId": meta.get("windowId"),
        }
    return None

for entry in approvals:
    if not isinstance(entry, dict):
        problems.append("approval index entry is not an object")
        continue
    ticket_id = entry.get("ticketId")
    rel = entry.get("file")
    where = rel if isinstance(rel, str) else ticket_id
    if not isinstance(ticket_id, str) or not ticket_id:
        problems.append("approval entry is missing ticketId")
        continue
    if ticket_id in seen_ids:
        problems.append(f"duplicate ticket {ticket_id}")
    seen_ids.add(ticket_id)
    if not inside_mock(rel) or rel != f"approvals/ticket-{ticket_id}.json":
        problems.append(f"{ticket_id} file must be approvals/ticket-{ticket_id}.json")
        continue
    if rel in seen_files:
        problems.append(f"duplicate approval file {rel}")
    seen_files.add(rel)
    allowed = set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
    if len(ticket_id) > 64 or any(ch not in allowed for ch in ticket_id):
        problems.append(f"{ticket_id} is not a safe ticket id")

    ticket = load_json(prefix + rel)
    if ticket is None:
        continue
    locator = ticket.get("locator")
    meta = ticket.get("metadata")
    if not isinstance(locator, dict) or not isinstance(meta, dict):
        problems.append(f"{rel} is missing locator or metadata")
        continue

    action = ticket.get("action")
    actions.add(action)
    status = ticket.get("status")
    statuses.add(status)
    if entry.get("action") != action or entry.get("storedStatus") != status:
        problems.append(f"{rel} action or status does not match the index")
    if entry.get("ticketId") != ticket.get("ticketId"):
        problems.append(f"{rel} ticketId does not match the index")
    for field in ("argumentsDigest", "targetDigest", "refId", "expiresAt"):
        if entry.get(field) != ticket.get(field):
            problems.append(f"{rel} {field} does not match the index")
    if entry.get("role") != locator.get("role") or entry.get("elementId") != locator.get("identifier"):
        problems.append(f"{rel} role or element id does not match the locator")
    if entry.get("windowId") != locator.get("windowId") or entry.get("refId") != locator.get("refId"):
        problems.append(f"{rel} window or ref does not match the locator")
    if ticket.get("refId") != locator.get("refId"):
        problems.append(f"{rel} ticket refId does not match the locator")

    app_name = entry.get("app")
    session_id = ticket.get("sessionId")
    apps_from_tickets.add(app_name)
    info = apps.get(app_name)
    app_key = mock_piece(app_name, "Mock")
    session_key = mock_piece(session_id, "mock-")
    if info is None or app_key is None or app_key != session_key or app_key != info["key"]:
        problems.append(f"{rel} app {app_name!r} session {session_id!r} is not in the mock world")
        info = None
    elif entry.get("sessionId") != session_id or session_id not in sessions:
        problems.append(f"{rel} session is not in the index")
    if meta.get("sessionId") != session_id:
        problems.append(f"{rel} metadata session does not match the ticket")
    if meta.get("createdPid") != "0":
        problems.append(f"{rel} createdPid must be 0 for a committed fixture")
    if created_at is not None and (
        ticket.get("createdAt") != created_at or locator.get("createdAt") != created_at
    ):
        problems.append(f"{rel} createdAt does not match the index clock")
    if created_iso is not None and meta.get("createdAtIso") != created_iso:
        problems.append(f"{rel} createdAtIso does not match the index clock")
    if locator.get("expiresAt") != ticket.get("expiresAt"):
        problems.append(f"{rel} locator expiry does not match the ticket")

    bundle = locator.get("bundleId")
    pid = locator.get("targetPid")
    window_id = locator.get("windowId")
    if info is not None:
        if bundle != info["bundle"] or pid != info["pid"]:
            problems.append(f"{rel} bundle or pid does not match list-apps")
        matched_windows = [
            window for window in windows
            if window["id"] == window_id and window["pid"] == info["pid"]
        ]
        if not matched_windows:
            problems.append(f"{rel} window {window_id} is not in list-windows")
        if not isinstance(locator.get("processStartTime"), int) or isinstance(locator.get("processStartTime"), bool):
            problems.append(f"{rel} processStartTime must be an integer")
        elif created_at is not None and not (0 < locator["processStartTime"] < created_at):
            problems.append(f"{rel} processStartTime is not before the fixture clock")
    if window_id and locator.get("rootKind") != "window":
        problems.append(f"{rel} rootKind must be window when a window id is set")

    digest_re = entry.get("targetDigest")
    if not isinstance(digest_re, str) or len(digest_re) != 64 or any(ch not in "0123456789abcdef" for ch in digest_re):
        problems.append(f"{rel} targetDigest is not lowercase sha256")
    elif target_digest(locator) != digest_re:
        problems.append(f"{rel} targetDigest does not match the locator")
    args_re = entry.get("argumentsDigest")
    if not isinstance(args_re, str) or len(args_re) != 64 or any(ch not in "0123456789abcdef" for ch in args_re):
        problems.append(f"{rel} argumentsDigest is not lowercase sha256")

    args = argument_map(ticket)
    if args is None or any(value is None or not isinstance(value, str) for value in args.values()):
        problems.append(f"{rel} action {action!r} is missing its argument fields")
    elif arguments_digest(args) != ticket.get("argumentsDigest"):
        problems.append(f"{rel} argumentsDigest does not match the stored arguments")

    expires_at = ticket.get("expiresAt")
    expired = isinstance(expires_at, int) and not isinstance(expires_at, bool) and expires_at < now
    if expired:
        expired_reads += 1
        if entry.get("readsAs") != "expired" or status != "pending":
            problems.append(f"{rel} is past expiry and must stay pending with readsAs expired")
        if live_expires is not None and not (created_at is not None and created_at < expires_at < live_expires):
            problems.append(f"{rel} expired ticket must sit between createdAt and liveExpiresAt")
    else:
        if "readsAs" in entry:
            problems.append(f"{rel} is still live and must not set readsAs")
        if live_expires is not None and expires_at != live_expires:
            problems.append(f"{rel} live expiry does not match liveExpiresAt")
        if status == "approved":
            approved_by = ticket.get("approvedBy")
            if not isinstance(approved_by, str) or not approved_by:
                problems.append(f"{rel} approved ticket has no approvedBy")
            elif meta.get("approvedBy") != approved_by or not meta.get("approvedAt"):
                problems.append(f"{rel} approval metadata does not match approvedBy")
            if ticket.get("rejectedBy") or ticket.get("rejectionReason"):
                problems.append(f"{rel} approved ticket also carries a rejection")
        elif status == "rejected":
            rejected_by = ticket.get("rejectedBy")
            reason = ticket.get("rejectionReason")
            if not isinstance(rejected_by, str) or not rejected_by or not isinstance(reason, str) or not reason:
                problems.append(f"{rel} rejected ticket is missing who rejected it or why")
            elif meta.get("rejectedBy") != rejected_by or meta.get("rejectionReason") != reason or not meta.get("rejectedAt"):
                problems.append(f"{rel} rejection metadata does not match the ticket")
            if ticket.get("approvedBy"):
                problems.append(f"{rel} rejected ticket also carries an approval")
        elif status == "pending":
            if ticket.get("approvedBy") or ticket.get("rejectedBy") or ticket.get("rejectionReason"):
                problems.append(f"{rel} pending ticket carries a decision")
        else:
            problems.append(f"{rel} status {status!r} is not pending, approved, or rejected")

    if action == "click" and meta.get("headed") != "false":
        problems.append(f"{rel} click must record headed false")
    if meta.get("headed") not in (None, "false"):
        problems.append(f"{rel} headed must be false")
    if "refId" in meta and meta.get("refId") != ticket.get("refId"):
        problems.append(f"{rel} metadata refId does not match the ticket")

    if action == "press":
        if locator.get("pathIndices") != [] or locator.get("role") != "AXApplication":
            problems.append(f"{rel} press locator must be an application with an empty path")
        if info is not None and ticket.get("refId") != f"@press:{info['pid']}":
            problems.append(f"{rel} press ref must be @press:<pid>")
        if locator.get("identifier") != entry.get("elementId") or meta.get("combo") != entry.get("elementId"):
            problems.append(f"{rel} press element id must be the key combo")
        if info is not None and locator.get("titleHash") != sha256(app_name):
            problems.append(f"{rel} press titleHash must be the app name digest")
        if meta.get("app") != app_name or meta.get("windowId") != window_id:
            problems.append(f"{rel} press metadata app or window does not match the index")
    elif info is not None and isinstance(app_name, str):
        snap = snapshots.get(app_name)
        indices = locator.get("pathIndices")
        if snap is None or not isinstance(indices, list) or any(not isinstance(i, int) or isinstance(i, bool) for i in indices):
            problems.append(f"{rel} pathIndices must walk the snapshot")
        else:
            node = node_at(snap["tree"], indices)
            if node is None:
                problems.append(f"{rel} path does not land on a snapshot node")
            else:
                if node.get("ref_id") != ticket.get("refId") or node.get("identifier") != entry.get("elementId"):
                    problems.append(f"{rel} snapshot node does not match the ticket ref")
                if node.get("role") != locator.get("role"):
                    problems.append(f"{rel} snapshot role does not match the locator")
                node_sub = node.get("subrole")
                loc_sub = locator.get("subrole")
                if loc_sub != node_sub and not (loc_sub in (None, "") and node_sub in (None, "")):
                    problems.append(f"{rel} snapshot subrole does not match the locator")
                title = node.get("title")
                if not isinstance(title, str) or locator.get("titleHash") != djb2(title):
                    problems.append(f"{rel} titleHash does not match the snapshot title")
                secure = locator.get("isSecure") is True or loc_sub == "AXSecureTextField"
                if secure:
                    if locator.get("isSecure") is not True or node_sub != "AXSecureTextField":
                        problems.append(f"{rel} secure field must set isSecure and AXSecureTextField")
                    if node.get("value") != "[PROTECTED_SECURE_FIELD]":
                        problems.append(f"{rel} secure field value must stay masked in the snapshot")
                    if meta.get("value") and meta.get("value") == node.get("value"):
                        problems.append(f"{rel} secure argument is visible in the snapshot")

needed_actions = {"click", "set-value", "focus", "type", "press"}
if not needed_actions <= actions:
    problems.append(f"missing actions {sorted(needed_actions - actions)}")
if not {"pending", "approved", "rejected"} <= statuses:
    problems.append("fixtures must include pending, approved, and rejected tickets")
if expired_reads != 1:
    problems.append(f"want exactly one ticket that reads as expired, found {expired_reads}")
if set(apps_from_tickets) != set(apps):
    problems.append("every mock app must have a ticket, and every ticket app must be mock")

if not inside_mock(refusal_rel):
    problems.append("refusal path escapes Fixtures/mock")
else:
    refusal = load_json(prefix + refusal_rel)
    if refusal is not None:
        message = refusal.get("message") if isinstance(refusal.get("message"), str) else ""
        error = refusal.get("error") if isinstance(refusal.get("error"), str) else ""
        if refusal.get("ok") is not False:
            problems.append("refusal ok must be false")
        if refusal.get("code") != "DESTRUCTIVE_SHORTCUT_BLOCKED" or refusal.get("error_code") != "DESTRUCTIVE_SHORTCUT_BLOCKED":
            problems.append("refusal must use DESTRUCTIVE_SHORTCUT_BLOCKED")
        if refusal.get("exit_code") != 1 or refusal.get("exitCode") != 1:
            problems.append("refusal exit code must be 1")
        if "cmd+q" not in message or message != error:
            problems.append("refusal must block cmd+q in both message and error")

if problems:
    sys.stderr.write("fixture-check: failed\n")
    for item in problems:
        sys.stderr.write(f"  {item}\n")
    sys.exit(1)

print(f"fixture-check: {len(tracked)} committed files")
print(f"fixture-check: {len(approvals)} approval tickets")
print("fixture-check: world matches the mock apps")
print("fixture-check: refusal stays blocked")
PY

printf 'fixture-check: ok\n'
