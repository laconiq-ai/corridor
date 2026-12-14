#!/bin/sh
# Remove only the LaconIQ Corridor install paths:
# ~/.local/bin/laconiq-corridor and ~/.local/bin/corridor.
# Do not remove any other binary, including ~/.local/bin/laconiq-desktop.

set -eu

dest_dir="$HOME/.local/bin"
dest_bin="$dest_dir/laconiq-corridor"
dest_link="$dest_dir/corridor"

rm -f -- "$dest_bin" "$dest_link"
