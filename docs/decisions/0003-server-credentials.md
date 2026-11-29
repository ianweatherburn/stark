# 0003. Server credentials

- Status: accepted
- Date: 2026-11-29
- Decided by: Ian

## Decision

- Plex: sign in to plex.tv with the server owner's account by PIN with redirect, plex.tv/link code,
  or username and password (with 2FA code). Plex Media Server has no local username and password.
- Silo: an unscoped API key created by a Silo admin account. Logs and CPU statistics are required
  for both Plex and Silo, and Silo's narrower `admin:monitor:read` scope cannot read them.
- Stark detects Plex Pass and labels the features that need it.

## Consequences

The Silo setup screen explains which key to create and why it needs admin rights. Silo's live log
socket is login-only, so Stark polls Silo's log endpoint.
