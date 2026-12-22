# Changelog

All notable changes to Stark are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and Stark uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Every change adds a line under **Unreleased**. A release moves those lines under
the new version number and date, and is tagged `vX.Y.Z` in git.

## [Unreleased]

## [0.13.0] - 2026-12-22

### Added

- Stark is now open source under the GNU Affero General Public License v3.0. The About page names the
  licence and links to the source code.
- **New on Silo**: an alert for movies and episodes added to a Silo library, like Plex's. While it
  is on, Stark asks each Silo server for the newest items in each library every two minutes (one
  small request per library and type). The first check only notes where each library stands.
- Settings > Notifications has a new **New in library** group holding New on Plex and New on Silo,
  with a **Grouping** choice: send after nothing new for 1, 2, 5 or 10 minutes (2 by default), but
  never wait longer than 5, 10, 15, 30 or 60 minutes (15 by default).

### Changed

- New-media alerts are grouped. Stark holds them until nothing new has arrived for the quiet
  period, then sends one message per show listing every new episode, with season and episode
  numbers padded to two digits, gaps shown and a tally, for example
  "The Summit (2023) · S01E01–E04, S01E06 added to Shows (5 episodes)." A single episode keeps its
  title. New movies in the same window become one message that lists each one, for example
  "3 movies added to Movies: Heat (1995), Dune (2021), Alien (1979)." A copy in two libraries is
  listed once. The Events page gets the same single entry.
- When Plex's webhook names only the show (Plex does this whenever one scan finds more than one
  episode), Stark asks Plex once for that library's 100 newest episodes and picks the show's new
  ones, so the message still says which season and episodes arrived. If Plex can't be asked, the
  message names the show alone, as before.
- Stark remembers what it announced for seven days, so a repeated webhook or check for the same
  episodes or movies sends nothing.
- New-media messages read "added to Shows" instead of "was added to Shows".
- The README, roadmap and decision records say what Stark covers and what release 1.0 needs, and
  examples use neutral server names and addresses.
- Every pull request is scanned for tokens, keys and passwords, in every commit, and git ignores more
  kinds of key and settings file.

## [0.12.0] - 2026-12-03

### Changed

- "Just added" at the end of Now Playing is now **Media**, with a **Shows** row and a **Movies** row
  for each server. Each row has a sort menu: Last episode added (shows only), Date added, Release
  date or Rating (Plex's audience rating; Silo's TMDB rating), and an arrow button that switches
  between newest (or highest) first and oldest (or lowest) first. The line under each poster shows
  the value it's sorted on: the newest episode and when it arrived, the date added, the release
  date or the rating.
- Stark remembers the sort you last picked for each row in this browser. Settings > Playing sets
  the default sort for Shows (Last episode added, newest first) and Movies (Date added, newest
  first), and how many posters each row shows (5, 10, 20 or 30; 10 by default). Changing a default
  puts that row back to it.
- Insights > Stats > Ratings: the list of rated titles has a sort menu (Rating, Title, Year
  released or Date rated) and an arrow that reverses it. Ties go to the higher rating, then the
  title A to Z. With all ratings it starts at Rating, highest first; with one star rating picked,
  at Year released, newest first. Stark remembers your last choice for each. To go back to all
  ratings, tap the picked rating again (the "All ratings" link is gone). The section follows the
  page's Movies or TV and Everyone / Others / Me filters.
- Insights > Library > a library's titles has a Sort button next to Filter: Title (the default,
  with the letter index), Last episode added (shows), Date added, Release date or Rating, in
  either order. Sorting is done by Plex or Silo and works with a filter. Stark remembers the
  sort for movie and show libraries separately in this browser.
- Insights > Stats: Ratings now comes right after Activity (before Titles), and its chip in the
  section bar moved to match.
- Filter buttons show the selected choice in Stark's blue, like its switches: the Insights filters
  (period, Movies or TV, whose plays, Plays or Duration), Server health ranges, Logs levels, the
  Plex update channel, the collection picker and the Appearance choice in Settings.
- On a computer (a wide window), the sidebar can shrink to just its icons. The button at its
  bottom switches between icons only and icons with names, and Stark remembers your choice in this
  browser. Hover an icon for its name. Phones and iPads in portrait keep their menu as before.
- Settings has an Expand all / Collapse all button at the top right, like Insights, that opens or
  closes every Settings group at once. Settings > Notifications has its own button that opens or
  closes just the notification groups.
- History: each day is a heading you can tap to fold or unfold that day's plays, and shows how many
  plays it has. The Expand all / Collapse all button at the top right folds or unfolds every day.

### Fixed

- iOS Home Screen app: after opening **Media** on Now Playing and scrolling, the tab bar could
  drift up into the page instead of staying at the bottom of the screen.
- iPhone: the tab bar's icons and labels sit closer to the bottom of the screen, and the header
  leaves a little more room under the status bar.
- Settings > Notifications: opening the Plex webhook setup steps also opened the Plex webhooks
  alerts group, and the other way round. Each now opens on its own.
- Insights > Stats > Ratings with Others, for someone who isn't an admin but may see everyone's
  stats, also counted their own ratings.
- The shows row could show fewer than 10 shows, and a different number on two devices. It was
  built from the 40 newest episodes, so one show adding a season at once crowded out the rest, and
  two browsers that read the server a few minutes apart could see different counts. Rows are now
  read as shows and movies, sorted by Plex or Silo, so a row has as many shows as it asks for.

## [0.11.0] - 2026-12-03

### Changed

- A Servers button at the top right of every page replaces the row of servers in the header. Its
  dot shows the worst server health (green, amber or red). Tap it for every server grouped by kind
  (Plex, then Silo, with Jellyfin later), each with its health, Local or Remote and ping time; tap
  a server to open its card on the Servers page.
- The header's right side is now Search, Servers and your profile. The light/dark button is gone
  from the header; choose the appearance in Settings (the sign-in page keeps its button).
- Search opens as a field in the title bar instead of a separate sheet, with results in a panel
  underneath (full screen below the bar on a phone). On larger screens the field sits at the right,
  next to the Servers and profile icons. Escape, the ✕ or a tap outside closes it.
- The All servers choice in every page's Server control uses the same server-rack icon as the header
  and the Servers tab, in place of the stacked layers.
- The same title kept in two Plex libraries (say Movies and Movies 4K) shows once: in Ratings (one
  row per title per person on each server; servers stay separate), in Just added and Insights >
  Library > Recently added (naming both libraries), and in search results (one result per server
  listing both libraries). History details already counted plays of every copy together.
- Insights > Stats has a Collapse all / Expand all button at the end of the section chips (it stays
  in place while the chips scroll on a phone). Tapping a chip for a folded section opens it. The
  note about how Stark records plays at the bottom of Stats is gone.
- Each Insights > Stats section has its own icon, on its chip and its heading: Overview (dashboard),
  Activity (calendar clock), Titles (clapperboard), People (people), Playback (screen) and Ratings
  (star).
- History has the same filters as Insights > Stats: time period (24h, 7d, 30d, 90d, Year, All;
  History starts at All), Movies & TV / Movies / TV, and Everyone / Others / Me for people who can
  see everyone's plays. They replace the filter menu next to the Server control. On a phone, Movies
  or TV and whose plays fold behind one button, as on Stats.
- Logs > Events has the same time periods (24h, 7d, 30d, 90d, Year, All; starts at All) and now
  pages back through every stored event (Stark keeps the last 2,000) instead of stopping at the
  newest 100. Server logs stay a live tail, since a date range would mean reading whole log files
  from Plex or Silo.
- Insights > Server health and Insights > Library move their notes from the bottom of the page to an
  ⓘ next to the server's name: how often Stark reads the server (and, for Plex, why there's no GPU
  or disk chart), and when libraries were last counted and how many are hidden.
- Add to collection has a search field that filters the list as you type (ignoring case and
  accents). When nothing matches, it offers to make a collection with that name.
- A collection whose poster is missing or doesn't load shows a grey card with the collection icon
  instead of a broken image.
- Now Playing has the same Collapse all / Expand all button, next to the Server control, which opens
  or closes the stream details on every card shown. Each card's own chevron still works on its own.
- Stark reads the ratings of everyone else on a Plex server once a day, as it does yours, when it
  holds their Plex sign-in or can get it without a PIN through your Plex Home. A rating whose
  webhook never arrived, or was lost, still shows.
- Search history: a clock in the search field lists your recent searches; tap one to search for it
  again. A search is remembered when you press Enter or open a result. Settings > Search sets how
  many are kept (Off, 5, 10, 20 or 50; 10 by default) and clears them. Kept in this browser,
  separately for each person using Stark on it.
- The phone tab bar gains Servers: Now Playing, History, Insights, Users, Servers, More. Servers
  moves above Logs in the sidebar to match.
- README, roadmap, deploy guide and access decision record brought up to date, with new and
  refreshed screenshots (Servers menu, Events, Add to collection).

### Fixed

- A rating someone else made in Plex (a Plex Home user or a friend) was kept as the owner's own
  rating, because Stark read Plex's "owner" flag, which is set on every event the owner's webhook
  sends. Stark now uses the account that rated. The wrongly kept rating then vanished at the next
  daily read of the owner's ratings, or when the owner opened the title.

- The heart and Add to Collection buttons are stacked, heart on top, on every page and screen
  size: Now Playing, History, History details and Insights > Library. On a Now Playing card they
  sit under the ⋮ menu, the heart beside the subtitle and the collection button beside the stars.
- The Plex "Rated" alert (from Plex's webhook, for ratings made in Plex) shows stars like Stark's
  own rating alert: "Rated ★★★½ on RIVENDELL." Both rating alerts show only the stars, without
  "(3.5 of 5 stars)" after them.
- Now Playing no longer shows the "Updates as streams start…" note under the streams.

## [0.10.0] - 2026-12-02

### Added

- Other people can use Stark. Settings > Stark users lists everyone with an account on your Plex
  and Silo servers; turn on Allowed and they sign in with their own Plex or Silo account. Nobody
  but the owner can use Stark until an admin allows them. Plex managed (Home) users have no
  plex.tv sign-in, so they pick their profile on a home-network device.
- Ratings and the heart for Plex managed users act as their own Plex account: Stark gets their
  token through the owner's Plex Home, as Plex's profile switcher does, and keeps it. A profile with
  a Plex PIN connects once under Settings > Account > Plex profile.
- Several admins. Turn on Admin for an allowed person. Only admins change who is allowed or who is
  an admin, and nobody can take their own access away. Taking someone's access away signs them
  out everywhere and deletes the tokens Stark kept for them.
- Admin-only functions in groups (stream control, user management, server management, metadata,
  collections and monitoring), each of which an admin can open to everyone. Stark's own settings
  (servers, alerts, Apprise, webhooks, links, updates and Stark users) always stay admin-only, and
  the server refuses anything a person isn't allowed to do, whatever the page shows.
- A profile picker on home-network devices (`STARK_LOCAL_NETWORKS`) once anyone besides the owner
  may use Stark. Admin profiles ask for a 4 to 8 digit PIN; other people can set one too. Set it
  under Settings > Account > Profile PIN. Switch user, from your picture at the top right, goes
  back to the picker.
- Your picture at the top right of every page, next to the appearance button. Tap it for who is
  signed in, Switch user and Sign out. The owner's picture is their own Plex or Silo account's.
- Pictures on the profile picker, with an admin badge on admin profiles.
- Settings > Account shows who is signed in and their role.

### Changed

- A person who isn't an admin sees only the servers their account reaches, and only their own Now
  Playing, History, Users, statistics and Events. Admins still see everyone's.
- "Everyone's history" under Settings > Stark users > Admin-only functions: opened to everyone, it
  lets people see every play in History on the servers their account reaches, not only their own,
  so they can find something to watch and heart it. Me and Others then mean them.
- "Everyone's statistics": Insights > Stats for everyone on a person's servers (Everyone, Others
  and Me, where Me is them), every person's page, and everyone on the Users page.
- "Everyone's events": every event on the Events page about a person's servers, and Stark's own.
- "Server details": the Servers page's Activity, Tasks and Devices and Conversions, to look at.
  Running, cancelling and signing devices out stay with Server management.
- Settings > Stark users lists the switches under "What people can see" and "What people can do",
  each labelled Open to everyone.
- "Everyone's Now Playing" does the same for Now Playing: every stream on their servers. Stopping
  or pausing someone's stream is still Stream control.
- Insights > Stats > Playback and Ratings show everyone's streams and ratings on the servers a
  person reaches, since they name no one. The rest of their statistics stay their own.
- Ratings and the heart act as the signed-in person's own Plex or Silo account, admins included,
  and their alerts name who made the change ("Gavin rated Heat", "Gavin added Heat to Watchlist").
  Collection changes are named the same way.
- Controls a person may not use are hidden: server settings, Stop, pause and message, Fix match,
  artwork, refresh and analyse, collections, library actions, Manage users, Link accounts, aliases,
  hiding people, the server log, Choose alerts and Clear events.
- Everyone sees Insights > Server health, and every library's ⋯ menu offers Library, Collections
  and Statistics to everyone. Scan, Refresh, Analyse, Empty trash and Stop scan need Server
  management.
- While only the owner may use Stark, home-network devices still act as the owner without
  signing in, as before.

## [0.9.0] - 2026-12-02

### Added

- Alerts for the heart and for collections: "Hearted in Stark" and "Heart removed in Stark"
  (your Plex Watchlist or Silo Favorites), and "Added to a collection" and "Removed from a
  collection" (making a new collection for a title counts as adding it). Each has its own Apprise
  and Events switches in Settings > Alerts, under "Ratings, hearts and collections", and the
  Apprise message carries the title's poster when posters are on.

### Changed

- "Rated in Stark" and the four new alerts start on, sent to Apprise and listed under Events, so
  changes you make in Stark leave a record without any setup. Every other alert still starts off.
  An alert you have already switched off stays off.
- "Rated in Stark" messages now carry the poster for Silo titles too, not only Plex.

## [0.8.0] - 2026-12-02

### Added

- A heart on Now Playing cards, History rows, History details and Insights > Library cards. On a
  Plex server it puts the title on your Plex Watchlist; on a Silo server it adds it to your Silo
  Favorites. Filled means it's there already; tap again to take it off. The Watchlist and Favorites
  take movies and shows, so on an episode the heart is its show's. Stark acts as the account it
  signs in with, so this is your list, never the viewer's. A Plex title matched with an older
  agent (not Plex's own) can't go on the Watchlist, so it shows no heart.
- Add to Collection (the stacked-cards button) in the same places. It lists the regular
  collections in the title's library with their posters, ticks the ones that already hold it,
  and adds or removes the title with a tap. New collection makes one holding the title. Smart
  and imported (TMDB, MDBList) collections fill themselves, so they aren't listed. On Plex an
  episode offers its show or its season, and season pages and rows can be added too; Silo keeps
  only movies and shows in collections.
- "Just added" at the end of Now Playing, after any streams: the 10 newest shows
  (each show once, by its newest episode) and the 10 newest movies on each server shown, as
  posters you can scroll. Tap one for its Media details. The line above it closes and opens it,
  and Settings > Playing turns it off. It follows the Server control, so All shows every server.
- Rate season and Rate show at the top of a Now Playing card's ⋮ menu when an episode is playing,
  above a separator. Each opens the season's or show's stars. Silo rates shows but not seasons,
  so a Silo episode offers Rate show only.
- History rows carry the title's id, so the heart and collection button can act on them.

### Changed

- Silo's reason for refusing a change (such as a rating) now shows as it is, not as "The server
  didn't answer".

## [0.7.0] - 2026-12-02

### Added

- Star ratings, half stars included, on Plex and Silo. Tap the stars on a Now Playing card, in
  History details or in Media details (from History, Library, search and Insights). The left half
  of a star gives half a star, and the × clears the rating. Stark rates as the account it signs in
  with, so these are your ratings.
- Rate a show or a season as well as an episode. Next to an episode's stars in Media details and
  History details, the ⋮ menu rates its season and its show. In Insights > Library, a show's page
  rates the show and a season's page rates the season. Insights counts them under TV, labelled
  Show or Season. Silo rates only movies and shows, so for a Silo episode Stark offers the show's
  stars instead, and Silo seasons have none.
- Insights > Stats > Ratings: how many titles have each rating, movies and TV apart, the average,
  and who rated. Tap a rating to list its titles; tap a title for its Media details. Your own
  ratings come from Plex and Silo (read once a day). Other people's come only from Plex's rating
  webhook (Plex Pass), as Silo doesn't share another account's ratings.
- A "Rated in Stark" alert (Settings > Notifications > Ratings) for Apprise and the Events page,
  off by default. When you rate a Plex title in Stark, Plex's own "Rated" webhook alert for it is
  skipped, so you hear about it once.
- People's pictures from Plex (plex.tv) and Silo (the account's main profile) in place of their
  initials, on Users, a person's statistics and Now Playing cards. Stark fetches each picture at
  most once a week and keeps it, so pictures don't ask the servers again on every visit.

### Changed

- Logs: API request lines (Plex and Silo log every request, Stark's own reads among them) are
  hidden by default. "Hide API requests" turns them back on. A request that ends in a warning or
  error always shows, and request lines now show the method, path and status when Silo gives them.
- Update monitoring checks again as soon as a server reports a new version (you updated it) and
  once after Stark starts, instead of waiting for the day to pass.
- Update monitoring compares Silo with the newest image Silo has published (`latest`), not with
  the newest commit on Silo's main branch. Silo publishes an image only after its tests pass, so
  main is often many commits ahead of anything you can pull. Stark reads that image's build number
  and commit from its labels on GitHub's container registry (ghcr.io). Commits waiting for an
  image are mentioned separately.
- Check now shows that it's checking, then the result ("everything is up to date" or how many
  servers have an update).

### Fixed

- History missed plays from apps that reuse their session id, such as many Plex apps on Android
  TV, and from autoplay into the next episode: the new play overwrote an old one instead of being
  added. Each title now gets its own play. Silo's last 7 days are read again once, to bring back
  any Silo plays this hid. Plex plays that were lost can't be brought back.
- Logs showed nothing for Plex. Plex sends its log only to a connection that asks for it, so
  Stark asks for it on its one Plex connection, only while a Plex server's Logs page is open (and
  for a minute after), and reads the lines in the form Plex sends them.
- Now Playing: showing a card's stream details opened every card. Each card opens on its own
  again; Settings still sets how new cards start.
- Rating a Silo title failed: Silo wants ratings to name a household profile, so Stark now acts as
  your primary profile, as it already does for Media details. When a server refuses a rating, the
  stars now say why.
- Media details failed for Silo titles whose video track reports Dolby Vision as text (Silo now
  sends a profile name where it used to send true or false).
- A rating could show its earlier value after you changed it: Plex's rating webhook for Stark's own
  change no longer overwrites it, a webhook without a rating no longer clears one, and what Plex
  or Silo reports when a title opens always wins.
- Pictures for Plex Home (managed) users, including ones the server's account list leaves out, and
  for accounts whose plex.tv picture is from Gravatar.
- Silo titles whose ids contain ":" were sent to Silo encoded twice, so Edit artwork, Refresh
  metadata and Fix match could fail for them. Their posters in History and Stats show again too.

## [0.6.0] - 2026-12-01

### Added

- Sort on Users (the arrows at the top right): Most watch time, Most plays (Movies and TV
  together), Last watched or Alphabetical. Stark remembers the choice.
- A "…" menu on each Now Playing card, like Plex Dash: Item history, User history, Edit artwork,
  Media details, Refresh metadata, Analyse (Plex) and Stop playback.
- Edit artwork: the posters and backgrounds Plex or Silo offers for a title, with the one in use
  marked, and an upload of your own JPEG, PNG or WebP image (up to 10 MB). Nothing changes until
  you press "Use this poster". For an episode you choose the show's artwork or the episode's.
- History can show one person's plays (User history on a Now Playing card), with a chip to go
  back to everyone.
- Sign in with Plex or Silo on the sign-in page. Plex: approve Stark on plex.tv with the Plex
  account you added your Plex server with. Silo: approve the 8-digit code in Silo with the account
  that owns Stark's API key. The username and password still work, and devices on
  `STARK_LOCAL_NETWORKS` still skip sign-in.
- Fix match, in the "…" menu on a Now Playing card and in search results: search the server's
  agents by title and year, then confirm the right movie or show. An episode is matched through its
  show. Works for Plex and Silo.
- Search in the top bar, next to the light and dark button (or press `/` or Ctrl+K): movies, shows
  and episodes on every server and in every library at once. Results open Media details.
- Links in Media details: Open in Plex or Silo, IMDb, TMDb, TVDB and Rotten Tomatoes. Settings >
  Links turns each one off or on, for every device.
- Release notes: "Update available" opens what changed. For Plex, the new release's own notes;
  for Silo, each change on Silo's main branch since your build.

### Changed

- One Server control, the same on every page and always at the top right, replaces the server
  drop-down in the top bar, the "This server | All servers" toggle on Now Playing, the
  "All | Silo | Plex" buttons on Stats, and the server choices in the History and Users menus.
  Now Playing, History, Users, Stats and Events offer All servers; Library, Server health, Logs
  and Manage users show one server at a time. Stark remembers one choice for every page.
- The top bar now shows every server's health and connection; tap it to open Servers.
- Stats picks servers by name instead of by type, so two Plex servers can be told apart.
- Servers no longer has "Make active", as each page picks its server itself.
- A new README with screenshots, a server support table, architecture diagrams, build and
  deployment steps, and a guide for contributors.

### Fixed

- Now Playing cards no longer run past the right edge of a phone screen.

## [0.5.0] - 2026-12-01

### Added

- Insights, one menu in place of Monitor and Features, with three tabs: Stats, Library and
  Server health. On a phone the tabs are Now Playing, History, Insights, Users and More.
- Insights > Stats brings Watch stats, Graphs and Top Played together in five sections, with a
  bar to jump between them and a fold on each: Overview (totals, plays or watch time over time,
  concurrent streams), Activity (day of the week, peak hours, when users are active), Titles (the
  top 10 movies and shows by plays and by viewers, plays by library, recently watched), People
  (the 10 most active users) and Playback (stream quality, transcode reasons, direct play by
  device, resolution changes, platforms, bandwidth).
- Stats filters: the last 24 hours, 7, 30 or 90 days, a year or all time; all servers, Plex or
  Silo; Movies and TV, Movies or TV; Everyone, Others or Me; and charts by plays or by duration,
  with Movies and TV stacked. The last 24 hours shows each hour.
- Users > Link accounts (the link icon on Users) for joining a person's Plex and Silo accounts and
  setting aliases, which used to be Watch stats > Users.
- Activity, Tasks and Devices tabs on each server card on the Servers page.
- Activity: what the server is doing in the background, such as a library scan, a metadata
  refresh, media analysis or preview thumbnails, with progress and Cancel where the server allows
  it. Plex reports it on the live connection; Silo shows running tasks and jobs.
- Tasks: Plex's Scheduled Tasks and Silo's tasks, with their schedule, last run and result, next
  run, and Run and Stop. Maintenance buttons: Clean bundles and Optimize database on Plex, Restart
  Silo with an optional message to people watching.
- Devices: on Plex, the devices signed in to your Plex account, with Remove (Stark and servers
  can't be removed); on Silo, every account's signed-in devices, with Sign out. Both also list
  every device that played on that server, with who used it and when. Search covers name,
  platform, person and address.
- A "…" menu on each library in Insights > Library: Scan, Refresh metadata, Analyze and Empty
  trash (Plex), and Cancel scan.
- An alias for each person, set from their stats page or Users > Link accounts. Stark shows the alias
  everywhere, including Now Playing, History, Users, Manage users and alerts, with the account
  name beside it where it helps.
- Settings > Notifications > Scans and tasks: Library scan finished, Other task finished (routine
  housekeeping such as Plex processing subscriptions or Silo cleaning images, which runs often),
  and Task failed. All are off until you switch them on.
- Attach posters (Settings > Notifications > Apprise, off by default): Apprise messages about a
  movie or show carry its poster. Stark fetches the poster from your server and uploads the image
  to Apprise, so Apprise never needs access to Plex or Silo.
- Insights > Library shows the total space used by the libraries shown. The refresh button at the
  top right counts every library again now (it was the Count now button at the bottom).
- Hide on each person in Users (the eye at the top right of their card). Hidden people leave the
  list and its totals until you tap the hidden count to show them. Their plays still count in
  watch statistics and History, and nothing changes on Plex or Silo.
- Most concurrent streams in Insights > Stats > Playback: the most streams, transcodes, direct
  streams and direct plays at the same moment in the period, each with when it first happened,
  from Stark's own history (asks no server).
- Library ages in Insights > Library read in years and months, such as "1 year 6 months old".
- Now Playing shows the subtitle being streamed, as "English (SRT)", below Audio and above
  Container, on each stream's card and in its details, for Plex and Silo, with forced, SDH,
  external file and burned in where they apply.
- Library browsing: the "…" on each library in Insights > Library now opens Library, Collections
  or Statistics, above Scan library files and the other library actions.
  - Library lists every movie or show A to Z, with the letter you're scrolling through (# for
    titles that start with a number), Filter and Refresh at the top right. Tap a movie for its
    details, or a show for its seasons, then episodes, then an episode's details.
  - Filter offers every filter Plex has for the library (Actor, Director, Genre, Country, Year,
    Decade, Resolution, Audio language and more), each with its list of values, plus yes/no
    filters such as Unwatched. Resolution is always offered on Plex, even when Plex doesn't list it: movies by their
    own resolution, shows by their episodes' (Episode resolution), to find low-resolution titles.
    Silo offers Genre, Decade and Content rating, the filters its API documents.
  - Collections lists the library's collections with poster, name and item count; tap one for its
    titles.
  - Statistics shows a donut of the library's video resolutions (4K, 1080p, 720p, SD and so on),
    with counts and percentages.

### Changed

- Plays imported from Plex's own history count as the full length of what was watched, in Stats
  and Users, because Plex keeps no watch time. Stark looks each title's length up once, a few
  hundred titles every 30 minutes, and remembers it.
- Graphs and Top Played no longer read your server's play history: they come from Stark's own
  history, like the rest of Stats, so opening them asks Plex and Silo for nothing.
- Old Monitor and Features links and bookmarks open the matching Insights tab.
- Each server card on the Servers page opens and closes from the arrow at its top right. Closed,
  it shows only the name, version and Online line (and any warning). Stark remembers it per server
  in this browser, and a closed card stops its Activity, Tasks and Devices tabs asking the server.
- "What Stark can do here" on each server card opens and closes, and starts closed.
- Settings > Notifications now holds the alerts, Apprise and Plex webhook settings itself, instead
  of a button to a separate Alerts page. Old links to the Alerts page open it there.
  Each alert group, Apprise and the Plex webhook open and close on their own, with a summary such
  as "2 of 4 on" while closed.
- Logs > Events shows the server chosen at the top, plus Stark's own events. The chip at the top
  left switches to All servers and back, and Clear clears only the events shown.
- Settings lists Account above System.
- The "When users are active" heatmap uses GitHub's contribution greens, in four steps up to the
  busiest hour, with GitHub's dark-theme greens in dark mode.

### Fixed

- Count now in Insights > Library showed "The string did not match the expected pattern" in Safari,
  though the count still ran. Requests the server answers with no body no longer show an error.
- Silo titles had no posters in Insights > Stats (Titles, Recently watched) and History. Stark now
  finds a Silo title's poster in Silo's admin catalog, which its admin key can read, and remembers
  each one (or that there is none) for 30 minutes so a long list doesn't ask Silo again.
- The Statistics donut was clipped at its edges.
- Browsing a Silo library failed with HTTP 422. Silo's catalog acts for a household profile, so
  Stark now names the account's primary profile (looked up once per server while Stark runs).
  Silo's Media Details and posters use the same fix. When Silo refuses a request and says why,
  Stark now shows Silo's reason instead of only the status code.
- An Apprise message with a poster that Apprise refuses (HTTP 400) is sent again without the
  poster, so the alert still arrives, and the log records Apprise's reason.
- Library scan finished alerts no longer end with the last folder Plex looked at (such as
  "Godzilla (1998) {tmdb-929}"), which read as if only that title had been scanned.

## [0.4.0] - 2026-11-30

### Added

- History, a new page: every play on every server, newest first and grouped by day, with search.
  The filter at the top right shows Everyone, Others or Me (the owner account on each server and
  any accounts linked to it), and narrows to one server.
- History Details: tap a play to see every time that title was played, on Plex and Silo together:
  who, when, how long and how far, the device and app, direct play or transcode with the reason,
  on or outside your network, and which server. The "i" at the top right opens Media details.
- Users, a new page: everyone with an account on your servers, one card per person even across
  Plex and Silo, with their Movies and TV watch time, plays and when they last watched. Search,
  a period filter (last 24 hours, 7, 30 or 90 days, last year, all time), a server filter, and a
  summary of users, total plays and total duration. A card opens that person's watch stats.
- Manage users (the icon at the top right of Users), for Plex and Silo: who each server is shared
  with, pending invitations with Cancel, and for each person their libraries and restrictions with
  Cancel and Save, and removing their access. Plex restrictions: downloads, Live TV, camera upload,
  and movie and TV limits by rating and label. Silo: account on or off, downloads, transcoding,
  streams and transcodes at once, highest quality, remote bitrate, and an age rating per profile.
- Invite friend (+): on Plex by username or email, with Plex sending the email; on Silo by an invite
  code to share or by creating the account with a temporary password. "Select contact" picks from
  the device's contacts where the browser allows it (Chrome on Android); everywhere else "Enter
  manually", and Share or Copy sends the invitation message.

### Changed

- Features > Graphs shows Movies in pink and TV in orange so the two are easy to
  tell apart. The Users cards use the same colours.
- The phone tab bar is now Now Playing, History, Monitor, Features and More. More lists Users,
  Logs, Servers, Settings and About. The sidebar lists every page.

## [0.3.0] - 2026-11-30

### Added

- Monitor page: CPU, RAM and network charts over the last 1, 5, 15 or 30 minutes, for the whole
  system and for Plex Media Server or Silo itself, with a readout at the pointer and a table view.
  Each chart has its own colours, and Plex and Silo have different colours for their own line.
  Plex shows bandwidth sent to players on your network (LAN) and outside it (WAN) (Plex Pass). Silo also shows GPU use (busy, video
  engine, hardware streams, VRAM) and free space on the transcode folder and each library disk.
  Stark reads a server only while the page is open and keeps 30 minutes in memory.
- Logs page with two tabs: Events (the alerts you send to Stark) and Server log for Plex and Silo,
  with a level filter, a text filter, following new lines, and a Live badge while Plex's live feed
  is connected. Plex's log files can be downloaded as a zip.
- Watch stats, a tab on Monitor next to System: plays over time, watch time, concurrent streams,
  plays by day, peak hours, when users are active, stream quality, why streams transcode, direct
  play by device, resolution changes, bandwidth, top platforms, most watched and most popular
  movies and shows, most active users and recently watched. Overview, Users and Libraries views,
  for a week, month, year or all time, and for all servers, Plex or Silo.
- Watch stats pages for each title and each user. Every movie and show in the top 5 lists, in
  Recently watched and in Users opens its own page: plays, watch time, viewers, rewatches, who
  watched and how far they got, plays over time, most watched episodes, stream quality and every
  play. A user's page has their accounts, charts, platforms, most watched shows and movies, devices,
  IP addresses and recent plays. Most active users shows the top 5, and the period and servers you
  picked carry over to these pages and back.
- The user's name in a stream's Stream details opens that user's watch stats.
- Monitor > System has a calendar button, top right, to show Realtime, the last 12 hours, the last
  24 hours or the last 7 days. Stark reads each server once a minute in the background for this
  and keeps 7 days of readings.
- Settings > Update monitoring (off by default): once a day Stark checks plex.tv for a newer Plex
  Media Server, on the public or beta (Plex Pass) channel, and compares Silo's build with the newest
  commit on Silo's GitHub repository. Each server card shows its version and whether it's up to
  date, and a new Update available alert can go to Apprise or Events.
- Servers page overview: streams, transcodes, conversions and bandwidth for each server. Streams,
  transcodes and bandwidth come from what Stark already knows. Conversions are Plex's background
  transcodes (Optimize, Downloads and Sync), read every 30 seconds only while Servers is open; Silo
  has none and shows Not available.
- New Features menu, after Monitor, for the server in the header:
  - Graphs: plays or watch time, movies and TV stacked, by date, month and day of the week, and
    the top 10 users, over 30 days, 90 days or a year.
  - Libraries: each movie and TV library as a card with its counts, such as "240 shows (8,912
    episodes)", size on disk, age and a faint backdrop, with search. Order and hide lets you
    reorder and hide libraries; Stark keeps that, not the server. Plex's age is when the library
    was created; Silo's is when its oldest item was added.
  - Recently Added: the newest movies and episodes (All, Movies or TV); tap one for Media details.
  - Top Played: movies or shows by plays, with how many people played each, for Everyone,
    Others or Me (the server's owner account), over 7, 30 or 90 days, a year or all time.
- The Docker image no longer downloads anything from Ubuntu's package servers while it builds;
  certificates and time zones come from the Swift build image, so an Ubuntu outage can't stop a
  deploy.
- Phones: the tab bar is now Now Playing, Monitor, Features, Servers and Settings. Logs opens from
  the Logs button on Monitor.
- Stream details no longer shows the cast. The cast is on the Info screen (the i button), and
  opening Stream details no longer asks the server for the title's details.
- Stark keeps its own play history, forever: it records every play as it happens, imports Silo's
  full playback history and Plex's finished views, and links a person's Plex and Silo accounts by
  email or name. Accounts can be linked, unlinked and renamed on the Users view.
- An optional live events key for Silo on the Servers page. Silo opens its live connection only for
  a key with the admin:monitor:read scope, not for Stark's full-access key. Each server card says
  whether the live connection is open.
- A badge on Now Playing in the menu and the phone tab bar shows how many streams are playing on
  all your servers.
- Pause, resume and send a message to a Silo stream from its Stream details.
- Live connections to Plex's notifications websocket and Silo's events socket while Stark is open
  or a stream alert is on. Now Playing updates as soon as a stream starts, pauses, resumes or stops.
- Alerts for high CPU and high memory (90% or more for 5 minutes, Plex Pass on Plex) and a nearly
  full Silo disk (90% or more), off until you turn them on.
- Now Playing can show or hide the video, audio, container, stream and address details with the
  arrow under any stream's progress bar. One arrow opens or closes them on every stream, so the
  cards stay the same size. Settings > Playing > Show stream details sets how they start.

### Changed

- Now Playing asks each server far less often while a live connection is open: on each change, and
  otherwise every 30 seconds while something plays and every 60 seconds when nothing does. The
  progress bar moves every second between checks.
- A refused live connection is logged once instead of every 30 minutes.
- The Plex websocket and Silo events socket now stay open all the time, so every play is recorded
  for watch statistics. Both are idle connections that cost the servers almost nothing.
- Menu order is now Now Playing, Monitor, Logs, Servers, Settings, About. The Events page moved to
  the Events tab of Logs, and the Changelog opens from the About page.
- Plex no longer lists "Message viewers" as a Plex Pass feature: Plex shows a message only as the
  reason when you stop a stream.
- Settings is grouped into sections that open and close: Appearance, Playing, Notifications, System
  and Account. Stark remembers which are open.

### Fixed

- Player and platform names that a server sends URL-encoded, such as "Plezy%20tvOS", are decoded
  everywhere, including names already stored in watch history.

## [0.2.0] - 2026-11-30

### Added

- Now Playing for Plex and Silo: who is watching what, on which player, progress and end time,
  paused or playing, Direct Play, Direct Stream or Transcode, source and output video, audio and
  container, hardware transcoding, bitrate, and whether the viewer is on your network. Posters load
  through Stark, so server tokens never reach the browser. It updates every 5 seconds while
  something plays and every 15 seconds otherwise, and shows the active server or all servers.
- Alerts you choose one by one: stream started, paused, resumed and stopped (Plex and Silo), server
  offline and back online, and from Plex webhooks new library items, new On Deck items, watched,
  rated, new device, database backed up and database corrupted. Each alert has its own switch for
  Apprise and for the Events page, and all are off until you turn them on.
- Events page listing the alerts you send there, live, grouped by day, with whether Apprise sent
  each one.
- Sending through Apprise: set the Apprise configuration key and an optional tag in Stark, and send a
  test. At most 10 Apprise messages per alert in 10 minutes, so a library scan can't flood you.
- Plex webhooks (Plex Pass) on a secret URL that Stark shows with a Copy button and setup steps, and
  that you can replace at any time. Stark ignores webhooks from servers it doesn't know, locks out
  addresses that guess the secret, shows when each server last sent one, and re-checks Now Playing
  as soon as Plex reports a play, pause or stop.

- Tap a stream on Now Playing for its details: user, server, app and version, platform
  and version, player, quality, Direct Play, Direct Stream or Transcode (and whether the transcoder is
  throttled), container, video and audio before and after (with hardware decoding and encoding and
  the audio language), subtitles and whether they're burned in, location, bandwidth, and whether
  the connection is secure or relayed. It stays live while open.
- The Stark logo and name go to Now Playing.
- Optional friendly name for each Plex and Silo server, set when adding it or later with Rename on
  its card. Stark shows it everywhere the server appears, with the server's own name on its card.
  Without one, Stark uses the server's own name as before.

- PNG app icons alongside the SVG one, so the Stark logo shows as the browser tab icon everywhere and
  on the iPhone and iPad home screen (iOS doesn't use SVG icons).

- Devices on your own network can use Stark without signing in. List the networks in
  `STARK_LOCAL_NETWORKS`, such as `192.168.0.0/24`. Off unless set, never through a reverse proxy,
  and nothing wider than a /8. The sign-in page opens Now Playing straight away on such a device,
  and Settings shows the address Stark sees for the device.

- Stream details has Stop and Info buttons. Stop ends the stream with a message the
  player shows (Plex needs Plex Pass for this). Info opens Media Details from the server: summary,
  file name, folder and size, bitrate, resolution and aspect ratio, video (codec, bitrate, frame
  rate, bit depth, chroma, HDR), every audio and subtitle track, duration, release and added dates,
  genres, studio, actors, director and writer. Works for Plex and Silo.
- A sideways-scrolling cast row under Stream details and Media Details. Tapping an actor lists the
  movies and shows on that server they appear in (and episodes, on Silo), and tapping one of those
  opens its Media Details.

### Fixed

- The startup log no longer says stream alerts arrive in a later release; they are in this one.

- While Plex transcodes, Now Playing showed the transcoder's output as the source (for example
  "SD H264" and "MP3 Stereo" instead of "1080p H264" and "DTS 5.1"). Stark now reads the source from
  the library.
- A throttled Plex transcode showed "0.0× speed". It now says "Throttled".

### Changed

- Less work for your servers. Stark checks Now Playing every 5 to 15 seconds only while a browser
  has Stark open and visible, or a stream alert is on; otherwise once a minute, with an immediate
  check when Stark is opened. A transcoded file's library details are read once per stream
  instead of on every check. Hidden browser tabs close their live connection, and each tab now
  opens one live connection instead of two. See "Load on your Plex and Silo servers" in
  docs/DEPLOY.md.

- Stream details are more compact: rows are grouped with space between groups,
  instead of a line under every row. Plex audio now shows the sample rate and bit depth (for
  example "DTS 48/24 5.1"), video shows HDR10, HLG or Dolby Vision, and DTS and TrueHD use
  their usual names instead of Plex's codec ids.

- Now Playing is the first page. Servers moved to its own tab, and on phones About and Changelog are
  reached from Settings.
- Plex and Silo servers show their own logos, the same size and rounded shape, instead of the letters
  P and S: in the header, on Servers, on Now Playing, and on the Add server buttons and pages.
## [0.1.0] - 2026-11-29

### Added

- Project documentation: README, roadmap, changelog, version file and decision records.
- Swift server (Hummingbird 2, Swift 6.4) with shared StarkCore, PlexKit and SiloKit packages that a
  future iOS app can reuse.
- Owner account created with a one-time setup code from the container log, sign-in and sign-out,
  password change, and 30-day sessions that end after 7 days without use.
- Security basics: origin checks, a content security policy, `HttpOnly` and `SameSite=Strict`
  cookies, sign-in lockout after repeated failures, an audit log, and encrypted storage of Plex
  tokens and Silo keys.
- Add a Plex server by signing in with Plex, a plex.tv/link code, or a Plex password. Stark prefers
  local, then remote connections, and uses relay only as a last resort.
- Add a Silo server with an unscoped admin API key. Stark checks the key can read admin routes and
  logs before saving it.
- Server cards show health, how Stark reaches each server and how fast, which features work, and
  which ones need Plex Pass or an admin key. Status updates live and is re-checked every minute.
- Web app for desktop, iPhone and iPad in portrait and landscape, with the active server always in
  the header, plus About and Changelog pages showing the running version.
- Docker image (non-root, with a health check), Compose example, deployment guide including
  optional Apprise setup, and CI.
- Git and Docker ignore the secret key file, `docker-compose.yml` and Apprise config created during
  deployment, so they can't be committed by mistake.
- The Compose example takes its settings (ports, user and group IDs, time zone, log level, Apprise,
  reverse proxy) from a `.env` file, documented in `.env.example`.
- Light, dark and auto appearance, chosen in Settings or with the header button. Auto follows the
  device. The choice is remembered per browser and applied before the page draws.
- Enter a Plex server's address on your network (such as `192.168.1.50:32400`) when adding it or
  later with Set address. Stark checks the right server answers there, prefers that address, and
  also tries the server's secure `plex.direct` name for it. This avoids relay when Plex runs in
  Docker and reports an address Stark can't reach. The sign-in step says where to enter it.
- A build number that goes up with every commit, shown with the version in the sidebar and on the
  About page alongside the commit and build time. `scripts/deploy.sh` pulls, stamps the build and
  restarts Stark in one step.

### Fixed

- Stark explains how to fix a data folder it can't write to (usually a `config` folder Docker
  created as root), instead of crashing with a stack trace.
