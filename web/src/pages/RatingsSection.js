import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { api } from "../lib/api";
import { ChartCard } from "../components/StatsCharts";
import { ErrorText } from "../components/Form";
import { MediaDetailsView, PersonView } from "../components/MediaPanels";
import { Sheet } from "../components/Sheet";
import { KindMark } from "../components/ServerBits";
import { useServers } from "../lib/hooks";
import { Stars, starsLabel } from "../components/StarRating";
import { Poster, Tile } from "./WatchStats";
/// Insights > Stats > Ratings: how titles are rated, and the titles behind each rating.
/// Reads only Stark's own record of ratings.
export function RatingsBody({ period, server, who, media }) {
    const [selected, setSelected] = useState(undefined);
    const summary = useQuery({
        queryKey: ["stats", "ratings", period, server, who, media],
        queryFn: () => api.statsRatings(period, server, who, media),
    });
    const titles = useQuery({
        queryKey: ["stats", "ratings", "titles", period, server, who, media, selected],
        queryFn: () => api.statsRatedTitles(period, server, who, media, selected),
    });
    const data = summary.data;
    if (summary.error)
        return _jsx(ErrorText, { error: summary.error });
    if (!data)
        return _jsx("p", { className: "text-sm text-slate-500", children: "Loading ratings\u2026" });
    const rows = [...data.buckets.keys()].reverse();
    const count = (index) => (media === "movie" ? data.buckets[index].movies : media === "tv" ? data.buckets[index].tv : data.buckets[index].movies + data.buckets[index].tv);
    const max = Math.max(1, ...rows.map(count));
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "grid grid-cols-2 gap-3 sm:grid-cols-3", children: [_jsx(Tile, { label: "Ratings", value: data.total.toLocaleString() }), _jsx(Tile, { label: "Average", value: data.average ? `${(data.average / 2).toFixed(1)} ★` : "–" }), _jsx(Tile, { label: data.people === 1 ? "Person rating" : "People rating", value: data.people.toLocaleString() })] }), _jsxs("div", { className: "grid gap-4 xl:grid-cols-2", children: [_jsx(ChartCard, { title: "Ratings", action: _jsx(Legend, { media: media }), note: "Tap a rating to see its titles. Your own ratings come from Plex and Silo; other people's only from Plex's rating webhook, as Silo doesn't share them.", children: data.total === 0 ? (_jsx("p", { className: "text-sm text-slate-500", children: "No ratings in this period. Rate a title with the stars on Now Playing or in Media details." })) : (_jsx("ul", { className: "space-y-1", children: rows.map((index) => {
                                const rating = index + 1;
                                const bucket = data.buckets[index];
                                const movies = media === "tv" ? 0 : bucket.movies;
                                const tv = media === "movie" ? 0 : bucket.tv;
                                const active = selected === rating;
                                return (_jsx("li", { children: _jsxs("button", { type: "button", onClick: () => setSelected(active ? undefined : rating), "aria-pressed": active, "aria-label": `${starsLabel(rating)}: ${movies + tv} ${movies + tv === 1 ? "title" : "titles"}`, className: `grid min-h-10 w-full grid-cols-[6.5rem_1fr_2.5rem] items-center gap-3 rounded-lg px-2 text-left text-sm ${active ? "bg-sky-50 ring-1 ring-sky-300 dark:bg-sky-500/10 dark:ring-sky-500/40" : "hover:bg-slate-50 dark:hover:bg-slate-800/60"}`, children: [_jsx(Stars, { value: rating, size: "size-4" }), _jsxs("span", { className: "flex h-2.5 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800", children: [_jsx("span", { className: "block h-full", style: { width: `${(movies / max) * 100}%`, background: "var(--media-movies)" } }), _jsx("span", { className: "block h-full", style: { width: `${(tv / max) * 100}%`, background: "var(--media-tv)" } })] }), _jsx("span", { className: "text-right text-xs tabular-nums text-slate-600 dark:text-slate-400", children: movies + tv })] }) }, rating));
                            }) })) }), _jsxs(ChartCard, { title: selected ? `Rated ${starsLabel(selected)}` : "Best rated", action: selected ? (_jsx("button", { type: "button", onClick: () => setSelected(undefined), className: "min-h-9 text-xs font-medium text-sky-600 dark:text-sky-400", children: "All ratings" })) : undefined, children: [titles.error && _jsx(ErrorText, { error: titles.error }), titles.data && _jsx(RatedList, { titles: titles.data.titles })] })] })] }));
}
function Legend({ media }) {
    return (_jsxs("span", { className: "flex gap-3 text-xs text-slate-600 dark:text-slate-400", children: [media !== "tv" && _jsxs("span", { className: "inline-flex items-center gap-1", children: [_jsx("span", { className: "size-2.5 rounded-sm", style: { background: "var(--media-movies)" } }), " Movies"] }), media !== "movie" && _jsxs("span", { className: "inline-flex items-center gap-1", children: [_jsx("span", { className: "size-2.5 rounded-sm", style: { background: "var(--media-tv)" } }), " TV"] })] }));
}
function RatedList({ titles }) {
    const servers = useServers();
    const byID = new Map((servers.data?.servers ?? []).map((s) => [s.id, s]));
    const [view, setView] = useState(null);
    if (titles.length === 0)
        return _jsx("p", { className: "text-sm text-slate-500", children: "No titles." });
    return (_jsxs(_Fragment, { children: [_jsx("ul", { className: "max-h-[32rem] divide-y divide-slate-100 overflow-y-auto dark:divide-slate-800", children: titles.map((title) => {
                    const kind = byID.get(title.serverID)?.kind;
                    return (_jsx("li", { children: _jsxs("button", { type: "button", onClick: () => setView({ kind: "media", title }), className: "flex w-full items-center gap-3 py-2 text-left hover:bg-slate-50 dark:hover:bg-slate-800/60", children: [_jsx("span", { className: "w-10 shrink-0", children: _jsx(Poster, { src: title.poster, title: title.title }) }), _jsxs("span", { className: "min-w-0 flex-1", children: [_jsx("span", { className: "block truncate text-sm font-medium", children: title.title }), title.subtitle && _jsx("span", { className: "block truncate text-xs text-slate-600 dark:text-slate-400", children: title.subtitle }), _jsxs("span", { className: "flex items-center gap-1.5 text-xs text-slate-500", children: [kind && _jsx(KindMark, { kind: kind }), _jsxs("span", { className: "truncate", children: [title.user, " \u00B7 ", new Date(title.ratedAt).toLocaleDateString([], { day: "numeric", month: "short", year: "numeric" })] })] })] }), _jsx("span", { className: "shrink-0", title: starsLabel(title.rating), children: _jsx(Stars, { value: title.rating, size: "size-3.5" }) })] }) }, `${title.serverID}|${title.itemID}|${title.user}`));
                }) }), view && (_jsx(Sheet, { title: view.kind === "media" ? "Media details" : view.member.name, onClose: () => setView(null), onBack: view.kind === "person" ? () => setView({ kind: "media", title: view.title }) : undefined, children: view.kind === "media" ? (_jsx(MediaDetailsView, { serverId: view.title.serverID, itemId: view.itemId ?? view.title.itemID, onPerson: (member) => setView({ kind: "person", title: view.title, member }) })) : (_jsx(PersonView, { serverId: view.title.serverID, member: view.member, onItem: (itemId) => setView({ kind: "media", title: view.title, itemId }) })) }))] }));
}
