import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { Link, useSearchParams } from "react-router";
import { BarChart3, Gauge, Library, ScrollText } from "lucide-react";
import { useActiveServer, useCan, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Card, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { LibrariesView, RecentlyAddedView } from "./Library";
import { ServerMonitor } from "./ServerHealth";
import { Segmented, StatsView } from "./WatchStats";
// Insights: Stats (watch statistics from Stark's own history, every server at once), Library
// (the chosen server's libraries and newest additions) and Server health (the chosen
// server's CPU, memory, network and disks). Only the open tab asks for anything.
const tabs = [
    { id: "stats", label: "Stats", icon: BarChart3 },
    { id: "library", label: "Library", icon: Library },
    { id: "health", label: "Server health", icon: Gauge },
];
export function InsightsPage() {
    const servers = useServers();
    const active = useActiveServer(servers.data?.servers);
    const [params, setParams] = useSearchParams();
    // Server health is for everyone; its link to the server's own log needs the Monitoring permission.
    const canMonitor = useCan("monitoring");
    const shownTabs = tabs;
    const tab = shownTabs.some((t) => t.id === params.get("tab")) ? params.get("tab") : "stats";
    return (_jsxs("div", { className: "space-y-4", children: [_jsx(PageTitle, { action: _jsxs("div", { className: "flex items-center gap-3", children: [tab === "health" && active && canMonitor && (_jsxs(Link, { to: "/logs?tab=server", className: "inline-flex min-h-11 items-center gap-2 text-sm font-medium text-sky-600 dark:text-sky-400", children: [_jsx(ScrollText, { className: "size-4", "aria-hidden": "true" }), " Server log"] })), _jsx(ServerPicker, { allowAll: tab === "stats" })] }), children: "Insights" }), _jsx("div", { role: "tablist", "aria-label": "Insights", className: "-mx-4 flex gap-1 overflow-x-auto border-b border-slate-200 px-4 lg:mx-0 lg:px-0 dark:border-slate-800", children: shownTabs.map(({ id, label, icon: Icon }) => (_jsxs("button", { role: "tab", id: `insights-tab-${id}`, "aria-selected": tab === id, "aria-controls": `insights-panel-${id}`, onClick: () => setParams(id === "stats" ? {} : { tab: id }, { replace: true }), className: `-mb-px inline-flex min-h-11 shrink-0 items-center gap-2 border-b-2 px-3 text-sm font-medium ${tab === id
                        ? "border-sky-600 text-slate-950 dark:border-sky-400 dark:text-white"
                        : "border-transparent text-slate-600 hover:text-slate-950 dark:text-slate-400 dark:hover:text-white"}`, children: [_jsx(Icon, { className: "size-4", "aria-hidden": "true" }), " ", label] }, id))) }), _jsxs("div", { role: "tabpanel", id: `insights-panel-${tab}`, "aria-labelledby": `insights-tab-${tab}`, children: [tab === "stats" && _jsx(StatsView, {}), tab !== "stats" && (_jsxs(_Fragment, { children: [servers.isSuccess && !active && (_jsx(Card, { children: _jsxs("p", { className: "text-sm", children: ["No servers yet. ", _jsx(Link, { to: "/servers", className: "font-medium text-sky-600 dark:text-sky-400", children: "Add a Plex or Silo server" }), " first."] }) })), active && tab === "health" && _jsx(ServerMonitor, { server: active }, active.id), active && tab === "library" && active.health === "offline" && (_jsx(Card, { children: _jsxs("p", { className: "text-sm", children: [active.name, " is offline, so Stark can't read it right now."] }) })), active && tab === "library" && active.health !== "offline" && _jsx(LibraryTab, { server: active }, active.id)] }))] })] }));
}
const libraryViews = [
    { value: "libraries", label: "Libraries" },
    { value: "recent", label: "Recently added" },
];
/// The chosen server: its libraries, or what was added to it most recently.
function LibraryTab({ server }) {
    const [params, setParams] = useSearchParams();
    const view = params.get("view") === "recent" ? "recent" : "libraries";
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "flex flex-wrap items-center gap-3", children: [_jsx(Segmented, { label: "Library view", value: view, options: [...libraryViews], onChange: (value) => setParams(value === "libraries" ? { tab: "library" } : { tab: "library", view: value }, { replace: true }) }), _jsxs("span", { className: "inline-flex items-center gap-1.5 text-sm text-slate-600 dark:text-slate-400", children: [_jsx(KindMark, { kind: server.kind }), " ", server.name] })] }), view === "libraries" ? _jsx(LibrariesView, { server: server }) : _jsx(RecentlyAddedView, { server: server })] }));
}
