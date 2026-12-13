# Deploying Stark

Stark runs as one Docker container on Linux. It listens on port 8080 and keeps its data in
`/config`. This guide covers a LAN install, which is what release 0.1.0 is built for.

## What you need

- Docker with Docker Compose.
- A Plex Media Server you own, and/or a Silo server.
- For Silo: an admin account, so you can create the API key Stark needs (see below).
- Optional: an Apprise API server, if you want notifications (see [Apprise](#apprise-optional)).

## 1. Get the code

Stark has no published image yet; Docker Compose builds it from the repository:

```sh
git clone https://github.com/ianweatherburn/stark.git
cd stark
```

## 2. Create the secret key

Stark encrypts the Plex tokens and Silo API keys it stores with a 32-byte key. Create one and keep
a copy somewhere safe, such as your password manager:

```sh
openssl rand -base64 32 > stark_secret_key.txt
chmod 600 stark_secret_key.txt
```

If you lose this key, Stark can't read its stored credentials, and you'll need to add your servers
again. Your Stark account is not affected.

If you don't supply a key, Stark generates one in `/config/secret.key` and logs a warning. That
works, but then anyone with a copy of the config folder (a backup, for example) can decrypt the
credentials. Supplying the key separately avoids that.

## 3. Start Stark

Copy the Compose file and the settings file:

```sh
cp docker-compose.example.yml docker-compose.yml
cp .env.example .env
```

### Port and user

Settings go in a `.env` file next to `docker-compose.yml`. Start from the documented example; Compose
reads `.env` automatically, and git ignores it:

```sh
cp .env.example .env
```

The ones most installs change:

```sh
STARK_HOST_PORT=8080   # the port you open in the browser: http://<server>:8080
STARK_UID=1000         # user that runs Stark
STARK_GID=1000         # that user's group
TZ=Africa/Johannesburg
```

- **Port.** Change `STARK_HOST_PORT` if 8080 is taken on your server. `STARK_PORT` is the port
  inside the container; leave it at 8080 unless you run Stark with `network_mode: host`, where it is
  the port Stark listens on directly.
- **User.** Stark runs as `STARK_UID:STARK_GID` (default 1000:1000). Use your own IDs, from
  `id -u` and `id -g`, so the files Stark writes belong to you. That user must own the `config`
  folder and be able to read the key file:

```sh
mkdir -p config
sudo chown -R "$(id -u):$(id -g)" config stark_secret_key.txt
```

Then build and start Stark with the deploy script:

```sh
scripts/deploy.sh --no-pull
```

The script builds the image, stamps it with the build number (the number of commits, which goes
up with every change), commit and build time, starts the container and shows its log. The first
build takes several minutes; later ones reuse cached steps. A plain `docker compose up -d` also
works, but then the About page can't show which build is running.

## 4. Create the owner account

This is a one-time step. The account lives in `config/stark.sqlite`, so rebuilding or updating
Stark keeps it. You only see a setup code again if that file is deleted.

On first start, Stark prints a one-time setup code in its log:

```sh
docker logs stark
```

Open `http://<your-server>:<STARK_HOST_PORT>` (8080 unless you changed it), enter the code, and choose a username and a password of at
least 12 characters. The code proves that the person creating the account can see the server's
logs. A new code is printed each time Stark restarts until setup is done.

This release has one account, the owner. If you forget the password, stop Stark, delete
`config/stark.sqlite`, and start again. You'll get a new setup code, and you'll need to add your
servers again.

## 5. Add your servers

### Plex

Choose **Add Plex** and sign in with your Plex account in one of three ways:

- **Sign in with Plex** opens Plex's own sign-in page in a new tab.
- **Link code** shows a 4-character code to enter at [plex.tv/link](https://plex.tv/link) on any
  device that is already signed in to Plex.
- **Plex password** sends your Plex email and password, plus your two-factor code if you use one,
  to plex.tv once. Stark doesn't store the password.

Then pick a server. Stark needs a server you own, because monitoring uses the owner's access.

Stark tries the server's local addresses first, then its remote addresses, and uses Plex's relay
only when nothing else answers. Each server card shows which one it picked and how quick it was.

**Plex in Docker, or Stark stuck on relay.** Plex in a Docker container often reports its internal
container address (such as `172.17.0.2`) to plex.tv, which Stark can't reach, so Stark falls back to
relay. Give Stark the address yourself: when adding the server, fill in **Server address on your
network**, or later choose **Set address** on the server card. Enter the IP address or host name of
the machine running Plex and its port, for example `192.168.1.50:32400`. Stark checks that this Plex
server answers there before saving, and the card then shows "Your address" as the connection.
If Plex's **Secure connections** setting is **Required**, Stark uses the server's secure
`plex.direct` name for that address instead; if that is blocked by your router's DNS rebinding
protection, set Secure connections to **Preferred**.

**Plex Pass.** Without Plex Pass, Stark still shows what's playing, history and logs. Stopping
streams, messaging viewers, and CPU and bandwidth statistics need Plex Pass, and the server card
marks each of these.

### Silo

Stark needs an **unscoped admin API key** from Silo. Without admin access, Silo won't share its
logs or CPU and memory statistics, or let Stark stop and pause streams. The same key lets Stark
run and cancel Silo's scheduled tasks, scan libraries, restart Silo, and sign any account's device
out of Silo from Servers > Devices.

1. Sign in to Silo with an administrator account.
2. Find API keys in Silo's settings and create a key named "Stark".
3. Make it an account key, not a profile key. Silo never gives a profile key admin access.
4. Leave the scopes empty, so the key is unscoped.
5. Copy the key. It starts with `sa_` and Silo shows it only once.

In Stark, choose **Add Silo** and enter Silo's address (for example `http://192.168.1.20:8096`,
or `http://silo:8096` if both containers share a Docker network) and the key. Stark checks the key
can read the admin routes and the logs before saving it, and tells you what's missing if not.

You can revoke the key in Silo at any time; Stark then shows the server as needing sign-in.

Stark also opens Silo's live events socket, so Now Playing hears about streams starting, pausing,
resuming and stopping as they happen, and watch statistics see every play. Silo opens that socket
only for keys that hold a monitoring scope such as `admin:monitor:read`, and a full-access key
doesn't count. If Silo refuses, Stark logs "refused Stark's live connection" once, keeps checking
Now Playing by polling, and tries again every 30 minutes. To fix it, add a second key:

1. In Silo, open **API keys** and create a key with only the **admin:monitor:read** scope.
2. In Stark, open **Servers**, choose **Add live events key** on the Silo server, paste the key and
   choose **Save key**. Stark checks Silo accepts it before saving, and connects at once.
3. The server card then says "Live connection open".

## Apprise (optional)

Stark can send alerts, such as a stream starting, pausing or stopping, through an
[Apprise API](https://github.com/caronc/apprise-api) server. Apprise turns one notification into
messages for Pushover, Telegram, Discord, email and many other services. It is a separate container
and Stark works without it.


To run Apprise next to Stark, add it to the same Compose file:

```yaml
services:
  apprise:
    image: caronc/apprise:latest
    container_name: apprise
    restart: unless-stopped
    volumes:
      - ./apprise-config:/config
    # No ports needed: Stark reaches it over the Compose network.
```

Then set `STARK_APPRISE_URL: http://apprise:8000` on the Stark service. If you already run Apprise
in another Compose project, put both containers on a shared Docker network instead (see the
commented `networks` lines in `docker-compose.example.yml`).

Stark sends to Apprise's saved configurations (`POST /notify/<key>`), so save your notification
services in Apprise first, under a key such as `apprise`. Then in Stark open **Settings**, **Alerts
settings**, enter that key (and a tag if you only want some of the services), and choose **Send a
test**.

## Alerts

Most alerts are off until you turn them on in **Settings**, **Alerts**. The exceptions are the
changes you make in Stark itself (rating a title, the heart, adding to or removing from a
collection), which start on so you have a record of them. Each alert has two switches: **Apprise**
sends it through Apprise, and **Events** lists it on the Events tab of the Logs page. These alerts
cost your servers nothing when they're off; when Apprise is on, Stark reads the title's details
once to find its poster.

To include a title's poster with Apprise messages about it (streams, ratings, hearts, collections,
new in library on Plex and Silo, and Plex's On Deck, watched and rated), switch on **Attach posters** under **Apprise**. It is off by default.
Stark fetches the poster from your Plex or Silo server, one image per message, and uploads it to
Apprise as a file, so Apprise needs no access to your servers. Services that can't show images get
the text only.

| Alerts | Servers | Needs |
|---|---|---|
| Stream started, paused, resumed, stopped | Plex and Silo | Nothing extra |
| Server offline (two failed checks in a row), back online | Plex and Silo | Nothing extra |
| New on Plex | Plex | Plex Pass and the Plex webhook |
| New on Silo | Silo | Nothing extra. Stark checks each library's newest items every two minutes while it is on |
| New On Deck, Watched, Rated, New device, Database backed up, Database corrupted | Plex | Plex Pass and the Plex webhook |
| Library scan finished, Other task finished, Task failed (Silo only) | Plex and Silo | Nothing extra |

New on Plex and New on Silo are grouped: Stark waits until nothing new has arrived for the quiet
period (2 minutes by default, never longer than 15), then sends one message per show, such as
"The Summit (2023) · S01E01–E04, S01E06 added to Shows (5 episodes).", and one listing every new
movie. Both times are under **Settings**, **Notifications**, **New in library**, **Grouping**.
Something Stark already announced in the last seven days isn't sent again.

Stark sends at most 10 Apprise messages per alert in 10 minutes, so a large library scan doesn't
flood your phone. The Events page still lists every one.

## Plex webhook (optional, Plex Pass)

Plex Pass lets Plex send events to a URL. Stark gives you a URL with a long secret in it:

1. In Stark, open **Settings**, **Notifications**, and copy the **Webhook URL**. Open Stark at its
   network address (for example `http://192.168.1.50:8080`) when you copy it, because the URL starts
   with the address in your browser, and your Plex server must be able to reach it.
2. In Plex Web, signed in as the server owner, open the user menu at the top right, choose
   **Account**, then **Webhooks**.
3. Choose **Add Webhook**, paste the URL and choose **Save Changes**.
4. Play something for a moment. Stark's Plex webhook card shows when each server last sent one.

The secret is the only thing proving a webhook comes from your Plex server, because Plex doesn't sign
webhooks, so keep the URL private. If it leaks, choose **New secret** and paste the new URL into Plex.
Stark ignores webhooks from Plex servers you haven't added, and locks out an address after 10 wrong
secrets. When Stark later sits behind a reverse proxy, set `STARK_PUBLIC_ORIGIN` so the URL uses
that address, or keep using the LAN address if Plex is on the same network.

Plex also sends play, pause, resume and stop webhooks. Stark uses them to refresh Now Playing at
once; the stream alerts above come from Now Playing, so you don't get each one twice.

## Settings

All of these except the secret key can be set in `.env` (see `.env.example`).

| Variable | Default | What it does |
|---|---|---|
| `STARK_SECRET_KEY` | none | Base64 32-byte key that encrypts stored credentials. |
| `STARK_SECRET_KEY_FILE` | none | Path to a file holding that key, for Docker secrets. |
| `STARK_PORT` | `8080` | Port inside the container. |
| `STARK_HOST` | `0.0.0.0` | Address to listen on. |
| `STARK_CONFIG_DIR` | `/config` | Database and, if generated, the secret key. |
| `STARK_APPRISE_URL` | none | Apprise API server, such as `http://apprise:8000`. The configuration key and tag are set in the app. |
| `STARK_PUBLIC_ORIGIN` | none | The address people use behind a reverse proxy, such as `https://stark.example.com`. |
| `STARK_COOKIE_SECURE` | `false` | Set `true` when Stark is served over HTTPS. |
| `STARK_LOCAL_NETWORKS` | none | Networks whose devices use Stark without signing in, such as `192.168.0.0/24`. Comma separated. See below. |
| `STARK_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `notice`, `warning` or `error`. |
| `TZ` | UTC | Time zone for log timestamps and the 4 AM library count. |

## Load on your Plex and Silo servers

Stark is built to stay out of your servers' way:

- **Live connections.** Stark keeps one connection open to each server all the time: Plex's
  notifications websocket and Silo's events socket. These cost the server almost nothing while
  idle, and they tell Stark the moment a stream starts, pauses, resumes or stops, which watch
  statistics need to record every play.
- **Now Playing** reads each server's list of live sessions, a quick in-memory answer on both Plex
  and Silo. With a live connection, Stark reads it when the server reports a change, and otherwise
  only every 30 seconds while something plays (to refresh positions and bandwidth; the progress bar
  moves on its own in between) and every 60 seconds when nothing plays. Without a live connection
  it asks every 5 seconds while something plays and every 15 seconds otherwise. With nobody looking
  and no stream alerts, it asks once a minute. Any number of open browsers share one check.
- **Watch statistics** (Insights > Stats) come from Stark's own history, so opening them asks no
  server for anything. Stark records each play from the Now Playing checks above. From Silo it also
  imports the whole playback history once (in pages of 200), then reads only plays that ended since
  the last read: about 90 seconds after a stream ends, and every 30 minutes. From Plex it imports
  the finished views in Plex's own history once. Plex keeps no watch time for those, so Stark looks
  up each title's length once, at most 500 titles (10 requests of 50) every 30 minutes, until every
  imported play has one; after that it asks nothing more. Account names and emails are read every 6 hours,
  to link a person's Plex and Silo accounts. Silo posters on the statistics page ask Silo for a
  fresh poster link at most once per title every 30 minutes.
- **Server health (Insights; CPU, memory, network, GPU, disk)** reads a server every 5 seconds
  (Silo) or 6 seconds (Plex) while that tab is open and visible. Silo samples on its own schedule, so this read
  never probes hardware; Plex returns its own recent history, the same data the Plex dashboard
  draws. With nobody looking, Stark reads each server **once a minute**, so Server health can show the last
  12 hours, 24 hours or 7 days. Each minute is averaged and stored in Stark's database for 7 days
  (about 10,000 small rows per server). Viewing 12 hours, 24 hours or 7 days reads only that
  database, not the server.
- **Update monitoring** (Settings, off by default) never asks your servers. Once a day it asks
  plex.tv for its list of Plex releases, ghcr.io (GitHub's container registry, four small reads)
  for the build number and commit of Silo's newest `latest` image, and api.github.com for how far
  your build is behind it (at most two requests, well inside GitHub's limit of 60 an hour without
  a sign-in). Stark needs outbound HTTPS to those hosts, and to pkg-containers.githubusercontent.com,
  where ghcr.io keeps image details, for it to work.
- **The "…" menu on a Now Playing card** asks a server only when you pick something. Refresh
  metadata and Analyse start that one job on the server. Edit artwork reads the title's list of
  posters or backgrounds once when opened (Silo: at most 200), and each preview once as it scrolls
  into view; previews of provider images are fetched by Plex's photo transcoder (Plex) or by Stark
  from the provider (Silo). Item history and User history read only Stark's own history. Fix match
  asks the server's agents once per search (Plex `/library/metadata/{id}/matches`, Silo
  `match/search`), and the server downloads metadata once when you confirm a match.
- **Search** in the top bar asks each Plex server (`/hubs/search`, up to 10 titles per type) and
  each Silo server (one catalog search, up to 30 titles) once per search, only after you stop
  typing for half a second. The same search within 2 minutes is answered from the browser.
  Recent searches are kept in the browser only, and picking one runs it like typing it.
- **Media details links** (IMDb, TMDb, TVDB, Rotten Tomatoes, Open in Plex or Silo) are built from
  the ids Media details already reads. Plex is asked for its ids with the same request
  (`includeGuids=1`); for a Silo episode Stark reads its show once more for the show's ids.
- **Sign in with Plex or Silo** asks nothing until someone signs in. Then Stark asks plex.tv about
  the sign-in every 2 seconds, or the Silo server every few seconds, for at most 10 minutes, and
  reads the linked accounts once (plex.tv's answer is kept 10 minutes).
- **Release notes** come with the daily update check: Plex's notes are in the same plex.tv answer,
  and Silo's come from the same GitHub comparison. Nothing extra is asked.
- **Conversions** on the Servers overview: Stark asks each Plex server for its transcode sessions
  (`/transcode/sessions`) every 30 seconds, only while the Servers page is open. Silo is not asked.
- **Insights > Library** asks the server chosen with its Server control, only while that tab is open:
  - **Recently added** reads the newest 40 movies and episodes each time you open it.
  - **Libraries** reads the list of libraries when opened. Counts and sizes need every movie and
    episode read once (Plex 500 a request, Silo 200), so Stark does it the first time you open
    Libraries, then once a day from 4 AM in Stark's time zone (`TZ`), and when you press Count now.
  - **Browsing a library** (Library, Collections, a show's seasons and episodes) reads 100 titles
    at a time, the next 100 only as you scroll near the end. Filter lists are read when you open
    Filter, and a filter's values when you pick it. Refresh reads the first page again. Nothing
    is read while you aren't on these pages.
  - **Silo's catalog** (browsing, Media Details, posters) needs a household profile, so Stark asks
    Silo for the account's profiles once while it runs and remembers the primary one.
  - **Statistics** (resolutions) asks the server nothing: the counts come from the daily library
    count above, which now also notes each title's resolution.
- **Resource alerts** (high CPU, high memory, nearly full Silo disk) are the one exception: while
  one is switched on, Stark reads Silo every 30 seconds and Plex every 60 seconds, even with nobody
  looking. They are all off until you turn them on.
- **Logs.** Silo: Stark asks for new lines only, every 5 seconds, and only while the Logs page is
  open. Plex: while a Plex server's Logs page is open, Stark reconnects its one Plex websocket
  asking for every notification, log lines included (`filters=`), and reconnects it without them
  a minute after the page closes; nothing is polled. Downloading Plex's log files is a one-off request when you press the button.
- **Ratings.** Setting a rating is one request to the server. Your own ratings set elsewhere are
  read once a day: Plex lists each movie and TV library best rated first, 200 titles a page, and
  Stark stops at the first unrated title, so only the rated part is read; Silo lists the profile's
  ratings, and Stark looks up at most 100 titles a day it hasn't seen. Opening Media details
  updates Stark's copy of your rating from the answer it already reads. Insights > Ratings reads
  only Stark's database. With the same daily read, Stark also reads the ratings of each other
  person it holds a Plex token for (Plex Home users without a PIN, and people who sign in to Stark
  with Plex), one person after another, so ratings they make in Plex itself reach Stark even
  without a webhook.
- **Watchlist, Favorites and collections.** The heart and Add to Collection on Now Playing,
  History, History details and Insights > Library cost almost nothing per page: Stark asks about
  every title on the page in one request, reads each title's ids once (Plex: one read per 50
  titles; Silo: one per 200) and remembers them while it runs, and reads your Plex Watchlist (from
  plex.tv, not your server) or your Silo Favorites at most once every 10 minutes, only while a page
  asks. Changes you make elsewhere can take up to 10 minutes to show. Tapping the heart is one
  request. The collection list is read only when you open it: the library's collections and which
  ones hold the title, about two requests, plus one for each change.
- **"Media"** on Now Playing reads one row of shows and one row of movies for each shown server,
  as many titles as the row shows (5, 10, 20 or 30), sorted by the server: one request per library
  on Plex, one request on Silo. Shows sorted by newest episode read the newest episodes 100 at a
  time until there are enough shows (at most 5 requests per library, usually one). Each row is
  read when the page opens and then at most every 10 minutes while the page is visible. Nothing is
  read while the section is closed, turned off in Settings, or the tab is hidden.
- **Pictures** of people are read with the account names (every 6 hours: Silo asks for each
  account's profiles), and each picture is downloaded at most once a week, the first time a page
  shows it. Plex pictures come from plex.tv, not your server.
- **Transcoding streams** need the file's own details from the library. Stark reads them once per
  stream, not on every check.
- **Health checks** send one small identity request per connection address every 60 seconds.
- **History and Users** come from Stark's own history, like Insights > Stats, so opening them asks no
  server for anything. History Details' "i" (Media details) reads the server only when tapped.
- **Manage Users** asks only while that page is open: on Plex it reads plex.tv (your friends, their
  shares and pending invitations), not your Plex server; on Silo it reads the account list, the
  libraries and the invite codes once when opened, and one account when you tap it.
- **Posters, Media Details and cast** are fetched only when you open them. Browsers keep posters
  for an hour.
- **Activity, Tasks and Devices** on the Servers page:
  - **Plex activity** (scans, metadata refreshes, media analysis) arrives on the live connection
    that is already open, so nothing is polled. When Stark starts or reconnects it reads
    `/activities` once.
  - **Silo activity** reads Silo's task list and job list every 5 seconds, only while a Silo
    server's Activity tab is open.
  - **Tasks** reads Plex's Scheduled Tasks (Butler) or Silo's task list when the tab opens and
    every 30 seconds while it stays open.
  - **Devices** reads the list once when the tab opens and when you press Refresh. On Plex this is
    plex.tv's list of devices on your account, not your server. On Silo it is one request for each
    account's sign-ins, 4 at a time. Devices that played on a server come from Stark's own history.
  - **Task alerts** (library scan finished, other task finished, task failed; off by default): Plex reports these on the live
    connection, so nothing is polled. For Silo, while one of them is switched on, Stark reads Silo's
    task list every 60 seconds, even with nobody looking.
  - **Library actions** (scan, refresh metadata, analyze, empty trash) and maintenance buttons
    (clean bundles, optimize database, restart Silo) send one request when you press them.
- A browser tab that is hidden or in the background closes its live connection and stops the
  Server health and Logs asking, so it doesn't keep Stark checking often.

## Manage Users

Users > Manage users (the person-and-gear icon) lists who each server is shared with.

- **Plex.** Stark uses the plex.tv account you signed in with when you added the server, so that
  account must own the server. Changes go to plex.tv through the same endpoints Plex Web uses.
  Plex doesn't document them, so a Plex update could change them; Stark shows Plex's own error
  if one is refused. Restrictions (downloads, Live TV, camera upload, ratings and labels) belong to
  the friend, not the server: Plex applies them to every server you share with that person.
  Invitations are sent by email from Plex. Removing someone stops sharing that one server; your
  friendship and other shares stay.
- **Silo.** Stark uses the Silo API key you gave it, which must belong to an admin account (the
  unscoped key the Silo setup steps ask for already does). You can change an account's libraries
  and limits, set an age rating per profile, disable or delete an account, create an invite code to
  share (Silo's invited sign-up must be turned on in Silo for people to use it), or create the
  account yourself with a temporary password. Stark won't change or delete the server owner's
  account.
- **Select contact** uses the browser's contact picker, which only Chrome on Android offers. On
  iPhone, iPad and desktop browsers, enter the address by hand; after an invitation, Share sends
  the message through Messages, Mail or another app.

Every change is written to Stark's audit log. Temporary passwords are never stored or logged.

## Sign in with Plex or Silo

The sign-in page offers **Sign in with Plex** when Stark has a Plex server and **Sign in with Silo**
for each Silo server. Your username and password always work too.

- **Plex** opens plex.tv in a new tab. Approve Stark with your Plex account.
- **Silo** shows an 8-digit code and a link to Silo's approval page. Approve it with your Silo
  account. The Silo server has to be reachable from Stark.

Who gets in:

- **The owner**: the Plex account you used to add your Plex server, or the Silo account that created
  Stark's API key. Stark keeps no token from the owner's sign-in, and signs that Silo session out
  straight away.
- **Other people** whom an admin has allowed under Settings > Stark users (see below). Stark keeps
  their plex.tv token, or their Silo session, sealed with your secret key, so their ratings and
  hearts can act as their own account.
- **Anyone else** is refused with "can't use Stark yet. Ask an admin". A refused account counts as
  a failed sign-in, the same as a wrong password, and is written to Stark's audit log.

## Stark users

Settings > Stark users (admins only) lists everyone with an account on your Plex and Silo servers.
Nobody but the owner can use Stark until you allow them.

1. Turn on **Show everyone**, find the person, and turn on **Allowed**.
2. They open Stark and choose **Sign in with Plex** or **Sign in with Silo** with their own account.
   Plex shared users and Silo users both work. Plex managed (Home) users have no plex.tv sign-in of
   their own, so they pick their profile on a home-network device. Their ratings and hearts still
   act as their own Plex account: Stark gets their token through your Plex Home, as Plex's profile
   switcher does. If their Plex profile has a Plex PIN, they enter it once under Settings > Account
   > Plex profile.
3. To make someone an admin, turn on **Admin** as well. Only admins change who is allowed or who is
   an admin, and nobody can take their own access away.

What a person who isn't an admin sees:

- Only the servers their own account reaches, and on them only their own Now Playing, History,
  Users, statistics and Events.
- Ratings and the heart act as their own Plex or Silo account, and the alert names them (for example
  "Gavin rated Heat", or "Gavin added Heat to Watchlist"). That is true for admins too.
- No Settings for servers, alerts, Apprise, webhooks, links, updates or Stark users. Apprise
  messages and alert settings stay with admins.

**Admin-only functions** on the same screen opens groups of functions to everyone with **Open to
everyone**. Each starts admin-only. What people see is always limited to the servers their own
account reaches.

What people can see:

| Switch | What it covers |
| --- | --- |
| Server logs | Each server's own log on the Logs page |
| Everyone's history | Every play in History and its History details, not only their own |
| Everyone's Now Playing | Every stream on Now Playing |
| Everyone's statistics | Insights > Stats for everyone (with Everyone, Others and Me), every person's page, and everyone on Users |
| Everyone's events | Every event on the Events page: everyone's streams and ratings, server health, updates |
| Server details | Background activity, scheduled tasks, signed-in devices and conversions on the Servers page |

What people can do:

| Switch | What it covers |
| --- | --- |
| Stream control | Stop, pause and message streams |
| User management | Manage users, invitations, Link accounts, aliases and hiding people |
| Server management | Running and cancelling tasks and activities, maintenance, signing devices out, library actions |
| Metadata | Fix match, artwork, refresh and analyse |
| Collections | Add to and remove from collections |

Stark's own settings (servers, alerts, Apprise, webhooks and Stark users) and Manage users' email
addresses and invitations always stay admin-only.
Turning **Allowed** off signs that person out everywhere and deletes the tokens Stark kept for them.

## Skip sign-in on your home network

Set `STARK_LOCAL_NETWORKS` to let devices on your own network open Stark without signing in.
Devices anywhere else still sign in.

- While nobody but the owner may use Stark, these devices act as the owner, as before.
- Once you allow anyone else under Settings > Stark users, these devices show a profile picker
  instead, like Plex's and Silo's own. Admin profiles, the owner's included, ask for their PIN.
  Other profiles ask for one only if that person set one.
- Set your PIN under Settings > Account > Profile PIN (4 to 8 digits). The owner confirms with the
  password. An admin with no PIN can't be picked: sign in with Plex, Silo or the password, then set
  one. Five wrong PINs from one address within 15 minutes lock it out for 15 minutes, like wrong passwords.
- Tap your picture at the top right of any page and choose **Switch user** to return to the picker.

1. In `.env`, add your network, for example `STARK_LOCAL_NETWORKS=192.168.0.0/24`. Several
   networks are separated by commas. A single address such as `192.168.0.20` also works.
2. In `docker-compose.yml`, under `environment:`, add
   `STARK_LOCAL_NETWORKS: ${STARK_LOCAL_NETWORKS:-}` (the example file already has it).
3. Run `scripts/deploy.sh`. The log line `Devices on 192.168.0.0/24 use Stark without signing in`
   confirms it.

Things to know:

- While only the owner may use Stark, anyone who can join that network, including guests on your
  Wi-Fi, can do what the owner can, except change the password. Allowing other people and setting
  an owner PIN closes that. Keep guests on a separate network if that matters.
- Stark ignores anything wider than a `/8` and logs an error for entries it can't read.
- A request that came through a reverse proxy (it carries `X-Forwarded-For`, `Forwarded` or
  `X-Real-IP`) always signs in, because its address is the proxy's, not the viewer's.
- Opening Stark on the Docker host itself comes from Docker's own network, such as `172.17.0.1`,
  so it still signs in unless you list that address too.
- Changing the password still asks for the current password.

## Reverse proxy (later)

Stark is built to sit behind an HTTPS reverse proxy, which is the planned route for access from
outside your network. When you add one, set `STARK_PUBLIC_ORIGIN` to the public address and
`STARK_COOKIE_SECURE=true`, and have the proxy pass the `Host` header through unchanged. Until a
release documents and tests this, keep Stark on your LAN and don't forward its port on your router.

## Security notes

- Stark refuses requests from other websites (origin checks), sets a strict content security
  policy, and uses `HttpOnly`, `SameSite=Strict` session cookies.
- Five wrong passwords in 15 minutes lock sign-in from that address for 15 minutes.
- Sessions last up to 30 days, and end after 7 days without use. Changing the password signs out
  every other browser.
- Plex tokens and Silo keys are encrypted at rest and never sent to the browser.

## Updating

Run the deploy script. It pulls the latest code, rebuilds, and restarts Stark:

```sh
scripts/deploy.sh
```

Your account, servers and settings are kept. The database is migrated automatically on start.

**Version and build.** The version (such as 0.1.0) changes only when a release is made, and the
Changelog page shows what each release contains. The build number goes up with every change pushed
to git. Both are shown in the sidebar and on the About page, with the commit and build time.
