# Paths

People read **LaconIQ Corridor**.

## Ticket directory

Each approval ticket is one JSON file. The directory pattern is:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the same pattern starts at `/tmp`.

`Sources/LaconiqCore/CorridorIdentity.swift` builds that storage root from `TMPDIR`, or from `/tmp`, and the directory name `laconiq-corridor-<uid>`. `Sources/LaconiqCore/Persistence/ApprovalStore.swift` adds the `approvals` directory and names each file `ticket-<ticketId>.json`. A ticket the store creates uses a UUID string as `<ticketId>`. The id is 1 to 64 characters and may contain only letters, digits, `-`, and `_`.

The `approvals` directory is mode `0700`, owned by the current user, and is a real directory. Each ticket file is mode `0600`.

## Install paths

[`scripts/install.sh`](../scripts/install.sh) copies the release binary to `~/.local/bin/laconiq-corridor` and symlinks `~/.local/bin/corridor` to it.

- `~/.local/bin/laconiq-corridor` is the copy of `.build/release/laconiq-corridor`, mode `0755`.
- `~/.local/bin/corridor` is a symlink whose target is the name `laconiq-corridor` in that same directory.

The script creates `~/.local/bin` when it is missing. [`scripts/uninstall.sh`](../scripts/uninstall.sh) removes only `~/.local/bin/laconiq-corridor` and `~/.local/bin/corridor`.
