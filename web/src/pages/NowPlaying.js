import { Fragment as _Fragment, jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useCallback, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery } from "@tanstack/react-query";
import { ArrowLeft, ChevronDown, Crosshair, CircleStop, Cpu, EllipsisVertical, Film, Gauge, Globe, History, ImagePlus, Info, Lock, LockOpen, MessageSquare, MonitorPlay, Music, Pause, Play, RefreshCw, ScanSearch, Star, Tv, UserRound, Wifi, X } from "lucide-react";
import { ApiError, api } from "../lib/api";
import { setServerChoice, useActivity, useCan, useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Button, Card, ErrorText, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { DetailGroup, DetailRow, MediaDetailsView, PersonView, StopPanel } from "../components/MediaPanels";
import { ArtworkSheet } from "../components/ArtworkSheet";
import { FixMatchSheet } from "../components/FixMatchSheet";
import { MenuAction, MenuButton, Sheet } from "../components/Sheet";
import { HistoryDialog } from "./History";
import { streamDetailsKey, suggestionsKey, useFlag } from "../lib/preferences";
import { RecentShelf } from "../components/RecentShelf";
import { linkClass, personHref } from "./WatchStats";
import { TitleRating, canRate } from "../components/StarRating";
import { TitleListActions } from "../components/TitleLists";
import { PersonAvatar } from "../components/PersonAvatar";
/// Stream details opened or closed by hand, per card, so opening one card leaves the others as
/// they were. It lasts while Stark is open; new cards start from the Settings default.
const detailsChoices = new Map();
/// The person Stark knows the stream's user as, once it has seen them.
function usePersonID(session) {
    const name = session.facts?.userName ?? session.user;
    const lookup = useQuery({
        queryKey: ["stats", "person-lookup", session.serverID, session.facts?.userID, name],
        queryFn: () => api.statsPersonLookup(session.serverID, session.facts?.userID ?? undefined, name),
        staleTime: 5 * 60_000,
    });
    return lookup.data?.personID;
}
/// The stream's user, linked to their watch stats once Stark knows who they are.
function UserLink({ session }) {
    const id = usePersonID(session);
    if (id === undefined)
        return _jsx(_Fragment, { children: session.user });
    return (_jsx(Link, { to: personHref(id, "week", "all"), className: linkClass, children: session.user }));
}
function formatTime(seconds) {
    if (seconds === undefined || !Number.isFinite(seconds))
        return "--:--";
    const total = Math.max(0, Math.floor(seconds));
    const hours = Math.floor(total / 3600);
    const minutes = Math.floor((total % 3600) / 60);
    const secs = total % 60;
    const pad = (value) => value.toString().padStart(2, "0");
    return hours > 0 ? `${hours}:${pad(minutes)}:${pad(secs)}` : `${minutes}:${pad(secs)}`;
}
function formatBitrate(kbps) {
    if (!kbps)
        return undefined;
    return kbps >= 1000 ? `${(kbps / 1000).toFixed(1)} Mbps` : `${kbps} kbps`;
}
const decisionStyle = {
    directPlay: { label: "Direct Play", className: "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200" },
    directStream: { label: "Direct Stream", className: "bg-sky-100 text-sky-900 dark:bg-sky-500/15 dark:text-sky-200" },
    transcode: { label: "Transcode", className: "bg-amber-100 text-amber-900 dark:bg-amber-500/20 dark:text-amber-200" },
    unknown: { label: "Playing", className: "bg-slate-200 text-slate-700 dark:bg-slate-800 dark:text-slate-300" },
};
function MediaIcon({ type }) {
    const className = "size-8 text-slate-400";
    if (type === "episode" || type === "show")
        return _jsx(Tv, { className: className, "aria-hidden": "true" });
    if (type === "track" || type === "album")
        return _jsx(Music, { className: className, "aria-hidden": "true" });
    return _jsx(Film, { className: className, "aria-hidden": "true" });
}
function Poster({ session }) {
    const [failed, setFailed] = useState(false);
    const square = session.mediaType === "track";
    const size = square ? "w-20 h-20 sm:w-24 sm:h-24" : "w-20 h-30 sm:w-24 sm:h-36";
    if (!session.posterPath || failed) {
        return (_jsx("div", { className: `${size} flex shrink-0 items-center justify-center rounded-lg bg-slate-100 dark:bg-slate-800`, children: _jsx(MediaIcon, { type: session.mediaType }) }));
    }
    return (_jsx("img", { src: session.posterPath, alt: "", loading: "lazy", onError: () => setFailed(true), className: `${size} shrink-0 rounded-lg bg-slate-100 object-cover dark:bg-slate-800` }));
}
function trackText(track) {
    const hw = (on) => (on ? " (HW)" : "");
    const source = `${track.source ?? ""}${hw(track.hardwareDecode)}`;
    const output = track.transcoding && track.output ? `${track.output}${hw(track.hardwareEncode)}` : undefined;
    return { source, output };
}
function TrackValue({ track }) {
    const { source, output } = trackText(track);
    return (_jsxs(_Fragment, { children: [source, output ? (_jsxs("span", { className: "text-amber-700 dark:text-amber-300", children: [" \u2192 ", output] })) : (_jsx("span", { className: "text-slate-500", children: " (direct)" })), track.language && _jsxs("span", { className: "text-slate-500", children: [", ", track.language] })] }));
}
/** "en" or "English" → "English"; anything Intl can't name is shown as it is. */
function languageName(language) {
    if (!language)
        return undefined;
    if (/^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$/.test(language)) {
        try {
            return new Intl.DisplayNames([navigator.language || "en"], { type: "language" }).of(language) ?? language;
        }
        catch {
            return language;
        }
    }
    return language;
}
/** Subtitles as "English (SRT)", with "burned in" or the format the player receives. */
export function SubtitleValue({ track }) {
    const language = languageName(track.language);
    return (_jsxs(_Fragment, { children: [language ? `${language} (${track.source})` : track.source, track.output && _jsxs("span", { className: "text-amber-700 dark:text-amber-300", children: [" ", track.transcoding ? track.output.toLowerCase() : `→ ${track.output}`] })] }));
}
function TrackRow({ label, track }) {
    if (!track?.source)
        return null;
    return (_jsxs("div", { className: "flex gap-2", children: [_jsx("dt", { className: "w-16 shrink-0 text-slate-500", children: label }), _jsx("dd", { className: "min-w-0", children: _jsx(TrackValue, { track: track }) })] }));
}
function streamLabel(session) {
    const base = decisionStyle[session.decision].label;
    if (session.throttled)
        return `${base} (throttled)`;
    if (session.transcodeSpeed && session.transcodeSpeed > 0)
        return `${base} (${session.transcodeSpeed.toFixed(1)}× speed)`;
    return base;
}
function endTime(session) {
    if (session.durationSeconds === undefined || session.positionSeconds === undefined)
        return undefined;
    const remaining = session.durationSeconds - session.positionSeconds;
    return new Date(Date.now() + remaining * 1000).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
}
// The position each stream last reported, and when this page saw it, so a playing stream's
// progress moves every second between checks instead of jumping.
const reported = new Map();
function useLivePosition(session) {
    const [, setTick] = useState(0);
    useEffect(() => {
        if (session.state !== "playing")
            return;
        const timer = window.setInterval(() => setTick((value) => value + 1), 1000);
        return () => window.clearInterval(timer);
    }, [session.state]);
    if (session.positionSeconds === undefined)
        return undefined;
    const entry = reported.get(session.id);
    if (!entry || entry.position !== session.positionSeconds) {
        reported.set(session.id, { position: session.positionSeconds, at: Date.now() });
        return session.positionSeconds;
    }
    if (session.state !== "playing")
        return entry.position;
    const position = entry.position + (Date.now() - entry.at) / 1000;
    return session.durationSeconds !== undefined ? Math.min(position, session.durationSeconds) : position;
}
function SessionCard({ session: reportedSession, server, onOpen, onAction }) {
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
    const [choice, setChoice] = useState(() => detailsChoices.get(session.id));
    const showDetails = choice ?? detailsDefault;
    const toggleDetails = () => {
        detailsChoices.set(session.id, !showDetails);
        setChoice(!showDetails);
    };
    const location = session.player.local === true ? "On your network" : session.player.local === false ? "Remote" : undefined;
    return (_jsxs(Card, { className: "flex cursor-pointer flex-col gap-3 transition hover:border-sky-400 focus-within:border-sky-400 dark:hover:border-sky-500/60", children: [_jsxs("div", { className: "flex gap-3 rounded-lg focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500", role: "button", tabIndex: 0, "aria-label": `Details for ${session.title}, ${session.user}`, onClick: onOpen, onKeyDown: (event) => {
                    if (event.key === "Enter" || event.key === " ") {
                        event.preventDefault();
                        onOpen();
                    }
                }, children: [_jsx(Poster, { session: session }), _jsxs("div", { className: "min-w-0 flex-1", children: [_jsxs("div", { className: "grid grid-cols-[minmax(0,1fr)_auto_auto] items-center gap-x-2", children: [_jsx("p", { className: "col-start-1 row-start-1 truncate text-base font-semibold", title: session.title, children: session.title }), _jsxs("span", { className: `col-start-2 row-start-1 inline-flex items-center gap-1 justify-self-end rounded-full px-2 py-0.5 text-xs font-medium ${session.state === "paused"
                                            ? "bg-slate-200 text-slate-700 dark:bg-slate-800 dark:text-slate-300"
                                            : "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200"}`, children: [session.state === "paused" ? _jsx(Pause, { className: "size-3", "aria-hidden": "true" }) : _jsx(Play, { className: "size-3", "aria-hidden": "true" }), session.state === "paused" ? "Paused" : session.state === "buffering" ? "Buffering" : "Playing"] }), _jsx("span", { className: "col-start-3 row-start-1 -my-1.5 -mr-2 justify-self-center", onClick: (event) => event.stopPropagation(), onKeyDown: (event) => event.stopPropagation(), children: _jsx(CardMenu, { session: session, server: server, onAction: onAction }) }), session.subtitle && _jsx("p", { className: "col-span-2 col-start-1 row-start-2 truncate text-sm text-slate-600 dark:text-slate-400", children: session.subtitle }), session.mediaID && (_jsxs(_Fragment, { children: [_jsx(TitleListActions, { serverId: session.serverID, itemId: session.mediaID, online: server.health !== "offline", collect: false, className: "col-start-3 row-start-2 -my-2 -mr-2 justify-self-center" }), (session.mediaType === "movie" || session.mediaType === "episode") && canRate(server.kind, session.mediaType) && (_jsx("span", { className: "col-span-2 col-start-1 row-start-3 mt-1 flex items-center", onKeyDown: (event) => event.stopPropagation(), children: _jsx(TitleRating, { serverId: session.serverID, itemId: session.mediaID, size: "size-5", compact: true }) })), _jsx(TitleListActions, { serverId: session.serverID, itemId: session.mediaID, online: server.health !== "offline", heart: false, className: "col-start-3 row-start-3 -my-1.5 -mr-2 justify-self-center" })] }))] }), _jsxs("p", { className: "mt-1 flex items-center gap-1.5 text-sm font-medium", children: [_jsx(PersonAvatar, { personId: personID, name: session.user, size: "size-5", text: "text-[10px]", hasAvatar: personID !== undefined }), _jsx("span", { className: "min-w-0 truncate", children: session.user })] }), _jsxs("p", { className: "flex items-start gap-1 text-sm text-slate-600 dark:text-slate-400", children: [_jsx(MonitorPlay, { className: "mt-0.5 size-3.5 shrink-0", "aria-hidden": "true" }), _jsx("span", { className: "min-w-0", children: [session.player.name, session.player.product !== session.player.name ? session.player.product : undefined, session.player.platform]
                                            .filter(Boolean)
                                            .join(" · ") || "Unknown player" })] }), _jsxs("div", { className: "mt-2 flex flex-wrap gap-1.5", children: [_jsx("span", { className: `rounded-full px-2 py-0.5 text-xs font-medium ${decision.className}`, children: decision.label }), session.hardwareTranscode && (_jsxs("span", { className: "inline-flex items-center gap-1 rounded-full bg-violet-100 px-2 py-0.5 text-xs font-medium text-violet-900 dark:bg-violet-500/15 dark:text-violet-200", children: [_jsx(Cpu, { className: "size-3", "aria-hidden": "true" }), " Hardware"] })), location && (_jsxs("span", { className: "inline-flex items-center gap-1 rounded-full bg-slate-100 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: [_jsx(Wifi, { className: "size-3", "aria-hidden": "true" }), " ", location] }))] })] })] }), _jsxs("div", { children: [_jsx("div", { className: "h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800", role: "progressbar", "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": progress !== undefined ? Math.round(progress) : undefined, "aria-label": "Progress", children: _jsx("div", { className: "h-full rounded-full bg-sky-500", style: { width: `${progress ?? 0}%` } }) }), _jsxs("div", { className: "mt-1 flex items-center justify-between gap-2 text-xs text-slate-500", children: [_jsxs("span", { children: [formatTime(session.positionSeconds), " / ", formatTime(session.durationSeconds)] }), _jsxs("span", { className: "flex items-center gap-1", children: [endsAt ? `Ends ${endsAt}` : remaining !== undefined ? `${formatTime(remaining)} left` : "", _jsx("button", { onClick: toggleDetails, "aria-expanded": showDetails, "aria-label": showDetails ? "Hide stream details" : "Show stream details", title: showDetails ? "Hide stream details" : "Show stream details", className: "-my-2 -mr-2 inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800", children: _jsx(ChevronDown, { className: `size-4 transition-transform ${showDetails ? "rotate-180" : ""}`, "aria-hidden": "true" }) })] })] })] }), showDetails && _jsxs("dl", { className: "space-y-1 text-sm", onClick: onOpen, children: [_jsx(TrackRow, { label: "Video", track: session.video }), _jsx(TrackRow, { label: "Audio", track: session.audio }), session.subtitles?.source && (_jsxs("div", { className: "flex gap-2", children: [_jsx("dt", { className: "w-16 shrink-0 text-slate-500", children: "Subtitles" }), _jsx("dd", { className: "min-w-0", children: _jsx(SubtitleValue, { track: session.subtitles }) })] })), _jsx(TrackRow, { label: "Container", track: session.container }), session.bitrateKbps !== undefined && (_jsxs("div", { className: "flex gap-2", children: [_jsx("dt", { className: "w-16 shrink-0 text-slate-500", children: "Stream" }), _jsxs("dd", { className: "flex flex-wrap items-center gap-x-2", children: [formatBitrate(session.bitrateKbps), (session.throttled || (session.transcodeSpeed ?? 0) > 0) && (_jsxs("span", { className: "inline-flex items-center gap-1 text-slate-600 dark:text-slate-400", children: [_jsx(Gauge, { className: "size-3.5", "aria-hidden": "true" }), session.throttled ? "Throttled" : `${session.transcodeSpeed.toFixed(1)}× speed`] }))] })] })), session.player.address && (_jsxs("div", { className: "flex gap-2", children: [_jsx("dt", { className: "w-16 shrink-0 text-slate-500", children: "Address" }), _jsx("dd", { className: "font-mono text-xs leading-5", children: session.player.address })] }))] })] }));
}
/// The "…" menu on a stream card, like Plex Dash: the title's and the person's history, artwork,
/// Media details, refresh, analyse and stop.
function CardMenu({ session, server, onAction }) {
    const navigate = useNavigate();
    const personID = usePersonID(session);
    const [note, setNote] = useState(null);
    const [rating, setRating] = useState(null);
    const item = session.mediaID;
    const online = server.health !== "offline";
    const metadata = useCan("metadata");
    const control = useCan("stream_control");
    const stopCapability = server.capabilities.find((capability) => capability.capability === "terminateStream");
    const canStop = control && stopCapability !== undefined && stopCapability.requirement !== "notSupported";
    const action = useMutation({
        mutationFn: (kind) => api.itemAction(session.serverID, item, kind),
        onSuccess: (result) => setNote({ text: result.message, failed: false }),
        onError: (error) => setNote({ text: error instanceof Error ? error.message : "That didn't work.", failed: true }),
    });
    useEffect(() => {
        if (!note)
            return;
        const timer = setTimeout(() => setNote(null), 6000);
        return () => clearTimeout(timer);
    }, [note]);
    const noItem = item ? undefined : "The server didn't say what is playing";
    return (_jsxs("span", { className: "relative inline-block", children: [_jsx(MenuButton, { label: `Actions for ${session.title}`, icon: _jsx(EllipsisVertical, { className: "size-5", "aria-hidden": "true" }), bare: true, children: (close) => (_jsxs("div", { role: "menu", "aria-label": `Actions for ${session.title}`, children: [item && session.mediaType === "episode" && (_jsxs(_Fragment, { children: [canRate(server.kind, "season") && (_jsx(MenuAction, { icon: _jsx(Star, {}), disabled: !online, onSelect: () => { close(); setRating("season"); }, children: "Rate season" })), _jsx(MenuAction, { icon: _jsx(Star, {}), disabled: !online, onSelect: () => { close(); setRating("show"); }, children: "Rate show" }), _jsx("div", { role: "separator", className: "mx-2 my-1 border-t border-slate-200 dark:border-slate-700" })] })), _jsx(MenuAction, { icon: _jsx(History, {}), disabled: !item, hint: noItem, onSelect: () => { close(); onAction("itemHistory"); }, children: "Item history" }), _jsx(MenuAction, { icon: _jsx(UserRound, {}), disabled: personID === undefined, hint: personID === undefined ? "Stark hasn't recorded a play by this person yet" : undefined, onSelect: () => { close(); navigate(`/history?person=${personID}&name=${encodeURIComponent(session.user)}`); }, children: "User history" }), metadata && _jsx(MenuAction, { icon: _jsx(ImagePlus, {}), disabled: !item || !online, hint: noItem, onSelect: () => { close(); onAction("artwork"); }, children: "Edit artwork" }), metadata && (session.mediaType === "movie" || session.mediaType === "episode") && (_jsx(MenuAction, { icon: _jsx(Crosshair, {}), disabled: !item || !online, hint: noItem, onSelect: () => { close(); onAction("match"); }, children: "Fix match" })), _jsx(MenuAction, { icon: _jsx(Info, {}), disabled: !item || !online, hint: noItem, onSelect: () => { close(); onAction("media"); }, children: "Media details" }), metadata && (_jsx(MenuAction, { icon: _jsx(RefreshCw, {}), disabled: !item || !online || action.isPending, hint: noItem, onSelect: () => { close(); action.mutate("refresh"); }, children: "Refresh metadata" })), metadata && server.kind === "plex" && (_jsx(MenuAction, { icon: _jsx(ScanSearch, {}), disabled: !item || !online || action.isPending, hint: noItem, onSelect: () => { close(); action.mutate("analyze"); }, children: "Analyse" })), canStop && (_jsxs(MenuAction, { icon: _jsx(CircleStop, {}), danger: true, onSelect: () => { close(); onAction("stop"); }, children: ["Stop playback", stopCapability?.available === false ? " (Plex Pass)" : ""] }))] })) }), rating && item &&
                createPortal(_jsx("span", { onClick: (event) => event.stopPropagation(), onKeyDown: (event) => event.stopPropagation(), children: _jsx(RateParentSheet, { serverId: session.serverID, itemId: item, kind: rating, onClose: () => setRating(null) }) }), document.body), note && (_jsx("span", { role: "status", className: `absolute right-0 top-full z-10 mt-1 w-64 rounded-lg px-3 py-2 text-xs shadow ${note.failed ? "bg-rose-50 text-rose-900 dark:bg-rose-950 dark:text-rose-200" : "bg-emerald-50 text-emerald-900 dark:bg-emerald-950 dark:text-emerald-200"}`, children: note.text }))] }));
}
/// Rates the season or show of the episode playing. Its season and show are asked of the server
/// once per episode, then remembered.
function RateParentSheet({ serverId, itemId, kind, onClose }) {
    const parents = useQuery({
        queryKey: ["rating-parents", serverId, itemId],
        queryFn: () => api.ratingParents(serverId, itemId).then((r) => r.parents),
        staleTime: Infinity,
        retry: false,
    });
    const parent = parents.data?.find((entry) => entry.kind === kind);
    const name = parent ? (parent.kind === "season" ? (parent.season !== undefined ? `Season ${parent.season}` : parent.title) : parent.title) : undefined;
    return (_jsx(Sheet, { title: kind === "season" ? "Rate season" : "Rate show", onClose: onClose, children: _jsxs("div", { className: "space-y-3 p-4", children: [_jsx(ErrorText, { error: parents.error }), parents.isPending && _jsxs("p", { className: "text-sm text-slate-500", children: ["Finding the ", kind, "\u2026"] }), parents.isSuccess && !parent && _jsxs("p", { className: "text-sm text-slate-500", children: ["The server didn't say which ", kind, " this episode belongs to."] }), parent && (_jsxs(_Fragment, { children: [_jsxs("div", { children: [parent.kind === "season" && parent.showTitle && _jsx("p", { className: "text-sm text-slate-500", children: parent.showTitle }), _jsx("p", { className: "text-lg font-semibold", children: name })] }), _jsx(TitleRating, { serverId: serverId, itemId: parent.id, size: "size-7", context: { kind: parent.kind, title: parent.title, showTitle: parent.showTitle, season: parent.season }, label: `Your rating of ${parent.kind === "season" && parent.showTitle ? `${parent.showTitle}, ${name}` : name}` })] }))] }) }));
}
/// Item history from a stream card: every play of what is playing, from Stark's own history.
function ItemHistory({ session, servers, onClose }) {
    const detail = useQuery({
        queryKey: ["history", "item", session.serverID, session.mediaID],
        queryFn: () => api.historyForItem(session.serverID, session.mediaID),
        retry: false,
    });
    if (detail.data)
        return _jsx(HistoryDialog, { play: detail.data.play, servers: servers, onClose: onClose });
    return (_jsx(Sheet, { title: "History details", onClose: onClose, children: _jsxs("div", { className: "p-4 text-sm", children: [detail.isPending && _jsx("p", { className: "text-slate-500", children: "Loading\u2026" }), detail.error instanceof ApiError && detail.error.status === 404 ? (_jsxs("p", { className: "text-slate-600 dark:text-slate-400", children: ["Stark hasn't recorded a play of ", session.title, " yet. This one appears once Stark records it."] })) : (_jsx(ErrorText, { error: detail.error }))] }) }));
}
/// Everything Stark knows about one stream. Stays live while open.
function SessionDetails({ session: reportedSession, server, start, onClose }) {
    const session = { ...reportedSession, positionSeconds: useLivePosition(reportedSession) };
    const closeRef = useRef(null);
    useEffect(() => {
        closeRef.current?.focus();
        const onKey = (event) => event.key === "Escape" && onClose();
        window.addEventListener("keydown", onKey);
        const overflow = document.body.style.overflow;
        document.body.style.overflow = "hidden";
        return () => {
            window.removeEventListener("keydown", onKey);
            document.body.style.overflow = overflow;
        };
    }, [onClose]);
    const [stack, setStack] = useState(start === "media" && reportedSession.mediaID ? [{ kind: "media", itemId: reportedSession.mediaID }] : []);
    const [stopping, setStopping] = useState(start === "stop");
    const [stopped, setStopped] = useState(false);
    const [messaging, setMessaging] = useState(false);
    const view = stack[stack.length - 1];
    const push = (next) => {
        setStack((current) => [...current, next]);
        scrollRef.current?.scrollTo({ top: 0 });
    };
    const scrollRef = useRef(null);
    const control = useCan("stream_control");
    const stopCapability = server?.capabilities.find((capability) => capability.capability === "terminateStream");
    const canStop = control && stopCapability?.requirement !== "notSupported";
    const needsPlexPass = server?.kind === "plex" && stopCapability?.available === false;
    const has = (name) => server?.capabilities.some((capability) => capability.capability === name && capability.available) ?? false;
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
    const withVersion = (name, version) => (name ? (version ? `${name} (${version})` : name) : undefined);
    const quality = [formatBitrate(session.bitrateKbps), session.decision === "transcode" ? session.video?.output?.split(" ")[0] : session.video?.source?.split(" ")[0]]
        .filter(Boolean)
        .join(" ");
    const container = session.container?.source
        ? session.container.output ? `${session.container.source} → ${session.container.output}` : `${session.container.source} (direct)`
        : undefined;
    return (_jsx("div", { className: "fixed inset-0 z-30 flex items-end justify-center bg-slate-950/60 sm:items-center sm:p-6", onClick: onClose, children: _jsxs("div", { role: "dialog", "aria-modal": "true", "aria-labelledby": "stream-details-title", onClick: (event) => event.stopPropagation(), ref: scrollRef, className: "max-h-[92dvh] w-full max-w-xl overflow-y-auto rounded-t-2xl bg-white pb-[env(safe-area-inset-bottom)] shadow-xl sm:rounded-2xl dark:bg-slate-900", children: [_jsxs("div", { className: "sticky top-0 z-10 flex items-center gap-1 border-b border-slate-200 bg-white/95 px-2 py-1.5 backdrop-blur dark:border-slate-800 dark:bg-slate-900/95", children: [view ? (_jsx("button", { onClick: () => setStack((current) => current.slice(0, -1)), className: iconButton, "aria-label": "Back", children: _jsx(ArrowLeft, { className: "size-5", "aria-hidden": "true" }) })) : (_jsxs(_Fragment, { children: [canStop && (_jsx("button", { onClick: () => setStopping((value) => !value), disabled: stopped, className: `${iconButton} text-rose-600 disabled:opacity-40 dark:text-rose-400`, "aria-label": "Stop this stream", title: "Stop this stream", children: _jsx(CircleStop, { className: "size-5", "aria-hidden": "true" }) })), canPause && (_jsx("button", { onClick: () => pause.mutate(), disabled: stopped || pause.isPending, className: `${iconButton} disabled:opacity-40`, "aria-label": session.state === "paused" ? "Resume this stream" : "Pause this stream", title: session.state === "paused" ? "Resume this stream" : "Pause this stream", children: session.state === "paused" ? _jsx(Play, { className: "size-5", "aria-hidden": "true" }) : _jsx(Pause, { className: "size-5", "aria-hidden": "true" }) })), canMessage && (_jsx("button", { onClick: () => setMessaging((value) => !value), disabled: stopped, className: `${iconButton} disabled:opacity-40`, "aria-label": "Send a message to this player", title: "Send a message to this player", children: _jsx(MessageSquare, { className: "size-5", "aria-hidden": "true" }) })), session.mediaID && (_jsx("button", { onClick: () => push({ kind: "media", itemId: session.mediaID }), className: iconButton, "aria-label": "Media details", title: "Media details", children: _jsx(Info, { className: "size-5", "aria-hidden": "true" }) }))] })), _jsx("h2", { id: "stream-details-title", className: "min-w-0 flex-1 truncate text-center text-base font-semibold", children: heading }), _jsx("button", { ref: closeRef, onClick: onClose, className: iconButton, "aria-label": "Close", children: _jsx(X, { className: "size-5", "aria-hidden": "true" }) })] }), view?.kind === "media" && (_jsx(MediaDetailsView, { serverId: session.serverID, itemId: view.itemId, onPerson: (member) => push({ kind: "person", member }) })), view?.kind === "person" && (_jsx(PersonView, { serverId: session.serverID, member: view.member, onItem: (itemId) => push({ kind: "media", itemId }) })), !view && (_jsxs(_Fragment, { children: [stopping && !stopped && (_jsx(StopPanel, { serverId: session.serverID, sessionId: session.id, title: session.title, user: session.user, needsPlexPass: needsPlexPass, onDone: () => {
                                setStopping(false);
                                setStopped(true);
                            }, onCancel: () => setStopping(false) })), pause.error && (_jsx("div", { className: "m-4", children: _jsx(ErrorText, { error: pause.error }) })), messaging && !stopped && (_jsx(MessagePanel, { serverId: session.serverID, sessionId: session.id, user: session.user, onClose: () => setMessaging(false) })), stopped && (_jsx("p", { role: "status", className: "m-4 rounded-lg bg-emerald-50 px-3 py-2 text-sm text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200", children: "Stop sent. The stream leaves Now Playing once the server ends it." })), _jsxs("div", { className: "flex gap-4 p-4", children: [_jsx(Poster, { session: session }), _jsxs("div", { className: "min-w-0 flex-1", children: [_jsx("p", { className: "text-lg font-semibold", children: session.title }), session.subtitle && _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: session.subtitle }), _jsx("div", { className: "mt-3 h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800", children: _jsx("div", { className: "h-full rounded-full bg-sky-500", style: { width: `${progress}%` } }) }), _jsxs("div", { className: "mt-1 flex flex-wrap justify-between gap-x-3 text-sm text-slate-600 dark:text-slate-400", children: [_jsxs("span", { className: "inline-flex items-center gap-1", children: [session.state === "paused" ? _jsx(Pause, { className: "size-3.5", "aria-label": "Paused" }) : _jsx(Play, { className: "size-3.5", "aria-label": "Playing" }), formatTime(session.positionSeconds), " / ", formatTime(session.durationSeconds)] }), eta && _jsxs("span", { children: ["Ends ", eta] })] })] })] }), _jsxs("dl", { className: "px-4 pb-4 text-sm", children: [_jsxs(DetailGroup, { children: [_jsx(DetailRow, { label: "User", children: _jsx(UserLink, { session: session }) }), server && _jsx(DetailRow, { label: "Server", children: server.name })] }), _jsxs(DetailGroup, { children: [session.player.product && _jsx(DetailRow, { label: "Product", children: withVersion(session.player.product, session.player.version) }), session.player.platform && _jsx(DetailRow, { label: "Platform", children: [session.player.platform, session.player.platformVersion].filter(Boolean).join(" ") }), session.player.name && _jsx(DetailRow, { label: "Player", children: session.player.name }), quality && _jsx(DetailRow, { label: "Quality", children: quality })] }), _jsxs(DetailGroup, { children: [_jsxs(DetailRow, { label: "Stream", children: [_jsx("span", { className: `rounded-full px-2 py-0.5 text-xs font-medium ${decisionStyle[session.decision].className}`, children: streamLabel(session) }), session.hardwareTranscode && _jsx("span", { className: "ml-2 text-xs text-violet-700 dark:text-violet-300", children: "Hardware" })] }), session.video?.source && _jsx(DetailRow, { label: "Video", children: _jsx(TrackValue, { track: session.video }) }), session.audio?.source && _jsx(DetailRow, { label: "Audio", children: _jsx(TrackValue, { track: session.audio }) }), session.subtitles?.source && (_jsx(DetailRow, { label: "Subtitles", children: _jsx(SubtitleValue, { track: session.subtitles }) })), container && _jsx(DetailRow, { label: "Container", children: container })] }), _jsxs(DetailGroup, { children: [(session.player.address || session.player.local !== undefined) && (_jsx(DetailRow, { label: "Location", children: _jsxs("span", { className: "inline-flex items-center gap-1.5", children: [session.player.local ? _jsx(Wifi, { className: "size-4 text-slate-500", "aria-hidden": "true" }) : _jsx(Globe, { className: "size-4 text-slate-500", "aria-hidden": "true" }), _jsx("span", { className: "font-mono", children: session.player.address ?? "" }), _jsx("span", { className: "text-slate-500", children: session.player.local === true ? "on your network" : session.player.local === false ? "remote" : "" })] }) })), session.bitrateKbps !== undefined && _jsx(DetailRow, { label: "Bandwidth", children: formatBitrate(session.bitrateKbps) }), (session.player.secure !== undefined || session.player.relayed) && (_jsx(DetailRow, { label: "Connection", children: _jsxs("span", { className: "inline-flex items-center gap-1.5", children: [session.player.secure ? _jsx(Lock, { className: "size-4 text-emerald-600 dark:text-emerald-400", "aria-hidden": "true" }) : _jsx(LockOpen, { className: "size-4 text-amber-600 dark:text-amber-400", "aria-hidden": "true" }), session.player.secure ? "Secure connection" : "Not encrypted", session.player.relayed && _jsx("span", { className: "text-amber-700 dark:text-amber-300", children: " \u00B7 through Plex relay" })] }) })), session.startedAt && (_jsx(DetailRow, { label: "Started", children: new Date(session.startedAt).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }) }))] })] })] }))] }) }));
}
function MessagePanel({ serverId, sessionId, user, onClose }) {
    const [text, setText] = useState("");
    const send = useMutation({ mutationFn: () => api.messageSession(serverId, sessionId, text.trim()) });
    return (_jsxs("div", { className: "m-4 rounded-xl border border-sky-300 bg-sky-50 p-4 dark:border-sky-500/40 dark:bg-sky-500/10", children: [_jsxs("label", { className: "block text-sm font-semibold", htmlFor: "player-message", children: ["Message to ", user, "'s player"] }), _jsx("p", { className: "mt-1 text-sm text-slate-600 dark:text-slate-400", children: "Silo shows it on the screen. Playback carries on." }), _jsx("textarea", { id: "player-message", value: text, maxLength: 500, rows: 2, onChange: (event) => setText(event.target.value), className: "mt-2 w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm dark:border-slate-700 dark:bg-slate-900" }), _jsxs("div", { className: "mt-3 space-y-3", children: [_jsx(ErrorText, { error: send.error }), send.isSuccess && _jsx("p", { role: "status", className: "text-sm text-emerald-800 dark:text-emerald-200", children: "Message sent." }), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Button, { onClick: () => send.mutate(), disabled: send.isPending || text.trim().length === 0, children: send.isPending ? "Sending…" : "Send message" }), _jsx(Button, { variant: "secondary", onClick: onClose, disabled: send.isPending, children: "Close" })] })] })] }));
}
const iconButton = "inline-flex size-11 shrink-0 items-center justify-center rounded-lg hover:bg-slate-100 dark:hover:bg-slate-800";
function ServerSessions({ server, sessions, problem, showName, onOpen }) {
    const totalBitrate = sessions.reduce((sum, session) => sum + (session.bitrateKbps ?? 0), 0);
    const transcodes = sessions.filter((session) => session.decision === "transcode").length;
    return (_jsxs("section", { className: "space-y-3", children: [_jsxs("div", { className: "flex flex-wrap items-center gap-2", children: [showName && (_jsxs(_Fragment, { children: [_jsx(KindMark, { kind: server.kind }), _jsx("h2", { className: "text-base font-semibold", children: server.name })] })), _jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: [sessions.length === 0
                                ? "Nothing playing"
                                : `${sessions.length} ${sessions.length === 1 ? "stream" : "streams"}`, transcodes > 0 && ` · ${transcodes} transcoding`, totalBitrate > 0 && ` · ${formatBitrate(totalBitrate)}`] })] }), problem && (_jsx("p", { className: "rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200", children: problem })), sessions.length > 0 && (_jsx("div", { className: "grid grid-cols-1 gap-3 md:grid-cols-2 2xl:grid-cols-3", children: sessions.map((session) => (_jsx(SessionCard, { session: session, server: server, onOpen: () => onOpen(session.id), onAction: (action) => onOpen(session.id, action) }, session.id))) }))] }));
}
export function NowPlayingPage() {
    const servers = useServers();
    const choice = useServerChoice(servers.data?.servers);
    const activity = useActivity();
    const [opened, setOpened] = useState(null);
    const openID = opened?.id ?? null;
    const open = useCallback((id, action) => setOpened({ id, action }), []);
    const closeDetails = useCallback(() => setOpened(null), []);
    const byServer = new Map((activity.data?.servers ?? []).map((entry) => [entry.serverID, entry]));
    const list = servers.data?.servers ?? [];
    const [showSuggestions] = useFlag(suggestionsKey, true);
    if (servers.isSuccess && list.length === 0) {
        return (_jsxs("div", { className: "mx-auto max-w-2xl", children: [_jsx(PageTitle, { children: "Now Playing" }), _jsx(Card, { children: _jsxs("p", { className: "text-sm", children: ["No servers yet. ", _jsx(Link, { to: "/servers", className: "font-medium text-sky-600 dark:text-sky-400", children: "Add a Plex or Silo server" }), " to see what's playing."] }) })] }));
    }
    const showAll = choice === "all";
    const shown = showAll ? list : list.filter((server) => server.id === choice);
    const openSession = openID
        ? (activity.data?.servers ?? []).flatMap((entry) => entry.sessions).find((session) => session.id === openID)
        : undefined;
    const others = list.filter((server) => server.id !== choice);
    const otherStreams = others.reduce((sum, server) => sum + (byServer.get(server.id)?.sessions.length ?? 0), 0);
    return (_jsxs("div", { className: "space-y-6", children: [_jsx(PageTitle, { action: _jsx(ServerPicker, { allowAll: true }), children: "Now Playing" }), shown.map((server) => {
                const entry = byServer.get(server.id);
                return _jsx(ServerSessions, { server: server, sessions: entry?.sessions ?? [], problem: entry?.problem, showName: showAll, onOpen: open }, server.id);
            }), !showAll && otherStreams > 0 && (_jsxs("button", { onClick: () => setServerChoice("all"), className: "min-h-11 text-sm font-medium text-sky-600 dark:text-sky-400", children: [otherStreams, " more ", otherStreams === 1 ? "stream" : "streams", " on your other servers"] })), showSuggestions && _jsx(RecentShelf, { servers: shown }), openSession && (opened?.action === undefined || opened.action === "media" || opened.action === "stop") && (_jsx(SessionDetails, { session: openSession, server: list.find((server) => server.id === openSession.serverID), start: opened?.action, onClose: closeDetails })), openSession && opened?.action === "itemHistory" && openSession.mediaID && (_jsx(ItemHistory, { session: openSession, servers: new Map(list.map((server) => [server.id, server])), onClose: closeDetails })), openSession && opened?.action === "artwork" && openSession.mediaID && (_jsx(ArtworkSheet, { serverId: openSession.serverID, itemId: openSession.mediaID, title: openSession.title, showTitle: openSession.mediaType === "episode" ? openSession.facts?.seriesTitle ?? openSession.subtitle?.split(" · ")[0] : undefined, episode: openSession.mediaType === "episode", onClose: closeDetails })), openSession && opened?.action === "match" && openSession.mediaID && (_jsx(FixMatchSheet, { serverId: openSession.serverID, itemId: openSession.mediaID, title: openSession.mediaType === "episode" ? openSession.facts?.seriesTitle ?? openSession.subtitle?.split(" · ")[0] ?? openSession.title : openSession.title, kind: list.find((server) => server.id === openSession.serverID)?.kind, onClose: closeDetails }))] }));
}
