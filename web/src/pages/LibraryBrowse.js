import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useInfiniteQuery, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, Check, ChevronRight, Filter, RefreshCw, Search } from "lucide-react";
import { api } from "../lib/api";
import { useServers } from "../lib/hooks";
import { ErrorText } from "../components/Form";
import { Sheet, iconButton } from "../components/Sheet";
import { MediaDialog, libraryHref } from "./Library";
import { Poster } from "./WatchStats";
import { TitleRating, canRate } from "../components/StarRating";
import { TitleListActions } from "../components/TitleLists";
function useLibraryParams() {
    const { server = "", library = "" } = useParams();
    const [params] = useSearchParams();
    const kind = (["movie", "show", "mixed"].includes(params.get("kind") ?? "") ? params.get("kind") : "movie");
    const libraries = useQuery({ queryKey: ["features", "libraries", server], queryFn: () => api.libraries(server), staleTime: 60_000, enabled: server !== "" });
    const card = libraries.data?.libraries.find((l) => l.id === library);
    const servers = useServers();
    const serverName = servers.data?.servers.find((s) => s.id === server)?.name;
    const serverKind = servers.data?.servers.find((s) => s.id === server)?.kind;
    return { server, library, kind, card, libraries, serverName, serverKind };
}
/// Back to where the person came from, or to Insights > Library when opened directly.
function BackButton() {
    const navigate = useNavigate();
    const location = useLocation();
    return (_jsx("button", { onClick: () => (location.key !== "default" ? navigate(-1) : navigate("/insights?tab=library")), className: "inline-flex size-11 shrink-0 items-center justify-center rounded-lg border border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800", "aria-label": "Back", children: _jsx(ArrowLeft, { className: "size-5", "aria-hidden": "true" }) }));
}
function Header({ title, subtitle, action }) {
    return (_jsxs("div", { className: "flex items-center gap-3", children: [_jsx(BackButton, {}), _jsxs("div", { className: "min-w-0 flex-1", children: [_jsx("h1", { className: "truncate text-xl font-semibold", children: title }), subtitle && _jsx("p", { className: "truncate text-sm text-slate-500", children: subtitle })] }), action] }));
}
function plural(count, one, many) {
    return `${count.toLocaleString()} ${count === 1 ? one : many}`;
}
function subtitle(item, libraryKind) {
    switch (item.kind) {
        case "movie":
            return item.year ? String(item.year) : undefined;
        case "show":
            return item.count !== undefined ? plural(item.count, "season", "seasons") : item.year ? String(item.year) : undefined;
        case "season":
            return item.count !== undefined ? plural(item.count, "episode", "episodes") : undefined;
        case "episode":
            return item.index !== undefined ? `Episode ${item.index}` : undefined;
        case "collection":
            return item.count !== undefined
                ? plural(item.count, libraryKind === "show" ? "show" : libraryKind === "movie" ? "movie" : "title", libraryKind === "show" ? "shows" : libraryKind === "movie" ? "movies" : "titles")
                : undefined;
    }
}
/// The letter a title files under: A to Z, or # for anything else. Leading articles are
/// skipped when the server gives no sort title.
export function letterFor(item) {
    const name = (item.sortTitle ?? item.title.replace(/^(the|a|an)\s+/i, "")).trim();
    const first = name.normalize("NFD").charAt(0).toUpperCase();
    return first >= "A" && first <= "Z" ? first : "#";
}
/// The page header's height, so letter headings stick just below it.
function useHeaderHeight() {
    const [height, setHeight] = useState(0);
    useEffect(() => {
        const header = document.querySelector("header");
        if (!header)
            return;
        const update = () => setHeight(header.getBoundingClientRect().height);
        update();
        const observer = new ResizeObserver(update);
        observer.observe(header);
        return () => observer.disconnect();
    }, []);
    return height;
}
/// Loads the next page when the end of the list comes into view.
function LoadMore({ onVisible, active }) {
    const ref = useRef(null);
    const callback = useRef(onVisible);
    callback.current = onVisible;
    useEffect(() => {
        if (!active || !ref.current)
            return;
        const observer = new IntersectionObserver((entries) => entries.some((e) => e.isIntersecting) && callback.current(), { rootMargin: "600px" });
        observer.observe(ref.current);
        return () => observer.disconnect();
    }, [active]);
    return _jsx("div", { ref: ref, className: "h-1", "aria-hidden": "true" });
}
function ItemRow({ item, libraryKind, serverId, online, onOpen }) {
    const wide = item.kind === "episode";
    const sub = subtitle(item, libraryKind);
    const drills = item.kind === "show" || item.kind === "season" || item.kind === "collection";
    // Movies and shows get the heart; a season row only Add to Collection, as its heart would be the show's.
    const lists = item.kind === "movie" || item.kind === "show" || item.kind === "season";
    return (_jsxs("div", { className: "flex items-center rounded-xl border border-slate-200 bg-white shadow-sm hover:border-sky-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-sky-500", children: [_jsxs("button", { onClick: onOpen, className: "flex min-w-0 flex-1 items-center gap-3 rounded-xl p-2.5 text-left", children: [_jsx("span", { className: wide ? "w-28 shrink-0" : "w-14 shrink-0", children: wide ? (item.posterPath ? (_jsx("img", { src: item.posterPath, alt: "", loading: "lazy", className: "aspect-video w-full rounded-md object-cover" })) : (_jsx("span", { className: "block aspect-video w-full rounded-md bg-slate-100 dark:bg-slate-800", "aria-hidden": "true" }))) : (_jsx(Poster, { src: item.posterPath, title: item.title })) }), _jsxs("span", { className: "min-w-0 flex-1", children: [_jsx("span", { className: "block truncate text-base font-medium", children: item.title }), sub && _jsx("span", { className: "block text-sm text-slate-600 dark:text-slate-400", children: sub })] }), drills && _jsx(ChevronRight, { className: "size-5 shrink-0 text-slate-400", "aria-hidden": "true" })] }), lists && _jsx(TitleListActions, { serverId: serverId, itemId: item.id, online: online, heart: item.kind !== "season", className: "pr-1.5" })] }));
}
/// A list of titles: rows under sticky letter headings when `letters`, loading more as it scrolls.
function ItemList({ pages, letters, libraryKind, onOpen, fetchNext, hasNext, loadingNext }) {
    const top = useHeaderHeight();
    const { server = "" } = useParams();
    const online = useServers().data?.servers.find((s) => s.id === server)?.health !== "offline";
    const items = pages.flatMap((page) => page.items);
    const groups = useMemo(() => {
        if (!letters)
            return [{ letter: "", items }];
        const result = [];
        for (const item of items) {
            const letter = letterFor(item);
            if (result.at(-1)?.letter === letter)
                result.at(-1).items.push(item);
            else
                result.push({ letter, items: [item] });
        }
        return result;
    }, [items, letters]);
    return (_jsxs("div", { children: [groups.map((group, index) => (_jsxs("section", { "aria-label": group.letter ? `Titles under ${group.letter}` : undefined, children: [group.letter && (_jsx("h2", { style: { top }, className: "sticky z-[5] -mx-4 border-y border-slate-200 bg-white/90 px-4 py-1 text-sm font-semibold backdrop-blur lg:mx-0 lg:rounded-lg lg:border dark:border-slate-800 dark:bg-slate-900/90", children: group.letter })), _jsx("ul", { className: "grid gap-2 py-2 lg:grid-cols-2", children: group.items.map((item) => (_jsx("li", { children: _jsx(ItemRow, { item: item, libraryKind: libraryKind, serverId: server, online: online, onOpen: () => onOpen(item) }) }, `${item.kind}-${item.id}`))) })] }, `${group.letter}-${index}`))), _jsx(LoadMore, { onVisible: fetchNext, active: hasNext && !loadingNext }), loadingNext && _jsx("p", { className: "py-2 text-sm text-slate-500", children: "Loading more\u2026" })] }));
}
function childrenHref(server, library, libraryKind, item, show) {
    const query = `kind=${libraryKind}&of=${item.kind}&title=${encodeURIComponent(item.title)}${item.kind === "season" && show ? `&show=${encodeURIComponent(show)}` : ""}${item.kind === "season" && item.index !== undefined ? `&season=${item.index}` : ""}`;
    return `/insights/library/${encodeURIComponent(server)}/${encodeURIComponent(library)}/children/${encodeURIComponent(item.id)}?${query}`;
}
/// Opens a title: shows, seasons and collections list what's in them; movies and episodes
/// show Media details over the page.
function useOpener(server, library, libraryKind, show) {
    const navigate = useNavigate();
    const [details, setDetails] = useState(null);
    const open = (item) => {
        if (item.kind === "movie" || item.kind === "episode")
            setDetails(item.id);
        else
            navigate(childrenHref(server, library, libraryKind, item, show));
    };
    const dialog = details ? _jsx(MediaDialog, { serverId: server, itemId: details, onClose: () => setDetails(null) }) : null;
    return { open, dialog };
}
// MARK: Titles
/// Insights > Library > a library > Library: every movie or show, A to Z, with filters.
export function LibraryTitlesPage() {
    const { server, library, kind, card, serverName } = useLibraryParams();
    const [params, setParams] = useSearchParams();
    const filter = params.get("filter") && params.get("value") ? { key: params.get("filter"), value: params.get("value") } : undefined;
    const filterLabel = params.get("label") ?? undefined;
    const [choosing, setChoosing] = useState(false);
    const queryClient = useQueryClient();
    const key = ["browse", server, library, kind, filter?.key ?? "", filter?.value ?? ""];
    const query = useInfiniteQuery({
        queryKey: key,
        queryFn: ({ pageParam }) => api.browse(server, library, kind, filter, pageParam).then((r) => r.page),
        initialPageParam: undefined,
        getNextPageParam: (last) => last.next,
        staleTime: 5 * 60_000,
    });
    const { open, dialog } = useOpener(server, library, kind);
    const total = query.data?.pages[0]?.total;
    const noun = kind === "show" ? ["show", "shows"] : kind === "movie" ? ["movie", "movies"] : ["title", "titles"];
    const setFilter = (next) => {
        setParams((current) => {
            const updated = new URLSearchParams(current);
            for (const name of ["filter", "value", "label"])
                updated.delete(name);
            if (next) {
                updated.set("filter", next.key);
                updated.set("value", next.value);
                updated.set("label", next.label);
            }
            return updated;
        }, { replace: true });
        setChoosing(false);
    };
    return (_jsxs("div", { className: "space-y-3", children: [_jsx(Header, { title: card?.name ?? "Library", subtitle: [serverName, total !== undefined ? plural(total, noun[0], noun[1]) : undefined, filterLabel].filter(Boolean).join(" · "), action: _jsxs("div", { className: "flex shrink-0 items-center rounded-full border border-slate-300 dark:border-slate-700", children: [_jsx("button", { onClick: () => setChoosing(true), className: `${iconButton} rounded-full ${filter ? "text-sky-600 dark:text-sky-400" : ""}`, "aria-label": "Filter", title: "Filter", children: _jsx(Filter, { className: "size-5", "aria-hidden": "true" }) }), _jsx("button", { onClick: () => queryClient.resetQueries({ queryKey: key }), className: `${iconButton} rounded-full`, "aria-label": "Refresh", title: "Refresh", children: _jsx(RefreshCw, { className: `size-5 ${query.isFetching ? "animate-spin" : ""}`, "aria-hidden": "true" }) })] }) }), filter && (_jsxs("p", { className: "flex flex-wrap items-center gap-2 text-sm", children: [_jsx("span", { className: "rounded-full bg-sky-100 px-3 py-1 font-medium text-sky-900 dark:bg-sky-500/15 dark:text-sky-200", children: filterLabel ?? filter.value }), _jsx("button", { onClick: () => setFilter(), className: "min-h-11 font-medium text-sky-700 dark:text-sky-300", children: "Clear filter" })] })), _jsx(ErrorText, { error: query.error }), query.isPending && _jsxs("p", { className: "text-sm text-slate-500", children: ["Reading ", serverName ?? "the server", "\u2026"] }), query.data && query.data.pages[0].items.length === 0 && _jsx("p", { className: "text-sm text-slate-500", children: filter ? "Nothing matches this filter." : "This library is empty." }), query.data && (_jsx(ItemList, { pages: query.data.pages, letters: true, libraryKind: kind, onOpen: open, fetchNext: () => query.fetchNextPage(), hasNext: query.hasNextPage, loadingNext: query.isFetchingNextPage })), choosing && _jsx(FilterSheet, { server: server, library: library, kind: kind, current: filter, onClose: () => setChoosing(false), onChoose: setFilter }), dialog] }));
}
/// The library's filters, then a filter's values. Boolean filters (such as HDR) apply at once.
function FilterSheet({ server, library, kind, current, onClose, onChoose }) {
    const [picked, setPicked] = useState(null);
    const [search, setSearch] = useState("");
    const filters = useQuery({ queryKey: ["browse-filters", server, library, kind], queryFn: () => api.browseFilters(server, library, kind), staleTime: 10 * 60_000 });
    const values = useQuery({
        queryKey: ["browse-filter-values", server, library, kind, picked?.key],
        queryFn: () => api.browseFilterValues(server, library, kind, picked.key),
        enabled: picked !== null,
        staleTime: 10 * 60_000,
    });
    const row = "flex min-h-12 w-full items-center gap-3 px-4 text-left text-base hover:bg-slate-50 dark:hover:bg-slate-800/60";
    const shown = (values.data?.values ?? []).filter((v) => v.title.toLowerCase().includes(search.trim().toLowerCase()));
    return (_jsxs(Sheet, { title: picked ? picked.title : "Filters", onClose: onClose, onBack: picked ? () => { setPicked(null); setSearch(""); } : undefined, scrollKey: picked?.key ?? "filters", children: [!picked && (_jsxs(_Fragment, { children: [_jsx(ErrorText, { error: filters.error }), filters.isPending && _jsx("p", { className: "px-4 py-3 text-sm text-slate-500", children: "Reading filters\u2026" }), _jsxs("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: [_jsx("li", { children: _jsxs("button", { className: row, onClick: () => onChoose(), children: [_jsx("span", { className: "flex-1", children: "No filters" }), !current && _jsx(Check, { className: "size-5 text-sky-600 dark:text-sky-400", "aria-label": "Selected" })] }) }), (filters.data?.filters ?? []).map((filter) => (_jsx("li", { children: _jsxs("button", { className: row, onClick: () => (filter.kind === "boolean" ? onChoose({ key: filter.key, value: "1", label: filter.title }) : setPicked(filter)), children: [_jsx("span", { className: "flex-1", children: filter.title }), current?.key === filter.key && _jsx(Check, { className: "size-5 text-sky-600 dark:text-sky-400", "aria-label": "In use" }), filter.kind === "list" && _jsx(ChevronRight, { className: "size-5 text-slate-400", "aria-hidden": "true" })] }) }, filter.key)))] })] })), picked && (_jsxs(_Fragment, { children: [_jsxs("label", { className: "relative mx-4 my-2 block", children: [_jsxs("span", { className: "sr-only", children: ["Search ", picked.title] }), _jsx(Search, { className: "pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400", "aria-hidden": "true" }), _jsx("input", { type: "search", value: search, onChange: (event) => setSearch(event.target.value), placeholder: `Search ${picked.title.toLowerCase()}`, className: "min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-base dark:border-slate-700 dark:bg-slate-950" })] }), _jsx(ErrorText, { error: values.error }), values.isPending && _jsxs("p", { className: "px-4 py-3 text-sm text-slate-500", children: ["Reading ", picked.title.toLowerCase(), "\u2026"] }), values.data && shown.length === 0 && _jsx("p", { className: "px-4 py-3 text-sm text-slate-500", children: "Nothing to choose." }), _jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: shown.slice(0, 500).map((value) => (_jsx("li", { children: _jsxs("button", { className: row, onClick: () => onChoose({ key: picked.key, value: value.value, label: `${picked.title}: ${value.title}` }), children: [_jsx("span", { className: "flex-1", children: value.title }), current?.key === picked.key && current.value === value.value && _jsx(Check, { className: "size-5 text-sky-600 dark:text-sky-400", "aria-label": "Selected" })] }) }, value.value))) }), shown.length > 500 && _jsxs("p", { className: "px-4 py-3 text-sm text-slate-500", children: ["Showing 500 of ", shown.length.toLocaleString(), ". Search to narrow it down."] })] }))] }));
}
// MARK: Collections and children
/// Insights > Library > a library > Collections.
export function LibraryCollectionsPage() {
    const { server, library, kind, card, serverName } = useLibraryParams();
    const query = useInfiniteQuery({
        queryKey: ["browse-collections", server, library],
        queryFn: ({ pageParam }) => api.browseCollections(server, library, pageParam).then((r) => r.page),
        initialPageParam: undefined,
        getNextPageParam: (last) => last.next,
        staleTime: 5 * 60_000,
    });
    const { open, dialog } = useOpener(server, library, kind);
    const count = query.data?.pages.reduce((sum, page) => sum + page.items.length, 0);
    return (_jsxs("div", { className: "space-y-3", children: [_jsx(Header, { title: `${card?.name ?? "Library"} collections`, subtitle: [serverName, query.hasNextPage ? undefined : count !== undefined ? plural(count, "collection", "collections") : undefined].filter(Boolean).join(" · ") }), _jsx(ErrorText, { error: query.error }), query.isPending && _jsxs("p", { className: "text-sm text-slate-500", children: ["Reading ", serverName ?? "the server", "\u2026"] }), query.data && count === 0 && _jsx("p", { className: "text-sm text-slate-500", children: "No collections in this library." }), query.data && (_jsx(ItemList, { pages: query.data.pages, letters: false, libraryKind: kind, onOpen: open, fetchNext: () => query.fetchNextPage(), hasNext: query.hasNextPage, loadingNext: query.isFetchingNextPage })), dialog] }));
}
/// What's in a collection, a show's seasons, or a season's episodes.
export function LibraryChildrenPage() {
    const { server, library, kind, serverName, serverKind } = useLibraryParams();
    const { id = "" } = useParams();
    const [params] = useSearchParams();
    const of = (["collection", "show", "season"].includes(params.get("of") ?? "") ? params.get("of") : "collection");
    const title = params.get("title") ?? "";
    const query = useInfiniteQuery({
        queryKey: ["browse-children", server, library, of, id],
        queryFn: ({ pageParam }) => api.browseChildren(server, library, id, of, pageParam).then((r) => r.page),
        initialPageParam: undefined,
        getNextPageParam: (last) => last.next,
        staleTime: 5 * 60_000,
    });
    const { open, dialog } = useOpener(server, library, kind, of === "show" ? title : undefined);
    const items = query.data?.pages.flatMap((page) => page.items) ?? [];
    const show = params.get("show") ?? undefined;
    const seasonNumber = params.get("season") ? Number(params.get("season")) : undefined;
    const what = of === "show" ? ["season", "seasons"] : of === "season" ? ["episode", "episodes"] : kind === "show" ? ["show", "shows"] : kind === "movie" ? ["movie", "movies"] : ["title", "titles"];
    return (_jsxs("div", { className: "space-y-3", children: [_jsx(Header, { title: title || "Library", subtitle: [of === "season" ? show : undefined, serverName, query.hasNextPage ? undefined : query.data ? plural(items.length, what[0], what[1]) : undefined].filter(Boolean).join(" · "), action: (of === "show" || of === "season") && _jsx(TitleListActions, { serverId: server, itemId: id, heart: of === "show", className: "-mr-2" }) }), (of === "show" || of === "season") && canRate(serverKind, of) && (_jsxs("div", { className: "flex flex-wrap items-center gap-x-3", children: [_jsx("span", { className: "text-sm font-medium text-slate-600 dark:text-slate-400", children: of === "show" ? "Your rating of the show" : "Your rating of this season" }), _jsx(TitleRating, { serverId: server, itemId: id, context: of === "show" ? { kind: "show", title } : { kind: "season", title, showTitle: show, season: Number.isFinite(seasonNumber) ? seasonNumber : undefined }, label: of === "show" ? `Your rating of ${title}` : `Your rating of ${[show, title].filter(Boolean).join(", ")}` })] })), _jsx(ErrorText, { error: query.error }), query.isPending && _jsxs("p", { className: "text-sm text-slate-500", children: ["Reading ", serverName ?? "the server", "\u2026"] }), query.data && items.length === 0 && _jsx("p", { className: "text-sm text-slate-500", children: "Nothing here." }), query.data && (_jsx(ItemList, { pages: query.data.pages, letters: false, libraryKind: kind, onOpen: open, fetchNext: () => query.fetchNextPage(), hasNext: query.hasNextPage, loadingNext: query.isFetchingNextPage })), dialog] }));
}
// MARK: Statistics
const resolutionOrder = ["4K", "2K", "1080p", "720p", "576p", "480p", "SD"];
const resolutionColors = ["#f0a050", "#e85a7d", "#4aa8e0", "#4fd1a5", "#b086d8", "#e3c84a", "#8b97a8"];
/// Insights > Library > a library > Statistics: how many titles are in each resolution. It
/// comes from Stark's daily count of the library, so it asks the server nothing.
export function LibraryStatsPage() {
    const { server, card, libraries, serverName } = useLibraryParams();
    const episodes = card?.kind === "show";
    const entries = Object.entries(card?.resolutions ?? {}).sort(([a, x], [b, y]) => (resolutionOrder.indexOf(a) + 1 || 99) - (resolutionOrder.indexOf(b) + 1 || 99) || y - x);
    const total = entries.reduce((sum, [, count]) => sum + count, 0);
    const sorted = [...entries].sort(([, x], [, y]) => y - x);
    return (_jsxs("div", { className: "space-y-4", children: [_jsx(Header, { title: `Statistics: ${card?.name ?? "Library"}`, subtitle: serverName }), _jsx(ErrorText, { error: libraries.error }), libraries.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Loading\u2026" }), libraries.data && !card && _jsx("p", { className: "text-sm text-slate-500", children: "That library isn't on this server any more." }), card && total === 0 && (_jsxs("p", { className: "text-sm text-slate-500", children: [libraries.data?.counting
                        ? "Stark is counting this library now. The chart appears when it's done."
                        : "Stark hasn't counted resolutions for this library yet. They're worked out with the daily count from 4 AM, or press the refresh button at the top of ", !libraries.data?.counting && _jsx(Link, { to: "/insights?tab=library", className: "font-medium text-sky-700 dark:text-sky-300", children: "Insights, Library" }), !libraries.data?.counting && "."] })), card && total > 0 && (_jsxs("div", { className: "mx-auto max-w-xl rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900", children: [_jsx(Donut, { entries: sorted.map(([label, count]) => ({ label, count, color: colorFor(label, entries) })), total: total, noun: episodes ? "episodes" : card.kind === "movie" ? "movies" : "titles" }), _jsx("ul", { className: "mt-4 flex flex-wrap justify-center gap-x-4 gap-y-1 text-sm", children: sorted.map(([label, count]) => (_jsxs("li", { className: "inline-flex items-center gap-1.5", children: [_jsx("span", { className: "inline-block h-1.5 w-3 rounded-full", style: { background: colorFor(label, entries) }, "aria-hidden": "true" }), label, " ", _jsxs("span", { className: "tabular-nums text-slate-500", children: ["(", percent(count, total), ", ", count.toLocaleString(), ")"] })] }, label))) }), _jsxs("p", { className: "mt-3 text-center text-xs text-slate-500", children: [episodes ? "Each episode" : "Each movie", " counts once, by its first file.", libraries.data?.countedAt && ` Counted ${new Date(libraries.data.countedAt).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}.`] })] })), card && (_jsx("p", { className: "text-center text-sm", children: _jsxs(Link, { to: libraryHref(server, card), className: "font-medium text-sky-700 dark:text-sky-300", children: ["Browse ", card.name] }) }))] }));
}
function colorFor(label, entries) {
    const index = resolutionOrder.indexOf(label);
    if (index >= 0)
        return resolutionColors[index];
    return resolutionColors[(entries.findIndex(([l]) => l === label) % resolutionColors.length) || 0];
}
function percent(count, total) {
    const value = (count / total) * 100;
    return `${value >= 1 || value === 0 ? Math.round(value) : value.toFixed(1)}%`;
}
/// A ring with one arc per resolution, the count on each big enough arc.
function Donut({ entries, total, noun }) {
    const size = 280;
    const radius = 104; // outer edge 136 of 140, so the stroke is never clipped
    const width = 64;
    const center = size / 2;
    let angle = -Math.PI / 2;
    const arcs = entries.map((entry) => {
        const sweep = (entry.count / total) * Math.PI * 2;
        const start = angle;
        angle += sweep;
        return { ...entry, start, end: angle, sweep };
    });
    const point = (a, r) => [center + r * Math.cos(a), center + r * Math.sin(a)];
    return (_jsxs("svg", { viewBox: `0 0 ${size} ${size}`, className: "mx-auto block w-full max-w-xs", role: "img", "aria-label": entries.map((e) => `${e.label} ${e.count}`).join(", "), children: [arcs.map((arc) => {
                if (arc.sweep >= Math.PI * 2 - 0.0001) {
                    return _jsx("circle", { cx: center, cy: center, r: radius, fill: "none", stroke: arc.color, strokeWidth: width }, arc.label);
                }
                const [x1, y1] = point(arc.start, radius);
                const [x2, y2] = point(arc.end, radius);
                return (_jsx("path", { d: `M ${x1} ${y1} A ${radius} ${radius} 0 ${arc.sweep > Math.PI ? 1 : 0} 1 ${x2} ${y2}`, fill: "none", stroke: arc.color, strokeWidth: width, className: "stroke-linecap-butt" }, arc.label));
            }), arcs
                .filter((arc) => arc.sweep > 0.35)
                .map((arc) => {
                const [x, y] = point(arc.start + arc.sweep / 2, radius);
                return (_jsx("text", { x: x, y: y, textAnchor: "middle", dominantBaseline: "central", className: "fill-slate-950 text-[13px] font-medium tabular-nums", children: arc.count.toLocaleString() }, `${arc.label}-n`));
            }), _jsx("text", { x: center, y: center - 10, textAnchor: "middle", className: "fill-slate-500 text-[12px]", children: "# of" }), _jsx("text", { x: center, y: center + 14, textAnchor: "middle", className: "fill-slate-900 text-[22px] font-semibold dark:fill-white", children: noun })] }));
}
