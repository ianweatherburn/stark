import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { AlertOctagon, AlertTriangle, Bell, Download, Info, Radio, Bug, ScrollText } from "lucide-react";
import { api } from "../lib/api";
import { useActiveServer, useCan, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Card, ErrorText, PageTitle, Toggle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { EventsPanel } from "./Events";
import { hideRequestsKey, useFlag } from "../lib/preferences";
const levels = [
    { value: "debug", label: "All" },
    { value: "info", label: "Info" },
    { value: "warning", label: "Warnings" },
    { value: "error", label: "Errors" },
];
const rank = { debug: 0, info: 1, warning: 2, error: 3 };
const keep = 1000;
function LevelMark({ level }) {
    const className = "mt-0.5 size-3.5 shrink-0";
    switch (level) {
        case "error":
            return _jsx(AlertOctagon, { className: `${className} text-rose-600 dark:text-rose-400`, "aria-label": "Error" });
        case "warning":
            return _jsx(AlertTriangle, { className: `${className} text-amber-600 dark:text-amber-400`, "aria-label": "Warning" });
        case "debug":
            return _jsx(Bug, { className: `${className} text-slate-400`, "aria-label": "Debug" });
        default:
            return _jsx(Info, { className: `${className} text-sky-600 dark:text-sky-400`, "aria-label": "Info" });
    }
}
/// Lines for one server, kept while the page is open. Each request asks only for what's new.
function useLogLines(serverId) {
    const [lines, setLines] = useState([]);
    const newest = useRef(undefined);
    const query = useQuery({
        queryKey: ["logs", serverId],
        queryFn: async () => {
            const report = await api.logs(serverId, newest.current);
            if (report.reset || report.lines.length) {
                setLines((current) => {
                    const next = report.reset ? report.lines : [...current, ...report.lines];
                    return next.slice(-keep);
                });
                if (report.lines.length)
                    newest.current = report.lines[report.lines.length - 1].id;
            }
            return report;
        },
        refetchInterval: (state) => (state.state.data?.refreshSeconds ?? 5) * 1000,
        refetchIntervalInBackground: false,
    });
    return { lines, report: query.data, error: query.error };
}
function ServerLogs({ server }) {
    const { lines, report, error } = useLogLines(server.id);
    const [minimum, setMinimum] = useState("info");
    const [filter, setFilter] = useState("");
    const [follow, setFollow] = useState(true);
    const listRef = useRef(null);
    const [hideRequests, setHideRequests] = useFlag(hideRequestsKey, true);
    const needle = filter.trim().toLowerCase();
    const hasRequests = lines.some((line) => line.isRequest);
    // Warnings and errors always show, even for a request.
    const shown = lines.filter((line) => rank[line.level] >= rank[minimum] &&
        !(hideRequests && line.isRequest && rank[line.level] < rank.warning) &&
        (!needle || line.message.toLowerCase().includes(needle) || line.source?.toLowerCase().includes(needle) || line.detail?.toLowerCase().includes(needle)));
    useLayoutEffect(() => {
        if (follow && listRef.current)
            listRef.current.scrollTop = listRef.current.scrollHeight;
    }, [shown.length, follow]);
    // Scrolling up stops following; scrolling back to the bottom resumes it.
    function onScroll() {
        const element = listRef.current;
        if (!element)
            return;
        setFollow(element.scrollHeight - element.scrollTop - element.clientHeight < 24);
    }
    useEffect(() => setFollow(true), [server.id]);
    return (_jsxs("div", { className: "space-y-3", children: [_jsxs("div", { className: "flex flex-wrap items-center justify-between gap-3", children: [_jsxs("div", { className: "flex items-center gap-2", children: [_jsx(KindMark, { kind: server.kind }), _jsx("h2", { className: "text-base font-semibold", children: server.name }), report?.live && (_jsxs("span", { className: "inline-flex items-center gap-1 rounded-full bg-emerald-100 px-2 py-0.5 text-xs font-medium text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200", children: [_jsx(Radio, { className: "size-3", "aria-hidden": "true" }), " Live"] }))] }), server.kind === "plex" && (_jsxs("a", { href: api.logArchiveUrl(server.id), className: "inline-flex min-h-11 items-center gap-2 text-sm font-medium text-sky-600 dark:text-sky-400", download: true, children: [_jsx(Download, { className: "size-4", "aria-hidden": "true" }), " Download Plex log files"] }))] }), _jsxs("div", { className: "flex flex-wrap items-center gap-2", children: [_jsx("div", { className: "inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700", role: "group", "aria-label": "Levels shown", children: levels.map((option) => (_jsx("button", { onClick: () => setMinimum(option.value), "aria-pressed": minimum === option.value, className: `min-h-10 rounded-md px-3 font-medium ${minimum === option.value ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"}`, children: option.label }, option.value))) }), _jsx("input", { type: "search", value: filter, onChange: (event) => setFilter(event.target.value), placeholder: "Filter", "aria-label": "Filter log lines", className: "min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base sm:max-w-xs dark:border-slate-700 dark:bg-slate-950" }), _jsx(Toggle, { label: "Hide API requests", checked: hideRequests, onChange: setHideRequests })] }), hideRequests && hasRequests && (_jsx("p", { className: "text-xs text-slate-500", children: "API requests are hidden, including Stark's own reads while this page is open. Requests that end in a warning or error still show." })), _jsx(ErrorText, { error: error }), report?.problem && (_jsx("p", { className: "rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200", children: report.problem })), _jsx(Card, { className: "p-0", children: _jsxs("div", { ref: listRef, onScroll: onScroll, className: "h-[60dvh] overflow-y-auto px-3 py-2 font-mono text-xs leading-5", role: "log", "aria-live": "polite", "aria-label": `${server.name} log`, children: [shown.length === 0 && _jsx("p", { className: "py-6 text-center font-sans text-sm text-slate-500", children: lines.length ? "No lines match." : "No log lines yet." }), shown.map((line) => (_jsxs("div", { className: "flex gap-2 border-b border-slate-100 py-0.5 last:border-0 dark:border-slate-800/60", children: [_jsx(LevelMark, { level: line.level }), _jsx("time", { className: "shrink-0 tabular-nums text-slate-500", dateTime: line.at, children: new Date(line.at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23" }) }), _jsxs("p", { className: "min-w-0 flex-1 whitespace-pre-wrap break-words", children: [line.source && _jsxs("span", { className: "text-slate-500", children: [line.source, " "] }), line.message, line.detail && _jsxs("span", { className: "text-slate-500", children: [" ", line.detail] })] })] }, line.id)))] }) }), !follow && (_jsx("button", { onClick: () => setFollow(true), className: "min-h-11 text-sm font-medium text-sky-600 dark:text-sky-400", children: "Jump to newest" })), _jsxs("p", { className: "text-xs text-slate-500", children: [report?.note ?? `Stark reads new lines from ${server.name} every ${report?.refreshSeconds ?? 5} seconds while this tab is open.`, " Stark keeps the newest ", keep, " lines on this page."] })] }));
}
const tabs = [
    { id: "events", label: "Events", icon: Bell },
    { id: "server", label: "Server log", icon: ScrollText },
];
function ServerLogPanel() {
    const servers = useServers();
    const active = useActiveServer(servers.data?.servers);
    return (_jsxs(_Fragment, { children: [servers.isSuccess && !active && (_jsx(Card, { children: _jsxs("p", { className: "text-sm", children: ["No servers yet. ", _jsx(Link, { to: "/servers", className: "font-medium text-sky-600 dark:text-sky-400", children: "Add a Plex or Silo server" }), " to read its log."] }) })), active && (_jsx("div", { className: "mb-3 flex justify-end", children: _jsx(ServerPicker, { allowAll: false }) })), active && _jsx(ServerLogs, { server: active }, active.id)] }));
}
/// Events (Stark's own alerts) and the chosen server's log, one tab each. The tab is in the
/// address (`?tab=server`), so a link or a reload opens the same one. Only the open tab asks
/// for anything, so the server log is read only while its tab is showing.
export function LogsPage() {
    const [params, setParams] = useSearchParams();
    const monitoring = useCan("monitoring");
    const tab = monitoring && params.get("tab") === "server" ? "server" : "events";
    return (_jsxs("div", { className: "space-y-4", children: [_jsx(PageTitle, { children: "Logs" }), _jsx("div", { role: "tablist", "aria-label": "Logs", className: "flex gap-1 border-b border-slate-200 dark:border-slate-800", children: tabs.filter(({ id }) => monitoring || id === "events").map(({ id, label, icon: Icon }) => (_jsxs("button", { role: "tab", id: `logs-tab-${id}`, "aria-selected": tab === id, "aria-controls": `logs-panel-${id}`, onClick: () => setParams(id === "events" ? {} : { tab: id }, { replace: true }), className: `-mb-px inline-flex min-h-11 items-center gap-2 border-b-2 px-3 text-sm font-medium ${tab === id
                        ? "border-sky-600 text-slate-950 dark:border-sky-400 dark:text-white"
                        : "border-transparent text-slate-600 hover:text-slate-950 dark:text-slate-400 dark:hover:text-white"}`, children: [_jsx(Icon, { className: "size-4", "aria-hidden": "true" }), " ", label] }, id))) }), _jsx("div", { role: "tabpanel", id: `logs-panel-${tab}`, "aria-labelledby": `logs-tab-${tab}`, children: tab === "events" ? _jsx(EventsPanel, {}) : _jsx(ServerLogPanel, {}) })] }));
}
