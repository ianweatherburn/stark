# Roadmap

Stark's goal is a Docker web app that works with
both Plex and Silo. Jellyfin follows later.

## 0.1.0: Foundation (in progress)

- Stark owner account: first-run setup protected by a one-time setup code, password sign-in,
  server-side sessions.
- Plex sign-in: PIN with redirect, plex.tv/link code, username and password with 2FA.
- Plex connection probing that prefers local and direct connections and only uses relay as a
  last resort, shown on a "connected via" badge.
- Silo connection with an admin API key.
- Version, About and Changelog pages in the app.
- Docker image and compose example, with Apprise documented as optional.

## Next: Plex webhooks

Ian asked for this to be the next feature and to be reminded about it.

- Receive Plex Pass webhooks on a secret Stark URL.
- Alerts for `admin.database.corrupted`, `admin.database.backup`, `device.new`,
  `library.new`, `media.scrobble` and `media.rate`.
- Plex only; Silo has no equivalent for database alerts.

## Then: Activity

- Now playing for Plex and Silo: user, player, quality, progress, ETA, transcode decision.
- Terminate stream with a message (Plex Pass on Plex).
- Pause, resume and message streams on Silo.
- Live CPU, RAM and bandwidth charts for both servers (Plex Pass on Plex).
- Logs for both servers.
- Stream started, paused, resumed and stopped alerts through Apprise (optional) and Web Push.

## Later

- History and statistics recorded by Stark, top media and users, recently added.
- Library browsing, refresh and scan.
- Users and devices, tasks, server update monitoring.
- Sign in to Stark with a linked Plex or Silo account.
- TOTP and passkeys, more Stark users and roles.
- Reverse proxy deployment guide; Tailscale.
- Jellyfin adapter.
- Native iOS app on the shared Swift packages.
