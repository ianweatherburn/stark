# Stark

Stark monitors Plex and Silo media servers from any browser: who is watching, how hard the server
is working, and the controls to act on it. It runs as a single Docker container on your network
and works on desktop, iPhone and iPad, in portrait and landscape.

Stark monitors Plex and Silo servers. Jellyfin
support is planned.

> Status: early development. See [the roadmap](docs/ROADMAP.md) and
> [the changelog](CHANGELOG.md).

## Highlights

- One view of Plex and Silo servers, always showing which server you are looking at and how Stark
  reaches it (local, remote or relay).
- Connects to Plex directly on your network, using relay only as a last resort.
- Stark has its own sign-in. Plex and Silo credentials never reach the browser.
- Now Playing for Plex and Silo: who is watching what, on which player, and whether it transcodes.
- Alerts you choose one by one, sent through [Apprise](https://github.com/caronc/apprise)
  (optional) and listed on the Events page, including Plex webhook events with Plex Pass.

## Documentation

- [Deployment guide](docs/DEPLOY.md)
- [Roadmap](docs/ROADMAP.md)
- [Changelog](CHANGELOG.md)
- [Decision records](docs/decisions/README.md)
