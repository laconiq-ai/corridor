#!/bin/sh
# Install LaconIQ Corridor.
# Copy the release binary to ~/.local/bin/laconiq-corridor and symlink
# ~/.local/bin/corridor at that file. Leave every other binary in place,
# including ~/.local/bin/laconiq-desktop.

set -eu

script_dir=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
repo_root=$(CDPATH= cd -- "$script_dir/.." && pwd)
release_bin="$repo_root/.build/release/laconiq-corridor"
dest_dir="$HOME/.local/bin"
dest_bin="$dest_dir/laconiq-corridor"
dest_link="$dest_dir/corridor"

if [ ! -x "$release_bin" ]; then
  if swift build --help 2>&1 | grep -q -- '--build-system'; then
    swift build --build-system native -c release --package-path "$repo_root"
  else
    swift build -c release --package-path "$repo_root"
  fi
fi

if [ ! -f "$release_bin" ]; then
  echo "install: release binary not found at $release_bin" >&2
  exit 1
fi

mkdir -p "$dest_dir"
install -m 755 "$release_bin" "$dest_bin"
ln -sfn laconiq-corridor "$dest_link"

printf '%s\n' "$dest_bin"
printf '%s\n' "$dest_link"
