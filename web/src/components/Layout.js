import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { NavLink, Outlet, useLocation, useNavigate } from "react-router";
import { useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ChartNoAxesCombined, History, Info, LogOut, Menu, MonitorPlay, ScrollText, Server, Settings, UserRound, Users } from "lucide-react";
import { api } from "../lib/api";
import { kindLabel } from "../lib/labels";
import { useActivity, useLiveUpdates, useServers } from "../lib/hooks";
import { ConnectionBadge, HealthIcon, KindMark } from "./ServerBits";
import { SearchButton, SearchField, useSearchShortcut } from "./GlobalSearch";
import { MenuAction, MenuButton } from "./Sheet";
import { PersonAvatar } from "./PersonAvatar";
// The sidebar lists every page. The phone tab bar has room for six: the pages with `tab`, then
// More, which lists the rest.
export const navItems = [
    { to: "/", label: "Now Playing", icon: MonitorPlay, end: true, tab: true },
    { to: "/history", label: "History", icon: History, end: false, tab: true },
    { to: "/insights", label: "Insights", icon: ChartNoAxesCombined, end: false, tab: true },
    { to: "/users", label: "Users", icon: Users, end: false, tab: true },
    { to: "/servers", label: "Servers", icon: Server, end: false, tab: true },
    { to: "/logs", label: "Logs", icon: ScrollText, end: false, tab: false },
    { to: "/settings", label: "Settings", icon: Settings, end: false, tab: false },
    { to: "/about", label: "About", icon: Info, end: false, tab: false },
];
const moreItem = { to: "/more", label: "More", icon: Menu, end: false, tab: true };
const tabItems = [...navItems.filter((item) => item.tab), moreItem];
/// Pages reached from More, which light up the More tab.
const morePaths = navItems.filter((item) => !item.tab).map((item) => item.to);
export function Layout() {
    const servers = useServers();
    useLiveUpdates();
    const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });
    const queryClient = useQueryClient();
    const navigate = useNavigate();
    const location = useLocation();
    const me = useQuery({ queryKey: ["me"], queryFn: api.me });
    const [searching, setSearching] = useState(false);
    useSearchShortcut(() => setSearching(true));
    // Streams on every server. Stark already pushes Now Playing to each open tab, so the badge
    // costs no extra reads of Plex or Silo.
    const activity = useActivity();
    const streams = (activity.data?.servers ?? []).reduce((sum, entry) => sum + entry.sessions.length, 0);
    const badgeFor = (to) => (to === "/" && streams > 0 ? streams : undefined);
    const badgeLabel = streams === 1 ? "1 active stream" : `${streams} active streams`;
    async function signOut() {
        await api.logout().catch(() => undefined);
        queryClient.clear();
        navigate("/login", { replace: true });
    }
    const versionText = version.data
        ? `Stark ${version.data.version}${version.data.build ? ` build ${version.data.build}` : ""}`
        : "Stark";
    return (_jsxs("div", { className: "flex min-h-dvh", children: [_jsxs("aside", { className: "hidden w-60 shrink-0 flex-col border-r border-slate-200 bg-white px-3 py-4 lg:flex dark:border-slate-800 dark:bg-slate-900", children: [_jsxs(NavLink, { to: "/", className: "mb-6 flex min-h-11 items-center gap-2 rounded-lg px-2", "aria-label": "Stark, go to Now Playing", children: [_jsx("img", { src: "/icon.svg", alt: "", className: "size-8" }), _jsx("span", { className: "text-lg font-semibold", children: "Stark" })] }), _jsx("nav", { className: "flex flex-col gap-1", children: navItems.map(({ to, label, icon: Icon, end }) => (_jsxs(NavLink, { to: to, end: end, className: ({ isActive }) => `flex min-h-11 items-center gap-3 rounded-lg px-3 text-sm font-medium ${isActive ? "bg-slate-100 text-slate-950 dark:bg-slate-800 dark:text-white" : "text-slate-600 hover:bg-slate-50 dark:text-slate-400 dark:hover:bg-slate-800/60"}`, children: [_jsx(Icon, { className: "size-4", "aria-hidden": "true" }), label, badgeFor(to) !== undefined && (_jsxs("span", { className: "ml-auto min-w-6 rounded-full bg-sky-600 px-1.5 py-0.5 text-center text-xs font-semibold tabular-nums text-white dark:bg-sky-500 dark:text-slate-950", children: [_jsx("span", { "aria-hidden": "true", children: badgeFor(to) }), _jsxs("span", { className: "sr-only", children: [", ", badgeLabel] })] }))] }, to))) }), _jsx("div", { className: "mt-auto space-y-2 px-2", children: _jsx(NavLink, { to: "/about", className: "block text-xs text-slate-500", children: versionText }) })] }), _jsxs("div", { className: "flex min-w-0 flex-1 flex-col", children: [_jsx("header", { className: "sticky top-0 z-10 border-b border-slate-200 bg-white/90 px-4 pb-2 pt-[max(0.5rem,env(safe-area-inset-top))] backdrop-blur dark:border-slate-800 dark:bg-slate-900/90", children: _jsxs("div", { className: "flex items-center gap-3", children: [_jsx(NavLink, { to: "/", className: "shrink-0 lg:hidden", "aria-label": "Go to Now Playing", children: _jsx("img", { src: "/icon.svg", alt: "", className: "size-7" }) }), searching && _jsx("span", { className: "hidden flex-1 sm:block" }), searching ? (_jsx(SearchField, { onClose: () => setSearching(false) })) : (_jsx("span", { className: "flex-1 truncate text-base font-semibold", children: servers.data && servers.data.servers.length === 0 ? "No server connected" : "" })), _jsxs("div", { className: `shrink-0 items-center ${searching ? "hidden sm:flex" : "flex"}`, children: [!searching && _jsx(SearchButton, { onOpen: () => setSearching(true) }), servers.data && servers.data.servers.length > 0 && _jsx(ServersMenu, { servers: servers.data.servers }), me.data?.signedIn && (_jsx(ProfileMenu, { name: me.data.name ?? me.data.username ?? "You", personId: me.data.avatarPersonId ?? undefined, role: me.data.owner ? "Owner" : me.data.admin ? "Admin" : "User", automatic: me.data.localNetwork, onSwitch: signOut }))] })] }) }), _jsx("main", { className: "flex-1 px-4 py-5 pb-[calc(5rem+env(safe-area-inset-bottom))] lg:px-8 lg:pb-8", children: _jsx(Outlet, {}) }), _jsx("nav", { className: "fixed inset-x-0 bottom-0 z-10 flex border-t border-slate-200 bg-white/95 pb-[env(safe-area-inset-bottom)] backdrop-blur lg:hidden dark:border-slate-800 dark:bg-slate-900/95", children: tabItems.map(({ to, label, icon: Icon, end }) => (_jsxs(NavLink, { to: to, end: end, className: ({ isActive }) => `flex min-h-14 min-w-0 flex-1 flex-col items-center justify-center gap-0.5 whitespace-nowrap text-[11px] font-medium tracking-tight ${isActive || (to === "/more" && morePaths.some((path) => location.pathname.startsWith(path))) ? "text-sky-600 dark:text-sky-400" : "text-slate-500"}`, children: [_jsxs("span", { className: "relative", children: [_jsx(Icon, { className: "size-5", "aria-hidden": "true" }), badgeFor(to) !== undefined && (_jsxs("span", { className: "absolute -right-2.5 -top-1.5 min-w-4 rounded-full bg-sky-600 px-1 text-center text-[10px] font-semibold leading-4 tabular-nums text-white ring-2 ring-white dark:bg-sky-500 dark:text-slate-950 dark:ring-slate-900", children: [_jsx("span", { "aria-hidden": "true", children: badgeFor(to) }), _jsx("span", { className: "sr-only", children: badgeLabel })] }))] }), label] }, to))) })] })] }));
}
/// Who is signed in, at the top right of every page: tap for Switch user and Sign out. Both end
/// this session; the sign-in page then shows the profile picker on a home-network device, or the
/// sign-in choices elsewhere.
function ProfileMenu({ name, personId, role, automatic, onSwitch }) {
    return (_jsx(MenuButton, { label: `${name}, ${role.toLowerCase()}. Switch user or sign out`, bare: true, icon: _jsx(PersonAvatar, { personId: personId, name: name, size: "size-8", text: "text-sm" }), children: (close) => (_jsxs("div", { role: "menu", children: [_jsxs("div", { className: "flex items-center gap-3 px-3 pb-3 pt-2", children: [_jsx(PersonAvatar, { personId: personId, name: name, size: "size-10" }), _jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "truncate font-semibold", children: name }), _jsx("p", { className: "text-xs text-slate-500", children: role })] })] }), automatic ? (_jsx("p", { className: "border-t border-slate-200 px-3 pt-2 text-xs text-slate-500 dark:border-slate-700", children: "Signed in automatically on your home network. Once you allow other people under Settings, Stark users, this device shows a profile picker." })) : (_jsxs("div", { className: "border-t border-slate-200 pt-1 dark:border-slate-700", children: [_jsx(MenuAction, { icon: _jsx(UserRound, {}), onSelect: () => { close(); onSwitch(); }, children: "Switch user" }), _jsx(MenuAction, { icon: _jsx(LogOut, {}), onSelect: () => { close(); onSwitch(); }, children: "Sign out" })] }))] })) }));
}
const kindOrder = ["plex", "silo", "jellyfin"];
const healthRank = { online: 0, unknown: 1, degraded: 2, unauthorized: 3, offline: 3 };
/// Every server Stark watches, at the top right of every page: the icon's dot shows the worst
/// health, and the menu lists the servers by kind (Plex, then Silo, then Jellyfin), each with its
/// health and how Stark reaches it. A server opens its card on the Servers page.
function ServersMenu({ servers }) {
    const navigate = useNavigate();
    const worst = Math.max(...servers.map((server) => healthRank[server.health]));
    const dot = worst === 0 ? "bg-emerald-500" : worst === 1 ? "bg-slate-400" : worst === 2 ? "bg-amber-500" : "bg-rose-500";
    const problems = servers.filter((server) => healthRank[server.health] >= 2).length;
    const groups = kindOrder
        .map((kind) => servers.filter((server) => server.kind === kind))
        .filter((group) => group.length > 0);
    return (_jsx(MenuButton, { bare: true, width: "max-sm:fixed max-sm:inset-x-4 max-sm:top-[calc(3.75rem+env(safe-area-inset-top))] max-sm:mt-0 max-sm:max-w-none sm:w-80", label: problems > 0 ? `Servers: ${problems} need attention` : "Servers", icon: _jsxs("span", { className: "relative", children: [_jsx(Server, { className: "size-5", "aria-hidden": "true" }), _jsx("span", { className: `absolute -right-1 -top-1 size-2.5 rounded-full ring-2 ring-white dark:ring-slate-900 ${dot}`, "aria-hidden": "true" })] }), children: (close) => (_jsx("div", { role: "menu", "aria-label": "Servers", children: groups.map((group, index) => (_jsxs("div", { className: index > 0 ? "mt-1 border-t border-slate-200 pt-1 dark:border-slate-700" : "", children: [_jsx("p", { className: "px-3 pb-1 pt-1.5 text-xs font-semibold text-slate-500", children: kindLabel[group[0].kind] }), group.map((server) => (_jsxs("button", { role: "menuitem", onClick: () => {
                            close();
                            navigate(`/servers#server-${encodeURIComponent(server.id)}`);
                        }, className: "flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800", children: [_jsx(KindMark, { kind: server.kind, className: "size-5!" }), _jsx("span", { className: "min-w-0 flex-1 truncate font-semibold", children: server.name }), _jsx(HealthIcon, { health: server.health }), _jsx(ConnectionBadge, { server: server })] }, server.id)))] }, group[0].kind))) })) }));
}
