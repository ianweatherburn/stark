import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { ChevronDown } from "lucide-react";
import { api } from "../lib/api";
import { suggestionsOpenKey, useFlag } from "../lib/preferences";
import { MediaDialog } from "../pages/Library";
import { Poster } from "../pages/WatchStats";
// "Just added" at the end of Now Playing: the newest shows and movies on each server
// shown. Read only while the section is open, and kept 10 minutes, so an idle Now Playing page
// asks each server for its newest titles at most every 10 minutes.
const shelfSize = 10;
/// The newest 10 movies, or the 10 shows with the newest episodes (each show once).
export function shelfItems(items, kind) {
    if (kind === "movie")
        return items.filter((item) => item.kind === "movie").slice(0, shelfSize);
    const seen = new Set();
    const shows = [];
    for (const item of items) {
        if (item.kind !== "episode")
            continue;
        const show = item.show ?? item.title;
        if (seen.has(show))
            continue;
        seen.add(show);
        shows.push(item);
        if (shows.length === shelfSize)
            break;
    }
    return shows;
}
export function RecentShelf({ servers }) {
    const [open, setOpen] = useFlag(suggestionsOpenKey, true);
    const [opened, setOpened] = useState(null);
    const online = servers.filter((server) => server.health !== "offline" && (server.kind === "plex" || server.kind === "silo"));
    if (online.length === 0)
        return null;
    return (_jsxs("section", { "aria-label": "Just added", className: "space-y-4", children: [_jsxs("button", { type: "button", onClick: () => setOpen(!open), "aria-expanded": open, className: "group flex min-h-11 w-full items-center gap-3 text-left", children: [_jsx("span", { className: "h-px flex-1 bg-slate-300 dark:bg-slate-700", "aria-hidden": "true" }), _jsx("span", { className: "text-sm font-semibold text-slate-700 group-hover:text-slate-950 dark:text-slate-300 dark:group-hover:text-white", children: "Just added" }), _jsx(ChevronDown, { className: `size-4 text-slate-500 transition ${open ? "" : "-rotate-90"}`, "aria-hidden": "true" }), _jsx("span", { className: "h-px flex-1 bg-slate-300 dark:bg-slate-700", "aria-hidden": "true" })] }), open &&
                online.map((server) => (_jsxs("div", { className: "space-y-4", children: [_jsx(Shelf, { server: server, kind: "show", onOpen: (itemId) => setOpened({ serverId: server.id, itemId }) }), _jsx(Shelf, { server: server, kind: "movie", onOpen: (itemId) => setOpened({ serverId: server.id, itemId }) })] }, server.id))), opened && _jsx(MediaDialog, { serverId: opened.serverId, itemId: opened.itemId, onClose: () => setOpened(null) })] }));
}
function Shelf({ server, kind, onOpen }) {
    // The same reads as Insights > Library > Recently Added, so the two share Stark's cache.
    const query = useQuery({
        queryKey: ["features", "recent", server.id, kind],
        queryFn: () => api.recentlyAdded(server.id, kind),
        staleTime: 10 * 60_000,
        refetchInterval: 10 * 60_000,
        refetchIntervalInBackground: false,
        retry: false,
    });
    const items = shelfItems(query.data?.items ?? [], kind);
    if (query.isSuccess && items.length === 0)
        return null;
    if (query.isError)
        return null;
    const heading = `New ${kind === "show" ? "shows" : "movies"}`;
    return (_jsxs("div", { children: [_jsxs("h3", { className: "mb-2 text-sm font-semibold", children: [heading, " ", _jsxs("span", { className: "font-normal text-slate-500", children: ["\u00B7 ", server.name] })] }), _jsxs("ul", { className: "-mx-4 flex snap-x gap-3 overflow-x-auto px-4 pb-2 lg:mx-0 lg:px-0", "aria-label": `${heading} on ${server.name}`, children: [query.isPending &&
                        Array.from({ length: 6 }, (_, index) => (_jsx("li", { className: "w-24 shrink-0 sm:w-28", "aria-hidden": "true", children: _jsx("span", { className: "block aspect-[2/3] animate-pulse rounded-lg bg-slate-200 dark:bg-slate-800" }) }, index))), items.map((item) => {
                        const title = kind === "show" ? item.show ?? item.title : item.title;
                        const detail = kind === "show"
                            ? item.season !== undefined && item.episode !== undefined ? `New: S${item.season} · E${item.episode}` : undefined
                            : item.year?.toString();
                        return (_jsx("li", { className: "w-24 shrink-0 snap-start sm:w-28", children: _jsxs("button", { type: "button", onClick: () => onOpen(item.id), className: "block w-full text-left", title: title, children: [_jsx(Poster, { src: item.posterPath, title: title }), _jsx("span", { className: "mt-1 block truncate text-xs font-medium", children: title }), detail && _jsx("span", { className: "block truncate text-[11px] text-slate-500", children: detail }), item.libraries && (_jsx("span", { className: "block truncate text-[11px] text-slate-500", title: `In ${item.libraries.join(", ")}`, children: item.libraries.join(" · ") }))] }) }, item.id));
                    })] })] }));
}
