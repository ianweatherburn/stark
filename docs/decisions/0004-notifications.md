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
