import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { ServerPicker } from "../components/ServerPicker";
import { useState } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, Pencil } from "lucide-react";
import { api } from "../lib/api";
import { ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { BarChart, BucketChart, ChartCard, Heatmap, RankedBars } from "../components/StatsCharts";
import { PersonAvatar } from "../components/PersonAvatar";
import { useCan } from "../lib/hooks";
import { PlayList, Poster, Quality, Segmented, Tile, TopTitles, bucketLabels, colors, duration, hoursLabel, linkClass, periods, personHref, sum, useServerOptions, useStatsFilters, whenFormat, } from "./WatchStats";
function ago(ms) {
    const minutes = Math.max(0, Math.round((Date.now() - ms) / 60_000));
    if (minutes < 1)
        return "Just now";
    if (minutes < 60)
        return `${minutes} min ago`;
    const hours = Math.floor(minutes / 60);
    if (hours < 24)
        return `${hours} ${hours === 1 ? "hour" : "hours"} ago`;
    const days = Math.floor(hours / 24);
    return `${days} ${days === 1 ? "day" : "days"} ago`;
}
/// Back to where the person came from, or to the watch stats when this page was opened directly.
function BackButton({ period, server }) {
    const navigate = useNavigate();
    const location = useLocation();
    const fallback = () => {
        const query = new URLSearchParams();
        if (period !== "week")
            query.set("period", period);
        if (server !== "all")
            query.set("server", server);
        navigate(`/insights${query.size ? `?${query}` : ""}`);
    };
    return (_jsx("button", { onClick: () => (location.key !== "default" ? navigate(-1) : fallback()), className: "inline-flex size-11 shrink-0 items-center justify-center rounded-lg border border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800", "aria-label": "Back", children: _jsx(ArrowLeft, { className: "size-5", "aria-hidden": "true" }) }));
}
function Filters() {
    const { period, setPeriod } = useStatsFilters();
    return (_jsxs("div", { className: "flex flex-wrap items-center gap-2", children: [_jsx(Segmented, { value: period, options: periods, onChange: setPeriod, label: "Time period" }), _jsx(ServerPicker, { allowAll: true })] }));
}
function PlaysOverTime({ data }) {
    return (_jsx(ChartCard, { title: "Plays over time", children: _jsx(BucketChart, { labels: bucketLabels(data), label: "Plays over time", format: (v) => String(Math.round(v)), idle: (s) => String(sum(s.values)), series: [{ key: "plays", label: "Plays", color: colors.plays, values: data.buckets.map((b) => b.plays), area: true }] }) }));
}
/// One movie's or show's statistics: who watched, when, which episodes, and how it played.
export function TitleStatsPage() {
    const [params] = useSearchParams();
    const { period, server } = useStatsFilters();
    const type = (params.get("type") === "movie" ? "movie" : "show");
    const title = params.get("title") ?? "";
    const year = params.get("year") ? Number(params.get("year")) : undefined;
    const query = useQuery({
        queryKey: ["stats", "title", type, title, year, period, server],
        queryFn: () => api.statsTitle(period, server, type, title, year),
        enabled: title !== "",
    });
    const data = query.data;
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "flex items-center gap-3", children: [_jsx(BackButton, { period: period, server: server }), _jsx("span", { className: "w-12 shrink-0", children: _jsx(Poster, { src: data?.poster, title: title }) }), _jsxs("div", { className: "min-w-0", children: [_jsxs("h1", { className: "truncate text-xl font-semibold", children: [data?.title ?? title, data?.year ? ` (${data.year})` : ""] }), _jsx("p", { className: "text-sm text-slate-500", children: type === "movie" ? "Movie" : "Show" })] })] }), _jsx(Filters, {}), _jsx(ErrorText, { error: query.error }), !data && !query.error && _jsx("p", { className: "text-sm text-slate-500", children: "Loading statistics\u2026" }), data && (_jsxs(_Fragment, { children: [_jsxs("div", { className: "grid grid-cols-2 gap-3 lg:grid-cols-4", children: [_jsx(Tile, { label: "Plays", value: String(data.stats.totals.plays) }), _jsx(Tile, { label: "Watch time", value: duration(data.stats.totals.watchSeconds) }), _jsx(Tile, { label: "Viewers", value: String(data.viewers.length) }), _jsx(Tile, { label: "Rewatches", value: String(data.rewatches) })] }), _jsx(ChartCard, { title: "Who watched", children: data.viewers.length === 0 ? (_jsx("p", { className: "text-sm text-slate-500", children: "Nobody in this period." })) : (_jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: data.viewers.map((viewer) => {
                                const finished = type === "show"
                                    ? viewer.finished === 0 ? "No episodes finished" : `${viewer.finished} ${viewer.finished === 1 ? "episode" : "episodes"} finished`
                                    : viewer.finished > 0 ? "Finished" : "Not finished";
                                return (_jsxs("li", { className: "flex items-center justify-between gap-3 py-2", children: [_jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "truncate text-sm font-semibold", children: viewer.personID !== undefined ? _jsx(Link, { to: personHref(viewer.personID, period, server), className: linkClass, children: viewer.name }) : viewer.name }), _jsx("p", { className: "truncate text-xs text-slate-500", children: [finished, viewer.lastEpisode && `last ${viewer.lastEpisode}`, `${viewer.plays} ${viewer.plays === 1 ? "play" : "plays"}`, viewer.watchSeconds > 0 && duration(viewer.watchSeconds)]
                                                        .filter(Boolean)
                                                        .join(" · ") })] }), _jsx("span", { className: "shrink-0 text-xs text-slate-500", title: whenFormat(viewer.lastPlayed), children: ago(viewer.lastPlayed) })] }, `${viewer.personID ?? viewer.name}`));
                            }) })) }), _jsxs("div", { className: "grid gap-4 xl:grid-cols-2", children: [_jsx(PlaysOverTime, { data: data.stats }), type === "show" && (_jsx(ChartCard, { title: "Most watched episodes", children: _jsx(RankedBars, { items: data.episodes, color: colors.plays, unit: "play", empty: "No episodes in this period." }) })), _jsx(ChartCard, { title: "Stream quality", children: _jsx(Quality, { counts: data.stats.quality }) })] }), _jsx(ChartCard, { title: "Plays", children: _jsx(PlayList, { plays: data.stats.recent, period: period, server: server }) })] }))] }));
}
/// One person's statistics across their linked Plex and Silo accounts.
export function PersonStatsPage() {
    const id = Number(useParams().id);
    const { period, server } = useStatsFilters();
    const { byID } = useServerOptions();
    const canManage = useCan("user_management");
    const queryClient = useQueryClient();
    const query = useQuery({
        queryKey: ["stats", "person", id, period, server],
        queryFn: () => api.statsPerson(period, server, id),
        enabled: Number.isInteger(id),
    });
    const rename = useMutation({
        mutationFn: (alias) => api.setAlias(id, alias),
        onSuccess: async () => {
            await queryClient.invalidateQueries({ queryKey: ["stats"] });
            await queryClient.invalidateQueries({ queryKey: ["users"] });
            await queryClient.invalidateQueries({ queryKey: ["history"] });
        },
    });
    const [editing, setEditing] = useState(false);
    const [draft, setDraft] = useState("");
    const data = query.data;
    const stats = data?.stats;
    const labels = stats ? bucketLabels(stats) : [];
    const name = data?.person.name ?? "";
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "flex items-center gap-3", children: [_jsx(BackButton, { period: period, server: server }), _jsx(PersonAvatar, { personId: data?.person.id, name: name, size: "size-12", text: "text-lg" }), editing ? (_jsxs("form", { className: "flex min-w-0 flex-1 gap-2", onSubmit: (event) => {
                            event.preventDefault();
                            rename.mutate(draft.trim());
                            setEditing(false);
                        }, children: [_jsx("input", { value: draft, onChange: (event) => setDraft(event.target.value), "aria-label": "Alias", placeholder: data?.person.accountName ?? name, autoFocus: true, maxLength: 60, className: "min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950" }), _jsx("button", { type: "submit", className: "min-h-11 rounded-lg bg-slate-900 px-3 text-sm font-semibold text-white dark:bg-slate-100 dark:text-slate-900", children: "Save" }), _jsx("button", { type: "button", onClick: () => setEditing(false), className: "min-h-11 rounded-lg border border-slate-300 px-3 text-sm font-medium dark:border-slate-700", children: "Cancel" })] })) : (_jsxs("div", { className: "flex min-w-0 flex-1 items-center justify-between gap-2", children: [_jsxs("div", { className: "min-w-0", children: [_jsx("h1", { className: "truncate text-xl font-semibold", children: name }), data?.person.alias && data.person.accountName && (_jsxs("p", { className: "truncate text-sm text-slate-500 dark:text-slate-400", children: ["Alias for ", data.person.accountName] }))] }), data && canManage && (_jsxs("button", { onClick: () => {
                                    setDraft(data.person.alias ?? "");
                                    setEditing(true);
                                }, className: "inline-flex min-h-11 shrink-0 items-center gap-1.5 rounded-lg border border-slate-300 px-3 text-sm font-medium dark:border-slate-700", title: "An alias is shown everywhere in Stark instead of the Plex or Silo username: Now Playing, History, Users, statistics and alerts.", children: [_jsx(Pencil, { className: "size-3.5", "aria-hidden": "true" }), " ", data.person.alias ? "Change alias" : "Set alias"] }))] }))] }), _jsx(Filters, {}), _jsx(ErrorText, { error: query.error ?? rename.error }), !data && !query.error && _jsx("p", { className: "text-sm text-slate-500", children: "Loading statistics\u2026" }), data && stats && (_jsxs(_Fragment, { children: [_jsxs("div", { className: "grid grid-cols-2 gap-3 lg:grid-cols-4", children: [_jsx(Tile, { label: "Plays", value: String(stats.totals.plays) }), _jsx(Tile, { label: "Watch time", value: duration(stats.totals.watchSeconds) }), _jsx(Tile, { label: "Titles", value: String(stats.totals.titles) }), _jsx(Tile, { label: "Devices", value: String(data.deviceList.length) })] }), _jsxs(ChartCard, { title: "Accounts", children: [_jsx("ul", { className: "space-y-2", children: data.person.accounts.map((account) => {
                                    const owner = byID.get(account.serverID);
                                    return (_jsxs("li", { className: "flex items-center gap-2 text-sm", children: [owner && _jsx(KindMark, { kind: owner.kind }), _jsx("span", { className: "font-medium", children: account.name ?? "Unknown" }), _jsxs("span", { className: "text-slate-500", children: ["on ", owner?.name ?? "a removed server"] })] }, account.id));
                                }) }), canManage && _jsxs("p", { className: "mt-2 text-xs text-slate-500", children: ["Link or unlink accounts on ", _jsx(Link, { to: "/users/link", className: linkClass, children: "Link accounts" }), "."] })] }), _jsxs("div", { className: "grid gap-4 xl:grid-cols-2", children: [_jsx(PlaysOverTime, { data: stats }), _jsx(ChartCard, { title: "Watch time", children: _jsx(BucketChart, { labels: labels, label: "Watch time in hours", format: hoursLabel, idle: (s) => duration(sum(s.values) * 3600), series: [{ key: "watch", label: "Watch time", color: colors.watch, values: stats.buckets.map((b) => b.watchSeconds / 3600), area: true }] }) }), _jsx(ChartCard, { title: "Plays by day", children: _jsx(BarChart, { labels: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], values: stats.byWeekday, color: colors.plays, label: "Plays by weekday" }) }), _jsx(ChartCard, { title: "Peak hours", children: _jsx(BarChart, { labels: stats.byHour.map((_, hour) => String(hour).padStart(2, "0")), values: stats.byHour, color: colors.plays, label: "Plays by hour", tick: (hour) => hour % 6 === 0 }) }), _jsx(ChartCard, { title: "When they watch", children: _jsx(Heatmap, { values: stats.heatmap }) }), _jsx(ChartCard, { title: "Stream quality", children: _jsx(Quality, { counts: stats.quality }) }), _jsx(ChartCard, { title: "Why streams transcode", children: _jsx(RankedBars, { items: stats.reasons, color: colors.transcode, unit: "stream", empty: "No transcodes in this period." }) }), _jsx(ChartCard, { title: "Direct play by device", children: _jsx(RankedBars, { items: stats.devices.map((d) => ({ name: d.name, count: d.direct ?? 0, detail: `${Math.round(((d.direct ?? 0) / Math.max(1, d.count)) * 100)}% of ${d.count}` })), color: colors.directPlay, unit: "stream", empty: "No streams in this period." }) }), _jsx(ChartCard, { title: "Resolution changes", children: _jsx(RankedBars, { items: stats.resolutions, color: colors.transcode, unit: "stream", empty: "No resolution changes in this period." }) }), _jsx(ChartCard, { title: "Platforms", children: _jsx(RankedBars, { items: stats.platforms, color: colors.plays, unit: "play", empty: "No plays in this period." }) }), _jsx(TopTitles, { title: "Most watched shows", items: stats.topShows, metric: "plays", period: period, server: server }), _jsx(TopTitles, { title: "Most watched movies", items: stats.topMovies, metric: "plays", period: period, server: server }), _jsx(ChartCard, { title: "Devices", children: data.deviceList.length === 0 ? (_jsx("p", { className: "text-sm text-slate-500", children: "No devices in this period." })) : (_jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: data.deviceList.map((device) => (_jsxs("li", { className: "flex items-center justify-between gap-3 py-2", children: [_jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "truncate text-sm font-semibold", children: device.name }), _jsx("p", { className: "truncate text-xs text-slate-500", children: [device.platform, device.serverKind === "plex" ? "Plex" : device.serverKind === "silo" ? "Silo" : undefined, `${device.plays} ${device.plays === 1 ? "play" : "plays"}`]
                                                            .filter(Boolean)
                                                            .join(" · ") })] }), _jsx("span", { className: "shrink-0 text-xs text-slate-500", title: whenFormat(device.lastPlayed), children: ago(device.lastPlayed) })] }, device.name))) })) }), _jsx(ChartCard, { title: "IP addresses", children: data.addresses.length === 0 ? (_jsx("p", { className: "text-sm text-slate-500", children: "No addresses recorded in this period." })) : (_jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: data.addresses.map((address) => (_jsxs("li", { className: "flex items-center justify-between gap-3 py-2", children: [_jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "truncate font-mono text-sm font-semibold", children: address.address }), _jsx("p", { className: "truncate text-xs text-slate-500", children: [address.location === "lan" ? "LAN" : address.location === "wan" ? "Remote" : address.location, `${address.plays} ${address.plays === 1 ? "play" : "plays"}`]
                                                            .filter(Boolean)
                                                            .join(" · ") })] }), _jsx("span", { className: "shrink-0 text-xs text-slate-500", title: whenFormat(address.lastPlayed), children: ago(address.lastPlayed) })] }, address.address))) })) })] }), _jsx(ChartCard, { title: "Recent plays", children: _jsx(PlayList, { plays: stats.recent, period: period, server: server, showUser: false }) })] }))] }));
}
