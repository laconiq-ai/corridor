#!/usr/bin/env bash
# Local smoke check for the laconiq-corridor product.
# Builds the executable, checks its identity, walks the in-memory mock
# approval path, and checks ignore rules plus tree hygiene.
# Does not start CI, sign, notarize, or drive the GUI.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

fail() {
  printf 'smoke: %s\n' "$*" >&2
  exit 1
}

need() {
  command -v "$1" >/dev/null 2>&1 || fail "required command not found: $1"
}

need swift
need git
need python3

swift_sb_args=()
if swift build --help 2>&1 | grep -q -- '--build-system'; then
  swift_sb_args+=(--build-system native)
fi
if [ "${CORRIDOR_SWIFT_DISABLE_SANDBOX:-0}" = "1" ] || [ ! -w "${HOME}/Library/org.swift.swiftpm" ]; then
  swift_sb_args+=(--disable-sandbox)
fi

printf 'smoke: swift build --product laconiq-corridor\n'
swift build "${swift_sb_args[@]+"${swift_sb_args[@]}"}" --product laconiq-corridor

BIN_DIR="$(swift build "${swift_sb_args[@]+"${swift_sb_args[@]}"}" --product laconiq-corridor --show-bin-path)"
BIN="${BIN_DIR}/laconiq-corridor"
[ -x "$BIN" ] || fail "built binary is missing at ${BIN}"

SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/laconiq-corridor-smoke.XXXXXX")"
cleanup() {
  rm -rf "$SCRATCH"
}
trap cleanup EXIT

run_bin() {
  # Isolate ticket storage from the operator's TMPDIR. Drop broker env so
  # this check stays on the free local path.
  env \
    -u LACONIQ_MCP_BROKER_CONTEXT \
    -u LACONIQ_ALLOW_KEYBOARD \
    TMPDIR="$SCRATCH" \
    "$BIN" "$@"
}

printf 'smoke: identity\n'
run_bin version >"${SCRATCH}/version.json" 2>"${SCRATCH}/version.err"
python3 - "$SCRATCH/version.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
data = doc.get("data") or {}
problems = []
if doc.get("ok") is not True or doc.get("command") != "version":
    problems.append("version command did not return an ok envelope")
expect = {
    "package": "laconiq-corridor",
    "name": "LaconIQ Corridor",
    "command": "corridor",
    "version": "1.3.2",
    "app_id": "com.laconiq.corridor",
    "page": "https://corridor.laconiq.ai",
}
for key, value in expect.items():
    if data.get(key) != value:
        problems.append(f"{key}={data.get(key)!r} want {value!r}")
if problems:
    sys.stderr.write("smoke: binary identity mismatch\n")
    for item in problems:
        sys.stderr.write(f"  {item}\n")
    sys.exit(1)
print("smoke: binary answers as laconiq-corridor 1.3.2")
PY

printf 'smoke: mock approval\n'
set +e
run_bin --help >"${SCRATCH}/help.out" 2>"${SCRATCH}/help.err"
help_code=$?
set -e
if [ "$help_code" -ne 0 ]; then
  fail "help exited ${help_code}"
fi
if ! grep -q -- '--mock' "${SCRATCH}/help.out" "${SCRATCH}/help.err"; then
  printf 'smoke: no --mock flag in help; mock approval path skipped\n'
else
  run_bin --mock --session smoke list-apps >"${SCRATCH}/apps.json" 2>"${SCRATCH}/apps.err"
  python3 - "$SCRATCH/apps.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
apps = ((doc.get("data") or {}).get("apps")) or []
names = sorted(app.get("name") for app in apps)
bundles = [app.get("bundleId") or "" for app in apps]
if names != ["MockEditor", "MockSettings", "MockTerminal"]:
    sys.stderr.write(f"smoke: mock list-apps returned {names}\n")
    sys.exit(1)
if any(not bundle.startswith("com.laconiq.mock.") for bundle in bundles):
    sys.stderr.write(f"smoke: mock list-apps included a non-mock bundle: {bundles}\n")
    sys.exit(1)
print("smoke: --mock listed only in-memory apps")
PY

  run_bin --mock --session smoke snapshot --app MockEditor >"${SCRATCH}/snap.json" 2>"${SCRATCH}/snap.err"
  python3 - "$SCRATCH/snap.json" "${SCRATCH}/ref" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
tree = ((doc.get("data") or {}).get("tree"))
found = None

def walk(node):
    global found
    if not isinstance(node, dict) or found:
        return
    if node.get("role") == "AXButton" and node.get("title") == "Save" and node.get("ref_id"):
        found = node["ref_id"]
        return
    for child in node.get("children") or []:
        walk(child)

walk(tree)
if not found:
    sys.stderr.write("smoke: mock snapshot has no Save button ref\n")
    sys.exit(1)
open(sys.argv[2], "w").write(found)
print(f"smoke: mock snapshot ref {found}")
PY
  REF="$(cat "${SCRATCH}/ref")"

  set +e
  run_bin --mock --session smoke click "$REF" >"${SCRATCH}/click.json" 2>"${SCRATCH}/click.err"
  click_code=$?
  set -e
  if [ "$click_code" -ne 5 ]; then
    printf 'smoke: mock click stdout:\n' >&2
    cat "${SCRATCH}/click.json" >&2 || true
    printf 'smoke: mock click stderr:\n' >&2
    cat "${SCRATCH}/click.err" >&2 || true
    fail "mock click exited ${click_code}, want 5 (approval required)"
  fi
  python3 - "$SCRATCH/click.json" "${SCRATCH}/ticket" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
ticket = doc.get("ticketId") or doc.get("ticket_id") or ""
if doc.get("status") != "approval_required" or doc.get("action") != "click" or not ticket:
    sys.stderr.write("smoke: mock click did not return a click approval ticket\n")
    sys.stderr.write(json.dumps(doc, indent=2) + "\n")
    sys.exit(1)
open(sys.argv[2], "w").write(ticket)
print(f"smoke: mock click paused for ticket {ticket}")
PY
  TICKET="$(cat "${SCRATCH}/ticket")"

  run_bin --mock --session smoke approve "$TICKET" >"${SCRATCH}/approve.json" 2>"${SCRATCH}/approve.err"
  python3 - "$SCRATCH/approve.json" "$TICKET" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
data = doc.get("data") or {}
if doc.get("ok") is not True or data.get("ticketId") != sys.argv[2] or data.get("status") != "approved":
    sys.stderr.write("smoke: mock approve did not mark the ticket approved\n")
    sys.stderr.write(json.dumps(doc, indent=2) + "\n")
    sys.exit(1)
print("smoke: mock ticket approved by the operator command")
PY

  run_bin --mock --session smoke click "$REF" --approval-ticket "$TICKET" \
    >"${SCRATCH}/replay.json" 2>"${SCRATCH}/replay.err"
  python3 - "$SCRATCH/replay.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
if doc.get("ok") is not True or doc.get("command") != "click":
    sys.stderr.write("smoke: approved mock click did not complete\n")
    sys.stderr.write(json.dumps(doc, indent=2) + "\n")
    sys.exit(1)
if doc.get("status") == "approval_required":
    sys.stderr.write("smoke: approved mock click asked for another ticket\n")
    sys.exit(1)
print("smoke: approved mock click completed without the GUI")
PY
fi

printf 'smoke: gitignore\n'
expect_ignored() {
  local path="$1"
  local line
  line="$(git -c core.excludesFile=/dev/null check-ignore -v --no-index -- "$path" || true)"
  case "$line" in
    .gitignore:*)
      printf 'smoke: ignored %s\n' "$path"
      ;;
    "")
      fail "gitignore does not ignore ${path}"
      ;;
    *)
      fail "${path} is ignored by ${line}, not this repo's .gitignore"
      ;;
  esac
}

expect_visible() {
  local path="$1"
  local line
  line="$(git -c core.excludesFile=/dev/null check-ignore -v --no-index -- "$path" || true)"
  if [ -n "$line" ]; then
    fail "${path} should stay visible, ignored by ${line}"
  fi
}

# Probe a path inside .build that is not the debug symlink. Git refuses
# a pathspec that walks past that link, even when the ignore rule matches.
expect_ignored ".build/smoke-probe"
expect_ignored ".swiftpm/config"
expect_ignored "Package.resolved"
expect_ignored "DerivedData/Build/Products/Debug/laconiq-corridor"
expect_ignored ".DS_Store"
expect_ignored "Sources/.DS_Store"
expect_ignored "bin/laconiq-corridor"
expect_ignored "laconiq-corridor"
expect_ignored "corridor"
expect_ignored "dist/laconiq-corridor-1.3.2-macos-universal.tar.gz"
expect_ignored ".env"
expect_ignored ".env.local"
expect_ignored "secrets.json"
expect_ignored "credentials.json"
expect_ignored "keys/secret.pem"
expect_ignored "keys/AuthKey.p8"
expect_ignored "keys/cert.p12"
expect_ignored "keys/private.key"
expect_ignored "id_rsa"
expect_ignored "id_ed25519"
expect_ignored "profile.mobileprovision"
expect_ignored "profile.provisionprofile"
expect_ignored "machine.local"
expect_ignored "token.secret"

expect_visible "Package.swift"
expect_visible "LICENSE"
expect_visible "NOTICE"
expect_visible "README.md"
expect_visible "Sources/laconiq-corridor/main.swift"
expect_visible "scripts/smoke.sh"
expect_visible "assets/corridor-icon-dark.svg"

printf 'smoke: tree hygiene\n'
python3 - "$ROOT" <<'PY'
import os, subprocess, sys

root = sys.argv[1]

def listed(args):
    proc = subprocess.run(
        ["git", *args, "-z"],
        cwd=root,
        check=True,
        stdout=subprocess.PIPE,
    )
    return proc.stdout.split(b"\0")

paths = []
seen = set()
for item in listed(["ls-files"]) + listed(["ls-files", "--others", "--exclude-standard"]):
    if not item:
        continue
    rel = item.decode()
    if rel not in seen:
        seen.add(rel)
        paths.append(rel)

# Basenames of Spaces-only internal docs that stay out of this tree.
forbidden_names = {
    "SPACES_INTEGRATION_CONTRACT.md",
    "LaconIQ_Desktop_Actual_Workflow_Team_Guide.md",
    "laconic_spaces_mandate.md",
    "LACONIQ_WORKING_RULES.md",
    "WAKE_REFERENCE.md",
    "laconiq_desktop_automation_plan.md",
    "manual_testing_plan_laconiq_desktop.md",
    "laconiq_desktop_perplexity_research_and_upgrades.md",
}
forbidden_dirs = {"laconiq_docs", "laconiq_agents", "laconiq-spaces"}
# Phrases that belong to those internal docs, not to the product sources.
markers = (
    "SPACES_INTEGRATION_CONTRACT",
    "laconic_spaces_mandate",
    "Actual_Workflow_Team_Guide",
    "SPACES_ACCESS_REQUIRED",
)
# Build private-path needles without storing them as one literal.
users = "/" + "Users" + "/"
home = "/" + "home" + "/"
folders = "/" + "private" + "/" + "var" + "/" + "folders" + "/"
win = "\\" + "Users" + "\\"
needles = (users, home, folders, win)

problems = []
for rel in paths:
    parts = rel.split("/")
    base = parts[-1]
    if base in forbidden_names or base.startswith("teamwork_prompt_"):
        problems.append(f"Spaces-only internal doc present: {rel}")
    if any(part in forbidden_dirs for part in parts):
        problems.append(f"internal tree present: {rel}")
    full = os.path.join(root, rel)
    if not os.path.isfile(full):
        continue
    try:
        text = open(full, "r", encoding="utf-8", errors="replace").read()
    except OSError as err:
        problems.append(f"unreadable {rel}: {err}")
        continue
    for needle in needles:
        if needle in text:
            problems.append(f"private machine path in {rel}")
            break
    if rel != "scripts/smoke.sh":
        for marker in markers:
            if marker in text:
                problems.append(f"Spaces-only internal marker {marker} in {rel}")

if problems:
    sys.stderr.write("smoke: tree hygiene failed\n")
    for item in problems:
        sys.stderr.write(f"  {item}\n")
    sys.exit(1)
print(f"smoke: {len(paths)} files have no private machine paths or Spaces-only internal docs")
PY

printf 'smoke: ok\n'
