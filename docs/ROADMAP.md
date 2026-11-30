# Roadmap

Stark's goal is a Docker web app that works with
both Plex and Silo. Jellyfin follows later.

## 0.1.0: Foundation (released)

- Stark owner account, Plex and Silo sign-in, connection probing that avoids relay, version, About
  and Changelog pages, Docker image.

## 0.2.0: Now Playing, Plex webhooks and alerts (released)

- Now Playing for Plex and Silo with live updates.
- Plex Pass webhooks on a secret Stark URL.
- Opt-in alerts, each routed to Apprise and/or the Events page: streams, server health and Plex
  webhook events (library, On Deck, watched, rated, new device, database backup and corruption).
- Stream details, Media Details (file, streams, summary, people), a cast row, each actor's titles
  on the server, and Stop with a message (Plex Pass on Plex).

## 0.3.0: Monitoring

- Pause, resume and message streams on Silo.
- CPU, memory and network charts for both servers (Plex Pass on Plex), plus GPU and disk space for
  Silo. Plex's API reports no GPU or disk use.
- Logs for both servers, and a download of Plex's log files.
- Plex's live notification connection and Silo's events socket, so Now Playing changes arrive the
  moment they happen and Stark polls far less.
- Opt-in alerts for high CPU, high memory and a nearly full Silo disk.
- Watch statistics for all servers, Plex or Silo, over a week, month, year or all time: plays,
  watch time, concurrent streams, weekday and hour patterns, stream quality and transcode reasons,
  bandwidth, top platforms, titles and users, per user and per library. Stark keeps its own play
  history forever and links a person's Plex and Silo accounts.

## 0.4.0: History and Users

- History of every play, newest first, with an Everyone, Others or Me filter, search, and History
  Details: who played a title and when, on any server, how it played, and Media details.
- Users: everyone on the servers with their Movies and TV watch time over the last 24 hours to all
  time, search, and totals.
- Manage Users for Plex and Silo: libraries, restrictions, removing access, pending invitations,
  and invitations by Plex email, Silo invite code or a new Silo account.

## Next

- Web Push notifications, with the reverse-proxy and HTTPS release: iPhone and iPad allow Web Push
  only over HTTPS with Stark added to the Home Screen.

## Later

- Library browsing, refresh and scan.
- Users and devices, tasks, server update monitoring. Users get an optional alias,
  shown everywhere instead of the Plex or Silo username when set.
- Sign in to Stark with a linked Plex or Silo account.
- TOTP and passkeys, more Stark users and roles.
- Reverse proxy deployment guide; Tailscale.
- Jellyfin adapter.
- Native iOS app on the shared Swift packages.
