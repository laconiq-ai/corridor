# Doctor

LaconIQ Corridor reports the path of the running binary and Accessibility trust.

```sh
corridor doctor
```

The help line is `Report this binary path and Accessibility trust`. The command checks trust without prompting.

Standard output is one JSON object and a newline. Keys are sorted. Each colon has a space on each side. Each `/` in `binaryPath` is escaped as `\/`.

`data.binaryPath` is the canonical path of the executable that ran. The command reads its own path and resolves symbolic links. The `corridor` symlink prints the resolved `laconiq-corridor` file. A binary reached through `/tmp` prints under `/private/tmp`.

`data.accessibility` is `granted` or `denied`. `data.isTrusted` is `true` when that value is `granted`, and `false` when that value is `denied`.

When trust is granted, the process exits `0`. Standard error is:

`[INFO] Accessibility trust: granted`

```json
{
  "command" : "doctor",
  "data" : {
    "accessibility" : "granted",
    "binaryPath" : "\/Users\/example\/.local\/bin\/laconiq-corridor",
    "isTrusted" : true
  },
  "ok" : true
}
```

When trust is denied, the process exits `4`. Standard error is:

`[INFO] Accessibility trust: denied`

```json
{
  "command" : "doctor",
  "data" : {
    "accessibility" : "denied",
    "binaryPath" : "\/Users\/example\/.local\/bin\/laconiq-corridor",
    "isTrusted" : false
  },
  "ok" : true
}
```

The sample `binaryPath` is `~/.local/bin/laconiq-corridor` from `scripts/install.sh`, printed with escaped slashes. A live run prints the resolved path of the file that actually ran. `ok` stays `true` in both results. The exit code is `0` or `4`.
