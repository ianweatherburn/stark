# 0002. Access and security

- Status: accepted
- Date: 2026-11-29
- Decided by: Ian

## Decision

- Stark always requires its own sign-in. The first release has a single Owner account.
- First-run setup is locked until the operator enters a one-time setup code printed in the
  container log.
- Passwords are hashed with bcrypt. Sessions are random opaque ids stored server-side, sent as an
  `HttpOnly`, `SameSite=Strict` cookie (`Secure` when served over HTTPS).
- Plex and Silo tokens are encrypted at rest with AES-GCM and never sent to the browser.
- Signing in with a linked Plex or Silo account comes later; the Stark username and password stay
  as the fallback sign-in.
- The first release targets the LAN. It is built to sit behind a reverse proxy later: trusted
  proxy list, secure cookies, origin checks. Tailscale is deferred.
- No TOTP in the first release.

## Why

Stark holds owner-level credentials for every connected server. A Plex token is a plex.tv account
token, not just a key to one server, so it must never reach a browser or be readable from a
stolen database alone.

## Later changes

- 0.10.0 (2026-12-02): other people can sign in with their own Plex or Silo account once an admin
  allows them in Settings > Stark users. There can be several admins. Destructive actions stay
  admin-only; read-only server information and some functions can be opened to everyone. Ratings
  and hearts act as each person's own account. On the home network a profile picker with PINs
  replaces typing a password. See the 0.10.0 entry in the [changelog](../../CHANGELOG.md).
