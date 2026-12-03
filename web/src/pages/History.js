import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useInfiniteQuery, useQuery } from "@tanstack/react-query";
import { Info, ListFilter, Search, X } from "lucide-react";
import { api } from "../lib/api";
import { useCan, useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Button, Card, ErrorText, PageTitle } from "../components/Form";
import { MediaDetailsView, PersonView } from "../components/MediaPanels";
import { KindMark } from "../components/ServerBits";
import { MenuButton, MenuChoice, MenuHeading, Sheet, iconButton } from "../components/Sheet";
import { EpisodeRatings, TitleRating, canRate } from "../components/StarRating";
import { TitleListActions } from "../components/TitleLists";
import { DecisionBadge, Poster, duration, linkClass, personHref } from "./WatchStats";
// History: every play Stark has recorded, newest first. Reads Stark's own history, never a server.
const whoOptions = [
    { value: "everyone", label: "Everyone" },
    { value: "others", label: "Others" },
    { value: "me", label: "Me" },
];
export function HistoryPage() {
    const [params, setParams] = useSearchParams();
    const who = (whoOptions.some((o) => o.value === params.get("who")) ? params.get("who") : "everyone");
    const server = useServerChoice(useServers().data?.servers);
    // One person's plays, from "User history" on a Now Playing card.
    const personParam = Number(params.get("person"));
    const person = Number.isInteger(personParam) && personParam > 0 ? personParam : undefined;
    const personName = params.get("name") ?? undefined;
    const [search, setSearch] = useState("");
    const [query, setQuery] = useState("");
    const [open, setOpen] = useState(null);
    const servers = useServers();
    const list = servers.data?.servers ?? [];
    const byID = new Map(list.map((s) => [s.id, s]));
    useEffect(() => {
        const timer = setTimeout(() => setQuery(search.trim()), 300);
        return () => clearTimeout(timer);
    }, [search]);
    const set = (key, value, fallback) => setParams((current) => {
        const next = new URLSearchParams(current);
        if (value === fallback)
            next.delete(key);
        else
            next.set(key, value);
        return next;
    }, { replace: true });
    const history = useInfiniteQuery({
        queryKey: ["history", who, server, query, person],
        queryFn: ({ pageParam }) => api.history(who, server, pageParam, query || undefined, person),
        initialPageParam: undefined,
        getNextPageParam: (last) => last.next,
    });
    const plays = history.data?.pages.flatMap((page) => page.plays) ?? [];
    // Load the next page as the end of the list scrolls into view.
    const sentinel = useRef(null);
    useEffect(() => {
        const element = sentinel.current;
        if (!element || !history.hasNextPage)
            return;
        const observer = new IntersectionObserver((entries) => {
            if (entries.some((entry) => entry.isIntersecting) && !history.isFetchingNextPage)
                history.fetchNextPage();
        }, { rootMargin: "400px" });
        observer.observe(element);
        return () => observer.disconnect();
    }, [history.hasNextPage, history.isFetchingNextPage, history.fetchNextPage, plays.length]);
    // Someone who isn't an admin sees only their own plays unless an admin opened Everyone's history.
    const admin = useCan("admin");
    const everyone = useCan("everyone_history");
    const filtered = everyone && who !== "everyone";
    const filterLabel = whoOptions.find((o) => o.value === who)?.label ?? "Everyone";
    return (_jsxs("div", { className: "space-y-4", children: [_jsx(PageTitle, { action: _jsxs("div", { className: "flex items-center gap-2", children: [_jsx(ServerPicker, { allowAll: true }), everyone && _jsx(MenuButton, { label: `Filter history: ${filterLabel}`, icon: _jsx(ListFilter, { className: "size-5", "aria-hidden": "true" }), badge: filtered, children: (close) => (_jsxs("div", { role: "menu", "aria-label": "Filter history", children: [_jsx(MenuHeading, { children: "Show plays by" }), whoOptions.map((option) => (_jsx(MenuChoice, { selected: who === option.value, onSelect: () => { set("who", option.value, "everyone"); close(); }, children: option.label }, option.value)))] })) })] }), children: "History" }), _jsxs("div", { className: "-mt-3 flex flex-wrap items-center gap-2", children: [_jsxs("label", { className: "relative min-w-0 flex-1 sm:max-w-sm", children: [_jsx("span", { className: "sr-only", children: "Search history" }), _jsx(Search, { className: "pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400", "aria-hidden": "true" }), _jsx("input", { type: "search", value: search, onChange: (event) => setSearch(event.target.value), placeholder: "Search titles or people", className: "block min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950" })] }), person !== undefined && (_jsxs("button", { type: "button", onClick: () => setParams((current) => { const next = new URLSearchParams(current); next.delete("person"); next.delete("name"); return next; }, { replace: true }), className: "inline-flex min-h-8 items-center gap-1.5 rounded-full bg-sky-50 px-3 text-xs font-medium text-sky-800 dark:bg-sky-500/15 dark:text-sky-200", "aria-label": `Showing plays by ${personName ?? "one person"}. Show everyone's plays`, children: [personName ?? "One person", " ", _jsx(X, { className: "size-3.5", "aria-hidden": "true" })] })), filtered && _jsx("span", { className: "rounded-full bg-sky-50 px-3 py-1 text-xs font-medium text-sky-800 dark:bg-sky-500/15 dark:text-sky-200", children: filterLabel })] }), filtered && admin && (_jsx("p", { className: "text-xs text-slate-500", children: "Me is the owner account on each server, together with any accounts linked to it under Users, Link accounts." })), !everyone && _jsx("p", { className: "text-xs text-slate-500", children: "Your own plays." }), _jsx(ErrorText, { error: history.error }), history.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Loading history\u2026" }), history.isSuccess && plays.length === 0 && (_jsx(Card, { children: _jsx("p", { className: "text-sm text-slate-500", children: query ? "Nothing matches that search." : "No plays yet. Stark records every play from now on, and imports what Plex and Silo already have." }) })), plays.length > 0 && _jsx(HistoryList, { plays: plays, servers: byID, onOpen: setOpen }), _jsx("div", { ref: sentinel }), history.hasNextPage && (_jsx("div", { className: "flex justify-center", children: _jsx(Button, { variant: "secondary", onClick: () => history.fetchNextPage(), disabled: history.isFetchingNextPage, children: history.isFetchingNextPage ? "Loading…" : "Load more" }) })), open && _jsx(HistoryDialog, { play: open, servers: byID, onClose: () => setOpen(null) })] }));
}
function dayLabel(ms) {
    const date = new Date(ms);
    const today = new Date();
    const start = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
    const days = Math.round((start(today) - start(date)) / 86_400_000);
    if (days === 0)
        return "Today";
    if (days === 1)
        return "Yesterday";
    return date.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long", year: date.getFullYear() === today.getFullYear() ? undefined : "numeric" });
}
const timeFormat = (ms) => new Date(ms).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
function HistoryList({ plays, servers, onOpen }) {
    const groups = [];
    for (const play of plays) {
        const label = dayLabel(play.startedAt);
        if (groups.at(-1)?.label === label)
            groups.at(-1).plays.push(play);
        else
            groups.push({ label, plays: [play] });
    }
    return (_jsx("div", { className: "space-y-4", children: groups.map((group) => (_jsxs("section", { "aria-label": group.label, children: [_jsx("h2", { className: "mb-1 text-sm font-semibold text-slate-600 dark:text-slate-400", children: group.label }), _jsx("ul", { className: "divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900", children: group.plays.map((play) => {
                        const server = servers.get(play.serverID);
                        return (_jsxs("li", { className: "flex items-center hover:bg-slate-50 dark:hover:bg-slate-800/60", children: [_jsxs("button", { onClick: () => onOpen(play), className: "flex min-w-0 flex-1 items-center gap-3 py-2.5 pl-3 pr-1 text-left", children: [_jsx("span", { className: "w-11 shrink-0", children: _jsx(Poster, { src: play.poster, title: play.title }) }), _jsxs("span", { className: "min-w-0 flex-1 text-sm", children: [_jsx("span", { className: "block truncate font-semibold", children: play.title }), play.subtitle && _jsx("span", { className: "block truncate", children: play.subtitle }), _jsxs("span", { className: "flex min-w-0 items-center gap-1.5 text-xs text-slate-500", children: [server && _jsx(KindMark, { kind: server.kind, className: "size-4!" }), _jsx("span", { className: "truncate", children: [play.user, play.player, timeFormat(play.startedAt)].filter(Boolean).join(" · ") })] })] }), _jsxs("span", { className: "flex shrink-0 flex-col items-end gap-1", children: [_jsx("span", { className: "rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-semibold tabular-nums text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: play.active ? "Watching" : play.percent !== undefined ? `${play.percent}%` : "Played" }), _jsx(DecisionBadge, { decision: play.decision })] })] }), play.itemID && server ? (_jsx(TitleListActions, { serverId: server.id, itemId: play.itemID, online: server.health !== "offline", className: "pr-1", size: "size-4" })) : null] }, play.id));
                    }) })] }, group.label))) }));
}
/// History Details, with "i" for the title's Media details.
export function HistoryDialog({ play, servers, onClose }) {
    const [stack, setStack] = useState([{ kind: "history" }]);
    const view = stack[stack.length - 1];
    const detail = useQuery({ queryKey: ["history", "detail", play.id], queryFn: () => api.historyDetail(play.id) });
    const push = (next) => setStack((current) => [...current, next]);
    const itemID = detail.data?.itemID;
    const server = servers.get(play.serverID);
    const canOpenMedia = Boolean(itemID && server && server.health !== "offline");
    const title = view.kind === "history" ? "History details" : view.kind === "media" ? "Media details" : "Appears in";
    return (_jsxs(Sheet, { title: title, onClose: onClose, onBack: stack.length > 1 ? () => setStack((current) => current.slice(0, -1)) : undefined, scrollKey: stack.length, action: view.kind === "history" ? (_jsx("button", { onClick: () => itemID && push({ kind: "media", itemId: itemID }), disabled: !canOpenMedia, className: `${iconButton} disabled:opacity-40`, "aria-label": "Media details", title: canOpenMedia ? "Media details" : `Media details need ${server?.name ?? "the server"} online`, children: _jsx(Info, { className: "size-5", "aria-hidden": "true" }) })) : undefined, children: [view.kind === "history" && (_jsxs("div", { className: "space-y-4 p-4", children: [_jsxs("div", { className: "flex gap-4", children: [_jsx("span", { className: "w-20 shrink-0", children: _jsx(Poster, { src: play.poster, title: play.title }) }), _jsxs("div", { className: "min-w-0 flex-1 space-y-1", children: [_jsx("p", { className: "text-lg font-semibold leading-tight", children: play.title }), play.subtitle && _jsx("p", { className: "text-sm", children: play.subtitle }), itemID && server && detail.data?.mediaType === "movie" && _jsx(TitleRating, { serverId: server.id, itemId: itemID, size: "size-5" }), itemID && server && detail.data?.mediaType === "episode" && _jsx(HistoryEpisodeRatings, { serverId: server.id, serverKind: server.kind, itemId: itemID, online: server.health !== "offline" }), detail.data && (_jsxs("p", { className: "text-sm text-slate-500", children: [detail.data.plays.length === 1 ? "Played once" : `Played ${detail.data.plays.length} times`, ` by ${new Set(detail.data.plays.map((p) => p.personID ?? p.user)).size === 1 ? "1 person" : `${new Set(detail.data.plays.map((p) => p.personID ?? p.user)).size} people`}`] }))] }), itemID && server && _jsx(TitleListActions, { serverId: server.id, itemId: itemID, online: server.health !== "offline", className: "-mr-2 -mt-1.5 self-start" })] }), _jsx(ErrorText, { error: detail.error }), detail.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Loading plays\u2026" }), detail.data && (_jsx("ul", { className: "space-y-3", children: detail.data.plays.map((entry) => (_jsx(PlayCard, { play: entry, server: servers.get(entry.serverID), highlighted: entry.id === play.id, onNavigate: onClose }, entry.id))) }))] })), view.kind === "media" && server && _jsx(MediaDetailsView, { serverId: server.id, itemId: view.itemId, onPerson: (member) => push({ kind: "person", member }) }), view.kind === "person" && server && _jsx(PersonView, { serverId: server.id, member: view.member, onItem: (id) => push({ kind: "media", itemId: id }) })] }));
}
/// An episode's stars, with its season's and show's once Stark knows them (asked of the server
/// once per episode, then remembered).
function HistoryEpisodeRatings({ serverId, serverKind, itemId, online }) {
    const parents = useQuery({
        queryKey: ["rating-parents", serverId, itemId],
        queryFn: () => api.ratingParents(serverId, itemId).then((r) => r.parents),
        enabled: online,
        staleTime: Infinity,
        retry: false,
    });
    if (!parents.data?.length)
        return canRate(serverKind, "episode") ? _jsx(TitleRating, { serverId: serverId, itemId: itemId, size: "size-5" }) : null;
    return _jsx(EpisodeRatings, { serverId: serverId, serverKind: serverKind, itemId: itemId, parents: parents.data });
}
const locationLabel = { lan: "On your network", wan: "Outside your network" };
function PlayCard({ play, server, highlighted, onNavigate }) {
    const when = new Date(play.startedAt).toLocaleString([], { weekday: "short", day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
    const device = [play.device, play.product && play.product !== play.device ? play.product : undefined, play.platform && play.platform !== play.product ? play.platform : undefined]
        .filter(Boolean)
        .join(" · ");
    const resolution = play.sourceResolution
        ? play.outputResolution && play.outputResolution !== play.sourceResolution ? `${play.sourceResolution} → ${play.outputResolution}` : play.sourceResolution
        : undefined;
    return (_jsxs("li", { className: `rounded-xl border p-3 text-sm ${highlighted ? "border-sky-300 bg-sky-50/60 dark:border-sky-500/40 dark:bg-sky-500/10" : "border-slate-200 dark:border-slate-800"}`, children: [_jsxs("div", { className: "flex items-start justify-between gap-2", children: [_jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "font-semibold", children: play.personID !== undefined ? (_jsx(Link, { to: personHref(play.personID, "month", "all"), onClick: onNavigate, className: linkClass, children: play.user })) : (play.user) }), _jsx("p", { className: "text-slate-600 dark:text-slate-400", children: when })] }), _jsx("span", { className: "shrink-0 rounded-full bg-slate-100 px-2 py-0.5 text-xs font-semibold tabular-nums text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: play.active ? "Watching now" : play.percent !== undefined ? `${play.percent}% complete` : "Played" })] }), _jsxs("dl", { className: "mt-2 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]", children: [_jsx("dt", { className: "text-slate-500", children: "Watched" }), _jsxs("dd", { children: [play.watchSeconds !== undefined ? duration(play.watchSeconds) : "Not recorded", play.endedAt ? `, until ${timeFormat(play.endedAt)}` : ""] }), device && (_jsxs(_Fragment, { children: [_jsx("dt", { className: "text-slate-500", children: "Device" }), _jsx("dd", { className: "min-w-0 break-words", children: device })] })), play.decision && (_jsxs(_Fragment, { children: [_jsx("dt", { className: "text-slate-500", children: "Stream" }), _jsxs("dd", { className: "flex flex-wrap items-center gap-1.5", children: [_jsx(DecisionBadge, { decision: play.decision }), resolution && _jsx("span", { children: resolution }), play.reasons.length > 0 && _jsxs("span", { className: "text-slate-500", children: ["(", play.reasons.join(", "), ")"] })] })] })), play.location && (_jsxs(_Fragment, { children: [_jsx("dt", { className: "text-slate-500", children: "Where" }), _jsx("dd", { children: locationLabel[play.location] })] })), _jsx("dt", { className: "text-slate-500", children: "Server" }), _jsxs("dd", { className: "flex items-center gap-1.5", children: [server && _jsx(KindMark, { kind: server.kind, className: "size-4!" }), server?.name ?? "Removed server"] })] }), play.imported && _jsx("p", { className: "mt-2 text-xs text-slate-500", children: "Imported from Plex's own history, which keeps only who watched it and when." })] }));
}
