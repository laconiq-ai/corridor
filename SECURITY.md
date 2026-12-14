# Security policy

## Report a problem

Email **support@laconiq.ai** with the subject "Corridor security". Please include:

- the Corridor version (`corridor version`) and your macOS version
- what you did, what you expected, and what happened
- a minimal way to reproduce it, if you have one

Please do not open a public GitHub issue for a security problem. We will reply to confirm we have it, tell you what we plan to do, and credit you in the changelog if you want that.

## What is in scope

- The local MCP server and the `corridor` command line tool in this repository.
- The approval model: approval tickets, per-session approvals, folder rules, blocked destructive shortcuts, and the protection of sign-in and private folders.
- The local activity log and the Local Permissions Dashboard that runs on `127.0.0.1`.

## What is out of scope

- Other apps, AI apps and MCP servers that you connect to Corridor.
- A person or program that already has full control of your Mac user account. Any program running as your Mac user can do what you can do.
- Corridor Remote, a separate hosted service for using Corridor from web AI apps, is not part of this repository.

## Bug bounty

We do not run a bug bounty program and do not promise a reward. We do read every report.

## Supported versions

Security fixes go into the latest release. Current release: 1.3.2.
