import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { CalendarClock, ChevronDown, ChevronsDownUp, ChevronsUpDown, Clapperboard, Film, LayoutDashboard, MonitorPlay, Star, Link2, SlidersHorizontal, Users as UsersIcon } from "lucide-react";
import { api, } from "../lib/api";
import { setServerChoice, useCan, useServerChoice, useServers } from "../lib/hooks";
import { useFlag } from "../lib/preferences";
import { ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { RatingsBody } from "./RatingsSection";
import { BarChart, BucketChart, ChartCard, Heatmap, RankedBars, StackedBarChart, StackedRows } from "../components/StatsCharts";
// Insights > Stats: every watch statistic, worked out from Stark's own history, in five
// sections. Opening it asks no Plex or Silo server for anything.
export const periods = [
    { value: "day", label: "24h" },
    { value: "week", label: "7d" },
    { value: "month", label: "30d" },
    { value: "quarter", label: "90d" },
    { value: "year", label: "Year" },
    { value: "all", label: "All" },
];
const mediaOptions = [
    { value: "all", label: "Movies & TV" },
    { value: "movie", label: "Movies" },
    { value: "tv", label: "TV" },
];
const whoOptions = [
    { value: "everyone", label: "Everyone" },
    { value: "others", label: "Others" },
    { value: "me", label: "Me" },
];
const measureOptions = [
    { value: "plays", label: "Plays" },
    { value: "time", label: "Duration" },
];
export const colors = {
    plays: "var(--series-1)",
    watch: "var(--chart-cpu-silo)",
    streams: "var(--chart-net-wan)",
    transcodes: "var(--chart-net-lan)",
    directPlay: "var(--chart-ram-silo)",
    directStream: "var(--chart-net-wan)",
    transcode: "var(--chart-net-lan)",
    busiest: "var(--chart-gpu-busy)",
    local: "var(--chart-net-lan)",
    remote: "var(--chart-net-wan)",
};
export function duration(seconds) {
    const minutes = Math.round(seconds / 60);
    if (minutes < 60)
        return `${minutes}m`;
    const hours = Math.floor(minutes / 60);
    if (hours < 48)
        return `${hours}h ${minutes % 60}m`;
    return `${Math.floor(hours / 24)}d ${hours % 24}h`;
}
export function hoursLabel(hours) {
    return hours >= 10 || Number.isInteger(hours) ? `${Math.round(hours)}h` : `${hours.toFixed(1)}h`;
}
export function bits(value) {
    if (value >= 1e9)
        return `${(value / 1e9).toFixed(1)} Gbps`;
    if (value >= 1e6)
        return `${(value / 1e6).toFixed(value >= 1e7 ? 0 : 1)} Mbps`;
    if (value >= 1e3)
        return `${Math.round(value / 1e3)} kbps`;
    return `${Math.round(value)} bps`;
}
export const whenFormat = (ms) => new Date(ms).toLocaleString([], { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
export function Segmented({ value, options, onChange, label }) {
    return (_jsx("div", { className: "inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700", role: "group", "aria-label": label, children: options.map((option) => (_jsx("button", { onClick: () => onChange(option.value), "aria-pressed": value === option.value, className: `min-h-10 rounded-md px-3 font-medium ${value === option.value ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"}`, children: option.label }, option.value))) }));
}
/// The period, Movies or TV, whose plays and plays-or-time a stats page shows, kept in the address so Back and links keep them.
/// The server is the shared Server control's choice, like every other page.
export function useStatsFilters() {
    const [params, setParams] = useSearchParams();
    const period = (periods.some((p) => p.value === params.get("period")) ? params.get("period") : "week");
    const server = useServerChoice(useServers().data?.servers);
    const media = (["movie", "tv"].includes(params.get("media") ?? "") ? params.get("media") : "all");
    const who = (["me", "others"].includes(params.get("who") ?? "") ? params.get("who") : "everyone");
    const measure = (params.get("measure") === "time" ? "time" : "plays");
    const set = (key, value, fallback) => setParams((current) => {
        const next = new URLSearchParams(current);
        if (value === fallback)
            next.delete(key);
        else
            next.set(key, value);
        return next;
    }, { replace: true });
    return {
        period,
        server,
        media,
        who,
        measure,
        params,
        setPeriod: (value) => set("period", value, "week"),
        setServer: setServerChoice,
        set,
    };
}
export function useServerOptions() {
    const servers = useServers();
    const list = servers.data?.servers ?? [];
    return { byID: new Map(list.map((s) => [s.id, s])) };
}
/// Spaces as %20, not "+", so a title reads back exactly as it was written.
function queryString(values) {
    return Object.entries(values)
        .filter((entry) => entry[1] !== undefined)
        .map(([key, value]) => `${key}=${encodeURIComponent(value)}`)
        .join("&");
}
// The server isn't in links any more: every page follows the shared Server control.
function filterValues(period, _server) {
    return { period: period !== "week" ? period : undefined };
}
/// A title's own statistics page.
export function titleHref(type, title, year, period, server) {
    return `/insights/title?${queryString({ ...filterValues(period, server), type, title, year: year !== undefined ? String(year) : undefined })}`;
}
/// A person's own statistics page.
export function personHref(id, period, server) {
    const query = queryString(filterValues(period, server));
    return `/insights/user/${id}${query ? `?${query}` : ""}`;
}
export const linkClass = "underline decoration-slate-300 underline-offset-2 hover:text-sky-700 hover:decoration-sky-500 dark:decoration-slate-600 dark:hover:text-sky-300";
export function Tile({ label, value }) {
    return (_jsxs("div", { className: "rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900", children: [_jsx("p", { className: "text-2xl font-semibold tabular-nums", children: value }), _jsx("p", { className: "text-xs text-slate-500", children: label })] }));
}
export function Poster({ src, title }) {
    const [failed, setFailed] = useState(false);
    if (!src || failed) {
        return (_jsx("span", { className: "flex aspect-[2/3] w-full items-center justify-center rounded-md bg-slate-100 text-slate-400 dark:bg-slate-800", "aria-hidden": "true", children: _jsx(Film, { className: "size-5" }) }));
    }
    return _jsx("img", { src: src, alt: `Poster for ${title}`, loading: "lazy", onError: () => setFailed(true), className: "aspect-[2/3] w-full rounded-md object-cover" });
}
/// The top titles, with the first one's poster. Each title opens its own statistics.
export function TopTitles({ title, items, metric, period, server }) {
    return (_jsx(ChartCard, { title: title, action: _jsx("span", { className: "text-xs text-slate-500", children: metric === "plays" ? "Plays" : "Users" }), children: items.length === 0 ? (_jsx("p", { className: "text-sm text-slate-500", children: "Nothing yet" })) : (_jsxs("div", { className: "grid grid-cols-[4.5rem_1fr] gap-4", children: [_jsx(Link, { to: titleHref(items[0].type, items[0].title, items[0].year, period, server), tabIndex: -1, "aria-hidden": "true", children: _jsx(Poster, { src: items[0].poster, title: items[0].title }) }), _jsx("ol", { className: "min-w-0 space-y-1.5 text-sm", children: items.map((item, index) => (_jsxs("li", { className: `flex items-baseline gap-2 ${index === 0 ? "text-base" : ""}`, children: [_jsx("span", { className: "w-4 shrink-0 text-xs tabular-nums text-slate-500", children: index + 1 }), _jsxs("span", { className: `min-w-0 flex-1 truncate ${index === 0 ? "font-semibold" : ""}`, title: item.title, children: [_jsx(Link, { to: titleHref(item.type, item.title, item.year, period, server), className: linkClass, children: item.title }), item.subtitle && _jsxs("span", { className: "text-slate-500", children: [" (", item.subtitle, ")"] })] }), _jsx("span", { className: `tabular-nums ${index === 0 ? "font-semibold text-sky-700 dark:text-sky-300" : "text-slate-600 dark:text-slate-400"}`, children: metric === "plays" ? item.plays : item.users })] }, `${item.title}-${item.year ?? ""}`))) })] })) }));
}
const decisionLabel = { directPlay: "Direct play", directStream: "Direct stream", transcode: "Transcode" };
export function DecisionBadge({ decision }) {
    if (!decision || !decisionLabel[decision])
        return null;
    const tone = decision === "transcode"
        ? "bg-orange-100 text-orange-900 dark:bg-orange-500/15 dark:text-orange-200"
        : decision === "directStream"
            ? "bg-sky-100 text-sky-900 dark:bg-sky-500/15 dark:text-sky-200"
            : "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200";
    return _jsx("span", { className: `rounded-full px-2 py-0.5 text-[11px] font-medium ${tone}`, children: decisionLabel[decision] });
}
export function Quality({ counts }) {
    const total = counts.reduce((sum, c) => sum + c.count, 0);
    const parts = [
        { key: "directPlay", label: "Direct play", color: colors.directPlay },
        { key: "directStream", label: "Direct stream", color: colors.directStream },
        { key: "transcode", label: "Transcode", color: colors.transcode },
    ].map((part) => ({ ...part, count: counts.find((c) => c.name === part.key)?.count ?? 0 }));
    return (_jsxs("div", { children: [_jsx("div", { className: "flex h-3 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800", role: "img", "aria-label": parts.map((p) => `${p.label} ${p.count}`).join(", "), children: total > 0 && parts.map((part) => part.count > 0 && _jsx("span", { style: { width: `${(part.count / total) * 100}%`, background: part.color } }, part.key)) }), _jsx("div", { className: "mt-3 grid grid-cols-3 gap-3", children: parts.map((part) => (_jsxs("div", { children: [_jsxs("p", { className: "flex items-center gap-1.5 text-xs text-slate-600 dark:text-slate-400", children: [_jsx("span", { className: "inline-block size-2 rounded-sm", style: { background: part.color }, "aria-hidden": "true" }), " ", part.label] }), _jsxs("p", { className: "text-xl font-semibold tabular-nums", children: [total ? Math.round((part.count / total) * 100) : 0, "%"] }), _jsxs("p", { className: "text-xs text-slate-500", children: [part.count, " ", part.count === 1 ? "play" : "plays"] })] }, part.key))) })] }));
}
export function bucketLabels(data) {
    return data.buckets.map((bucket) => data.granularity === "hour"
        ? new Date(bucket.start).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
        : new Date(bucket.start).toLocaleDateString([], data.monthly ? { month: "short", year: "2-digit" } : { day: "numeric", month: "short" }));
}
/// Each bucket's full name for the legend: the day and hour, the date, or the month.
export function bucketNames(data) {
    return data.buckets.map((bucket) => data.granularity === "hour"
        ? whenFormat(bucket.start)
        : new Date(bucket.start).toLocaleDateString([], data.monthly ? { month: "long", year: "numeric" } : { weekday: "short", day: "numeric", month: "short", year: "numeric" }));
}
export const sum = (values) => values.reduce((a, b) => a + b, 0);
/// Plays with poster, a link to the title and to the person, how far they got and how it played.
export function PlayList({ plays, period, server, showUser = true }) {
    if (plays.length === 0)
        return _jsx("p", { className: "text-sm text-slate-500", children: "Nothing yet" });
    return (_jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: plays.map((play) => {
            const href = play.type ? titleHref(play.type, play.title, play.year, period, server) : undefined;
            return (_jsxs("li", { className: "flex items-center gap-3 py-2", children: [_jsx("span", { className: "w-11 shrink-0", children: href ? (_jsx(Link, { to: href, tabIndex: -1, "aria-hidden": "true", children: _jsx(Poster, { src: play.poster, title: play.title }) })) : (_jsx(Poster, { src: play.poster, title: play.title })) }), _jsxs("div", { className: "min-w-0 flex-1 text-sm", children: [_jsx("p", { className: "truncate font-semibold", children: href ? _jsx(Link, { to: href, className: linkClass, children: play.title }) : play.title }), play.subtitle && _jsx("p", { className: "truncate", children: play.subtitle }), _jsxs("p", { className: "truncate text-xs text-slate-500", children: [showUser && (play.personID !== undefined ? _jsx(Link, { to: personHref(play.personID, period, server), className: linkClass, children: play.user }) : play.user), [showUser ? "" : undefined, play.player, whenFormat(play.startedAt)].filter((part) => part !== undefined).join(" · ")] })] }), _jsxs("div", { className: "flex shrink-0 flex-col items-end gap-1", children: [_jsx("span", { className: "rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-semibold tabular-nums text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: play.active ? "Watching" : play.percent !== undefined ? `${play.percent}%` : "Unknown" }), _jsx(DecisionBadge, { decision: play.decision })] })] }, play.id));
        }) }));
}
/// Movies and TV as two stacked parts, by plays or by time watched.
const mediaParts = [
    { key: "movies", label: "Movies", color: "var(--media-movies)" },
    { key: "tv", label: "TV", color: "var(--media-tv)" },
];
function splitValues(splits, measure, media) {
    return mediaParts
        .filter((part) => media === "all" || (media === "movie") === (part.key === "movies"))
        .map((part) => ({
        ...part,
        values: splits.map((split) => measure === "plays" ? (part.key === "movies" ? split.movies : split.tv) : part.key === "movies" ? split.movieSeconds : split.tvSeconds),
    }));
}
function measureFormat(measure) {
    return measure === "plays" ? (value) => Math.round(value).toLocaleString() : (value) => timeLabel(value);
}
/// Seconds as hours for an axis or legend: "12h", "1.5h", or minutes under an hour.
function timeLabel(seconds) {
    if (seconds <= 0)
        return "0";
    const hours = seconds / 3600;
    return hours >= 10 ? `${Math.round(hours).toLocaleString()}h` : hours >= 1 ? `${hours.toFixed(1)}h` : duration(seconds);
}
// Each section's icon shows on its jump-bar chip and its heading, so the two are easy to match up.
const sections = [
    { id: "overview", label: "Overview", icon: LayoutDashboard },
    { id: "activity", label: "Activity", icon: CalendarClock },
    { id: "titles", label: "Titles", icon: Clapperboard },
    { id: "people", label: "People", icon: UsersIcon },
    { id: "playback", label: "Playback", icon: MonitorPlay },
    { id: "ratings", label: "Ratings", icon: Star },
];
/// Every section's open state, for Collapse all / Expand all and for opening a section the jump bar points at.
function useSectionFolds() {
    // sections is a fixed list, so the hooks run in the same order on every render.
    const flags = sections.map((section) => useFlag(`stark.insights.${section.id}`, true));
    return {
        anyOpen: flags.some(([open]) => open),
        setAll: (open) => flags.forEach(([, set]) => set(open)),
        open: (id) => flags[sections.findIndex((section) => section.id === id)][1](true),
    };
}
/// One section of the stats: a heading that folds it away, remembered per browser.
function StatsSection({ id, title, summary, children }) {
    const [open, setOpen] = useFlag(`stark.insights.${id}`, true);
    const Icon = sections.find((section) => section.id === id).icon;
    return (_jsxs("section", { id: `stats-${id}`, "aria-labelledby": `stats-${id}-title`, className: "scroll-mt-32 space-y-3", children: [_jsx("h2", { id: `stats-${id}-title`, children: _jsxs("button", { onClick: () => setOpen(!open), "aria-expanded": open, "aria-controls": `stats-${id}-body`, className: "flex min-h-11 w-full items-center gap-2 border-b border-slate-200 text-left dark:border-slate-800", children: [_jsx(Icon, { className: "size-5 shrink-0 text-sky-600 dark:text-sky-400", "aria-hidden": "true" }), _jsx("span", { className: "text-base font-semibold", children: title }), summary && _jsx("span", { className: "min-w-0 flex-1 truncate text-sm text-slate-500", children: summary }), _jsx(ChevronDown, { className: `ml-auto size-5 shrink-0 text-slate-500 transition-transform ${open ? "rotate-180" : ""}`, "aria-hidden": "true" })] }) }), _jsx("div", { id: `stats-${id}-body`, hidden: !open, children: open && children })] }));
}
/// Insights > Stats: filters, a jump bar, and the six sections.
export function StatsView() {
    const admin = useCan("everyone_stats");
    const filters = useStatsFilters();
    const { period, server, media, who, measure, set, setPeriod } = filters;
    const { byID } = useServerOptions();
    const query = useQuery({
        queryKey: ["stats", "overview", period, server, who, media],
        queryFn: () => api.statsOverview(period, server, who, media),
        refetchInterval: 60_000,
    });
    const libraries = useQuery({
        queryKey: ["stats", "libraries", period, server, who, media],
        queryFn: () => api.statsLibraries(period, server, who, media),
    });
    const data = query.data;
    const [filtersOpen, setFiltersOpen] = useState(false);
    const folds = useSectionFolds();
    const filterSummary = [
        server === "all" ? "All servers" : (byID.get(server)?.name ?? server),
        mediaOptions.find((o) => o.value === media).label,
        whoOptions.find((o) => o.value === who).label,
        measureOptions.find((o) => o.value === measure).label,
    ].join(" · ");
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "flex flex-wrap items-center gap-2", children: [_jsx(Segmented, { value: period, options: periods, onChange: setPeriod, label: "Time period" }), _jsxs("button", { onClick: () => setFiltersOpen(!filtersOpen), "aria-expanded": filtersOpen, "aria-controls": "stats-filters", className: "inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-slate-300 px-3 text-sm sm:hidden dark:border-slate-700", children: [_jsx(SlidersHorizontal, { className: "size-4 shrink-0", "aria-hidden": "true" }), _jsx("span", { className: "truncate", children: filterSummary }), _jsx(ChevronDown, { className: `size-4 shrink-0 transition-transform ${filtersOpen ? "rotate-180" : ""}`, "aria-hidden": "true" })] }), _jsxs("div", { id: "stats-filters", className: `${filtersOpen ? "flex" : "hidden"} flex-wrap items-center gap-2 sm:flex`, children: [_jsx(Segmented, { value: media, options: mediaOptions, onChange: (value) => set("media", value, "all"), label: "Movies or TV" }), admin && _jsx(Segmented, { value: who, options: whoOptions, onChange: (value) => set("who", value, "everyone"), label: "Whose plays" }), _jsx(Segmented, { value: measure, options: measureOptions, onChange: (value) => set("measure", value, "plays"), label: "Measure charts by" })] })] }), _jsxs("div", { className: "flex items-center gap-2", children: [_jsx("nav", { "aria-label": "Stats sections", className: "-ml-4 flex min-w-0 flex-1 gap-2 overflow-x-auto pl-4 lg:ml-0 lg:pl-0", children: sections.map((section) => (_jsxs("a", { href: `#stats-${section.id}`, onClick: (event) => {
                                event.preventDefault();
                                folds.open(section.id);
                                // Let an opened section render before scrolling to it.
                                requestAnimationFrame(() => document.getElementById(`stats-${section.id}`)?.scrollIntoView({ behavior: "smooth", block: "start" }));
                            }, className: "inline-flex min-h-10 shrink-0 items-center gap-1.5 rounded-full border border-slate-300 px-3 text-sm font-medium text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800", children: [_jsx(section.icon, { className: "size-4 shrink-0 text-sky-600 dark:text-sky-400", "aria-hidden": "true" }), section.label] }, section.id))) }), _jsx("button", { onClick: () => folds.setAll(!folds.anyOpen), "aria-label": folds.anyOpen ? "Collapse all sections" : "Expand all sections", title: folds.anyOpen ? "Collapse all" : "Expand all", className: "inline-flex size-10 shrink-0 items-center justify-center rounded-full border border-slate-300 text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800", children: folds.anyOpen ? _jsx(ChevronsDownUp, { className: "size-5", "aria-hidden": "true" }) : _jsx(ChevronsUpDown, { className: "size-5", "aria-hidden": "true" }) })] }), query.error && _jsx(ErrorText, { error: query.error }), !data && !query.error && _jsx("p", { className: "text-sm text-slate-500", children: "Loading statistics\u2026" }), data && (_jsxs(_Fragment, { children: [_jsx(OverviewSection, { data: data, filters: filters, servers: byID }), _jsx(ActivitySection, { data: data, filters: filters }), _jsx(TitlesSection, { data: data, filters: filters, libraries: libraries.data?.libraries, servers: byID }), _jsx(PeopleSection, { data: data, filters: filters }), _jsx(PlaybackSection, { data: data, filters: filters }), _jsx(StatsSection, { id: "ratings", title: "Ratings", summary: admin ? "How titles are rated" : "How everyone on your servers rates titles", children: _jsx(RatingsBody, { period: period, server: server, who: who, media: media }) })] }))] }));
}
const periodWords = {
    day: "Last 24 hours",
    week: "Last 7 days",
    month: "Last 30 days",
    quarter: "Last 90 days",
    year: "Last year",
    all: "All time",
};
function OverviewSection({ data, filters, servers }) {
    const { period, server, media, who, measure } = filters;
    const labels = bucketLabels(data);
    const names = bucketNames(data);
    const step = Math.max(1, Math.ceil(labels.length / 6));
    const plexSince = [...servers.values()]
        .filter((s) => s.kind === "plex" && (server === "all" || server === "plex" || server === s.id))
        .map((s) => data.recordingSince[s.id])
        .filter((value) => value !== undefined);
    const notes = [];
    const { estimatedPlays, untimedPlays } = data.totals;
    if (estimatedPlays > 0) {
        notes.push(`${estimatedPlays.toLocaleString()} ${estimatedPlays === 1 ? "play" : "plays"} imported from Plex's own history count as the full length of what was watched, because Plex keeps no watch time.`);
    }
    if (untimedPlays > 0) {
        notes.push(`${untimedPlays.toLocaleString()} imported ${untimedPlays === 1 ? "play has" : "plays have"} no watch time yet: Stark looks lengths up from Plex a few hundred at a time, and Plex no longer has some items.`);
    }
    if (plexSince.length) {
        notes.push(`Stark has recorded Plex plays in full since ${new Date(Math.min(...plexSince)).toLocaleDateString([], { day: "numeric", month: "long", year: "numeric" })}.`);
    }
    const everyStream = media !== "all" || who !== "everyone";
    const overTime = measure === "plays" ? "Plays over time" : "Watch time over time";
    return (_jsx(StatsSection, { id: "overview", title: "Overview", summary: periodWords[period], children: _jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "grid grid-cols-2 gap-3 lg:grid-cols-4", children: [_jsx(Tile, { label: "Plays", value: data.totals.plays.toLocaleString() }), _jsx(Tile, { label: "Watch time", value: duration(data.totals.watchSeconds) }), _jsx(Tile, { label: "Users", value: String(data.totals.users) }), _jsx(Tile, { label: "Titles", value: data.totals.titles.toLocaleString() })] }), notes.length > 0 && _jsx("p", { className: "text-xs text-slate-500", children: notes.join(" ") }), _jsxs("div", { className: "grid gap-4 xl:grid-cols-2", children: [_jsx(ChartCard, { title: `${overTime}, by ${data.granularity}`, children: _jsx(StackedBarChart, { labels: labels, hoverLabel: (index) => names[index], parts: splitValues(data.buckets.map((b) => b.split), measure, media), format: measureFormat(measure), label: `${overTime}, movies and TV`, tick: (index) => index % step === 0 }) }), _jsx(ChartCard, { title: "Concurrent streams", note: (data.peakStreams
                                ? `Peak ${data.peakStreams.value} ${data.peakStreams.value === 1 ? "stream" : "streams"}, ${whenFormat(data.peakStreams.at)}, ${data.peakStreams.transcodes ?? 0} transcoding.`
                                : "No streams recorded yet in this period.") + (everyStream ? " Counts every stream, whoever watched what." : ""), children: _jsx(BucketChart, { labels: labels, label: "Concurrent streams", format: (v) => String(Math.round(v)), idle: (s) => String(Math.max(0, ...s.values)), series: [
                                    { key: "streams", label: "Streams", color: colors.streams, values: data.buckets.map((b) => b.streams) },
                                    { key: "transcodes", label: "Transcodes", color: colors.transcodes, values: data.buckets.map((b) => b.transcodes) },
                                ] }) })] })] }) }));
}
const weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
function ActivitySection({ data, filters }) {
    const { media, measure } = filters;
    return (_jsx(StatsSection, { id: "activity", title: "Activity", summary: "When people watch", children: _jsxs("div", { className: "grid gap-4 xl:grid-cols-2", children: [_jsx(ChartCard, { title: measure === "plays" ? "Plays by day of week" : "Watch time by day of week", children: _jsx(StackedBarChart, { labels: weekdayNames, parts: splitValues(data.weekdays, measure, media), format: measureFormat(measure), label: "Movies and TV by day of the week" }) }), _jsx(ChartCard, { title: "Peak hours", children: _jsx(BarChart, { labels: data.byHour.map((_, hour) => String(hour).padStart(2, "0")), values: data.byHour, color: colors.plays, label: "Plays by hour", tick: (hour) => hour % 6 === 0 }) }), _jsx(ChartCard, { title: "When users are active", note: "Plays by day and hour, in this browser's time.", children: _jsx(Heatmap, { values: data.heatmap }) })] }) }));
}
function TitlesSection({ data, filters, libraries, servers }) {
    const { period, server, media } = filters;
    return (_jsx(StatsSection, { id: "titles", title: "Titles", summary: "What people watch", children: _jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "grid gap-4 xl:grid-cols-2", children: [media !== "tv" && _jsx(TopTitles, { title: "Most watched movies", items: data.topMovies, metric: "plays", period: period, server: server }), media !== "tv" && _jsx(TopTitles, { title: "Most popular movies", items: data.popularMovies, metric: "users", period: period, server: server }), media !== "movie" && _jsx(TopTitles, { title: "Most watched shows", items: data.topShows, metric: "plays", period: period, server: server }), media !== "movie" && _jsx(TopTitles, { title: "Most popular shows", items: data.popularShows, metric: "users", period: period, server: server }), _jsx(ChartCard, { title: "By library", action: _jsx("span", { className: "text-xs text-slate-500", children: "Plays" }), children: _jsx(LibraryRows, { libraries: libraries, servers: servers }) })] }), _jsx(ChartCard, { title: "Recently watched", children: _jsx(PlayList, { plays: data.recent, period: period, server: server }) })] }) }));
}
function LibraryRows({ libraries, servers }) {
    if (!libraries)
        return _jsx("p", { className: "text-sm text-slate-500", children: "Loading libraries\u2026" });
    if (!libraries.length)
        return _jsx("p", { className: "text-sm text-slate-500", children: "No plays in this period." });
    const max = Math.max(1, ...libraries.map((l) => l.plays));
    return (_jsx("ol", { className: "space-y-2.5", children: libraries.slice(0, 10).map((library) => {
            const owner = servers.get(library.serverID);
            return (_jsxs("li", { className: "text-sm", children: [_jsxs("div", { className: "flex items-baseline gap-2", children: [_jsxs("span", { className: "flex min-w-0 flex-1 items-center gap-1.5 truncate", children: [owner && _jsx(KindMark, { kind: owner.kind }), _jsx("span", { className: "truncate font-medium", children: library.name }), _jsx("span", { className: "truncate text-xs text-slate-500", children: owner?.name ?? "Removed server" })] }), _jsx("span", { className: "shrink-0 text-xs tabular-nums text-slate-500", children: duration(library.watchSeconds) }), _jsx("span", { className: "w-10 shrink-0 text-right font-semibold tabular-nums", children: library.plays.toLocaleString() })] }), _jsx("div", { className: "mt-1 h-2 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800", children: _jsx("div", { className: "h-full rounded-full", style: { width: `${(library.plays / max) * 100}%`, background: colors.plays } }) }), library.topTitle && _jsxs("p", { className: "mt-0.5 truncate text-xs text-slate-500", children: ["Most watched: ", library.topTitle] })] }, `${library.serverID}-${library.name}`));
        }) }));
}
function PeopleSection({ data, filters }) {
    const { period, server, media, measure } = filters;
    const parts = splitValues([], measure, media);
    const rows = data.topUsers.map((user) => ({
        name: user.name,
        href: personHref(user.personID, period, server),
        values: splitValues([user.split], measure, media).map((part) => part.values[0]),
    }));
    if (measure === "time")
        rows.sort((a, b) => sum(b.values) - sum(a.values));
    return (_jsx(StatsSection, { id: "people", title: "People", summary: "Who watches most", children: _jsx(ChartCard, { title: measure === "plays" ? "Most active users, by plays" : "Most active users, by watch time", action: _jsxs("span", { className: "flex gap-3 text-sm", children: [_jsxs(Link, { to: "/users", className: "inline-flex min-h-10 items-center gap-1.5 font-medium text-sky-700 dark:text-sky-300", children: [_jsx(UsersIcon, { className: "size-4", "aria-hidden": "true" }), " All users"] }), _jsxs(Link, { to: "/users/link", className: "inline-flex min-h-10 items-center gap-1.5 font-medium text-sky-700 dark:text-sky-300", children: [_jsx(Link2, { className: "size-4", "aria-hidden": "true" }), " Link accounts"] })] }), children: _jsx(StackedRows, { rows: rows, parts: parts, format: measureFormat(measure), empty: "Nobody watched anything in this period." }) }) }));
}
function PlaybackSection({ data, filters }) {
    const admin = useCan("everyone_stats");
    const everyStream = filters.media !== "all" || filters.who !== "everyone";
    const labels = bucketLabels(data);
    return (_jsxs(StatsSection, { id: "playback", title: "Playback", summary: admin ? "How streams play" : "How everyone's streams play on your servers", children: [_jsx(ChartCard, { title: "Most concurrent streams", note: `The most streams playing at the same moment in this period, and when it first happened.${everyStream ? " Counts only the streams these filters include." : ""} Plays imported from Plex's own history have no start and end, so they aren't counted.`, children: _jsx("div", { className: "grid grid-cols-2 gap-3 lg:grid-cols-4", children: [
                        ["Streams", data.concurrency?.streams],
                        ["Transcodes", data.concurrency?.transcodes],
                        ["Direct streams", data.concurrency?.directStreams],
                        ["Direct plays", data.concurrency?.directPlays],
                    ].map(([label, peak]) => (_jsxs("div", { className: "rounded-lg bg-slate-50 p-3 dark:bg-slate-800/60", children: [_jsx("p", { className: "text-2xl font-semibold tabular-nums", children: peak ? peak.value : 0 }), _jsxs("p", { className: "text-xs font-medium text-slate-700 dark:text-slate-300", children: ["Concurrent ", label.toLowerCase()] }), _jsx("p", { className: "mt-0.5 text-xs text-slate-500", children: peak ? whenFormat(peak.at) : "None in this period" })] }, label))) }) }), _jsxs("div", { className: "grid gap-4 xl:grid-cols-2", children: [_jsx(ChartCard, { title: "Stream quality", children: _jsx(Quality, { counts: data.quality }) }), _jsx(ChartCard, { title: "Why streams transcode", children: _jsx(RankedBars, { items: data.reasons, color: colors.transcode, unit: "stream", empty: "No transcodes in this period." }) }), _jsx(ChartCard, { title: "Direct play by device", children: _jsx(RankedBars, { items: data.devices.map((d) => ({ name: d.name, count: d.direct ?? 0, detail: `${Math.round(((d.direct ?? 0) / Math.max(1, d.count)) * 100)}% of ${d.count}` })), color: colors.directPlay, unit: "stream", empty: "No streams in this period." }) }), _jsx(ChartCard, { title: "Resolution changes", children: _jsx(RankedBars, { items: data.resolutions, color: colors.transcode, unit: "stream", empty: "No resolution changes in this period." }) }), _jsx(ChartCard, { title: "Top platforms", children: _jsx(RankedBars, { items: data.platforms, color: colors.plays, unit: "play", empty: "No plays in this period." }) }), _jsx(ChartCard, { title: "Bandwidth", note: (data.peakBandwidth ? `Peak ${bits(data.peakBandwidth.value)}, ${whenFormat(data.peakBandwidth.at)}.` : "No streams recorded yet in this period.") + (everyStream ? " Counts every stream, whoever watched what." : ""), children: _jsx(BucketChart, { labels: labels, label: "Bandwidth", format: bits, idle: (s) => bits(Math.max(0, ...s.values)), series: [
                                { key: "peak", label: "Busiest minute", color: colors.busiest, values: data.buckets.map((b) => b.peakBps) },
                                { key: "lan", label: "Local (average)", color: colors.local, values: data.buckets.map((b) => b.lanBps) },
                                { key: "wan", label: "Remote (average)", color: colors.remote, values: data.buckets.map((b) => b.wanBps) },
                            ] }) })] })] }));
}
