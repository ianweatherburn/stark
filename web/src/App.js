import { jsx as _jsx, Fragment as _Fragment, jsxs as _jsxs } from "react/jsx-runtime";
import { Navigate, Route, Routes, useLocation, useParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { api } from "./lib/api";
import { useCan } from "./lib/hooks";
import { Layout } from "./components/Layout";
import { PersonStatsPage, TitleStatsPage } from "./pages/StatsDetail";
import { SetupPage } from "./pages/Setup";
import { LoginPage } from "./pages/Login";
import { ServersPage } from "./pages/Servers";
import { AddPlexPage } from "./pages/AddPlex";
import { AddSiloPage } from "./pages/AddSilo";
import { AboutPage } from "./pages/About";
import { ChangelogPage } from "./pages/Changelog";
import { SettingsPage } from "./pages/Settings";
import { NowPlayingPage } from "./pages/NowPlaying";
import { AlertsPage } from "./pages/Alerts";
import { InsightsPage } from "./pages/Insights";
import { LogsPage } from "./pages/Logs";
import { LibraryLayoutPage } from "./pages/Library";
import { LinkAccountsPage } from "./pages/LinkAccounts";
import { LibraryChildrenPage, LibraryCollectionsPage, LibraryStatsPage, LibraryTitlesPage } from "./pages/LibraryBrowse";
import { HistoryPage } from "./pages/History";
import { UsersPage } from "./pages/Users";
import { ManageUsersPage } from "./pages/ManageUsers";
import { MorePage } from "./pages/More";
function Splash({ children }) {
    return _jsx("div", { className: "flex min-h-dvh items-center justify-center p-6 text-sm text-slate-500", children: children });
}
/// Sends the person to first-run setup or sign-in before any protected page renders.
function AuthGate({ children }) {
    const location = useLocation();
    const setup = useQuery({ queryKey: ["setupStatus"], queryFn: api.setupStatus });
    const me = useQuery({ queryKey: ["me"], queryFn: api.me, enabled: setup.data?.needsSetup === false });
    if (setup.isPending)
        return _jsx(Splash, { children: "Loading Stark\u2026" });
    if (setup.isError)
        return _jsx(Splash, { children: "Stark is not responding. Check that the container is running." });
    if (setup.data.needsSetup)
        return _jsx(Navigate, { to: "/setup", replace: true });
    if (me.isPending)
        return _jsx(Splash, { children: "Loading Stark\u2026" });
    if (!me.data?.signedIn)
        return _jsx(Navigate, { to: "/login", replace: true, state: { from: location.pathname } });
    return _jsx(_Fragment, { children: children });
}
/// A page only some Stark users may open: anyone else lands on Now Playing. The server refuses
/// them anyway; this keeps them from a page that can only show errors.
function Allowed({ to, children }) {
    return useCan(to) ? _jsx(_Fragment, { children: children }) : _jsx(Navigate, { to: "/", replace: true });
}
/// Monitor and Features became Insights in 0.6.0; old links and bookmarks land in the right place.
function MonitorRedirect() {
    const location = useLocation();
    const params = new URLSearchParams(location.search);
    if (params.get("tab") !== "stats")
        return _jsx(Navigate, { to: "/insights?tab=health", replace: true });
    if (params.get("view") === "users")
        return _jsx(Navigate, { to: "/users/link", replace: true });
    params.delete("tab");
    params.delete("view");
    const query = params.toString();
    return _jsx(Navigate, { to: `/insights${query ? `?${query}` : ""}`, replace: true });
}
function FeaturesRedirect() {
    const tab = new URLSearchParams(useLocation().search).get("tab");
    if (tab === "libraries")
        return _jsx(Navigate, { to: "/insights?tab=library", replace: true });
    if (tab === "recent")
        return _jsx(Navigate, { to: "/insights?tab=library&view=recent", replace: true });
    return _jsx(Navigate, { to: "/insights", replace: true });
}
function KeepQuery({ to }) {
    const { id } = useParams();
    const location = useLocation();
    return _jsx(Navigate, { to: `${to.replace(":id", id ?? "")}${location.search}`, replace: true });
}
export function App() {
    return (_jsxs(Routes, { children: [_jsx(Route, { path: "/setup", element: _jsx(SetupPage, {}) }), _jsx(Route, { path: "/login", element: _jsx(LoginPage, {}) }), _jsxs(Route, { element: _jsx(AuthGate, { children: _jsx(Layout, {}) }), children: [_jsx(Route, { index: true, element: _jsx(NowPlayingPage, {}) }), _jsx(Route, { path: "history", element: _jsx(HistoryPage, {}) }), _jsx(Route, { path: "users", element: _jsx(UsersPage, {}) }), _jsx(Route, { path: "users/manage", element: _jsx(Allowed, { to: "user_management", children: _jsx(ManageUsersPage, {}) }) }), _jsx(Route, { path: "more", element: _jsx(MorePage, {}) }), _jsx(Route, { path: "insights", element: _jsx(InsightsPage, {}) }), _jsx(Route, { path: "insights/title", element: _jsx(TitleStatsPage, {}) }), _jsx(Route, { path: "insights/user/:id", element: _jsx(PersonStatsPage, {}) }), _jsx(Route, { path: "insights/libraries/edit", element: _jsx(Allowed, { to: "admin", children: _jsx(LibraryLayoutPage, {}) }) }), _jsx(Route, { path: "insights/library/:server/:library", element: _jsx(LibraryTitlesPage, {}) }), _jsx(Route, { path: "insights/library/:server/:library/collections", element: _jsx(LibraryCollectionsPage, {}) }), _jsx(Route, { path: "insights/library/:server/:library/stats", element: _jsx(LibraryStatsPage, {}) }), _jsx(Route, { path: "insights/library/:server/:library/children/:id", element: _jsx(LibraryChildrenPage, {}) }), _jsx(Route, { path: "users/link", element: _jsx(Allowed, { to: "user_management", children: _jsx(LinkAccountsPage, {}) }) }), _jsx(Route, { path: "monitor", element: _jsx(MonitorRedirect, {}) }), _jsx(Route, { path: "monitor/stats/title", element: _jsx(KeepQuery, { to: "/insights/title" }) }), _jsx(Route, { path: "monitor/stats/user/:id", element: _jsx(KeepQuery, { to: "/insights/user/:id" }) }), _jsx(Route, { path: "features", element: _jsx(FeaturesRedirect, {}) }), _jsx(Route, { path: "features/libraries/edit", element: _jsx(Navigate, { to: "/insights/libraries/edit", replace: true }) }), _jsx(Route, { path: "logs", element: _jsx(LogsPage, {}) }), _jsx(Route, { path: "servers", element: _jsx(ServersPage, {}) }), _jsx(Route, { path: "events", element: _jsx(Navigate, { to: "/logs", replace: true }) }), _jsx(Route, { path: "alerts", element: _jsx(Allowed, { to: "admin", children: _jsx(AlertsPage, {}) }) }), _jsx(Route, { path: "servers/add/plex", element: _jsx(Allowed, { to: "admin", children: _jsx(AddPlexPage, {}) }) }), _jsx(Route, { path: "servers/add/silo", element: _jsx(Allowed, { to: "admin", children: _jsx(AddSiloPage, {}) }) }), _jsx(Route, { path: "changelog", element: _jsx(ChangelogPage, {}) }), _jsx(Route, { path: "about", element: _jsx(AboutPage, {}) }), _jsx(Route, { path: "settings", element: _jsx(SettingsPage, {}) }), _jsx(Route, { path: "*", element: _jsx(Navigate, { to: "/", replace: true }) })] })] }));
}
