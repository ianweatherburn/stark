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

## 0.5.0: Server management

- Activity on each server card: what Plex and Silo are doing in the background, with progress and
  Cancel where the server allows it.
- Scan, refresh metadata, analyze and empty trash for each library (Insights > Library).
- Scheduled tasks for Plex (Butler) and Silo with Run and Stop, and maintenance: clean bundles and
  optimize the database on Plex, restart Silo.
- Devices for each server: Plex account devices and Silo sign-ins, with Remove where the server
  allows it, plus every device that played on the server.
- An alias for each person, shown everywhere instead of the Plex or Silo username.
- Opt-in alerts when a task or scan finishes or fails.
- One Insights menu in place of Monitor and Features: Stats, Library and Server health.
- Stats merges Watch stats, Graphs and Top Played into Overview, Activity, Titles, People and
  Playback, all from Stark's own history, with Movies or TV, Everyone, Others or Me, and plays or
  duration, over the last 24 hours to all time.
- Plays imported from Plex's history count as the full length of what was watched.
- Library browsing: each library's titles A to Z with filters, its collections, and a resolution
  breakdown.

## 0.6.0: Now Playing actions and one way to choose servers

- Sort Users by watch time, plays, last watched or name.
- A "…" menu on each Now Playing card: item and user history, edit artwork, Media details,
  refresh metadata, analyse and stop playback.
- One Server control on every page, with All servers where combining makes sense.
- Sign in with a linked Plex or Silo account.
- Fix match for Plex and Silo.
- Search every server and library from the top bar.
- Open in Plex or Silo, IMDb, TMDb, TVDB and Rotten Tomatoes links, each one optional.
- Release notes for available Plex and Silo updates.

## 0.7.0: Ratings, pictures and fixes

- Star ratings with half stars on Plex and Silo, from Now Playing, History and Media details, with
  a Ratings section in Insights and an optional alert.
- People's pictures from Plex and Silo.
- Fixes: History plays lost to reused session ids, Plex logs, Silo update check, Now Playing
  details per card; Silo's API request lines hidden in Logs.

## Next

- Web Push notifications, with the reverse-proxy and HTTPS release: iPhone and iPad allow Web Push
  only over HTTPS with Stark added to the Home Screen.
- The stream count as an app icon badge, which needs Stark on the Home Screen and Web Push to stay
  current in the background.

## Later

- Total duration of each library.
- Email users (one address or everyone, by BCC).
- TOTP and passkeys, more Stark users and roles.
- Reverse proxy deployment guide; Tailscale.
- Jellyfin adapter.
- Native iOS app on the shared Swift packages.
