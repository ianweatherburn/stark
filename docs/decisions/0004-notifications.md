# 0004. Notifications

- Status: accepted
- Date: 2026-11-29
- Decided by: Ian

## Decision

- Stream started, paused, resumed and stopped alerts for Plex and Silo.
- Sources: the Plex server notification websocket and Silo's events socket (`sessions` channel),
  plus Stark's own health checks for "server down".
- Delivery: Apprise (always optional, via the Apprise API container) and Web Push.
- Plex webhooks (Plex Pass) are the next feature after the foundation release.

## Why

Plex delivers its own push notifications only to the official Plex app; there is no third-party
API for them. Silo's outbound webhooks cover only new episodes and requests and refuse LAN
addresses by default.

## Update for 0.2.0 (2026-11-29, decided by Ian)

- Every alert Stark can raise is opt-in, with separate switches for Apprise (only when Apprise is
  set up) and the in-app Events page.
- Stream alerts come from Now Playing (polling every 5 seconds while something plays) for both
  Plex and Silo. Plex playback webhooks only trigger an immediate re-check, so alerts aren't sent
  twice.
- Plex webhooks arrive on a secret URL that the owner pastes into Plex Web. Plex doesn't sign
  webhooks, so the secret is the only check; Stark also matches the server's id and rate-limits
  wrong secrets.
- The live Plex notification socket and Silo events socket replace polling in a later release.
