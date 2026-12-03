import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { createPortal } from "react-dom";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery } from "@tanstack/react-query";
import { ArrowLeft, ChevronDown, ChevronsDownUp, ChevronsUpDown, Crosshair, CircleStop, Cpu, EllipsisVertical, Film, Gauge, Globe, History, ImagePlus, Info, Lock, LockOpen, MessageSquare, MonitorPlay, Music, Pause, Play, RefreshCw, ScanSearch, Star, Tv, UserRound, Wifi, X } from "lucide-react";
import { ApiError, api, type NowPlayingSession, type PlaybackDecision, type ServerStatus, type Track } from "../lib/api";
import { setServerChoice, useActivity, useCan, useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Button, Card, ErrorText, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { DetailGroup, DetailRow, MediaDetailsView, PersonView, StopPanel } from "../components/MediaPanels";
import { ArtworkSheet } from "../components/ArtworkSheet";
import { FixMatchSheet } from "../components/FixMatchSheet";
import { MenuAction, MenuButton, Sheet } from "../components/Sheet";
import { HistoryDialog } from "./History";
import type { CastMember } from "../lib/api";
import { streamDetailsKey, suggestionsKey, useFlag } from "../lib/preferences";
import { RecentShelf } from "../components/RecentShelf";
import { linkClass, personHref } from "./WatchStats";
import { TitleRating, canRate } from "../components/StarRating";
import { TitleListActions } from "../components/TitleLists";
import { PersonAvatar } from "../components/PersonAvatar";

/// Stream details opened or closed by hand, per card, so opening one card leaves the others as
/// they were. It lasts while Stark is open; new cards start from the Settings default.
const detailsChoices = new Map<string, boolean>();
const detailsListeners = new Set<() => void>();
let detailsVersion = 0;
function subscribeDetails(listener: () => void) {
  detailsListeners.add(listener);
  return () => detailsListeners.delete(listener);
}
/// Opens or closes stream details on the given cards, and tells every card and the page.
function setDetails(ids: string[], open: boolean) {
  for (const id of ids) detailsChoices.set(id, open);
  detailsVersion += 1;
  detailsListeners.forEach((listener) => listener());
}
/// Re-renders when any card's stream details open or close.
function useDetailsVersion() {
  return useSyncExternalStore(subscribeDetails, () => detailsVersion);
}

/// The person Stark knows the stream's user as, once it has seen them.
function usePersonID(session: NowPlayingSession): number | undefined {
  const name = session.facts?.userName ?? session.user;
  const lookup = useQuery({
    queryKey: ["stats", "person-lookup", session.serverID, session.facts?.userID, name],
    queryFn: () => api.statsPersonLookup(session.serverID, session.facts?.userID ?? undefined, name),
    staleTime: 5 * 60_000,
  });
  return lookup.data?.personID;
}

/// The stream's user, linked to their watch stats once Stark knows who they are.
function UserLink({ session }: { session: NowPlayingSession }) {
  const id = usePersonID(session);
  if (id === undefined) return <>{session.user}</>;
  return (
    <Link to={personHref(id, "week", "all")} className={linkClass}>
      {session.user}
    </Link>
  );
}

function formatTime(seconds?: number): string {
  if (seconds === undefined || !Number.isFinite(seconds)) return "--:--";
  const total = Math.max(0, Math.floor(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const secs = total % 60;
  const pad = (value: number) => value.toString().padStart(2, "0");
  return hours > 0 ? `${hours}:${pad(minutes)}:${pad(secs)}` : `${minutes}:${pad(secs)}`;
}

function formatBitrate(kbps?: number): string | undefined {
  if (!kbps) return undefined;
  return kbps >= 1000 ? `${(kbps / 1000).toFixed(1)} Mbps` : `${kbps} kbps`;
}

const decisionStyle: Record<PlaybackDecision, { label: string; className: string }> = {
  directPlay: { label: "Direct Play", className: "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200" },
  directStream: { label: "Direct Stream", className: "bg-sky-100 text-sky-900 dark:bg-sky-500/15 dark:text-sky-200" },
  transcode: { label: "Transcode", className: "bg-amber-100 text-amber-900 dark:bg-amber-500/20 dark:text-amber-200" },
  unknown: { label: "Playing", className: "bg-slate-200 text-slate-700 dark:bg-slate-800 dark:text-slate-300" },
};

function MediaIcon({ type }: { type?: string }) {
  const className = "size-8 text-slate-400";
  if (type === "episode" || type === "show") return <Tv className={className} aria-hidden="true" />;
  if (type === "track" || type === "album") return <Music className={className} aria-hidden="true" />;
  return <Film className={className} aria-hidden="true" />;
}

function Poster({ session }: { session: NowPlayingSession }) {
  const [failed, setFailed] = useState(false);
  const square = session.mediaType === "track";
  const size = square ? "w-20 h-20 sm:w-24 sm:h-24" : "w-20 h-30 sm:w-24 sm:h-36";
  if (!session.posterPath || failed) {
    return (
      <div className={`${size} flex shrink-0 items-center justify-center rounded-lg bg-slate-100 dark:bg-slate-800`}>
        <MediaIcon type={session.mediaType} />
      </div>
    );
  }
  return (
    <img
      src={session.posterPath}
      alt=""
      loading="lazy"
      onError={() => setFailed(true)}
      className={`${size} shrink-0 rounded-lg bg-slate-100 object-cover dark:bg-slate-800`}
    />
  );
}

function trackText(track: Track): { source: string; output?: string } {
  const hw = (on?: boolean) => (on ? " (HW)" : "");
  const source = `${track.source ?? ""}${hw(track.hardwareDecode)}`;
  const output = track.transcoding && track.output ? `${track.output}${hw(track.hardwareEncode)}` : undefined;
  return { source, output };
}

function TrackValue({ track }: { track: Track }) {
  const { source, output } = trackText(track);
  return (
    <>
      {source}
      {output ? (
        <span className="text-amber-700 dark:text-amber-300"> → {output}</span>
      ) : (
        <span className="text-slate-500"> (direct)</span>
      )}
      {track.language && <span className="text-slate-500">, {track.language}</span>}
    </>
  );
}

/** "en" or "English" → "English"; anything Intl can't name is shown as it is. */
function languageName(language?: string): string | undefined {
  if (!language) return undefined;
  if (/^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$/.test(language)) {
    try {
      return new Intl.DisplayNames([navigator.language || "en"], { type: "language" }).of(language) ?? language;
    } catch {
      return language;
    }
  }
  return language;
}

/** Subtitles as "English (SRT)", with "burned in" or the format the player receives. */
export function SubtitleValue({ track }: { track: Track }) {
  const language = languageName(track.language);
  return (
    <>
      {language ? `${language} (${track.source})` : track.source}
      {track.output && <span className="text-amber-700 dark:text-amber-300"> {track.transcoding ? track.output.toLowerCase() : `→ ${track.output}`}</span>}
    </>
  );
}

function TrackRow({ label, track }: { label: string; track?: Track }) {
  if (!track?.source) return null;
  return (
    <div className="flex gap-2">
      <dt className="w-16 shrink-0 text-slate-500">{label}</dt>
      <dd className="min-w-0">
        <TrackValue track={track} />
      </dd>
    </div>
  );
}

function streamLabel(session: NowPlayingSession): string {
  const base = decisionStyle[session.decision].label;
  if (session.throttled) return `${base} (throttled)`;
  if (session.transcodeSpeed && session.transcodeSpeed > 0) return `${base} (${session.transcodeSpeed.toFixed(1)}× speed)`;
  return base;
}

function endTime(session: NowPlayingSession): string | undefined {
  if (session.durationSeconds === undefined || session.positionSeconds === undefined) return undefined;
  const remaining = session.durationSeconds - session.positionSeconds;
  return new Date(Date.now() + remaining * 1000).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
}

// The position each stream last reported, and when this page saw it, so a playing stream's
// progress moves every second between checks instead of jumping.
const reported = new Map<string, { position: number; at: number }>();

function useLivePosition(session: NowPlayingSession): number | undefined {
  const [, setTick] = useState(0);
  useEffect(() => {
    if (session.state !== "playing") return;
    const timer = window.setInterval(() => setTick((value) => value + 1), 1000);
    return () => window.clearInterval(timer);
  }, [session.state]);
  if (session.positionSeconds === undefined) return undefined;
  const entry = reported.get(session.id);
  if (!entry || entry.position !== session.positionSeconds) {
    reported.set(session.id, { position: session.positionSeconds, at: Date.now() });
    return session.positionSeconds;
  }
  if (session.state !== "playing") return entry.position;
  const position = entry.position + (Date.now() - entry.at) / 1000;
  return session.durationSeconds !== undefined ? Math.min(position, session.durationSeconds) : position;
}

/// What the "…" menu on a stream card opens.
type CardAction = "itemHistory" | "artwork" | "match" | "media" | "stop";

function SessionCard({ session: reportedSession, server, onOpen, onAction }: {
  session: NowPlayingSession;
  server: ServerStatus;
  onOpen: () => void;
  onAction: (action: CardAction) => void;
}) {
  const session = { ...reportedSession, positionSeconds: useLivePosition(reportedSession) };
  const progress = session.durationSeconds && session.positionSeconds !== undefined
    ? Math.min(100, Math.max(0, (session.positionSeconds / session.durationSeconds) * 100))
    : undefined;
  const remaining = session.durationSeconds !== undefined && session.positionSeconds !== undefined
    ? session.durationSeconds - session.positionSeconds
    : undefined;
  const endsAt = remaining !== undefined && session.state === "playing"
    ? new Date(Date.now() + remaining * 1000).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })
    : undefined;
  const decision = decisionStyle[session.decision];
  const [detailsDefault] = useFlag(streamDetailsKey, true);
  const personID = usePersonID(reportedSession);
  useDetailsVersion();
  const showDetails = detailsChoices.get(session.id) ?? detailsDefault;
  const toggleDetails = () => setDetails([session.id], !showDetails);
  const location = session.player.local === true ? "On your network" : session.player.local === false ? "Remote" : undefined;

  return (
    <Card className="flex cursor-pointer flex-col gap-3 transition hover:border-sky-400 focus-within:border-sky-400 dark:hover:border-sky-500/60">
      <div
        className="flex gap-3 rounded-lg focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500"
        role="button"
        tabIndex={0}
        aria-label={`Details for ${session.title}, ${session.user}`}
        onClick={onOpen}
        onKeyDown={(event) => {
          if (event.key === "Enter" || event.key === " ") {
            event.preventDefault();
            onOpen();
          }
        }}
      >
        <Poster session={session} />
        <div className="min-w-0 flex-1">
          {/* Title, subtitle and stars on the left; the ⋮ menu, heart and collection button stacked
              on the right, each on the line of the text beside it. */}
          <div className="grid grid-cols-[minmax(0,1fr)_auto_auto] items-center gap-x-2">
            <p className="col-start-1 row-start-1 truncate text-base font-semibold" title={session.title}>{session.title}</p>
            <span
              className={`col-start-2 row-start-1 inline-flex items-center gap-1 justify-self-end rounded-full px-2 py-0.5 text-xs font-medium ${
                session.state === "paused"
                  ? "bg-slate-200 text-slate-700 dark:bg-slate-800 dark:text-slate-300"
                  : "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200"
              }`}
            >
              {session.state === "paused" ? <Pause className="size-3" aria-hidden="true" /> : <Play className="size-3" aria-hidden="true" />}
              {session.state === "paused" ? "Paused" : session.state === "buffering" ? "Buffering" : "Playing"}
            </span>
            <span className="col-start-3 row-start-1 -my-1.5 -mr-2 justify-self-center" onClick={(event) => event.stopPropagation()} onKeyDown={(event) => event.stopPropagation()}>
              <CardMenu session={session} server={server} onAction={onAction} />
            </span>
            {session.subtitle && <p className="col-span-2 col-start-1 row-start-2 truncate text-sm text-slate-600 dark:text-slate-400">{session.subtitle}</p>}
            {session.mediaID && (
              <>
                <TitleListActions serverId={session.serverID} itemId={session.mediaID} online={server.health !== "offline"} collect={false} className="col-start-3 row-start-2 -my-2 -mr-2 justify-self-center" />
                {(session.mediaType === "movie" || session.mediaType === "episode") && canRate(server.kind, session.mediaType) && (
                  <span className="col-span-2 col-start-1 row-start-3 mt-1 flex items-center" onKeyDown={(event) => event.stopPropagation()}>
                    <TitleRating serverId={session.serverID} itemId={session.mediaID} size="size-5" compact />
                  </span>
                )}
                <TitleListActions serverId={session.serverID} itemId={session.mediaID} online={server.health !== "offline"} heart={false} className="col-start-3 row-start-3 -my-1.5 -mr-2 justify-self-center" />
              </>
            )}
          </div>
          <p className="mt-1 flex items-center gap-1.5 text-sm font-medium">
            <PersonAvatar personId={personID} name={session.user} size="size-5" text="text-[10px]" hasAvatar={personID !== undefined} />
            <span className="min-w-0 truncate">{session.user}</span>
          </p>
          <p className="flex items-start gap-1 text-sm text-slate-600 dark:text-slate-400">
            <MonitorPlay className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
            <span className="min-w-0">
              {[session.player.name, session.player.product !== session.player.name ? session.player.product : undefined, session.player.platform]
                .filter(Boolean)
                .join(" · ") || "Unknown player"}
            </span>
          </p>
          <div className="mt-2 flex flex-wrap gap-1.5">
            <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${decision.className}`}>{decision.label}</span>
            {session.hardwareTranscode && (
              <span className="inline-flex items-center gap-1 rounded-full bg-violet-100 px-2 py-0.5 text-xs font-medium text-violet-900 dark:bg-violet-500/15 dark:text-violet-200">
                <Cpu className="size-3" aria-hidden="true" /> Hardware
              </span>
            )}
            {location && (
              <span className="inline-flex items-center gap-1 rounded-full bg-slate-100 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300">
                <Wifi className="size-3" aria-hidden="true" /> {location}
              </span>
            )}
          </div>
        </div>
      </div>

      <div>
        <div
          className="h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800"
          role="progressbar"
          aria-valuemin={0}
          aria-valuemax={100}
          aria-valuenow={progress !== undefined ? Math.round(progress) : undefined}
          aria-label="Progress"
        >
          <div className="h-full rounded-full bg-sky-500" style={{ width: `${progress ?? 0}%` }} />
        </div>
        <div className="mt-1 flex items-center justify-between gap-2 text-xs text-slate-500">
          <span>{formatTime(session.positionSeconds)} / {formatTime(session.durationSeconds)}</span>
          <span className="flex items-center gap-1">
            {endsAt ? `Ends ${endsAt}` : remaining !== undefined ? `${formatTime(remaining)} left` : ""}
            <button
              onClick={toggleDetails}
              aria-expanded={showDetails}
              aria-label={showDetails ? "Hide stream details" : "Show stream details"}
              title={showDetails ? "Hide stream details" : "Show stream details"}
              className="-my-2 -mr-2 inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800"
            >
              <ChevronDown className={`size-4 transition-transform ${showDetails ? "rotate-180" : ""}`} aria-hidden="true" />
            </button>
          </span>
        </div>
      </div>

      {showDetails && <dl className="space-y-1 text-sm" onClick={onOpen}>
        <TrackRow label="Video" track={session.video} />
        <TrackRow label="Audio" track={session.audio} />
        {session.subtitles?.source && (
          <div className="flex gap-2">
            <dt className="w-16 shrink-0 text-slate-500">Subtitles</dt>
            <dd className="min-w-0"><SubtitleValue track={session.subtitles} /></dd>
          </div>
        )}
        <TrackRow label="Container" track={session.container} />
        {session.bitrateKbps !== undefined && (
          <div className="flex gap-2">
            <dt className="w-16 shrink-0 text-slate-500">Stream</dt>
            <dd className="flex flex-wrap items-center gap-x-2">
              {formatBitrate(session.bitrateKbps)}
              {(session.throttled || (session.transcodeSpeed ?? 0) > 0) && (
                <span className="inline-flex items-center gap-1 text-slate-600 dark:text-slate-400">
                  <Gauge className="size-3.5" aria-hidden="true" />
                  {session.throttled ? "Throttled" : `${session.transcodeSpeed!.toFixed(1)}× speed`}
                </span>
              )}
            </dd>
          </div>
        )}
        {session.player.address && (
          <div className="flex gap-2">
            <dt className="w-16 shrink-0 text-slate-500">Address</dt>
            <dd className="font-mono text-xs leading-5">{session.player.address}</dd>
          </div>
        )}
      </dl>}
    </Card>
  );
}

/// The "…" menu on a stream card, like Plex Dash: the title's and the person's history, artwork,
/// Media details, refresh, analyse and stop.
function CardMenu({ session, server, onAction }: { session: NowPlayingSession; server: ServerStatus; onAction: (action: CardAction) => void }) {
  const navigate = useNavigate();
  const personID = usePersonID(session);
  const [note, setNote] = useState<{ text: string; failed: boolean } | null>(null);
  const [rating, setRating] = useState<"season" | "show" | null>(null);
  const item = session.mediaID;
  const online = server.health !== "offline";
  const metadata = useCan("metadata");
  const control = useCan("stream_control");
  const stopCapability = server.capabilities.find((capability) => capability.capability === "terminateStream");
  const canStop = control && stopCapability !== undefined && stopCapability.requirement !== "notSupported";
  const action = useMutation({
    mutationFn: (kind: "refresh" | "analyze") => api.itemAction(session.serverID, item!, kind),
    onSuccess: (result) => setNote({ text: result.message, failed: false }),
    onError: (error) => setNote({ text: error instanceof Error ? error.message : "That didn't work.", failed: true }),
  });
  useEffect(() => {
    if (!note) return;
    const timer = setTimeout(() => setNote(null), 6000);
    return () => clearTimeout(timer);
  }, [note]);
  const noItem = item ? undefined : "The server didn't say what is playing";
  return (
    <span className="relative inline-block">
      <MenuButton label={`Actions for ${session.title}`} icon={<EllipsisVertical className="size-5" aria-hidden="true" />} bare>
        {(close) => (
          <div role="menu" aria-label={`Actions for ${session.title}`}>
            {item && session.mediaType === "episode" && (
              <>
                {canRate(server.kind, "season") && (
                  <MenuAction icon={<Star />} disabled={!online} onSelect={() => { close(); setRating("season"); }}>Rate season</MenuAction>
                )}
                <MenuAction icon={<Star />} disabled={!online} onSelect={() => { close(); setRating("show"); }}>Rate show</MenuAction>
                <div role="separator" className="mx-2 my-1 border-t border-slate-200 dark:border-slate-700" />
              </>
            )}
            <MenuAction icon={<History />} disabled={!item} hint={noItem} onSelect={() => { close(); onAction("itemHistory"); }}>Item history</MenuAction>
            <MenuAction
              icon={<UserRound />}
              disabled={personID === undefined}
              hint={personID === undefined ? "Stark hasn't recorded a play by this person yet" : undefined}
              onSelect={() => { close(); navigate(`/history?person=${personID}&name=${encodeURIComponent(session.user)}`); }}
            >
              User history
            </MenuAction>
            {metadata && <MenuAction icon={<ImagePlus />} disabled={!item || !online} hint={noItem} onSelect={() => { close(); onAction("artwork"); }}>Edit artwork</MenuAction>}
            {metadata && (session.mediaType === "movie" || session.mediaType === "episode") && (
              <MenuAction icon={<Crosshair />} disabled={!item || !online} hint={noItem} onSelect={() => { close(); onAction("match"); }}>Fix match</MenuAction>
            )}
            <MenuAction icon={<Info />} disabled={!item || !online} hint={noItem} onSelect={() => { close(); onAction("media"); }}>Media details</MenuAction>
            {metadata && (
              <MenuAction icon={<RefreshCw />} disabled={!item || !online || action.isPending} hint={noItem} onSelect={() => { close(); action.mutate("refresh"); }}>
                Refresh metadata
              </MenuAction>
            )}
            {metadata && server.kind === "plex" && (
              <MenuAction icon={<ScanSearch />} disabled={!item || !online || action.isPending} hint={noItem} onSelect={() => { close(); action.mutate("analyze"); }}>
                Analyse
              </MenuAction>
            )}
            {canStop && (
              <MenuAction icon={<CircleStop />} danger onSelect={() => { close(); onAction("stop"); }}>
                Stop playback{stopCapability?.available === false ? " (Plex Pass)" : ""}
              </MenuAction>
            )}
          </div>
        )}
      </MenuButton>
      {rating && item &&
        createPortal(
          <span onClick={(event) => event.stopPropagation()} onKeyDown={(event) => event.stopPropagation()}>
            <RateParentSheet serverId={session.serverID} itemId={item} kind={rating} onClose={() => setRating(null)} />
          </span>,
          document.body,
        )}
      {note && (
        <span
          role="status"
          className={`absolute right-0 top-full z-10 mt-1 w-64 rounded-lg px-3 py-2 text-xs shadow ${
            note.failed ? "bg-rose-50 text-rose-900 dark:bg-rose-950 dark:text-rose-200" : "bg-emerald-50 text-emerald-900 dark:bg-emerald-950 dark:text-emerald-200"
          }`}
        >
          {note.text}
        </span>
      )}
    </span>
  );
}

/// Rates the season or show of the episode playing. Its season and show are asked of the server
/// once per episode, then remembered.
function RateParentSheet({ serverId, itemId, kind, onClose }: { serverId: string; itemId: string; kind: "season" | "show"; onClose: () => void }) {
  const parents = useQuery({
    queryKey: ["rating-parents", serverId, itemId],
    queryFn: () => api.ratingParents(serverId, itemId).then((r) => r.parents),
    staleTime: Infinity,
    retry: false,
  });
  const parent = parents.data?.find((entry) => entry.kind === kind);
  const name = parent ? (parent.kind === "season" ? (parent.season !== undefined ? `Season ${parent.season}` : parent.title) : parent.title) : undefined;
  return (
    <Sheet title={kind === "season" ? "Rate season" : "Rate show"} onClose={onClose}>
      <div className="space-y-3 p-4">
        <ErrorText error={parents.error} />
        {parents.isPending && <p className="text-sm text-slate-500">Finding the {kind}…</p>}
        {parents.isSuccess && !parent && <p className="text-sm text-slate-500">The server didn't say which {kind} this episode belongs to.</p>}
        {parent && (
          <>
            <div>
              {parent.kind === "season" && parent.showTitle && <p className="text-sm text-slate-500">{parent.showTitle}</p>}
              <p className="text-lg font-semibold">{name}</p>
            </div>
            <TitleRating
              serverId={serverId}
              itemId={parent.id}
              size="size-7"
              context={{ kind: parent.kind, title: parent.title, showTitle: parent.showTitle, season: parent.season }}
              label={`Your rating of ${parent.kind === "season" && parent.showTitle ? `${parent.showTitle}, ${name}` : name}`}
            />
          </>
        )}
      </div>
    </Sheet>
  );
}

/// Item history from a stream card: every play of what is playing, from Stark's own history.
function ItemHistory({ session, servers, onClose }: { session: NowPlayingSession; servers: Map<string, ServerStatus>; onClose: () => void }) {
  const detail = useQuery({
    queryKey: ["history", "item", session.serverID, session.mediaID],
    queryFn: () => api.historyForItem(session.serverID, session.mediaID!),
    retry: false,
  });
  if (detail.data) return <HistoryDialog play={detail.data.play} servers={servers} onClose={onClose} />;
  return (
    <Sheet title="History details" onClose={onClose}>
      <div className="p-4 text-sm">
        {detail.isPending && <p className="text-slate-500">Loading…</p>}
        {detail.error instanceof ApiError && detail.error.status === 404 ? (
          <p className="text-slate-600 dark:text-slate-400">Stark hasn't recorded a play of {session.title} yet. This one appears once Stark records it.</p>
        ) : (
          <ErrorText error={detail.error} />
        )}
      </div>
    </Sheet>
  );
}

/// Everything Stark knows about one stream. Stays live while open.
function SessionDetails({ session: reportedSession, server, start, onClose }: {
  session: NowPlayingSession;
  server?: ServerStatus;
  /// Opens straight on Media details or the Stop panel, from the card's menu.
  start?: "media" | "stop";
  onClose: () => void;
}) {
  const session = { ...reportedSession, positionSeconds: useLivePosition(reportedSession) };
  const closeRef = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    closeRef.current?.focus();
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && onClose();
    window.addEventListener("keydown", onKey);
    const overflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      window.removeEventListener("keydown", onKey);
      document.body.style.overflow = overflow;
    };
  }, [onClose]);

  // Info, a cast member and their titles open on top of the stream; Back returns.
  type View = { kind: "media"; itemId: string } | { kind: "person"; member: CastMember };
  const [stack, setStack] = useState<View[]>(start === "media" && reportedSession.mediaID ? [{ kind: "media", itemId: reportedSession.mediaID }] : []);
  const [stopping, setStopping] = useState(start === "stop");
  const [stopped, setStopped] = useState(false);
  const [messaging, setMessaging] = useState(false);
  const view = stack[stack.length - 1];
  const push = (next: View) => {
    setStack((current) => [...current, next]);
    scrollRef.current?.scrollTo({ top: 0 });
  };
  const scrollRef = useRef<HTMLDivElement>(null);
  const control = useCan("stream_control");
  const stopCapability = server?.capabilities.find((capability) => capability.capability === "terminateStream");
  const canStop = control && stopCapability?.requirement !== "notSupported";
  const needsPlexPass = server?.kind === "plex" && stopCapability?.available === false;
  const has = (name: string) => server?.capabilities.some((capability) => capability.capability === name && capability.available) ?? false;
  const canPause = control && has("pauseResumeStream");
  const canMessage = control && has("messageStream");
  const pause = useMutation({
    mutationFn: () => api.pauseSession(session.serverID, session.id, session.state !== "paused"),
  });
  const heading = view?.kind === "media" ? "Media details" : view?.kind === "person" ? "Appears in" : "Stream details";

  const progress = session.durationSeconds && session.positionSeconds !== undefined
    ? Math.min(100, Math.max(0, (session.positionSeconds / session.durationSeconds) * 100))
    : 0;
  const eta = endTime(session);
  const withVersion = (name?: string, version?: string) => (name ? (version ? `${name} (${version})` : name) : undefined);
  const quality = [formatBitrate(session.bitrateKbps), session.decision === "transcode" ? session.video?.output?.split(" ")[0] : session.video?.source?.split(" ")[0]]
    .filter(Boolean)
    .join(" ");
  const container = session.container?.source
    ? session.container.output ? `${session.container.source} → ${session.container.output}` : `${session.container.source} (direct)`
    : undefined;

  return (
    <div className="fixed inset-0 z-30 flex items-end justify-center bg-slate-950/60 sm:items-center sm:p-6" onClick={onClose}>
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="stream-details-title"
        onClick={(event) => event.stopPropagation()}
        ref={scrollRef}
        className="max-h-[92dvh] w-full max-w-xl overflow-y-auto rounded-t-2xl bg-white pb-[env(safe-area-inset-bottom)] shadow-xl sm:rounded-2xl dark:bg-slate-900"
      >
        <div className="sticky top-0 z-10 flex items-center gap-1 border-b border-slate-200 bg-white/95 px-2 py-1.5 backdrop-blur dark:border-slate-800 dark:bg-slate-900/95">
          {view ? (
            <button onClick={() => setStack((current) => current.slice(0, -1))} className={iconButton} aria-label="Back">
              <ArrowLeft className="size-5" aria-hidden="true" />
            </button>
          ) : (
            <>
              {canStop && (
                <button
                  onClick={() => setStopping((value) => !value)}
                  disabled={stopped}
                  className={`${iconButton} text-rose-600 disabled:opacity-40 dark:text-rose-400`}
                  aria-label="Stop this stream"
                  title="Stop this stream"
                >
                  <CircleStop className="size-5" aria-hidden="true" />
                </button>
              )}
              {canPause && (
                <button
                  onClick={() => pause.mutate()}
                  disabled={stopped || pause.isPending}
                  className={`${iconButton} disabled:opacity-40`}
                  aria-label={session.state === "paused" ? "Resume this stream" : "Pause this stream"}
                  title={session.state === "paused" ? "Resume this stream" : "Pause this stream"}
                >
                  {session.state === "paused" ? <Play className="size-5" aria-hidden="true" /> : <Pause className="size-5" aria-hidden="true" />}
                </button>
              )}
              {canMessage && (
                <button
                  onClick={() => setMessaging((value) => !value)}
                  disabled={stopped}
                  className={`${iconButton} disabled:opacity-40`}
                  aria-label="Send a message to this player"
                  title="Send a message to this player"
                >
                  <MessageSquare className="size-5" aria-hidden="true" />
                </button>
              )}
              {session.mediaID && (
                <button onClick={() => push({ kind: "media", itemId: session.mediaID! })} className={iconButton} aria-label="Media details" title="Media details">
                  <Info className="size-5" aria-hidden="true" />
                </button>
              )}
            </>
          )}
          <h2 id="stream-details-title" className="min-w-0 flex-1 truncate text-center text-base font-semibold">{heading}</h2>
          <button ref={closeRef} onClick={onClose} className={iconButton} aria-label="Close">
            <X className="size-5" aria-hidden="true" />
          </button>
        </div>
        {view?.kind === "media" && (
          <MediaDetailsView serverId={session.serverID} itemId={view.itemId} onPerson={(member) => push({ kind: "person", member })} />
        )}
        {view?.kind === "person" && (
          <PersonView serverId={session.serverID} member={view.member} onItem={(itemId) => push({ kind: "media", itemId })} />
        )}
        {!view && (
        <>
        {stopping && !stopped && (
          <StopPanel
            serverId={session.serverID}
            sessionId={session.id}
            title={session.title}
            user={session.user}
            needsPlexPass={needsPlexPass}
            onDone={() => {
              setStopping(false);
              setStopped(true);
            }}
            onCancel={() => setStopping(false)}
          />
        )}
        {pause.error && (
          <div className="m-4"><ErrorText error={pause.error} /></div>
        )}
        {messaging && !stopped && (
          <MessagePanel serverId={session.serverID} sessionId={session.id} user={session.user} onClose={() => setMessaging(false)} />
        )}
        {stopped && (
          <p role="status" className="m-4 rounded-lg bg-emerald-50 px-3 py-2 text-sm text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200">
            Stop sent. The stream leaves Now Playing once the server ends it.
          </p>
        )}
        <div className="flex gap-4 p-4">
          <Poster session={session} />
          <div className="min-w-0 flex-1">
            <p className="text-lg font-semibold">{session.title}</p>
            {session.subtitle && <p className="text-sm text-slate-600 dark:text-slate-400">{session.subtitle}</p>}
            <div className="mt-3 h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800">
              <div className="h-full rounded-full bg-sky-500" style={{ width: `${progress}%` }} />
            </div>
            <div className="mt-1 flex flex-wrap justify-between gap-x-3 text-sm text-slate-600 dark:text-slate-400">
              <span className="inline-flex items-center gap-1">
                {session.state === "paused" ? <Pause className="size-3.5" aria-label="Paused" /> : <Play className="size-3.5" aria-label="Playing" />}
                {formatTime(session.positionSeconds)} / {formatTime(session.durationSeconds)}
              </span>
              {eta && <span>Ends {eta}</span>}
            </div>
          </div>
        </div>
        <dl className="px-4 pb-4 text-sm">
          <DetailGroup>
            <DetailRow label="User"><UserLink session={session} /></DetailRow>
            {server && <DetailRow label="Server">{server.name}</DetailRow>}
          </DetailGroup>
          <DetailGroup>
            {session.player.product && <DetailRow label="Product">{withVersion(session.player.product, session.player.version)}</DetailRow>}
            {session.player.platform && <DetailRow label="Platform">{[session.player.platform, session.player.platformVersion].filter(Boolean).join(" ")}</DetailRow>}
            {session.player.name && <DetailRow label="Player">{session.player.name}</DetailRow>}
            {quality && <DetailRow label="Quality">{quality}</DetailRow>}
          </DetailGroup>
          <DetailGroup>
            <DetailRow label="Stream">
              <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${decisionStyle[session.decision].className}`}>{streamLabel(session)}</span>
              {session.hardwareTranscode && <span className="ml-2 text-xs text-violet-700 dark:text-violet-300">Hardware</span>}
            </DetailRow>
            {session.video?.source && <DetailRow label="Video"><TrackValue track={session.video} /></DetailRow>}
            {session.audio?.source && <DetailRow label="Audio"><TrackValue track={session.audio} /></DetailRow>}
            {session.subtitles?.source && (
              <DetailRow label="Subtitles"><SubtitleValue track={session.subtitles} /></DetailRow>
            )}
            {container && <DetailRow label="Container">{container}</DetailRow>}
          </DetailGroup>
          <DetailGroup>
            {(session.player.address || session.player.local !== undefined) && (
              <DetailRow label="Location">
                <span className="inline-flex items-center gap-1.5">
                  {session.player.local ? <Wifi className="size-4 text-slate-500" aria-hidden="true" /> : <Globe className="size-4 text-slate-500" aria-hidden="true" />}
                  <span className="font-mono">{session.player.address ?? ""}</span>
                  <span className="text-slate-500">{session.player.local === true ? "on your network" : session.player.local === false ? "remote" : ""}</span>
                </span>
              </DetailRow>
            )}
            {session.bitrateKbps !== undefined && <DetailRow label="Bandwidth">{formatBitrate(session.bitrateKbps)}</DetailRow>}
            {(session.player.secure !== undefined || session.player.relayed) && (
              <DetailRow label="Connection">
                <span className="inline-flex items-center gap-1.5">
                  {session.player.secure ? <Lock className="size-4 text-emerald-600 dark:text-emerald-400" aria-hidden="true" /> : <LockOpen className="size-4 text-amber-600 dark:text-amber-400" aria-hidden="true" />}
                  {session.player.secure ? "Secure connection" : "Not encrypted"}
                  {session.player.relayed && <span className="text-amber-700 dark:text-amber-300"> · through Plex relay</span>}
                </span>
              </DetailRow>
            )}
            {session.startedAt && (
              <DetailRow label="Started">{new Date(session.startedAt).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })}</DetailRow>
            )}
          </DetailGroup>
        </dl>
        </>
        )}
      </div>
    </div>
  );
}

function MessagePanel({ serverId, sessionId, user, onClose }: { serverId: string; sessionId: string; user: string; onClose: () => void }) {
  const [text, setText] = useState("");
  const send = useMutation({ mutationFn: () => api.messageSession(serverId, sessionId, text.trim()) });
  return (
    <div className="m-4 rounded-xl border border-sky-300 bg-sky-50 p-4 dark:border-sky-500/40 dark:bg-sky-500/10">
      <label className="block text-sm font-semibold" htmlFor="player-message">Message to {user}'s player</label>
      <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">Silo shows it on the screen. Playback carries on.</p>
      <textarea
        id="player-message"
        value={text}
        maxLength={500}
        rows={2}
        onChange={(event) => setText(event.target.value)}
        className="mt-2 w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm dark:border-slate-700 dark:bg-slate-900"
      />
      <div className="mt-3 space-y-3">
        <ErrorText error={send.error} />
        {send.isSuccess && <p role="status" className="text-sm text-emerald-800 dark:text-emerald-200">Message sent.</p>}
        <div className="flex flex-wrap gap-2">
          <Button onClick={() => send.mutate()} disabled={send.isPending || text.trim().length === 0}>
            {send.isPending ? "Sending…" : "Send message"}
          </Button>
          <Button variant="secondary" onClick={onClose} disabled={send.isPending}>Close</Button>
        </div>
      </div>
    </div>
  );
}

const iconButton = "inline-flex size-11 shrink-0 items-center justify-center rounded-lg hover:bg-slate-100 dark:hover:bg-slate-800";

function ServerSessions({ server, sessions, problem, showName, onOpen }: {
  server: ServerStatus;
  sessions: NowPlayingSession[];
  problem?: string;
  showName: boolean;
  onOpen: (id: string, action?: CardAction) => void;
}) {
  const totalBitrate = sessions.reduce((sum, session) => sum + (session.bitrateKbps ?? 0), 0);
  const transcodes = sessions.filter((session) => session.decision === "transcode").length;
  return (
    <section className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        {showName && (
          <>
            <KindMark kind={server.kind} />
            <h2 className="text-base font-semibold">{server.name}</h2>
          </>
        )}
        <p className="text-sm text-slate-600 dark:text-slate-400">
          {sessions.length === 0
            ? "Nothing playing"
            : `${sessions.length} ${sessions.length === 1 ? "stream" : "streams"}`}
          {transcodes > 0 && ` · ${transcodes} transcoding`}
          {totalBitrate > 0 && ` · ${formatBitrate(totalBitrate)}`}
        </p>
      </div>
      {problem && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200">{problem}</p>
      )}
      {sessions.length > 0 && (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2 2xl:grid-cols-3">
          {sessions.map((session) => (
            <SessionCard key={session.id} session={session} server={server} onOpen={() => onOpen(session.id)} onAction={(action) => onOpen(session.id, action)} />
          ))}
        </div>
      )}
    </section>
  );
}

export function NowPlayingPage() {
  const servers = useServers();
  const choice = useServerChoice(servers.data?.servers);
  const activity = useActivity();
  const [opened, setOpened] = useState<{ id: string; action?: CardAction } | null>(null);
  const openID = opened?.id ?? null;
  const open = useCallback((id: string, action?: CardAction) => setOpened({ id, action }), []);
  const closeDetails = useCallback(() => setOpened(null), []);
  const byServer = new Map((activity.data?.servers ?? []).map((entry) => [entry.serverID, entry]));
  const list = servers.data?.servers ?? [];
  const [showSuggestions] = useFlag(suggestionsKey, true);
  const [detailsDefault] = useFlag(streamDetailsKey, true);
  useDetailsVersion();

  if (servers.isSuccess && list.length === 0) {
    return (
      <div className="mx-auto max-w-2xl">
        <PageTitle>Now Playing</PageTitle>
        <Card>
          <p className="text-sm">No servers yet. <Link to="/servers" className="font-medium text-sky-600 dark:text-sky-400">Add a Plex or Silo server</Link> to see what's playing.</p>
        </Card>
      </div>
    );
  }

  const showAll = choice === "all";
  const shown = showAll ? list : list.filter((server) => server.id === choice);
  const openSession = openID
    ? (activity.data?.servers ?? []).flatMap((entry) => entry.sessions).find((session) => session.id === openID)
    : undefined;
  const others = list.filter((server) => server.id !== choice);
  const otherStreams = others.reduce((sum, server) => sum + (byServer.get(server.id)?.sessions.length ?? 0), 0);
  // Expand all / Collapse all for the stream details on every card shown.
  const shownIDs = shown.flatMap((server) => byServer.get(server.id)?.sessions ?? []).map((session) => session.id);
  const anyOpen = shownIDs.some((id) => detailsChoices.get(id) ?? detailsDefault);

  return (
    <div className="space-y-6">
      <PageTitle
        action={
          <div className="flex items-center gap-2">
            {shownIDs.length > 0 && (
              <button
                onClick={() => setDetails(shownIDs, !anyOpen)}
                aria-label={anyOpen ? "Collapse all stream details" : "Expand all stream details"}
                title={anyOpen ? "Collapse all" : "Expand all"}
                className="inline-flex size-10 shrink-0 items-center justify-center rounded-full border border-slate-300 text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800"
              >
                {anyOpen ? <ChevronsDownUp className="size-5" aria-hidden="true" /> : <ChevronsUpDown className="size-5" aria-hidden="true" />}
              </button>
            )}
            <ServerPicker allowAll />
          </div>
        }
      >
        Now Playing
      </PageTitle>
      {shown.map((server) => {
        const entry = byServer.get(server.id);
        return <ServerSessions key={server.id} server={server} sessions={entry?.sessions ?? []} problem={entry?.problem} showName={showAll} onOpen={open} />;
      })}
      {!showAll && otherStreams > 0 && (
        <button onClick={() => setServerChoice("all")} className="min-h-11 text-sm font-medium text-sky-600 dark:text-sky-400">
          {otherStreams} more {otherStreams === 1 ? "stream" : "streams"} on your other servers
        </button>
      )}
      {showSuggestions && <RecentShelf servers={shown} />}
      {openSession && (opened?.action === undefined || opened.action === "media" || opened.action === "stop") && (
        <SessionDetails session={openSession} server={list.find((server) => server.id === openSession.serverID)} start={opened?.action as "media" | "stop" | undefined} onClose={closeDetails} />
      )}
      {openSession && opened?.action === "itemHistory" && openSession.mediaID && (
        <ItemHistory session={openSession} servers={new Map(list.map((server) => [server.id, server]))} onClose={closeDetails} />
      )}
      {openSession && opened?.action === "artwork" && openSession.mediaID && (
        <ArtworkSheet
          serverId={openSession.serverID}
          itemId={openSession.mediaID}
          title={openSession.title}
          showTitle={openSession.mediaType === "episode" ? openSession.facts?.seriesTitle ?? openSession.subtitle?.split(" · ")[0] : undefined}
          episode={openSession.mediaType === "episode"}
          onClose={closeDetails}
        />
      )}
      {openSession && opened?.action === "match" && openSession.mediaID && (
        <FixMatchSheet
          serverId={openSession.serverID}
          itemId={openSession.mediaID}
          title={openSession.mediaType === "episode" ? openSession.facts?.seriesTitle ?? openSession.subtitle?.split(" · ")[0] ?? openSession.title : openSession.title}
          kind={list.find((server) => server.id === openSession.serverID)?.kind}
          onClose={closeDetails}
        />
      )}
    </div>
  );
}
