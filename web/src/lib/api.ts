// Typed client for Stark's own API. Every call goes to the same origin with the session cookie;
// Plex and Silo tokens never reach the browser.

export type ServerKind = "plex" | "silo" | "jellyfin";

/** Admin-only function groups an admin can open to everyone. */
export type Permission = "stream_control" | "user_management" | "server_management" | "metadata" | "collections" | "monitoring" | "everyone_history" | "everyone_streams" | "everyone_stats" | "everyone_events" | "server_details";

export interface Me {
  signedIn: boolean;
  username?: string;
  /** Signed in only because the device is on a local network (nobody else uses Stark). */
  localNetwork?: boolean;
  address?: string;
  name?: string;
  admin?: boolean;
  owner?: boolean;
  personId?: number | null;
  /** Whose picture to show: the person, or the owner's own Plex or Silo account. */
  avatarPersonId?: number | null;
  can?: Permission[];
  hasPin?: boolean;
  /** Has a Plex account but no Plex token yet: Settings offers to connect it. */
  plexPending?: boolean;
  /** A local device that must pick whose Stark it is. */
  pickProfile?: boolean;
}

export interface ProfileChoice {
  personId: number | null;
  name: string;
  admin: boolean;
  needsPin: boolean;
  hasAvatar: boolean;
  avatarPersonId?: number | null;
}

export interface StarkUser {
  personID: number;
  name: string;
  accounts: { serverID: string; serverName: string; kind: ServerKind; name?: string }[];
  allowed: boolean;
  admin: boolean;
  hasPin: boolean;
  isOwner: boolean;
}

export interface StarkUsers {
  users: StarkUser[];
  permissions: { id: Permission; label: string; help: string; everyone: boolean; see: boolean }[];
  ownerHasPin: boolean;
}
export type ConnectionScope = "local" | "remote" | "relay" | "overlay";
export type ServerHealth = "unknown" | "online" | "degraded" | "offline" | "unauthorized";
export type CapabilityRequirement = "plexPass" | "adminCredential" | "notSupported";

export interface ServerConnection {
  url: string;
  scope: ConnectionScope;
  /** True for an address the person entered. */
  manual?: boolean;
}

export interface ConnectionProbe {
  connection: ServerConnection;
  latencyMilliseconds?: number;
  failure?: string;
}

export interface CapabilityState {
  capability: string;
  available: boolean;
  requirement?: CapabilityRequirement;
}

export interface ServerStatus {
  id: string;
  kind: ServerKind;
  /** The friendly name when one is set, otherwise the server's own name. */
  name: string;
  /** The server's own name, only when a friendly name differs from it. */
  reportedName?: string;
  version?: string;
  health: ServerHealth;
  activeConnection?: ServerConnection;
  latencyMilliseconds?: number;
  probes: ConnectionProbe[];
  capabilities: CapabilityState[];
  checkedAt?: string;
  message?: string;
}

export interface MediaFile {
  name?: string;
  folder?: string;
  sizeBytes?: number;
  bitrateKbps?: number;
  container?: string;
  resolution?: string;
  video?: string;
  audio: string[];
  subtitles: string[];
}

export interface CastMember {
  id: string;
  name: string;
  character?: string;
  photoPath?: string;
}

export interface MediaDetails {
  id: string;
  title: string;
  subtitle?: string;
  mediaType?: string;
  summary?: string;
  tagline?: string;
  posterPath?: string;
  durationSeconds?: number;
  released?: string;
  added?: string;
  year?: number;
  contentRating?: string;
  genres: string[];
  studios: string[];
  directors: string[];
  writers: string[];
  cast: CastMember[];
  files: MediaFile[];
  /// IMDb, TMDb and TVDB ids. For an episode, these are the show's.
  externalIDs?: ExternalIDs;
  /// Opens the title in Plex Web or Silo's web app.
  openURL?: string;
  /** Your rating, 1 to 10 (half stars), when rated. */
  userRating?: number;
  /** For an episode, its season and show, which can be rated too. */
  parents?: RatingParent[];
}

/** A season or show above an episode. */
export interface RatingParent {
  id: string;
  kind: "season" | "show";
  title: string;
  showTitle?: string;
  season?: number;
  /** Your rating, when the server reported it. */
  userRating?: number;
}

/** What Stark keeps with a season's or show's rating. */
export interface RatingContext {
  kind: "season" | "show";
  title?: string;
  showTitle?: string;
  season?: number;
}

export interface ExternalIDs {
  imdb?: string;
  tmdb?: string;
  tvdb?: string;
  /// True when the ids are a show's.
  show?: boolean;
}

export interface PersonCredits {
  id: string;
  name: string;
  photoPath?: string;
  items: { id: string; title: string; subtitle?: string; mediaType?: string; year?: number; posterPath?: string }[];
}

export interface BuildInfo {
  version: string;
  build?: string;
  commit?: string;
  buildDate?: string;
}

export interface ChangelogRelease {
  version: string;
  date?: string;
  sections: { title: string; items: string[] }[];
}

export interface PlexServerChoice {
  clientIdentifier: string;
  name: string;
  version?: string;
  owned: boolean;
  alreadyAdded: boolean;
  connections: ServerConnection[];
}

export interface Track {
  source?: string;
  output?: string;
  transcoding: boolean;
  language?: string;
  hardwareDecode?: boolean;
  hardwareEncode?: boolean;
}

export type PlaybackState = "playing" | "paused" | "buffering";
export type PlaybackDecision = "directPlay" | "directStream" | "transcode" | "unknown";

export interface NowPlayingSession {
  id: string;
  serverID: string;
  /** The server's id for what is playing, for Media Details. */
  mediaID?: string;
  user: string;
  /** Who is playing, as the server knows them; the API sends more, only these are used here. */
  facts?: { userID?: string; userName?: string; seriesTitle?: string };
  title: string;
  subtitle?: string;
  mediaType?: string;
  state: PlaybackState;
  positionSeconds?: number;
  durationSeconds?: number;
  player: {
    name?: string;
    product?: string;
    version?: string;
    platform?: string;
    platformVersion?: string;
    address?: string;
    local?: boolean;
    secure?: boolean;
    relayed?: boolean;
  };
  decision: PlaybackDecision;
  video?: Track;
  audio?: Track;
  container?: Track;
  subtitles?: Track;
  bitrateKbps?: number;
  location?: string;
  transcodeSpeed?: number;
  hardwareTranscode?: boolean;
  throttled?: boolean;
  posterPath?: string;
  startedAt?: string;
}

export interface ServerActivity {
  serverID: string;
  sessions: NowPlayingSession[];
  checkedAt?: string;
  problem?: string;
}

export type AlertSource = "streams" | "health" | "resources" | "plexWebhook" | "maintenance" | "ratings" | "library";

/// How long new-media alerts wait so a batch becomes one message.
export interface NewMediaGrouping {
  quietMinutes: number;
  maxMinutes: number;
}

export interface AlertSettings {
  alerts: AlertSetting[];
  appriseConfigured: boolean;
  newMediaGrouping: NewMediaGrouping;
}

export interface AlertSetting {
  kind: string;
  label: string;
  help: string;
  source: AlertSource;
  apprise: boolean;
  events: boolean;
}

export interface EventRecord {
  id: number;
  at: string;
  kind: string;
  serverID?: string;
  serverName?: string;
  title: string;
  body: string;
  severity: "info" | "success" | "warning" | "failure";
  /** sent, off, no_apprise, throttled or "failed: why". */
  apprise: string;
}

export interface PlexWebhookSettings {
  path: string;
  publicOrigin?: string;
  servers: { id: string; name: string; hasPlexPass: boolean; lastReceivedAt?: string; lastEvent?: string }[];
}

export interface NotificationSettings {
  appriseConfigured: boolean;
  appriseUrl?: string;
  appriseKey: string;
  appriseTag?: string;
  attachPosters: boolean;
}

export interface GPUSample {
  device?: string;
  vendor?: string;
  busyPercent?: number;
  videoPercent?: number;
  renderPercent?: number;
  memoryUsedMB?: number;
  memoryTotalMB?: number;
  sessions?: number;
}

export interface ResourceSample {
  at: string;
  cpuPercent?: number;
  processCPUPercent?: number;
  memoryPercent?: number;
  processMemoryPercent?: number;
  memoryUsedMB?: number;
  memoryTotalMB?: number;
  networkInBps?: number;
  networkOutBps?: number;
  lanOutBps?: number;
  wanOutBps?: number;
  load1?: number;
  cores?: number;
  gpus?: GPUSample[];
}

export interface DiskUsage {
  role: string;
  path?: string;
  usedGB: number;
  totalGB: number;
  scratch: boolean;
  stale: boolean;
}

export interface ResourceReport {
  serverID: string;
  samples: ResourceSample[];
  /** Send back as `after` to get only readings added or changed since. */
  cursor: number;
  /** True when `samples` is everything, to replace what the page has. */
  reset: boolean;
  disks?: DiskUsage[];
  refreshSeconds: number;
  problem?: string;
  requirement?: CapabilityRequirement;
}

export type LogLevel = "debug" | "info" | "warning" | "error";

export interface LogLine {
  id: string;
  at: string;
  level: LogLevel;
  message: string;
  source?: string;
  /** An API request's method, path and status. */
  detail?: string;
  /** Silo logged an API request (Stark's own reads among them). */
  isRequest?: boolean;
}

export interface LogReport {
  serverID: string;
  lines: LogLine[];
  reset: boolean;
  live: boolean;
  refreshSeconds: number;
  note?: string;
  problem?: string;
}

export class ApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export type StatsPeriod = "day" | "week" | "month" | "quarter" | "year" | "all";
export type StatsWho = "everyone" | "others" | "me";
export type StatsMedia = "all" | "movie" | "tv";
/** Movies and TV apart, as plays and as seconds watched. */
export interface StatsSplit {
  movies: number;
  tv: number;
  movieSeconds: number;
  tvSeconds: number;
}
/** "all", "plex", "silo", or one server's id. */
export type StatsServers = string;

export interface StatsBucket {
  start: number;
  plays: number;
  watchSeconds: number;
  split: StatsSplit;
  streams: number;
  transcodes: number;
  peakBps: number;
  lanBps: number;
  wanBps: number;
}

export interface StatsCount {
  name: string;
  count: number;
  direct?: number;
}

export type StatsTitleType = "movie" | "show";

export interface StatsTitle {
  type: StatsTitleType;
  title: string;
  year?: number;
  subtitle?: string;
  plays: number;
  users: number;
  poster?: string;
  serverID: string;
}

export interface StatsPlay {
  id: number;
  serverID: string;
  type?: StatsTitleType;
  title: string;
  year?: number;
  subtitle?: string;
  user: string;
  personID?: number;
  player?: string;
  startedAt: number;
  percent?: number;
  decision?: string;
  poster?: string;
  active: boolean;
  /** The title's id on its server. */
  itemID?: string;
}

export interface StatsOverview {
  period: StatsPeriod;
  monthly: boolean;
  granularity: "hour" | "day" | "month";
  totals: { plays: number; watchSeconds: number; users: number; titles: number; untimedPlays: number; estimatedPlays: number };
  buckets: StatsBucket[];
  peakStreams?: { at: number; value: number; transcodes?: number };
  peakBandwidth?: { at: number; value: number };
  /** Most plays at once in the period, overall and by how they played. */
  concurrency: {
    streams?: { at: number; value: number; transcodes?: number };
    transcodes?: { at: number; value: number };
    directStreams?: { at: number; value: number };
    directPlays?: { at: number; value: number };
  };
  byWeekday: number[];
  weekdays: StatsSplit[];
  byHour: number[];
  heatmap: number[][];
  quality: StatsCount[];
  reasons: StatsCount[];
  devices: StatsCount[];
  resolutions: StatsCount[];
  platforms: StatsCount[];
  topMovies: StatsTitle[];
  popularMovies: StatsTitle[];
  topShows: StatsTitle[];
  popularShows: StatsTitle[];
  topUsers: { personID: number; name: string; plays: number; watchSeconds: number; split: StatsSplit }[];
  recent: StatsPlay[];
  recordingSince: Record<string, number>;
}

export interface StatsPerson {
  id: number;
  /** The alias when one is set, otherwise the person's name. */
  name: string;
  alias?: string;
  /** The name from the server, shown next to an alias. */
  accountName?: string;
  accounts: { id: number; serverID: string; name?: string }[];
  plays: number;
  watchSeconds: number;
  lastPlayed?: number;
  platform?: string;
  topTitle?: string;
}

export interface StatsViewer {
  personID?: number;
  name: string;
  plays: number;
  watchSeconds: number;
  lastPlayed: number;
  finished: number;
  lastEpisode?: string;
}

export interface StatsTitleDetail {
  type: StatsTitleType;
  title: string;
  year?: number;
  poster?: string;
  stats: StatsOverview;
  viewers: StatsViewer[];
  rewatches: number;
  episodes: StatsCount[];
}

export interface StatsPersonDetail {
  person: StatsPerson;
  stats: StatsOverview;
  deviceList: { name: string; platform?: string; serverKind: string; plays: number; lastPlayed: number }[];
  addresses: { address: string; location?: string; plays: number; lastPlayed: number }[];
}

export interface BackgroundActivity {
  id: string;
  kind: string;
  title: string;
  subtitle?: string;
  /** 0 to 100. */
  progress?: number;
  cancellable: boolean;
  libraryID?: string;
  startedAt?: number;
}

export interface ServerActivityReport {
  serverID: string;
  kind: ServerKind;
  activities: BackgroundActivity[];
  live: boolean;
  refreshSeconds: number;
  problem?: string;
}

export interface ServerTask {
  id: string;
  name: string;
  description?: string;
  category?: string;
  enabled?: boolean;
  schedule?: string;
  running: boolean;
  progress?: number;
  startedAt?: number;
  lastRunAt?: number;
  lastResult?: "completed" | "failed" | "cancelled" | string;
  lastError?: string;
  lastDurationSeconds?: number;
  nextRunAt?: number;
  canRun: boolean;
  canCancel: boolean;
}

export interface ServerTasks {
  serverID: string;
  kind: ServerKind;
  tasks: ServerTask[];
  /** cleanBundles, optimizeDatabase (Plex) or restart (Silo). */
  actions: string[];
  note?: string;
}

export interface ServerDevice {
  id: string;
  name: string;
  product?: string;
  platform?: string;
  version?: string;
  user?: string;
  userID?: string;
  address?: string;
  lastSeenAt?: number;
  createdAt?: number;
  current: boolean;
  removable: boolean;
}

export interface DeviceGroup {
  id: string;
  title: string;
  help?: string;
  devices: ServerDevice[];
  problem?: string;
}

export type LibraryAction = "scan" | "refresh" | "cancel" | "emptyTrash" | "analyze";

export interface UpdateSettings {
  enabled: boolean;
  plexChannel: "public" | "beta";
}

/// Which outside links Media details shows, for every device.
export interface SearchHit {
  id: string;
  kind: "movie" | "show" | "episode";
  title: string;
  subtitle?: string;
  year?: number;
  library?: string;
  posterPath?: string;
}

export interface SearchResults {
  query: string;
  servers: { serverID: string; hits: SearchHit[]; problem?: string }[];
}

export interface MatchChoice {
  id: string;
  title: string;
  year?: number;
  summary?: string;
  score?: number;
  source?: string;
  previewURL?: string;
}

/// Fix match results. `itemID` is the title being matched: for an episode, its show.
export interface MatchList {
  itemID: string;
  title: string;
  year?: number;
  choices: MatchChoice[];
}

/// A Plex or Silo sign-in: still waiting, or signed in.
export type ProviderLoginResult = { status: "pending" } | Me;

export interface LinkSettings {
  imdb: boolean;
  tmdb: boolean;
  tvdb: boolean;
  rottenTomatoes: boolean;
  openInServer: boolean;
}

export interface ServerUpdate {
  serverID: string;
  current?: string;
  latest?: string;
  upToDate?: boolean;
  behindBy?: number;
  /** Silo: commits on main that no published image has yet. */
  pendingCommits?: number;
  releasedAt?: string;
  checkedAt: string;
  problem?: string;
  /// The newest release's notes for Plex; for Silo, the commits since this build, newest first.
  notes?: { title: string; items: string[] }[];
  notesURL?: string;
}

export interface UpdateReport {
  settings: UpdateSettings;
  servers: ServerUpdate[];
  lastCheck?: string;
}

export interface StatsLibrary {
  serverID: string;
  id?: string;
  name: string;
  plays: number;
  watchSeconds: number;
  users: number;
  lastPlayed?: number;
  topTitle?: string;
}

function statsQuery(period: StatsPeriod, server: StatsServers, who: StatsWho = "everyone", media: StatsMedia = "all") {
  const query = new URLSearchParams({ period, server, tz: String(-new Date().getTimezoneOffset()) });
  if (who !== "everyone") query.set("who", who);
  if (media !== "all") query.set("media", media);
  return query.toString();
}

export interface RatingResponse {
  serverID: string;
  itemID: string;
  rating?: number;
}

export interface RatingsSummary {
  /** Index 0 is half a star (1), index 9 five stars (10). */
  buckets: StatsSplit[];
  total: number;
  average?: number;
  people: number;
  othersAvailable: boolean;
}

/** How Insights > Stats > Ratings lists titles: field and direction. */
export type RatedSort = `${"rating" | "title" | "year" | "rated"}:${"desc" | "asc"}`;

export interface RatedTitle {
  serverID: string;
  itemID: string;
  mediaType?: string;
  title: string;
  subtitle?: string;
  poster?: string;
  rating: number;
  ratedAt: number;
  user: string;
  personID?: number;
}

export function avatarUrl(personId: number): string {
  return `/api/people/${personId}/avatar`;
}

export interface LibraryCard {
  id: string;
  name: string;
  kind: "movie" | "show" | "mixed";
  hidden: boolean;
  movies?: number;
  shows?: number;
  episodes?: number;
  sizeBytes?: number;
  since?: string;
  backdrop?: string;
  /** Movies (or episodes) by resolution, from the daily count. */
  resolutions?: Record<string, number>;
}

export type BrowseKind = "movie" | "show" | "season" | "episode" | "collection";

export interface BrowseItem {
  id: string;
  kind: BrowseKind;
  title: string;
  sortTitle?: string;
  year?: number;
  count?: number;
  index?: number;
  posterPath?: string;
}

export interface BrowsePage {
  items: BrowseItem[];
  total?: number;
  next?: string;
}

export interface BrowseFilter {
  key: string;
  title: string;
  kind: "boolean" | "list";
}

export interface BrowseFilterValue {
  value: string;
  title: string;
}

export interface LibrariesResponse {
  libraries: LibraryCard[];
  countedAt?: string;
  counting: boolean;
}

export interface LibraryLayout {
  order: string[];
  hidden: string[];
}

export interface AddedItem {
  id: string;
  kind: "movie" | "episode";
  title: string;
  show?: string;
  season?: number;
  episode?: number;
  year?: number;
  posterPath?: string;
  backdropPath?: string;
  addedAt?: string;
  /** Every library holding a copy, when the server has it in more than one (Plex 1080p and 4K). */
  libraries?: string[];
}

/** One poster on a Now Playing Media row, with the value the row is sorted on. */
export interface ShelfItem {
  id: string;
  kind: "movie" | "show";
  title: string;
  year?: number;
  posterPath?: string;
  addedAt?: string;
  /** Shows: when the newest episode arrived, and which it was, where Stark knows. */
  lastEpisodeAt?: string;
  lastSeason?: number;
  lastEpisode?: number;
  /** YYYY-MM-DD. */
  releaseDate?: string;
  /** 0 to 10: Plex's audience rating, Silo's TMDB (or IMDb) rating. */
  rating?: number;
  libraries?: string[];
}

// History, Users and Manage Users.

export type HistoryWho = "everyone" | "others" | "me";
export type UsersPeriod = "day" | "week" | "month" | "quarter" | "year" | "all";

export interface HistoryPlayDetail {
  id: number;
  serverID: string;
  user: string;
  personID?: number;
  startedAt: number;
  endedAt?: number;
  watchSeconds?: number;
  percent?: number;
  device?: string;
  product?: string;
  platform?: string;
  decision?: string;
  reasons: string[];
  sourceResolution?: string;
  outputResolution?: string;
  location?: "lan" | "wan";
  active: boolean;
  imported: boolean;
}

export type ArtworkKind = "poster" | "backdrop";

export interface ArtworkChoice {
  id: string;
  previewURL?: string;
  selected: boolean;
  provider?: string;
  width?: number;
  height?: number;
}

export interface ArtworkList {
  /** The title the artwork belongs to: the item, or an episode's show. */
  itemID: string;
  kind: ArtworkKind;
  choices: ArtworkChoice[];
}

export interface HistoryDetail {
  play: StatsPlay;
  itemID?: string;
  mediaType?: string;
  plays: HistoryPlayDetail[];
}

export interface UserCard {
  id: number;
  /** The alias when one is set, otherwise the person's name. */
  name: string;
  alias?: string;
  accountName?: string;
  accounts: { id: number; serverID: string; name?: string }[];
  plays: number;
  movieSeconds: number;
  tvSeconds: number;
  moviePlays: number;
  tvPlays: number;
  lastPlayed?: number;
  isOwner: boolean;
  /** Hidden from the Users page unless Show hidden is on. */
  hidden: boolean;
  /** A picture from Plex or Silo: /api/people/{id}/avatar. */
  hasAvatar?: boolean;
}

export interface UsersSummary {
  users: UserCard[];
  totalPlays: number;
  totalSeconds: number;
  untimedPlays: number;
}

export interface ManagedUserSummary {
  id: string;
  name: string;
  /** The person's alias in Stark. */
  alias?: string;
  detail?: string;
  thumb?: string;
  status: "active" | "pending" | "disabled";
  libraryCount?: number;
  restricted: boolean;
  home: boolean;
  owner: boolean;
  admin: boolean;
  personID?: number;
}

export interface ManagedInvite {
  id: string;
  name: string;
  detail?: string;
  createdAt?: number;
  code?: string;
  uses?: number;
  maxUses?: number;
}

export interface ManagedLibrary {
  id: string;
  name: string;
  type?: string;
}

export interface ManageServer {
  serverID: string;
  kind: ServerKind;
  users: ManagedUserSummary[];
  invites: ManagedInvite[];
  libraries: ManagedLibrary[];
  signupEnabled?: boolean;
  signupURL?: string;
}

export interface PlexContentFilter {
  ratings: string[];
  labels: string[];
  excludedLabels: string[];
  other: string[];
}

export interface PlexRestrictions {
  allowDownloads: boolean;
  allowCameraUpload: boolean;
  allowLiveTV: boolean;
  movies: PlexContentFilter;
  television: PlexContentFilter;
}

export interface SiloRestrictionValues {
  downloadAllowed?: boolean;
  transcodeAllowed?: boolean;
  maxStreams?: number;
  maxTranscodes?: number;
  maxQuality?: string;
  maxRemoteBitrateKbps?: number;
}

export interface SiloRestrictions extends SiloRestrictionValues {
  enabled: boolean;
  profiles: { id: string; name: string; primary: boolean; maxAge?: number }[];
  defaults?: SiloRestrictionValues;
}

export interface ManagedUserDetail {
  user: ManagedUserSummary;
  libraryIDs?: string[];
  plex?: PlexRestrictions;
  silo?: SiloRestrictions;
}

export interface InviteRequest {
  kind: "plex" | "code" | "account";
  user?: string;
  allLibraries?: boolean;
  libraryIDs?: string[];
  allowDownloads?: boolean;
  label?: string;
  maxUses?: number;
  username?: string;
  password?: string;
  email?: string;
}

/// What a heart or a collection acts on: the title, or for an episode its show (or season).
export interface ListTarget {
  id: string;
  kind: "movie" | "show" | "season";
  title: string;
}

export interface ListLookupItem {
  itemID: string;
  favorite?: ListTarget;
  isFavorite: boolean;
  collect: ListTarget[];
}

export interface ListLookupResponse {
  /// Plex's Watchlist or Silo's Favorites.
  list: "watchlist" | "favorites";
  items: ListLookupItem[];
}

export interface CollectionChoice {
  id: string;
  title: string;
  poster?: string;
  count?: number;
  member: boolean;
}

export interface CollectionsResponse {
  itemID: string;
  kind: string;
  title: string;
  collections: CollectionChoice[];
}

async function request<T>(method: string, path: string, body?: unknown, signal?: AbortSignal): Promise<T> {
  const response = await fetch(path, {
    method,
    signal,
    credentials: "same-origin",
    headers: body === undefined ? { Accept: "application/json" } : { Accept: "application/json", "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (!response.ok) {
    let message = `Request failed (${response.status})`;
    try {
      const data = await response.json();
      if (data?.error?.message) message = data.error.message;
    } catch {
      // Not JSON; keep the generic message.
    }
    throw new ApiError(response.status, message);
  }
  // 202 and 204 replies (counting libraries, for one) carry no body; Safari's JSON error for an empty body
  // reads "The string did not match the expected pattern".
  const text = await response.text();
  return (text ? JSON.parse(text) : undefined) as T;
}

export const api = {
  setupStatus: () => request<{ needsSetup: boolean; version: string }>("GET", "/api/setup/status"),
  setup: (setupCode: string, username: string, password: string) =>
    request<{ signedIn: boolean; username?: string }>("POST", "/api/setup", { setupCode, username, password }),
  login: (username: string, password: string) =>
    request<Me>("POST", "/api/auth/login", { username, password }),
  logout: () => request<void>("POST", "/api/auth/logout", {}),
  signInProviders: () => request<{ plex: boolean; silo: { id: string; name: string }[] }>("GET", "/api/auth/providers"),
  startPlexLogin: () => request<{ id: string; authUrl: string }>("POST", "/api/auth/plex/start", {}),
  pollPlexLogin: (id: string) => request<ProviderLoginResult>("POST", `/api/auth/plex/${encodeURIComponent(id)}`, {}),
  startSiloLogin: (serverId: string) =>
    request<{ id: string; userCode: string; verificationUrl: string; verificationUrlComplete?: string; expiresInSeconds: number; intervalSeconds: number }>(
      "POST", "/api/auth/silo/start", { serverId },
    ),
  pollSiloLogin: (id: string) => request<ProviderLoginResult>("POST", `/api/auth/silo/${encodeURIComponent(id)}`, {}),
  cancelSiloLogin: (id: string) => request<void>("POST", `/api/auth/silo/${encodeURIComponent(id)}/cancel`, {}),
  me: () => request<Me>("GET", "/api/auth/me"),
  profiles: () => request<{ profiles: ProfileChoice[] }>("GET", "/api/auth/profiles"),
  pickProfile: (personId: number | null, pin?: string) => request<Me>("POST", "/api/auth/profiles/pick", { personId, pin }),
  setPin: (pin: string, password?: string) => request<Me>("PUT", "/api/auth/pin", { pin, password }),
  connectPlexHome: (pin?: string) => request<Me>("PUT", "/api/auth/plex-home", { pin }),
  starkUsers: () => request<StarkUsers>("GET", "/api/stark/users"),
  setStarkUser: (personId: number, allowed: boolean, admin: boolean) => request<StarkUsers>("PUT", `/api/stark/users/${personId}`, { allowed, admin }),
  setPermissions: (everyone: Record<string, boolean>) => request<StarkUsers>("PUT", "/api/stark/permissions", { everyone }),
  changePassword: (currentPassword: string, newPassword: string) =>
    request<void>("POST", "/api/auth/password", { currentPassword, newPassword }),

  version: () => request<BuildInfo>("GET", "/api/system/version"),
  changelog: () => request<{ releases: ChangelogRelease[] }>("GET", "/api/system/changelog"),

  servers: () => request<{ servers: ServerStatus[] }>("GET", "/api/servers"),
  refreshServer: (id: string) => request<{ server: ServerStatus }>("POST", `/api/servers/${encodeURIComponent(id)}/refresh`, {}),
  removeServer: (id: string) => request<void>("DELETE", `/api/servers/${encodeURIComponent(id)}`),

  startPlexPin: (mode: "redirect" | "link", forwardUrl?: string) =>
    request<{ pinId: number; code: string; authUrl?: string; linkUrl?: string; expiresInSeconds: number }>(
      "POST", "/api/plex/pins", { mode, forwardUrl },
    ),
  plexPinStatus: (pinId: number) =>
    request<{ status: "pending" | "approved" | "expired"; signInId?: string }>("GET", `/api/plex/pins/${pinId}`),
  plexPasswordSignIn: (login: string, password: string, verificationCode?: string) =>
    request<{ signInId: string }>("POST", "/api/plex/signin", { login, password, verificationCode }),
  plexServers: (signInId: string) =>
    request<{ account: { name: string; hasPlexPass: boolean }; servers: PlexServerChoice[] }>(
      "GET", `/api/plex/signins/${encodeURIComponent(signInId)}/servers`,
    ),
  addPlexServer: (signInId: string, clientIdentifier: string, address?: string, friendlyName?: string) =>
    request<{ server: ServerStatus }>("POST", `/api/plex/signins/${encodeURIComponent(signInId)}/servers`, { clientIdentifier, address, friendlyName }),
  setServerName: (id: string, name: string | null) =>
    request<{ server: ServerStatus }>("PUT", `/api/servers/${encodeURIComponent(id)}/name`, { name }),
  setServerAddress: (id: string, address: string | null) =>
    request<{ server: ServerStatus }>("PUT", `/api/servers/${encodeURIComponent(id)}/address`, { address }),

  addSiloServer: (url: string, apiKey: string, name?: string) =>
    request<{ server: ServerStatus }>("POST", "/api/silo/servers", { url, apiKey, name }),

  activity: () => request<{ servers: ServerActivity[] }>("GET", "/api/activity"),
  mediaDetails: (serverId: string, itemId: string) =>
    request<{ details: MediaDetails }>("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}`),
  person: (serverId: string, personId: string, name: string, photo?: string) =>
    request<{ person: PersonCredits }>(
      "GET",
      `/api/servers/${encodeURIComponent(serverId)}/people/${encodeURIComponent(personId)}?${new URLSearchParams({ name, ...(photo ? { photo } : {}) })}`,
    ),
  stopSession: (serverId: string, sessionId: string, reason: string) =>
    request<void>("POST", `/api/servers/${encodeURIComponent(serverId)}/sessions/stop`, { sessionId, reason }),
  pauseSession: (serverId: string, sessionId: string, paused: boolean) =>
    request<void>("POST", `/api/servers/${encodeURIComponent(serverId)}/sessions/pause`, { sessionId, paused }),
  messageSession: (serverId: string, sessionId: string, message: string) =>
    request<void>("POST", `/api/servers/${encodeURIComponent(serverId)}/sessions/message`, { sessionId, message }),
  resources: (serverId: string, after?: number) =>
    request<ResourceReport>("GET", `/api/servers/${encodeURIComponent(serverId)}/resources${after !== undefined ? `?after=${after}` : ""}`),
  conversions: (serverId: string) =>
    request<{ supported: boolean; count: number; items: { progress?: number; speed?: number }[]; problem?: string }>(
      "GET",
      `/api/servers/${encodeURIComponent(serverId)}/conversions`,
    ),
  browse: (serverId: string, library: string, kind: string, filter?: { key: string; value: string }, next?: string, sort?: string, order?: "asc" | "desc") => {
    // encodeURIComponent, not URLSearchParams: Stark's server reads "+" as a plus sign, not a space.
    const parts = [`kind=${kind}`];
    if (sort && sort !== "title") parts.push(`sort=${encodeURIComponent(sort)}`);
    if (order === "desc") parts.push("order=desc");
    if (filter) parts.push(`filter=${encodeURIComponent(filter.key)}`, `value=${encodeURIComponent(filter.value)}`);
    if (next) parts.push(`next=${encodeURIComponent(next)}`);
    return request<{ page: BrowsePage }>("GET", `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/items?${parts.join("&")}`);
  },
  browseFilters: (serverId: string, library: string, kind: string) =>
    request<{ filters: BrowseFilter[] }>("GET", `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/filters?kind=${kind}`),
  browseFilterValues: (serverId: string, library: string, kind: string, filter: string) =>
    request<{ values: BrowseFilterValue[] }>(
      "GET",
      `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/filters/${encodeURIComponent(filter)}?kind=${kind}`,
    ),
  browseCollections: (serverId: string, library: string, next?: string) =>
    request<{ page: BrowsePage }>(
      "GET",
      `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/collections${next ? `?next=${encodeURIComponent(next)}` : ""}`,
    ),
  browseChildren: (serverId: string, library: string, id: string, kind: "collection" | "show" | "season", next?: string) =>
    request<{ page: BrowsePage }>(
      "GET",
      `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/children/${encodeURIComponent(id)}?kind=${kind}${next ? `&next=${encodeURIComponent(next)}` : ""}`,
    ),
  libraries: (serverId: string) => request<LibrariesResponse>("GET", `/api/features/${encodeURIComponent(serverId)}/libraries`),
  saveLibraryLayout: (serverId: string, layout: LibraryLayout) =>
    request<LibraryLayout>("PUT", `/api/features/${encodeURIComponent(serverId)}/libraries/layout`, layout),
  countLibraries: (serverId: string) => request<void>("POST", `/api/features/${encodeURIComponent(serverId)}/libraries/count`),
  recentlyAdded: (serverId: string, type: "all" | "movie" | "show") =>
    request<{ items: AddedItem[] }>("GET", `/api/features/${encodeURIComponent(serverId)}/recent?type=${type}`),
  shelf: (serverId: string, kind: "show" | "movie", sort: string, order: "desc" | "asc", limit: number) =>
    request<{ items: ShelfItem[] }>(
      "GET",
      `/api/features/${encodeURIComponent(serverId)}/shelf?kind=${kind}&sort=${encodeURIComponent(sort)}&order=${order}&limit=${limit}`,
    ),
  updates: () => request<UpdateReport>("GET", "/api/updates"),
  saveUpdateSettings: (settings: UpdateSettings) => request<UpdateReport>("PUT", "/api/updates/settings", settings),
  checkUpdates: () => request<UpdateReport>("POST", "/api/updates/check"),
  linkSettings: () => request<LinkSettings>("GET", "/api/settings/links"),
  saveLinkSettings: (settings: LinkSettings) => request<LinkSettings>("PUT", "/api/settings/links", settings),
  resourceHistory: (serverId: string, hours: number) =>
    request<{ serverID: string; samples: ResourceSample[]; bucketSeconds: number }>(
      "GET",
      `/api/servers/${encodeURIComponent(serverId)}/resources/history?hours=${hours}`,
    ),
  logs: (serverId: string, after?: string) =>
    request<LogReport>("GET", `/api/servers/${encodeURIComponent(serverId)}/logs${after ? `?after=${encodeURIComponent(after)}` : ""}`),
  logArchiveUrl: (serverId: string) => `/api/servers/${encodeURIComponent(serverId)}/logs/archive`,
  liveConnection: (serverId: string) =>
    request<{ live: boolean; refused: boolean; eventsKeySet: boolean }>("GET", `/api/servers/${encodeURIComponent(serverId)}/live`),
  setSiloEventsKey: (serverId: string, apiKey: string | null) =>
    request<void>("PUT", `/api/servers/${encodeURIComponent(serverId)}/silo/events-key`, { apiKey }),
  statsOverview: (period: StatsPeriod, server: StatsServers, who?: StatsWho, media?: StatsMedia) =>
    request<StatsOverview>("GET", `/api/stats/overview?${statsQuery(period, server, who, media)}`),
  statsTitle: (period: StatsPeriod, server: StatsServers, type: StatsTitleType, title: string, year?: number) =>
    request<StatsTitleDetail>(
      "GET",
      // encodeURIComponent, not URLSearchParams: Stark's server reads "+" as a plus sign, not a space.
      `/api/stats/title?${statsQuery(period, server)}&type=${type}&title=${encodeURIComponent(title)}${year !== undefined ? `&year=${year}` : ""}`,
    ),
  listLookup: (serverId: string, items: string[]) =>
    request<ListLookupResponse>("POST", `/api/servers/${encodeURIComponent(serverId)}/lists/lookup`, { items }),
  setFavorite: (serverId: string, itemId: string, on: boolean) =>
    request<{ itemID: string; isFavorite: boolean }>("PUT", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/favorite`, { on }),
  collections: (serverId: string, itemId: string) =>
    request<CollectionsResponse>("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/collections`),
  setInCollection: (serverId: string, itemId: string, collectionId: string, on: boolean) =>
    request<CollectionsResponse>(
      on ? "PUT" : "DELETE",
      `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/collections/${encodeURIComponent(collectionId)}`,
    ),
  createCollection: (serverId: string, itemId: string, title: string) =>
    request<CollectionsResponse>("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/collections`, { title }),
  rating: (serverId: string, itemId: string) =>
    request<RatingResponse>("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/rating`),
  setRating: (serverId: string, itemId: string, rating: number | null, context?: RatingContext) =>
    request<RatingResponse>("PUT", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/rating`, { rating, context }),
  ratingParents: (serverId: string, itemId: string) =>
    request<{ parents: RatingParent[] }>("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/parents`),
  statsRatings: (period: StatsPeriod, server: StatsServers, who?: StatsWho, media?: StatsMedia) =>
    request<RatingsSummary>("GET", `/api/stats/ratings?${statsQuery(period, server, who, media)}`),
  statsRatedTitles: (period: StatsPeriod, server: StatsServers, who: StatsWho | undefined, media: StatsMedia | undefined, rating?: number, sort?: RatedSort) =>
    request<{ rating?: number; titles: RatedTitle[] }>(
      "GET",
      `/api/stats/ratings/titles?${statsQuery(period, server, who, media)}${rating ? `&rating=${rating}` : ""}${
        sort ? `&sort=${sort.split(":")[0]}&order=${sort.split(":")[1]}` : ""
      }`,
    ),
  statsPersonLookup: (serverId: string, userId: string | undefined, name: string) =>
    request<{ personID?: number }>(
      "GET",
      `/api/stats/person-lookup?server=${encodeURIComponent(serverId)}&name=${encodeURIComponent(name)}${userId ? `&user=${encodeURIComponent(userId)}` : ""}`,
    ),
  statsPerson: (period: StatsPeriod, server: StatsServers, id: number) =>
    request<StatsPersonDetail>("GET", `/api/stats/people/${id}?${statsQuery(period, server)}`),
  statsPeople: (period: StatsPeriod, server: StatsServers) => request<{ people: StatsPerson[] }>("GET", `/api/stats/people?${statsQuery(period, server)}`),
  statsLibraries: (period: StatsPeriod, server: StatsServers, who?: StatsWho, media?: StatsMedia) =>
    request<{ libraries: StatsLibrary[] }>("GET", `/api/stats/libraries?${statsQuery(period, server, who, media)}`),
  linkAccount: (accountId: number, personId: number | null) => request<void>("POST", `/api/stats/accounts/${accountId}/link`, { personId }),
  renamePerson: (personId: number, name: string) => request<void>("PUT", `/api/stats/people/${personId}`, { name }),
  /** Sets a person's alias; an empty string clears it. */
  setAlias: (personId: number, alias: string) => request<void>("PUT", `/api/stats/people/${personId}`, { alias }),
  setPersonHidden: (personId: number, hidden: boolean) => request<void>("PUT", `/api/stats/people/${personId}`, { hidden }),
  serverActivity: (serverId: string) => request<ServerActivityReport>("GET", `/api/servers/${encodeURIComponent(serverId)}/activity`),
  cancelActivity: (serverId: string, activityId: string) =>
    request<void>("POST", `/api/servers/${encodeURIComponent(serverId)}/activity/${encodeURIComponent(activityId)}/cancel`),
  serverTasks: (serverId: string) => request<ServerTasks>("GET", `/api/servers/${encodeURIComponent(serverId)}/tasks`),
  runTask: (serverId: string, taskId: string, stop = false) =>
    request<{ message: string }>("POST", `/api/servers/${encodeURIComponent(serverId)}/tasks/${encodeURIComponent(taskId)}/${stop ? "stop" : "run"}`),
  serverMaintenance: (serverId: string, action: string, message?: string) =>
    request<{ message: string }>("POST", `/api/servers/${encodeURIComponent(serverId)}/maintenance/${encodeURIComponent(action)}`, action === "restart" ? { message } : undefined),
  historyForItem: (serverId: string, itemId: string) =>
    request<HistoryDetail>("GET", `/api/history/item?server=${encodeURIComponent(serverId)}&item=${encodeURIComponent(itemId)}`),
  itemAction: (serverId: string, itemId: string, action: "refresh" | "analyze") =>
    request<{ message: string }>("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/${action}`, {}),
  artwork: (serverId: string, itemId: string, kind: ArtworkKind, show: boolean) =>
    request<ArtworkList>("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/artwork?kind=${kind}${show ? "&show=1" : ""}`),
  useArtwork: (serverId: string, itemId: string, kind: ArtworkKind, choice: string) =>
    request<{ message: string }>("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/artwork`, { kind, choice }),
  uploadArtwork: (serverId: string, itemId: string, kind: ArtworkKind, data: string) =>
    request<{ message: string }>("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/artwork/upload`, { kind, data }),
  search: (query: string, signal?: AbortSignal) => request<SearchResults>("GET", `/api/search?q=${encodeURIComponent(query)}`, undefined, signal),
  matches: (serverId: string, itemId: string, title?: string, year?: number) => {
    const query = new URLSearchParams();
    if (title) query.set("title", title);
    if (year) query.set("year", String(year));
    const suffix = query.toString();
    return request<MatchList>("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/match${suffix ? `?${suffix}` : ""}`);
  },
  applyMatch: (serverId: string, itemId: string, choice: string) =>
    request<{ message: string }>("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/match`, { choice }),
  libraryAction: (serverId: string, libraryId: string, action: LibraryAction) =>
    request<{ message: string }>("POST", `/api/servers/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(libraryId)}/${action}`),
  serverDevices: (serverId: string) =>
    request<{ serverID: string; kind: ServerKind; groups: DeviceGroup[] }>("GET", `/api/servers/${encodeURIComponent(serverId)}/devices`),
  removeDevice: (serverId: string, deviceId: string, userId?: string) =>
    request<{ message: string }>(
      "DELETE",
      `/api/servers/${encodeURIComponent(serverId)}/devices/${encodeURIComponent(deviceId)}${userId ? `?user=${encodeURIComponent(userId)}` : ""}`,
    ),
  history: (who: HistoryWho, server: string, before?: string, q?: string, person?: number, period: StatsPeriod = "all", media: StatsMedia = "all") =>
    request<{ plays: StatsPlay[]; next?: string }>(
      "GET",
      `/api/history?who=${who}&server=${encodeURIComponent(server)}&period=${period}&media=${media}${before ? `&before=${encodeURIComponent(before)}` : ""}${q ? `&q=${encodeURIComponent(q)}` : ""}${person !== undefined ? `&person=${person}` : ""}`,
    ),
  historyDetail: (id: number) => request<HistoryDetail>("GET", `/api/history/${id}`),
  users: (period: UsersPeriod, server: string) => request<UsersSummary>("GET", `/api/users?period=${period}&server=${encodeURIComponent(server)}`),
  manage: (serverId: string) => request<ManageServer>("GET", `/api/manage/${encodeURIComponent(serverId)}`),
  managedUser: (serverId: string, userId: string) =>
    request<ManagedUserDetail>("GET", `/api/manage/${encodeURIComponent(serverId)}/users/${encodeURIComponent(userId)}`),
  saveManagedUser: (
    serverId: string,
    userId: string,
    body: { allLibraries: boolean; libraryIDs?: string[]; plex?: PlexRestrictions; silo?: SiloRestrictions },
  ) => request<void>("PUT", `/api/manage/${encodeURIComponent(serverId)}/users/${encodeURIComponent(userId)}`, body),
  removeManagedUser: (serverId: string, userId: string) =>
    request<void>("DELETE", `/api/manage/${encodeURIComponent(serverId)}/users/${encodeURIComponent(userId)}`),
  invite: (serverId: string, body: InviteRequest) =>
    request<{ message: string; code?: string; signupURL?: string }>("POST", `/api/manage/${encodeURIComponent(serverId)}/invites`, body),
  cancelInvite: (serverId: string, inviteId: string) =>
    request<void>("DELETE", `/api/manage/${encodeURIComponent(serverId)}/invites/${encodeURIComponent(inviteId)}`),
  events: (serverId?: string, period: StatsPeriod = "all", before?: number) =>
    request<{ events: EventRecord[]; next?: number }>(
      "GET",
      `/api/events/alerts?period=${period}${serverId ? `&server=${encodeURIComponent(serverId)}` : ""}${before !== undefined ? `&before=${before}` : ""}`,
    ),
  clearEvents: (serverId?: string) =>
    request<void>("DELETE", `/api/events/alerts${serverId ? `?server=${encodeURIComponent(serverId)}` : ""}`),

  alertSettings: () => request<AlertSettings>("GET", "/api/settings/alerts"),
  updateAlerts: (alerts: Record<string, { apprise: boolean; events: boolean }>) =>
    request<AlertSettings>("PUT", "/api/settings/alerts", { alerts }),
  updateNewMediaGrouping: (grouping: NewMediaGrouping) => request<AlertSettings>("PUT", "/api/settings/alerts/grouping", grouping),
  plexWebhook: () => request<PlexWebhookSettings>("GET", "/api/settings/webhooks/plex"),
  regeneratePlexWebhook: () => request<PlexWebhookSettings>("POST", "/api/settings/webhooks/plex/secret", {}),
  notifications: () => request<NotificationSettings>("GET", "/api/settings/notifications"),
  updateNotifications: (appriseKey: string, appriseTag: string | null) =>
    request<NotificationSettings>("PUT", "/api/settings/notifications", { appriseKey, appriseTag }),
  setAttachPosters: (attachPosters: boolean) =>
    request<NotificationSettings>("PUT", "/api/settings/notifications/posters", { attachPosters }),
  testNotification: () => request<{ sent: boolean; message: string }>("POST", "/api/settings/notifications/test", {}),
};
