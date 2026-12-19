# Contributing

Thank you for helping. Issues and pull requests are welcome.

## Scope

Corridor is a local tool for macOS 13 or later. Please keep changes macOS-only. Changes that add network access, accounts or third-party Swift packages are unlikely to be accepted.

## Build and test

**Prerequisite:** Xcode or Xcode Command Line Tools (`xcode-select --install`).

```sh
swift build -c release
scripts/test.sh
```

`scripts/test.sh` builds and runs the pure-Swift test runner (`laconiq-corridor-tests`) in a temporary directory without driving your live GUI. Please run it before you open a pull request, and add a test for any behaviour you change.

## Pull requests

1. Open an issue first for anything large, so we can agree on the approach.
2. Keep each pull request small and focused.
3. Update the docs in `docs/` when behaviour changes.
4. Describe what changed, why, and how you tested it.

No sign-off or DCO is required. By submitting a contribution you agree it is licensed under the Apache License 2.0, as the rest of this repository is.

## Security problems

Do not file these as public issues. See [SECURITY.md](SECURITY.md).

## Conduct

Be kind and be clear. See [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
