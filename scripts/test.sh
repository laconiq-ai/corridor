#!/usr/bin/env bash
# Local pure-Swift automated test suite for LaconIQ Corridor.
# Builds and runs laconiq-corridor-tests in an isolated temporary directory.
# Does not trigger CI or drive the live macOS GUI.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

SYS_TMP="$(python3 -c 'import tempfile; print(tempfile.gettempdir())')"
WORK_DIR="$(mktemp -d "${SYS_TMP%/}/laconiq-corridor-tests.XXXXXX")"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

unset LACONIQ_MCP_BROKER_CONTEXT
unset LACONIQ_ALLOW_KEYBOARD

SWIFT_BUILD_ARGS=()
if swift build --help 2>&1 | grep -q -- '--build-system'; then
  SWIFT_BUILD_ARGS+=(--build-system native)
fi
if [[ "${CORRIDOR_SWIFT_DISABLE_SANDBOX:-0}" == "1" ]] || [[ ! -w "${HOME}/Library/org.swift.swiftpm" ]]; then
  SWIFT_BUILD_ARGS+=(--disable-sandbox)
fi

cd "$REPO_ROOT"
swift build "${SWIFT_BUILD_ARGS[@]+"${SWIFT_BUILD_ARGS[@]}"}"
BIN_DIR="$(swift build "${SWIFT_BUILD_ARGS[@]+"${SWIFT_BUILD_ARGS[@]}"}" --show-bin-path)"
case "$BIN_DIR" in
  /*) ;;
  *) BIN_DIR="$REPO_ROOT/$BIN_DIR" ;;
esac

cd "$WORK_DIR"
TMPDIR="$WORK_DIR" "$BIN_DIR/laconiq-corridor-tests" "$@"
