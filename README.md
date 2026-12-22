<div align="center">

<img src="web/public/icon.svg" alt="" width="88" height="88">

# Stark

**A self-hosted dashboard for Plex and Silo media servers.**
See who is watching, how hard each server is working and what is in its libraries, and act on it,
from any browser on desktop, iPhone or iPad.

[Features](#features) · [Screenshots](#screenshots) · [Server support](#server-support) ·
[Deploy](#deploy) · [Architecture](#architecture) · [Build from source](#build-from-source) ·
[Contributing](#contributing)

</div>

---

Stark runs as one Docker container on your own network. It talks to your Plex Media Server and
your [Silo](https://github.com/Silo-Server/silo-server) server directly, keeps its own history and
statistics in a small SQLite database, and serves a web app that works on desktop and mobile
browsers, in portrait and landscape, in light and dark mode.

Stark treats Plex and Silo alike, and is designed so that Jellyfin can join later. The owner runs
it, and can let other people on their servers sign in with their own Plex or Silo account.

> **Status:** active development, pre-1.0. Release 1.0 is planned once the features on the
> [roadmap](docs/ROADMAP.md) are complete and stable for both Plex and Silo. See also the
> [changelog](CHANGELOG.md).

## Contents

- [Features](#features)
- [Screenshots](#screenshots)
- [Server support](#server-support)
- [Deploy](#deploy)
- [Configuration](#configuration)
- [Load on your servers](#load-on-your-servers)
- [Security](#security)
- [Architecture](#architecture)
- [Repository layout](#repository-layout)
- [Build from source](#build-from-source)
- [Contributing](#contributing)
- [Versioning and releases](#versioning-and-releases)
- [Documentation](#documentation)
- [Licence](#licence)

## Features

**Now Playing**
- Every stream on every server: who, what, which player, where they are (on your network or not),
  and whether it plays directly or transcodes, with video, audio, container and bandwidth details.
- Live updates over Plex's notification socket and Silo's events socket. When neither is
  available, Stark polls, and only while someone is looking or an alert needs it.
- A "…" menu on each card: Item history, User history, Edit artwork, Fix match, Media details,
  Refresh metadata, Analyse (Plex) and Stop playback. Silo streams can also be paused, resumed and
  sent a message.
- Rate titles with stars, heart them (Plex Watchlist, Silo Favorites) and add them to a collection,
  with a search to find the collection or make a new one. One button expands or collapses every
  card's stream details.

**History, Users and Insights**
- A history of every play, kept by Stark itself, with imports of Plex's and Silo's existing
  history. Filter by period, Movies or TV, Everyone, Others or Me, person, server and search,
  the same way as Insights. A title held in two Plex libraries (say 1080p and 4K) is counted once.
- Users: everyone on your servers with plays and watch time. Sort by watch time, plays, last
  watched or name. Link a person's Plex and Silo accounts and give them an alias.
- Stats over 24 hours to all time: plays and watch time, concurrent streams, when people watch,
  top titles and people, players, platforms, transcode reasons and ratings. Each section has an
  icon in the jump bar, and one button collapses or expands them all.
- Library: each library's counts, size and age, recently added, A to Z browsing with filters and
  collections, and Scan, Refresh, Analyse and Empty trash.
- Server health: CPU, memory, bandwidth, network, GPU and disk charts, live or for the last 12
  hours, 24 hours or 7 days. Notes about what a server can report sit behind an ⓘ next to its
  name.

**Servers and administration**
- A Servers menu at the top right (a Servers tab on phones) shows every server's health,
  connection and ping at a glance.
- Server cards with health, connection (local, remote or relay) and latency, background activity
  with progress and cancel, scheduled tasks, and signed-in devices.
- Manage users: library access, restrictions, invitations and removal, for Plex and Silo.
- Logs: Stark's events, filtered by period and paged back as far as you scroll, and each server's
  own live log, with a download of Plex's log files.
- Update monitoring with release notes for new Plex releases and new Silo builds.

**Everywhere**
- Search every server and library at once from the top bar, with your recent searches kept in the
  browser. Copies of a title in several libraries show as one result.
- Media details with Open in Plex or Silo, IMDb, TMDb, TVDB and Rotten Tomatoes links, each one
  optional.
- Fix match and Edit artwork (choose a poster or background, or upload your own).
- Opt-in alerts for streams, server health, high CPU or memory, nearly full disks, finished tasks
  and available updates, each sent to [Apprise](https://github.com/caronc/apprise) and/or listed on
  the Events page, including ratings, hearts and collection changes. New movies and episodes on
  Plex (Plex Pass webhooks) and Silo are grouped into one message per show, with season and
  episode ranges.
- Light, dark and auto themes on every screen.

**People who use Stark**
- Let other people sign in with their own Plex or Silo account. They see only their servers and
  their own streams, history and events; ratings and hearts act as them.
- Several admins, admin-only groups of functions that can be opened to everyone, and a profile
  picker with PINs on your home network.

## Screenshots

The screenshots use sample data. Server names, people and posters are placeholders.

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/nowplaying-desktop-light.png" alt="Now Playing with streams on a Plex and a Silo server"><br><sub><b>Now Playing</b>, light</sub></td>
    <td width="50%"><img src="docs/screenshots/nowplaying-desktop-dark.png" alt="Now Playing in dark mode"><br><sub><b>Now Playing</b>, dark</sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/nowplaying-menu-desktop-light.png" alt="The actions menu on a Now Playing card"><br><sub><b>Card menu</b>: history, artwork, Fix match, refresh, stop</sub></td>
    <td><img src="docs/screenshots/insights-desktop-dark.png" alt="Insights stats with plays over time and concurrent streams"><br><sub><b>Insights > Stats</b></sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/health-desktop-light.png" alt="Server health charts for CPU, RAM, bandwidth and network"><br><sub><b>Insights > Server health</b></sub></td>
    <td><img src="docs/screenshots/library-desktop-dark.png" alt="Library cards with counts, sizes and ages"><br><sub><b>Insights > Library</b></sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/servers-desktop-light.png" alt="Servers overview with background activity"><br><sub><b>Servers</b>: overview, activity, updates</sub></td>
    <td><img src="docs/screenshots/history-desktop-dark.png" alt="History of plays"><br><sub><b>History</b></sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/users-desktop-light.png" alt="Users with watch time"><br><sub><b>Users</b></sub></td>
    <td><img src="docs/screenshots/search-details-desktop-light.png" alt="Media details opened from search, with outside links"><br><sub><b>Search > Media details</b> with links</sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/fixmatch-desktop-dark.png" alt="Fix match results"><br><sub><b>Fix match</b></sub></td>
    <td><img src="docs/screenshots/artwork-desktop-light.png" alt="Edit artwork with poster choices"><br><sub><b>Edit artwork</b></sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/servers-menu-desktop-dark.png" alt="The Servers menu listing each server's health and ping"><br><sub><b>Servers menu</b> in the top bar</sub></td>
    <td><img src="docs/screenshots/events-desktop-dark.png" alt="Events log filtered by period"><br><sub><b>Logs > Events</b> with a period filter</sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/collection-desktop-light.png" alt="Add to collection with a search field"><br><sub><b>Add to collection</b> with search</sub></td>
    <td><img src="docs/screenshots/release-notes-desktop-dark.png" alt="Release notes for a Plex update"><br><sub><b>Release notes</b> for an available update</sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/login-desktop-light.png" alt="Sign-in page with Plex and Silo buttons"><br><sub><b>Sign in</b> with a password, Plex or Silo</sub></td>
    <td></td>
  </tr>
</table>

On a phone, the sidebar becomes a tab bar:

<p>
  <img src="docs/screenshots/nowplaying-phone-dark.png" alt="Now Playing on a phone, dark" width="24%">
  <img src="docs/screenshots/insights-phone-light.png" alt="Insights on a phone, light" width="24%">
  <img src="docs/screenshots/health-phone-dark.png" alt="Server health on a phone, dark" width="24%">
  <img src="docs/screenshots/search-phone-light.png" alt="Search on a phone, light" width="24%">
</p>

## Server support

| | Plex Media Server | Silo | Jellyfin |
|---|---|---|---|
| Status | Supported | Supported | Planned |
| How Stark signs in | plex.tv PIN, account link code or password; Stark keeps the server token | An admin API key you create in Silo | |
| How Stark connects | Direct to the server on your network (address found or entered by hand); relay only as a last resort | The address you enter | |
| Live updates | Plex notification websocket; optional Plex Pass webhooks | Silo events socket (needs a second key with `admin:monitor:read`) | |
| Now Playing, history, stats, users | Yes | Yes | |
| Stop a stream | Plex Pass | Yes | |
| Pause, resume, message a stream | Not offered by Plex | Yes | |
| CPU, memory, bandwidth charts | Plex Pass | Yes, plus GPU and disks | |
| Logs | Yes, plus log file download | Yes | |
| Library actions, tasks, devices | Yes | Yes | |
| Analyse a single title | Yes | Not offered by Silo | |
| Manage users and invitations | Yes | Yes | |
| Fix match, Edit artwork | Yes | Yes | |
| Sign in to Stark with this account | The plex.tv account that added the server | The account that owns Stark's API key | |
| Update checks | plex.tv release list (public or beta) | Build compared with Silo's `main` branch on GitHub | |

Stark marks anything that needs Plex Pass, so a feature that is missing is never a silent failure.
Tested against Plex Media Server 1.43 and Silo build 3320.

## Deploy

Stark is built from this repository with Docker Compose; there is no published image yet. The full
walkthrough, including Apprise, Plex webhooks, Silo keys and updating, is in the
[deployment guide](docs/DEPLOY.md).

**Requirements:** a Linux host with Docker and Docker Compose, a Plex Media Server you own and/or a
Silo server where you have an admin account, and optionally an Apprise API server for notifications.

```sh
# 1. Get the code
git clone https://github.com/ianweatherburn/stark.git
cd stark

# 2. Create the key that encrypts stored Plex tokens and Silo keys (keep a copy)
openssl rand -base64 32 > stark_secret_key.txt
chmod 600 stark_secret_key.txt

# 3. Copy the Compose file and settings, then edit .env (port, user, time zone, Apprise)
cp docker-compose.example.yml docker-compose.yml
cp .env.example .env

# 4. Build and start, stamping the build number, commit and time
scripts/deploy.sh
```

Then open `http://<your-server>:8080`:

1. The first visit asks for the **setup code**, which Stark prints in its log
   (`docker compose logs stark`). Create the owner account.
2. Choose **Add Plex** and sign in to plex.tv, then pick your server. If Stark finds only a relay
   address, enter the server's local address and port.
3. Choose **Add Silo**, enter its address and an unscoped API key created by a Silo admin account
   (it starts with `sa_`). The [Silo section](docs/DEPLOY.md#silo) of the guide has the steps.

**Updating** is `scripts/deploy.sh` again: it pulls, rebuilds and restarts. To try a branch, switch
to it first:

```sh
git fetch origin
git switch <branch>
scripts/deploy.sh
```

## Configuration

Settings come from environment variables, which `docker-compose.example.yml` reads from `.env`.
Everything else (servers, alerts, Apprise key and tag, update checks, links) is set in the app and
stored in the database.

| Variable | Default | Purpose |
|---|---|---|
| `STARK_HOST_PORT` | `8080` | Port on the host you open in the browser (Compose only). |
| `STARK_PORT` | `8080` | Port inside the container. |
| `STARK_SECRET_KEY_FILE` / `STARK_SECRET_KEY` | none | 32-byte base64 key that encrypts stored credentials. Without one, Stark generates `/config/secret.key` and warns. |
| `STARK_LOCAL_NETWORKS` | none | Networks whose devices skip sign-in, such as `192.168.0.0/24`. |
| `STARK_APPRISE_URL` | none | Apprise API server, such as `http://apprise:8000`. |
| `STARK_PUBLIC_ORIGIN` | none | Public address behind a reverse proxy. |
| `STARK_COOKIE_SECURE` | `false` | `true` when served over HTTPS. |
| `STARK_LOG_LEVEL` | `info` | `trace` to `error`. |
| `TZ` | `UTC` | Time zone for logs and the daily 4 AM library count. |
| `STARK_UID` / `STARK_GID` | `1000` | User that runs the container; it must own `./config`. |

Stark's data lives in the `/config` volume: `stark.sqlite` (accounts, servers, history, stats,
settings, audit log) and, if generated, `secret.key`. Back up the folder and your key file.

## Load on your servers

Stark is designed to stay out of your servers' way. The short version:

- Stark keeps one live connection per server (Plex's notification socket, Silo's events socket),
  which costs almost nothing while idle.
- Now Playing is read when a server reports a change, or every 30 to 60 seconds otherwise. With
  nobody looking and no stream alerts, once a minute. Any number of browsers share one check.
- Stats, History and Users read Stark's own database, not your servers.
- Server health reads a server every 5 or 6 seconds only while that tab is visible, and once a
  minute otherwise for the 7-day history.
- Everything else (search, Fix match, artwork, library browsing, sign-in) asks a server only when
  you act.

Every request Stark makes, and how often, is listed in
[Load on your Plex and Silo servers](docs/DEPLOY.md#load-on-your-plex-and-silo-servers). New
features must add their load to that section.

## Security

- Stark has its own sign-in (bcrypt-hashed password, rate limiting, audit log). Sessions are
  HTTP-only, `SameSite=Strict` cookies, and requests that change anything must come from Stark's
  own origin.
- Plex tokens and Silo keys are encrypted at rest with your secret key (AES-GCM) and never reach
  the browser. Images from your servers are proxied through Stark.
- Only the owner can use Stark until an admin allows other people under Settings > Stark users.
  They sign in with their own Plex or Silo account and see only their own servers and activity.
  Destructive and server-wide functions are admin-only, in groups an admin can open to everyone,
  and the server checks every request against those rules (anything unlisted is admin-only).
- Stark keeps no token from the owner's Plex or Silo sign-in. For other people it keeps their
  plex.tv token or Silo session, encrypted, so ratings and hearts act as them.
- `STARK_LOCAL_NETWORKS` is opt-in, ignores anything wider than a `/8`, and never applies to
  requests that came through a proxy. Once other people may use Stark, those devices pick a
  profile instead, and admin profiles need a PIN.
- The container runs as a non-root user and ships with a health check.
- Remote access through a reverse proxy with HTTPS is planned. Until then, keep Stark on your local
  network or behind a VPN.

See [decision 0002](docs/decisions/0002-access-and-security.md) and
[decision 0003](docs/decisions/0003-server-credentials.md) for the reasoning.

## Architecture

Stark is a Swift server and a React single-page app shipped as one Docker image. The server owns
every conversation with Plex, plex.tv, Silo and Apprise; the browser only ever talks to Stark.

```mermaid
flowchart LR
  subgraph Browser["Browser (desktop, iPhone, iPad)"]
    SPA["React web app<br/>React Query, Tailwind"]
  end

  subgraph Container["Stark container"]
    direction TB
    HTTP["Hummingbird 2 HTTP server<br/>/api routes, static web app"]
    MW["Middleware<br/>sessions, local networks,<br/>origin check, security headers"]
    Services["Services<br/>ServerManager, ActivityMonitor,<br/>WatchHistory, WatchStats, ResourceMonitor,<br/>AlertCenter, UpdateChecker, Features"]
    Kits["PlexKit, SiloKit<br/>(server clients)"]
    DB[("SQLite<br/>/config/stark.sqlite")]
    HTTP --> MW --> Services
    Services --> Kits
    Services --> DB
  end

  Plex["Plex Media Server"]
  PlexTV["plex.tv"]
  Silo["Silo"]
  Apprise["Apprise API<br/>(optional)"]
  GitHub["GitHub API<br/>(Silo update check)"]

  SPA -- "JSON over HTTPS/HTTP,<br/>server-sent events" --> HTTP
  Kits -- "REST + notification websocket" --> Plex
  Kits -- "PINs, resources, account" --> PlexTV
  Kits -- "/api/v2 + events socket" --> Silo
  Plex -. "webhooks (Plex Pass)" .-> HTTP
  Services --> Apprise
  Services --> GitHub
```

### Swift packages

The Swift code is split so that everything below the web service can be reused by a future native
iOS app.

```mermaid
flowchart TB
  Stark["Stark<br/><i>executable: main.swift</i>"] --> StarkServerKit
  StarkServerKit["StarkServerKit<br/><i>HTTP routes, auth, storage,<br/>monitoring, alerts, stats</i>"] --> PlexKit
  StarkServerKit --> SiloKit
  StarkServerKit --> StarkCore
  PlexKit["PlexKit<br/><i>plex.tv and Plex Media Server</i>"] --> StarkCore
  SiloKit["SiloKit<br/><i>Silo /api/v2</i>"] --> StarkCore
  StarkCore["StarkCore<br/><i>server-agnostic models:<br/>NowPlaying, MediaDetails, Monitoring,<br/>Browse, Search, HTTPTransport</i>"]
```

- **StarkCore** has no dependencies. It defines the shared, server-agnostic model (a Now Playing
  session, Media details, a resource sample, a search hit) and the `HTTPTransport` protocol that
  every client uses, which is what makes the clients testable without a network.
- **PlexKit** and **SiloKit** translate each server's API into StarkCore types. Adding Jellyfin means
  adding a `JellyfinKit` beside them and a case in `ServerClient`.
- **StarkServerKit** is the application: Hummingbird routes, the SQLite database, sessions and
  secrets, the background services, and alerts.

### How live data flows

```mermaid
sequenceDiagram
  autonumber
  participant P as Plex / Silo
  participant R as Realtime + ActivityMonitor
  participant H as WatchHistory
  participant B as ActivityBoard
  participant W as Browser
  P->>R: "playing" / "session" event on the live socket
  R->>P: read the session list once
  R->>H: record start, pause, stop, progress
  R->>B: publish the new Now Playing
  B-->>W: server-sent event "activity"
  Note over W: React Query cache updates,<br/>cards re-render with no polling
  H->>H: per-minute stream samples feed Stats
```

One `/api/events` stream per browser tab carries server status and Now Playing. It is open only
while the tab is visible, which is also how Stark knows that someone is looking and should check
more often.

### Signing in with Plex or Silo

```mermaid
sequenceDiagram
  participant W as Browser
  participant S as Stark
  participant X as plex.tv or Silo
  W->>S: POST /api/auth/plex/start (or /silo/start)
  S->>X: create a PIN (Plex) or a bound device pairing (Silo)
  S-->>W: random sign-in id + plex.tv link or 8-digit code
  W->>X: the person approves in a new tab
  loop every 2 to 5 seconds, at most 10 minutes
    W->>S: POST /api/auth/.../{id}
    S->>X: poll
  end
  S->>X: who approved? (plex.tv account / Silo account)
  alt the account linked to Stark (the owner)
    S-->>W: Stark session cookie
  else a person an admin allowed
    S->>S: keep their plex.tv token or Silo session, sealed
    S-->>W: Stark session cookie, as that person
  else any other account
    S-->>W: 403, counted as a failed sign-in
  end
```

### Web app

- React 19 with React Router, TanStack React Query for server state, Tailwind CSS 4 and
  lucide icons. No component library: shared pieces live in `web/src/components`.
- `web/src/lib/api.ts` holds every API call and its TypeScript types, mirroring the Swift models.
- One shared server choice (`ServerPicker`) drives every page. Display preferences (theme, open
  panels) are per browser; anything that should follow you between devices is stored in Stark.
- Every screen supports light, dark and auto, and works from a 375 px phone up to desktop.

### Storage

SQLite via SQLiteNIO, created and migrated by `Database.swift`. Main tables: `owner`, `sessions`,
`servers` (credentials sealed with the secret key), `settings` (JSON values), `audit_log`,
`events`, `watch_people` and `watch_accounts` (people and their linked accounts), `plays`,
`stream_minutes` (concurrency for Stats) and `resource_minutes` (7 days of health history).

## Repository layout

```text
.
├── Sources/
│   ├── Stark/              executable entry point (also `Stark healthcheck`)
│   ├── StarkCore/          shared, server-agnostic models and protocols
│   ├── PlexKit/            plex.tv and Plex Media Server clients
│   ├── SiloKit/            Silo /api/v2 client
│   └── StarkServerKit/     HTTP routes, auth, database, services, alerts
├── Tests/                  Swift Testing suites for each module
├── web/                    React + Vite + TypeScript web app
│   ├── src/pages/          one file per screen
│   ├── src/components/     shared UI (sheets, menus, charts, server picker)
│   └── src/lib/            API client, hooks, preferences, theme
├── docs/
│   ├── DEPLOY.md           deployment and operations guide
│   ├── ROADMAP.md          released and planned work
│   ├── decisions/          architecture decision records
│   └── screenshots/        images used in this README
├── scripts/deploy.sh       pull, build with version stamps, restart
├── Dockerfile              three stages: web, Swift, Ubuntu runtime
├── docker-compose.example.yml
├── .env.example
├── VERSION                 the release version (SemVer)
└── CHANGELOG.md            Keep a Changelog format, shown in the app
```

## Build from source

You need **Swift 6.4** (or Docker with the `swift:6.4.3-noble` image), **Node.js 22** with
**pnpm 10** (`corepack enable`), and Docker for the full image.

### Swift server

```sh
swift build
swift test                      # Swift Testing; no network needed
```

Without a local Swift toolchain, use the same image CI uses:

```sh
docker run --rm -v "$PWD":/src -w /src swift:6.4.3-noble swift test
```

### Web app

```sh
cd web
pnpm install
pnpm typecheck                  # tsc --noEmit
pnpm build                      # type check + production build into web/dist
```

### Run both for development

```sh
# Terminal 1: the server, with a throwaway config folder and the built web app
mkdir -p .dev-config
STARK_CONFIG_DIR=.dev-config STARK_RESOURCES_DIR=. STARK_WEB_DIR=web/dist \
  STARK_SECRET_KEY="$(openssl rand -base64 32)" swift run Stark

# Terminal 2: the web app with hot reload; /api is proxied to port 8080
cd web && pnpm dev
```

Open the address Vite prints (usually `http://localhost:5173`). The setup code is in the server's
output. Use a fixed `STARK_SECRET_KEY` if you want stored servers to survive a restart.

### Docker image

```sh
docker build \
  --build-arg STARK_BUILD_NUMBER="$(git rev-list --count HEAD)" \
  --build-arg STARK_COMMIT="$(git rev-parse --short HEAD)" \
  -t stark:dev .
docker run --rm -p 8080:8080 -e STARK_SECRET_KEY="$(openssl rand -base64 32)" stark:dev
```

### Continuous integration

GitHub Actions ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs on every pull request:
a scan of every commit for tokens, keys and passwords, `swift build` and `swift test`, the web type
check and build, then a Docker build that starts the container and waits for `/api/health`.

## Contributing

Contributions are welcome. The project has a few firm conventions, and pull requests are reviewed
against them.

**Before you start**
- Open an issue or discussion for anything larger than a fix, so the design can be agreed first.
  Significant decisions get a short record in [`docs/decisions`](docs/decisions/README.md).
- Features should work for both Plex and Silo. A feature that only one server can
  support must say so in the UI (as Stark does for Plex Pass).

**Rules every change follows**
1. **Minimal load on media servers.** Read on demand, cache where it is safe, poll only while
   someone is looking or an alert needs it, and prefer Stark's own database. Document any new
   requests in the load section of `docs/DEPLOY.md`.
2. **Light and dark.** Every screen and component must work in light, dark and auto, and at phone
   width (375 px) without horizontal scrolling. Interactive targets are at least 44 px.
3. **Credentials stay on the server.** The browser never receives a Plex token or Silo key, and
   never gives Stark a URL to fetch. Images go through Stark's proxy routes.
4. **Tests for parsing and calls.** New Plex or Silo calls get a test that decodes a real-shaped
   response and checks the request Stark sends, using a recording `HTTPTransport`.
5. **Version and changelog.** Each pull request states its proposed version, updates `VERSION`,
   `web/package.json` and `CHANGELOG.md`, and describes what was and wasn't verified on real
   servers.

**Workflow**
1. Create a branch from `main`.
2. Make the change with tests. Run `swift test`, `pnpm typecheck` and `pnpm build`.
3. Add a changelog entry under the release you are proposing.
4. Open a pull request with screenshots (desktop and phone, light and dark) for UI changes.
5. Pull requests are merged with a **merge commit**, never squashed, because the build number is the
   commit count.

**Code style**
- Swift 6 strict concurrency: actors for shared state, `Sendable` models, async/await throughout.
  Route parameter names must match across routes that share a path prefix (Hummingbird refuses to
  start otherwise), for example `{itemId}`.
- Keep comments and UI text in plain, specific English. UI text says what will happen and what
  the person can do next.
- TypeScript is strict. Add API calls and their types to `web/src/lib/api.ts`.

**Adding a server type** (such as Jellyfin): add a `JellyfinKit` target that maps the server's API
onto StarkCore types with tests, add the kind to `ServerKind` and `ServerClient`, report its
capabilities honestly, and extend the add-server flow and the server support table above.

## Versioning and releases

Stark uses [Semantic Versioning](https://semver.org) and
[Keep a Changelog](https://keepachangelog.com). The **build number** is the number of commits on the
branch (`git rev-list --count HEAD`), so it rises with every push; `scripts/deploy.sh` and CI stamp
it into the image, and the About page shows the version, build, commit and build time. Before 1.0,
a minor version adds features and a patch version only fixes. See
[decision 0005](docs/decisions/0005-versioning.md).

## Documentation

- [Deployment guide](docs/DEPLOY.md): install, Plex and Silo setup, Apprise, webhooks, settings,
  server load, Manage users, sign-in options, security notes, updating.
- [Roadmap](docs/ROADMAP.md)
- [Changelog](CHANGELOG.md)
- [Decision records](docs/decisions/README.md)

## Licence

Stark is free software under the [GNU Affero General Public License v3.0](LICENSE). You can use,
change and share it. If you share a changed version, or let other people use one over a network,
you must offer them its source under the same licence. By contributing, you agree that your
contribution is licensed under the same terms.

Stark is not affiliated with Plex or Silo. Their names and logos belong to their owners.
