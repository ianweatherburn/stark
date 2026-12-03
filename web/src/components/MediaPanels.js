import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useState } from "react";
import { useMutation, useQuery } from "@tanstack/react-query";
import { Film, Music, Tv, User } from "lucide-react";
import { api } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { ExternalLinks } from "./ExternalLinks";
import { EpisodeRatings, TitleRating, canRate } from "./StarRating";
import { useServers } from "../lib/hooks";
/// A label and value, label right-aligned.
export function DetailRow({ label, children }) {
    return (_jsxs("div", { className: "grid grid-cols-[6.5rem_1fr] gap-x-3 py-0.5 sm:grid-cols-[8rem_1fr]", children: [_jsx("dt", { className: "text-right text-xs font-medium uppercase leading-6 tracking-wide text-slate-500", children: label }), _jsx("dd", { className: "min-w-0 break-words leading-6", children: children })] }));
}
/// A group of rows, set apart by space instead of lines.
export function DetailGroup({ children }) {
    return _jsx("div", { className: "py-1.5", children: children });
}
function Placeholder({ type, className }) {
    const Icon = type === "episode" || type === "show" || type === "series" ? Tv : type === "track" || type === "album" ? Music : Film;
    return (_jsx("div", { className: `${className} flex shrink-0 items-center justify-center rounded-lg bg-slate-100 dark:bg-slate-800`, children: _jsx(Icon, { className: "size-8 text-slate-400", "aria-hidden": "true" }) }));
}
export function PosterImage({ src, type, className = "w-24 h-36" }) {
    const [failed, setFailed] = useState(false);
    if (!src || failed)
        return _jsx(Placeholder, { type: type, className: className });
    return _jsx("img", { src: src, alt: "", loading: "lazy", onError: () => setFailed(true), className: `${className} shrink-0 rounded-lg bg-slate-100 object-cover dark:bg-slate-800` });
}
function Photo({ src, className }) {
    const [failed, setFailed] = useState(false);
    if (!src || failed) {
        return (_jsx("div", { className: `${className} flex items-center justify-center bg-slate-100 dark:bg-slate-800`, children: _jsx(User, { className: "size-8 text-slate-400", "aria-hidden": "true" }) }));
    }
    return _jsx("img", { src: src, alt: "", loading: "lazy", onError: () => setFailed(true), className: `${className} bg-slate-100 object-cover dark:bg-slate-800` });
}
/// Cast photos in a row that scrolls sideways. Tapping one opens that person's titles.
export function CastRow({ cast, onOpen }) {
    if (cast.length === 0)
        return null;
    return (_jsxs("section", { className: "pb-4", children: [_jsx("h3", { className: "px-4 pb-2 text-xs font-medium uppercase tracking-wide text-slate-500", children: "Cast" }), _jsx("ul", { className: "flex snap-x gap-3 overflow-x-auto px-4 pb-2 [scrollbar-width:thin]", children: cast.map((member) => (_jsx("li", { className: "w-24 shrink-0 snap-start", children: _jsxs("button", { onClick: () => onOpen(member), className: "w-full rounded-lg text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500", "aria-label": `${member.name}${member.character ? ` as ${member.character}` : ""}: show titles`, children: [_jsx(Photo, { src: member.photoPath, className: "h-32 w-24 rounded-lg" }), _jsx("p", { className: "mt-1 line-clamp-2 text-xs font-medium leading-4", children: member.name }), member.character && _jsx("p", { className: "line-clamp-2 text-xs leading-4 text-slate-500", children: member.character })] }) }, member.id))) })] }));
}
function formatDuration(seconds) {
    if (!seconds)
        return undefined;
    const minutes = Math.round(seconds / 60);
    return minutes >= 60 ? `${Math.floor(minutes / 60)} h ${minutes % 60} min` : `${minutes} min`;
}
function formatSize(bytes) {
    if (!bytes)
        return undefined;
    const units = ["B", "KB", "MB", "GB", "TB"];
    let value = bytes;
    let unit = 0;
    while (value >= 1000 && unit < units.length - 1) {
        value /= 1000;
        unit += 1;
    }
    return `${value.toFixed(value >= 100 || unit === 0 ? 0 : 1)} ${units[unit]}`;
}
function formatDate(value) {
    if (!value)
        return undefined;
    const date = new Date(value.length === 10 ? `${value}T12:00:00` : value);
    return Number.isNaN(date.getTime()) ? value : date.toLocaleDateString([], { year: "numeric", month: "short", day: "numeric" });
}
function Lines({ lines }) {
    return (_jsx(_Fragment, { children: lines.map((line, index) => (_jsx("span", { className: "block", children: line }, index))) }));
}
export function useMediaDetails(serverId, itemId) {
    return useQuery({
        queryKey: ["media", serverId, itemId],
        queryFn: () => api.mediaDetails(serverId, itemId).then((result) => result.details),
        enabled: !!itemId,
        staleTime: 5 * 60_000,
        retry: false,
    });
}
/// What the server knows about a title: summary, file, streams and people.
export function MediaDetailsView({ serverId, itemId, onPerson }) {
    const query = useMediaDetails(serverId, itemId);
    const kind = useServers().data?.servers.find((server) => server.id === serverId)?.kind;
    if (query.isPending)
        return _jsx("p", { className: "p-4 text-sm text-slate-500", children: "Loading details\u2026" });
    if (query.isError)
        return _jsx("div", { className: "p-4", children: _jsx(ErrorText, { error: query.error }) });
    const details = query.data;
    const multipleFiles = details.files.length > 1;
    return (_jsxs(_Fragment, { children: [_jsxs("div", { className: "flex items-end gap-4 p-4", children: [_jsx(PosterImage, { src: details.posterPath, type: details.mediaType }), _jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "text-lg font-semibold", children: details.title }), details.subtitle && _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: details.subtitle }), !details.subtitle && details.year && _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: details.year }), _jsx("div", { className: "mt-1", children: details.parents?.length ? (_jsx(EpisodeRatings, { serverId: serverId, serverKind: kind, itemId: itemId, initial: details.userRating ?? null, parents: details.parents })) : canRate(kind, details.mediaType) ? (_jsx(TitleRating, { serverId: serverId, itemId: itemId, initial: details.userRating ?? null })) : null }), details.contentRating && (_jsx("span", { className: "mt-1 inline-block rounded border border-slate-300 px-1.5 text-xs text-slate-600 dark:border-slate-700 dark:text-slate-400", children: details.contentRating }))] })] }), _jsx(ExternalLinks, { details: details, kind: kind }), (details.summary || details.tagline) && (_jsxs("div", { className: "px-4 pb-2", children: [_jsx("h3", { className: "text-xs font-medium uppercase tracking-wide text-slate-500", children: "Summary" }), details.tagline && _jsx("p", { className: "mt-1 text-sm italic text-slate-600 dark:text-slate-400", children: details.tagline }), details.summary && _jsx("p", { className: "mt-1 text-sm leading-6", children: details.summary })] })), _jsxs("dl", { className: "px-4 pb-2 text-sm", children: [details.files.map((file, index) => (_jsxs(DetailGroup, { children: [multipleFiles && _jsxs(DetailRow, { label: "Version", children: [index + 1, " of ", details.files.length] }), file.name && _jsx(DetailRow, { label: "File", children: file.name }), file.folder && _jsx(DetailRow, { label: "File path", children: file.folder }), file.sizeBytes ? _jsx(DetailRow, { label: "File size", children: formatSize(file.sizeBytes) }) : null, file.container && _jsx(DetailRow, { label: "Container", children: file.container }), file.bitrateKbps ? _jsxs(DetailRow, { label: "Bitrate", children: [file.bitrateKbps.toLocaleString(), " kbps"] }) : null, file.resolution && _jsx(DetailRow, { label: "Resolution", children: file.resolution }), file.video && _jsx(DetailRow, { label: "Video", children: file.video }), file.audio.length > 0 && _jsx(DetailRow, { label: "Audio", children: _jsx(Lines, { lines: file.audio }) }), file.subtitles.length > 0 && _jsx(DetailRow, { label: "Subtitles", children: _jsx(Lines, { lines: file.subtitles }) })] }, index))), _jsxs(DetailGroup, { children: [details.durationSeconds ? _jsx(DetailRow, { label: "Duration", children: formatDuration(details.durationSeconds) }) : null, details.released && _jsx(DetailRow, { label: "Released", children: formatDate(details.released) }), details.added && _jsx(DetailRow, { label: "Added", children: formatDate(details.added) }), details.genres.length > 0 && _jsx(DetailRow, { label: "Genres", children: details.genres.join(", ") }), details.studios.length > 0 && _jsx(DetailRow, { label: "Studio", children: details.studios.join(", ") }), details.cast.length > 0 && _jsx(DetailRow, { label: "Actors", children: details.cast.slice(0, 5).map((member) => member.name).join(", ") }), details.directors.length > 0 && _jsx(DetailRow, { label: "Director", children: details.directors.join(", ") }), details.writers.length > 0 && _jsx(DetailRow, { label: "Writer", children: details.writers.join(", ") })] })] }), _jsx(CastRow, { cast: details.cast, onOpen: onPerson })] }));
}
/// Everything on the server a person appears in. Tapping a title opens its Media Details.
export function PersonView({ serverId, member, onItem }) {
    const query = useQuery({
        queryKey: ["person", serverId, member.id],
        queryFn: () => api.person(serverId, member.id, member.name, member.photoPath).then((result) => result.person),
        staleTime: 5 * 60_000,
        retry: false,
    });
    return (_jsxs(_Fragment, { children: [_jsxs("div", { className: "flex items-end gap-4 p-4", children: [_jsx(Photo, { src: member.photoPath ?? query.data?.photoPath, className: "h-36 w-24 shrink-0 rounded-lg" }), _jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "text-lg font-semibold", children: member.name }), member.character && _jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: ["as ", member.character] }), query.data && (_jsxs("p", { className: "text-sm text-slate-500", children: [query.data.items.length === 1 ? "1 title" : `${query.data.items.length} titles`, " on this server"] }))] })] }), query.isPending && _jsx("p", { className: "px-4 pb-4 text-sm text-slate-500", children: "Finding titles\u2026" }), query.isError && _jsx("div", { className: "px-4 pb-4", children: _jsx(ErrorText, { error: query.error }) }), query.data && (_jsx("ul", { className: "grid grid-cols-3 gap-3 px-4 pb-4 sm:grid-cols-4", children: query.data.items.map((item) => (_jsx("li", { children: _jsxs("button", { onClick: () => onItem(item.id), className: "w-full rounded-lg text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500", children: [_jsx(PosterImage, { src: item.posterPath, type: item.mediaType, className: "aspect-[2/3] w-full" }), _jsx("p", { className: "mt-1 line-clamp-2 text-xs font-medium leading-4", children: item.title }), _jsx("p", { className: "text-xs leading-4 text-slate-500", children: item.subtitle ?? item.year ?? "" })] }) }, item.id))) }))] }));
}
/// Asks before stopping a stream, with a message the player shows.
export function StopPanel({ serverId, sessionId, title, user, needsPlexPass, onDone, onCancel }) {
    const [reason, setReason] = useState("The server owner stopped this stream.");
    const stop = useMutation({ mutationFn: () => api.stopSession(serverId, sessionId, reason.trim()), onSuccess: onDone });
    return (_jsxs("div", { className: "m-4 rounded-xl border border-rose-300 bg-rose-50 p-4 dark:border-rose-500/40 dark:bg-rose-500/10", children: [_jsxs("p", { className: "text-sm font-semibold", children: ["Stop ", user, "'s stream of ", title, "?"] }), _jsx("p", { className: "mt-1 text-sm text-slate-600 dark:text-slate-400", children: "The player closes the video and shows this message." }), needsPlexPass && _jsx("p", { className: "mt-1 text-sm text-amber-800 dark:text-amber-200", children: "Plex only allows this with Plex Pass, so it may be refused." }), _jsx("label", { className: "mt-3 block text-sm font-medium", htmlFor: "stop-reason", children: "Message" }), _jsx("textarea", { id: "stop-reason", value: reason, maxLength: 500, rows: 2, onChange: (event) => setReason(event.target.value), className: "mt-1 w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm dark:border-slate-700 dark:bg-slate-900" }), _jsxs("div", { className: "mt-3 space-y-3", children: [_jsx(ErrorText, { error: stop.error }), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Button, { variant: "danger", onClick: () => stop.mutate(), disabled: stop.isPending, children: stop.isPending ? "Stopping…" : "Stop stream" }), _jsx(Button, { variant: "secondary", onClick: onCancel, disabled: stop.isPending, children: "Cancel" })] })] })] }));
}
