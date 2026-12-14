# Snapshot diff

LaconIQ Corridor compares the previous accessibility snapshot of a process id with a new snapshot of that same process id. The result is the elements that were added, removed, or modified.

`desktop_diff_snapshots` is the tool. Its registry text says it captures a snapshot and compares it with the previous snapshot of that app in this process. The previous snapshot is the one stored for the resolved process id. The terminal command is `corridor diff`.

## The process that remembers

The memory is the `DesktopService` for the running process. `corridor mcp` builds one service and keeps it until the server exits. Each successful `snapshot` on that service stores the new tree.

These calls store a capture:

- `desktop_snapshot`
- `desktop_diff_snapshots`
- `desktop_find_elements`
- `corridor snapshot`
- `corridor diff`
- `corridor find`

A terminal command is its own process. It captures once and exits, so that capture is the first one for its process id. The MCP server stays up, and the three tools above share its stored snapshots.

The service stores the capture under the resolved process id, and stores the same capture under the resolved application name. The next comparison reads the process id. A resolved name that is the same text as a process id replaces the snapshot stored under that text.

The next comparison reads the stored tree and its snapshot id. The map ends when the process exits.

A session id is checked and then used to save the new locators. An omitted id uses `default`. The id has to be non-empty, at most 64 characters, and only letters, digits, `-`, and `_`. Those locators last 15 minutes. Every session in the process shares one stored snapshot per process id.

A resolve or capture that fails leaves the stored snapshot as it was.

## Which node matches

Both trees are flattened. A node with a non-empty `identifier` is matched on its `role` plus that identifier, as exact strings. The child index and the `@ref` stay out of that key. A later node in the walk with the same role and identifier replaces the earlier one. The earlier node is left out of the three lists. Its children are still matched on their own.

A node with a missing or empty `identifier` is matched on its `role`, its index path, and the `eN` tail of `ref_id`. The root path is `0`. Kept child `i` extends the parent path with `/i`, using the index in the `children` array on the node. The tail is the text after the last colon. The walk assigns `e1`, then `e2`, and so on. The same tree shape, walked the same way, keeps the same path and the same `eN`. An insert earlier in the walk changes a later index or a later `eN`, and that later node is removed from the old tree and added on the new one.

A different role is a different key. An identifier that becomes non-empty, or becomes empty, is a different key. The old key is listed in `removed_ref_ids` and the new key is listed in `added_elements`.

On a default Mac capture, a title, description, identifier, or string value is cut to 256 characters before it is stored. The match and the field comparison use those stored strings. A numeric accessibility value is stored as that number's string. A secure field stores `[PROTECTED_SECURE_FIELD]` in `value`, so a secret that stays behind that placeholder has the same `value` on both sides.

## Added, removed, and modified

`added_elements` is every node on the new tree whose key is missing from the previous tree. The entry is the node, including its `children`. A descendant with its own new key is a separate entry as well.

`removed_ref_ids` is the `ref_id` of every node on the previous tree whose key is missing from the new tree. Those refs belong to the previous snapshot.

`modified_elements` is a node whose key is in both trees and whose compared fields differ. Each entry has the new node's `ref_id`, its `role`, and `changes`. The compared fields are `value`, `title`, `description`, `is_focused`, and `is_enabled`. `from` is the previous string and `to` is the new string. A missing string is JSON `null`. Focus and enabled are the strings `true` and `false`. Equal fields are omitted. Bounds, actions, and subrole stay out of `changes`. A matched node whose compared fields are equal is omitted.

The lists follow the map walk. They are neither tree order nor alphabetical.

When the previous snapshot exists, the summary is:

```text
Diff between snapshot '<base snapshot id>' and '<target snapshot id>': +<added> added, -<removed> removed, ~<modified> modified.
```

The three counts are the lengths of `added_elements`, `removed_ref_ids`, and `modified_elements`.

A value change looks like this:

```json
{
  "ref_id": "@s501_1200_1:e4",
  "role": "AXTextField",
  "changes": {
    "is_focused": { "from": "false", "to": "true" },
    "value": { "from": "a", "to": "ab" }
  }
}
```

## The capture this command takes

`desktop_diff_snapshots` and `corridor diff` capture with the default options. The walk starts at the application, with skeleton off, depth 12, 1000 elements, bounds included, and text cut at 256 characters. Nodes deeper than 12, and nodes past the 1000th ref, are absent, so a shift at that boundary shows up as added and removed.

`app` is required. An integer is a process id. Text that contains `.` and no space is a bundle id. Any other text is an application name. `session_id` is optional.

`corridor diff` takes the app as `--app`, `-a`, or the positional argument:

```text
corridor diff --app Example
corridor diff Example
```

`desktop_snapshot` may use another depth, element cap, skeleton flag, or `window`. That capture becomes the stored snapshot. The next `desktop_diff_snapshots` still uses the default capture above, so the two trees can differ by those options as well as by the screen.

`desktop_find_elements` captures with the same defaults and stores that capture. The find response is the matches. The next diff compares against that capture.

On macOS the snapshot id is `s<pid>_<low 16 bits of the Unix time>_<counter>`. The counter starts at 0 in the process. A ref looks like `@s501_1200_0:e1`.

## When there is no previous snapshot

The first successful capture for a process id has no `diff` on the snapshot. `desktop_diff_snapshots` and `corridor diff` still return a diff object. `base_snapshot_id` is empty. `added_elements`, `removed_ref_ids`, and `modified_elements` are empty. The summary quotes the `app` text the caller passed and the capture's element count:

```text
First snapshot captured for 'Example' (12 elements). No prior snapshot to diff against.
```

A later `desktop_snapshot` for that process id returns the new snapshot with `diff` set to the comparison. `desktop_diff_snapshots` returns the comparison as its data. The unchanged tree stays out of that data. Added nodes are the exception, because each added entry includes the subtree it captured.

The MCP result uses command `diff_snapshots`. The terminal result uses command `diff`. Both set `ok` to true. The registry marks the tool read-only. The call captures the tree, saves the new locators, and runs without an approval ticket. See [MCP tools](tools.md).
