import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowUpDown, CalendarRange, Eye, EyeOff, Film, Search, Tv, UserCog, Link2 } from "lucide-react";
import { api } from "../lib/api";
import { useCan, useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Card, ErrorText, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { MenuButton, MenuChoice, MenuHeading, iconButton } from "../components/Sheet";
import { duration, personHref } from "./WatchStats";
import { PersonAvatar } from "../components/PersonAvatar";
import { useChoice, useFlag } from "../lib/preferences";
// Users: everyone on the servers with their Movies and TV watch time. Reads Stark's own history.
export const usersPeriods = [
    { value: "day", label: "Last 24 hours" },
    { value: "week", label: "Last 7 days" },
    { value: "month", label: "Last 30 days" },
    { value: "quarter", label: "Last 90 days" },
    { value: "year", label: "Last year" },
    { value: "all", label: "All time" },
];
const userSorts = [
    { value: "time", label: "Most watch time" },
    { value: "plays", label: "Most plays" },
    { value: "recent", label: "Last watched" },
    { value: "name", label: "Alphabetical" },
];
/// Orders users. Ties fall back to the name, so the order never jumps between visits.
export function sortUsers(users, sort) {
    const byName = (a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: "base" });
    const compare = {
        time: (a, b) => b.movieSeconds + b.tvSeconds - (a.movieSeconds + a.tvSeconds) || b.plays - a.plays || byName(a, b),
        plays: (a, b) => b.moviePlays + b.tvPlays - (a.moviePlays + a.tvPlays) || byName(a, b),
        recent: (a, b) => (b.lastPlayed ?? -1) - (a.lastPlayed ?? -1) || byName(a, b),
        name: byName,
    };
    return [...users].sort(compare[sort]);
}
export function UsersPage() {
    const [params, setParams] = useSearchParams();
    const period = (usersPeriods.some((p) => p.value === params.get("period")) ? params.get("period") : "month");
    const server = useServerChoice(useServers().data?.servers);
    const canManage = useCan("user_management");
    const [search, setSearch] = useState("");
    const servers = useServers();
    const list = servers.data?.servers ?? [];
    const byID = new Map(list.map((s) => [s.id, s]));
    const query = useQuery({ queryKey: ["users", period, server], queryFn: () => api.users(period, server) });
    const [showHidden, setShowHidden] = useFlag("stark.users.showHidden", false);
    const [sort, setSort] = useChoice("stark.users.sort", userSorts.map((o) => o.value), "time");
    const queryClient = useQueryClient();
    const hide = useMutation({
        mutationFn: ({ id, hidden }) => api.setPersonHidden(id, hidden),
        onSettled: () => queryClient.invalidateQueries({ queryKey: ["users"] }),
    });
    const set = (key, value, fallback) => setParams((current) => {
        const next = new URLSearchParams(current);
        if (value === fallback)
            next.delete(key);
        else
            next.set(key, value);
        return next;
    }, { replace: true });
    const needle = search.trim().toLowerCase();
    const all = query.data?.users ?? [];
    const hiddenCount = all.filter((user) => user.hidden).length;
    const listed = all.filter((user) => showHidden || !user.hidden);
    const totalPlays = listed.reduce((sum, user) => sum + user.plays, 0);
    const totalSeconds = listed.reduce((sum, user) => sum + user.movieSeconds + user.tvSeconds, 0);
    const users = sortUsers(listed.filter((user) => !needle || user.name.toLowerCase().includes(needle) || user.accounts.some((account) => account.name?.toLowerCase().includes(needle))), sort);
    const sortLabel = userSorts.find((o) => o.value === sort).label;
    const periodLabel = usersPeriods.find((p) => p.value === period).label;
    return (_jsxs("div", { className: "space-y-4", children: [_jsx(PageTitle, { action: _jsxs("div", { className: "flex items-center gap-2", children: [_jsx(ServerPicker, { allowAll: true }), _jsx(MenuButton, { label: `Period: ${periodLabel}`, icon: _jsx(CalendarRange, { className: "size-5", "aria-hidden": "true" }), badge: period !== "month", children: (close) => (_jsxs("div", { role: "menu", "aria-label": "Period", children: [_jsx(MenuHeading, { children: "Watched in" }), usersPeriods.map((option) => (_jsx(MenuChoice, { selected: period === option.value, onSelect: () => { set("period", option.value, "month"); close(); }, children: option.label }, option.value)))] })) }), _jsx(MenuButton, { label: `Sort: ${sortLabel}`, icon: _jsx(ArrowUpDown, { className: "size-5", "aria-hidden": "true" }), badge: sort !== "time", children: (close) => (_jsxs("div", { role: "menu", "aria-label": "Sort users", children: [_jsx(MenuHeading, { children: "Sort by" }), userSorts.map((option) => (_jsx(MenuChoice, { selected: sort === option.value, onSelect: () => { setSort(option.value); close(); }, children: option.label }, option.value)))] })) }), canManage && _jsxs(_Fragment, { children: [_jsx(Link, { to: "/users/link", className: `${iconButton} border border-slate-300 dark:border-slate-700`, "aria-label": "Link accounts", title: "Link a person's Plex and Silo accounts, and set aliases", children: _jsx(Link2, { className: "size-5", "aria-hidden": "true" }) }), _jsx(Link, { to: "/users/manage", className: `${iconButton} border border-slate-300 dark:border-slate-700`, "aria-label": "Manage users", title: "Manage users", children: _jsx(UserCog, { className: "size-5", "aria-hidden": "true" }) })] })] }), children: "Users" }), _jsxs("div", { className: "-mt-3 flex flex-wrap items-center gap-2", children: [_jsxs("label", { className: "relative min-w-full flex-1 sm:min-w-0 sm:max-w-sm", children: [_jsx("span", { className: "sr-only", children: "Search users" }), _jsx(Search, { className: "pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400", "aria-hidden": "true" }), _jsx("input", { type: "search", value: search, onChange: (event) => setSearch(event.target.value), placeholder: "Search users", className: "block min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950" })] }), _jsxs("span", { className: "rounded-full bg-slate-100 px-3 py-1 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: [periodLabel, server !== "all" ? ` · ${byID.get(server)?.name ?? server}` : "", " \u00B7 ", sortLabel] }), hiddenCount > 0 && (_jsxs("button", { type: "button", onClick: () => setShowHidden(!showHidden), "aria-pressed": showHidden, className: `inline-flex min-h-8 items-center gap-1.5 rounded-full border px-3 text-xs font-medium ${showHidden
                            ? "border-sky-300 bg-sky-50 text-sky-900 dark:border-sky-500/40 dark:bg-sky-500/15 dark:text-sky-200"
                            : "border-slate-300 text-slate-700 dark:border-slate-700 dark:text-slate-300"}`, children: [showHidden ? _jsx(Eye, { className: "size-3.5", "aria-hidden": "true" }) : _jsx(EyeOff, { className: "size-3.5", "aria-hidden": "true" }), showHidden ? `Showing ${hiddenCount} hidden` : `${hiddenCount} hidden`] }))] }), _jsx(ErrorText, { error: query.error ?? hide.error }), query.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Loading users\u2026" }), query.data && users.length === 0 && (_jsx(Card, { children: _jsx("p", { className: "text-sm text-slate-500", children: needle ? "No user matches that search." : hiddenCount > 0 ? "Everyone here is hidden. Tap the hidden count above to show them." : "No users yet. Stark lists everyone with an account on your servers." }) })), users.length > 0 && (_jsx("ul", { className: "grid gap-3 sm:grid-cols-2 xl:grid-cols-3", children: users.map((user) => _jsx(UserTile, { user: user, servers: byID, period: period, server: server, onHide: canManage ? (hidden) => hide.mutate({ id: user.id, hidden }) : undefined, busy: hide.isPending }, user.id)) })), query.data && (_jsxs("section", { "aria-label": "Summary", className: "rounded-xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-900", children: [_jsxs("dl", { className: "grid grid-cols-3 gap-2 text-center", children: [_jsx(Summary, { label: "Users", value: String(listed.length) }), _jsx(Summary, { label: "Total plays", value: totalPlays.toLocaleString() }), _jsx(Summary, { label: "Total duration", value: duration(totalSeconds) })] }), _jsxs("p", { className: "mt-3 text-center text-xs text-slate-500", children: ["Movies and TV, ", periodLabel.toLowerCase(), ".", hiddenCount > 0 && !showHidden && ` Leaves out ${hiddenCount === 1 ? "1 hidden person" : `${hiddenCount} hidden people`}.`, query.data.untimedPlays > 0 && ` ${query.data.untimedPlays.toLocaleString()} plays imported from Plex's own history have no watch time, so durations leave them out.`] })] }))] }));
}
function Summary({ label, value }) {
    return (_jsxs("div", { children: [_jsx("dt", { className: "text-xs text-slate-500", children: label }), _jsx("dd", { className: "text-xl font-semibold tabular-nums", children: value })] }));
}
function UserTile({ user, servers, period, server, onHide, busy }) {
    const kinds = [...new Set(user.accounts.map((a) => servers.get(a.serverID)).filter((s) => Boolean(s)).map((s) => s.id))]
        .map((id) => servers.get(id))
        .sort((a, b) => a.name.localeCompare(b.name));
    return (_jsxs("li", { className: "relative", children: [onHide && _jsx("button", { type: "button", onClick: () => onHide(!user.hidden), disabled: busy, "aria-label": user.hidden ? `Show ${user.name} in Users` : `Hide ${user.name} from Users`, title: user.hidden ? "Show in Users" : "Hide from Users. Their plays still count in statistics and History.", className: "absolute right-2 top-2 z-10 flex size-10 items-center justify-center rounded-lg text-slate-400 hover:bg-slate-100 hover:text-slate-700 disabled:opacity-50 dark:hover:bg-slate-800 dark:hover:text-slate-200", children: user.hidden ? _jsx(Eye, { className: "size-4", "aria-hidden": "true" }) : _jsx(EyeOff, { className: "size-4", "aria-hidden": "true" }) }), _jsxs(Link, { to: personHref(user.id, period, server), className: `block h-full rounded-xl border border-slate-200 bg-white p-4 shadow-sm hover:border-sky-300 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-sky-500/50 ${user.hidden ? "opacity-60" : ""}`, children: [_jsxs("div", { className: "flex items-center gap-3 pr-8", children: [_jsx(PersonAvatar, { personId: user.id, name: user.name, hasAvatar: user.hasAvatar ?? false }), _jsxs("div", { className: "min-w-0 flex-1", children: [_jsxs("p", { className: "truncate font-semibold", children: [user.name, user.alias && user.accountName && _jsx("span", { className: "ml-2 text-xs font-normal text-slate-500", children: user.accountName }), user.hidden && _jsx("span", { className: "ml-2 rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: "Hidden" }), user.isOwner && _jsx("span", { className: "ml-2 rounded-full bg-sky-100 px-2 py-0.5 text-[11px] font-medium text-sky-800 dark:bg-sky-500/15 dark:text-sky-200", children: "Me" })] }), _jsx("p", { className: "flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-slate-500", children: kinds.map((s) => (_jsxs("span", { className: "inline-flex items-center gap-1", children: [_jsx(KindMark, { kind: s.kind, className: "size-4!" }), s.name] }, s.id))) })] })] }), _jsxs("dl", { className: "mt-3 grid grid-cols-2 gap-2 text-sm", children: [_jsxs("div", { className: "rounded-lg bg-slate-50 px-3 py-2 dark:bg-slate-800/60", children: [_jsxs("dt", { className: "flex items-center gap-1.5 text-xs text-slate-500", children: [_jsx(Film, { className: "size-3.5 text-[var(--media-movies)]", "aria-hidden": "true" }), " Movies"] }), _jsx("dd", { className: "font-semibold tabular-nums", children: duration(user.movieSeconds) }), _jsx("dd", { className: "text-xs text-slate-500", children: user.moviePlays === 1 ? "1 play" : `${user.moviePlays} plays` })] }), _jsxs("div", { className: "rounded-lg bg-slate-50 px-3 py-2 dark:bg-slate-800/60", children: [_jsxs("dt", { className: "flex items-center gap-1.5 text-xs text-slate-500", children: [_jsx(Tv, { className: "size-3.5 text-[var(--media-tv)]", "aria-hidden": "true" }), " TV"] }), _jsx("dd", { className: "font-semibold tabular-nums", children: duration(user.tvSeconds) }), _jsx("dd", { className: "text-xs text-slate-500", children: user.tvPlays === 1 ? "1 play" : `${user.tvPlays} plays` })] })] }), _jsx("p", { className: "mt-2 text-xs text-slate-500", children: user.lastPlayed ? `Last watched ${new Date(user.lastPlayed).toLocaleDateString([], { day: "numeric", month: "short", year: "numeric" })}` : "Nothing watched in this period" })] })] }));
}
