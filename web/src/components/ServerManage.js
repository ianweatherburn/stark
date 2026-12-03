import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Activity, Hammer, ListChecks, LogOut, Play, RotateCcw, Smartphone, Square, X } from "lucide-react";
import { api } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { useCan } from "../lib/hooks";
function ago(ms) {
    const minutes = Math.max(0, Math.round((Date.now() - ms) / 60_000));
    if (minutes < 1)
        return "just now";
    if (minutes < 60)
        return `${minutes} min ago`;
    const hours = Math.floor(minutes / 60);
    if (hours < 24)
        return `${hours} ${hours === 1 ? "hour" : "hours"} ago`;
    const days = Math.floor(hours / 24);
    if (days < 60)
        return `${days} ${days === 1 ? "day" : "days"} ago`;
    return new Date(ms).toLocaleDateString([], { day: "numeric", month: "short", year: "numeric" });
}
function when(ms) {
    const date = new Date(ms);
    const sameDay = date.toDateString() === new Date().toDateString();
    return sameDay
        ? date.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })
        : date.toLocaleString([], { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
}
function seconds(value) {
    if (value < 60)
        return `${Math.max(1, Math.round(value))} s`;
    if (value < 3600)
        return `${Math.round(value / 60)} min`;
    return `${Math.floor(value / 3600)} h ${Math.round((value % 3600) / 60)} min`;
}
function ProgressBar({ value }) {
    return (_jsx("div", { className: "mt-2 h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800", role: "progressbar", "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": value, children: value !== undefined ? (_jsx("div", { className: "h-full rounded-full bg-sky-500 transition-[width] duration-500", style: { width: `${Math.max(2, Math.min(100, value))}%` } })) : (_jsx("div", { className: "h-full w-1/3 animate-pulse rounded-full bg-sky-500/70" })) }));
}
function Notice({ children, tone = "info" }) {
    const styles = {
        info: "bg-slate-50 text-slate-700 dark:bg-slate-800/60 dark:text-slate-300",
        success: "bg-emerald-50 text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200",
        warning: "bg-amber-50 text-amber-900 dark:bg-amber-500/10 dark:text-amber-200",
    };
    return _jsx("p", { className: `rounded-lg px-3 py-2 text-sm ${styles[tone]}`, children: children });
}
function ActivityRow({ server, activity }) {
    const queryClient = useQueryClient();
    const cancel = useMutation({
        mutationFn: () => api.cancelActivity(server.id, activity.id),
        onSuccess: () => queryClient.invalidateQueries({ queryKey: ["server-activity", server.id] }),
    });
    // Seeing is Server details; stopping, running and signing out are Server management.
    const canAct = useCan("server_management");
    return (_jsxs("li", { className: "py-3", children: [_jsxs("div", { className: "flex items-start gap-3", children: [_jsxs("div", { className: "min-w-0 flex-1", children: [_jsx("p", { className: "text-sm font-medium", children: activity.title }), activity.subtitle && _jsx("p", { className: "truncate text-xs text-slate-500 dark:text-slate-400", children: activity.subtitle })] }), _jsxs("span", { className: "shrink-0 text-xs tabular-nums text-slate-500", children: [activity.progress !== undefined ? `${Math.round(activity.progress)}%` : "", activity.startedAt ? `${activity.progress !== undefined ? " · " : ""}${seconds((Date.now() - activity.startedAt) / 1000)}` : ""] }), activity.cancellable && canAct && (_jsx("button", { className: "-my-2 inline-flex size-9 shrink-0 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-rose-600 dark:hover:bg-slate-800 dark:hover:text-rose-300", "aria-label": `Stop ${activity.title}`, title: "Stop", disabled: cancel.isPending, onClick: () => window.confirm(`Stop "${activity.title}" on ${server.name}?`) && cancel.mutate(), children: _jsx(X, { className: "size-4", "aria-hidden": "true" }) }))] }), _jsx(ProgressBar, { value: activity.progress }), _jsx(ErrorText, { error: cancel.error })] }));
}
function ActivityPanel({ server }) {
    const query = useQuery({
        queryKey: ["server-activity", server.id],
        queryFn: () => api.serverActivity(server.id),
        refetchInterval: (q) => (q.state.data?.refreshSeconds ?? 5) * 1000,
        refetchIntervalInBackground: false,
    });
    const data = query.data;
    return (_jsxs("div", { children: [_jsx(ErrorText, { error: query.error }), data?.problem && _jsx(Notice, { tone: "warning", children: data.problem }), data && data.activities.length === 0 && !data.problem && (_jsx("p", { className: "py-3 text-sm text-slate-500 dark:text-slate-400", children: "Nothing running in the background right now." })), data && data.activities.length > 0 && (_jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: data.activities.map((activity) => (_jsx(ActivityRow, { server: server, activity: activity }, activity.id))) })), query.isPending && _jsx("p", { className: "py-3 text-sm text-slate-500", children: "Loading\u2026" }), _jsx("p", { className: "mt-2 text-xs text-slate-500 dark:text-slate-400", children: data?.live
                    ? "Plex reports changes the moment they happen, on the live connection Stark already has open."
                    : server.kind === "silo"
                        ? "Stark reads Silo's task list every 5 seconds while this tab is open."
                        : "" })] }));
}
function resultBadge(task) {
    if (!task.lastResult)
        return null;
    const styles = {
        completed: "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200",
        failed: "bg-rose-100 text-rose-900 dark:bg-rose-500/15 dark:text-rose-200",
        cancelled: "bg-slate-200 text-slate-800 dark:bg-slate-800 dark:text-slate-300",
    };
    const words = { completed: "Completed", failed: "Failed", cancelled: "Cancelled" };
    return (_jsx("span", { className: `rounded-full px-2 py-0.5 text-xs font-medium ${styles[task.lastResult] ?? styles.cancelled}`, children: words[task.lastResult] ?? task.lastResult }));
}
function TaskRow({ server, task, onMessage }) {
    const canAct = useCan("server_management");
    const queryClient = useQueryClient();
    const run = useMutation({
        mutationFn: (stop) => api.runTask(server.id, task.id, stop),
        onSuccess: async (result) => {
            onMessage(result.message);
            await queryClient.invalidateQueries({ queryKey: ["server-tasks", server.id] });
            await queryClient.invalidateQueries({ queryKey: ["server-activity", server.id] });
        },
    });
    return (_jsxs("li", { className: "py-3", children: [_jsxs("div", { className: "flex items-start gap-3", children: [_jsxs("div", { className: "min-w-0 flex-1", children: [_jsxs("p", { className: "flex flex-wrap items-center gap-2 text-sm font-medium", children: [task.name, task.running && _jsx("span", { className: "rounded-full bg-sky-100 px-2 py-0.5 text-xs font-medium text-sky-900 dark:bg-sky-500/20 dark:text-sky-200", children: "Running" }), task.enabled === false && _jsx("span", { className: "rounded-full bg-slate-200 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: "Off in Plex" }), !task.running && resultBadge(task)] }), task.description && _jsx("p", { className: "mt-0.5 text-xs text-slate-600 dark:text-slate-400", children: task.description }), _jsx("p", { className: "mt-1 text-xs text-slate-500", children: [
                                    task.schedule,
                                    task.lastRunAt ? `Last ran ${ago(task.lastRunAt)}${task.lastDurationSeconds ? ` (${seconds(task.lastDurationSeconds)})` : ""}` : undefined,
                                    task.nextRunAt ? `Next ${when(task.nextRunAt)}` : undefined,
                                ]
                                    .filter(Boolean)
                                    .join(" · ") }), task.lastResult === "failed" && task.lastError && _jsx("p", { className: "mt-1 text-xs text-rose-700 dark:text-rose-300", children: task.lastError })] }), _jsxs("div", { className: "flex shrink-0 gap-1", children: [canAct && task.canRun && !task.running && (_jsxs(Button, { variant: "secondary", className: "min-h-9 px-3", disabled: run.isPending, onClick: () => window.confirm(`Run "${task.name}" on ${server.name} now?`) && run.mutate(false), children: [_jsx(Play, { className: "size-4", "aria-hidden": "true" }), " Run"] })), canAct && task.running && task.canCancel && (_jsxs(Button, { variant: "secondary", className: "min-h-9 px-3", disabled: run.isPending, onClick: () => run.mutate(true), children: [_jsx(Square, { className: "size-4", "aria-hidden": "true" }), " Stop"] }))] })] }), task.running && _jsx(ProgressBar, { value: task.progress }), _jsx(ErrorText, { error: run.error })] }));
}
const maintenanceInfo = {
    cleanBundles: {
        label: "Clean bundles",
        confirm: "Delete old bundles (artwork and metadata for items no longer in your libraries)?",
        help: "Deletes artwork and metadata Plex keeps for items that are gone.",
    },
    optimizeDatabase: {
        label: "Optimise database",
        confirm: "Optimise the Plex database now? Plex may answer slowly until it finishes.",
        help: "Compacts and re-indexes Plex's database. Plex may be slow while it runs.",
    },
    restart: {
        label: "Restart Silo",
        confirm: "Restart Silo now? Anyone watching sees a notice, then playback stops until Silo is back.",
        help: "Anyone watching is told first. Silo is usually back within a minute.",
    },
};
function TasksPanel({ server }) {
    const canAct = useCan("server_management");
    const queryClient = useQueryClient();
    const [message, setMessage] = useState();
    const query = useQuery({
        queryKey: ["server-tasks", server.id],
        queryFn: () => api.serverTasks(server.id),
        refetchInterval: 30_000,
        refetchIntervalInBackground: false,
    });
    const maintenance = useMutation({
        mutationFn: (action) => api.serverMaintenance(server.id, action),
        onSuccess: async (result) => {
            setMessage(result.message);
            await queryClient.invalidateQueries({ queryKey: ["server-activity", server.id] });
        },
    });
    const tasks = query.data?.tasks ?? [];
    return (_jsxs("div", { children: [_jsx(ErrorText, { error: query.error ?? maintenance.error }), message && _jsx(Notice, { tone: "success", children: message }), canAct && query.data && query.data.actions.length > 0 && (_jsxs("div", { className: "mt-2", children: [_jsx("h4", { className: "mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500", children: "Maintenance" }), _jsx("div", { className: "flex flex-wrap gap-2", children: query.data.actions.map((action) => {
                            const info = maintenanceInfo[action] ?? { label: action, confirm: `Run ${action}?`, help: "" };
                            const Icon = action === "restart" ? RotateCcw : Hammer;
                            return (_jsxs(Button, { variant: action === "restart" ? "danger" : "secondary", title: info.help, disabled: maintenance.isPending, onClick: () => window.confirm(`${info.confirm}\n\n${server.name}`) && maintenance.mutate(action), children: [_jsx(Icon, { className: "size-4", "aria-hidden": "true" }), " ", info.label] }, action));
                        }) })] })), _jsx("h4", { className: "mb-1 mt-4 text-xs font-semibold uppercase tracking-wide text-slate-500", children: "Scheduled tasks" }), query.isPending && _jsx("p", { className: "py-3 text-sm text-slate-500", children: "Loading\u2026" }), query.data && tasks.length === 0 && _jsxs("p", { className: "py-3 text-sm text-slate-500", children: [server.name, " reports no tasks."] }), _jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: tasks.map((task) => (_jsx(TaskRow, { server: server, task: task, onMessage: setMessage }, task.id))) }), query.data?.note && _jsx("p", { className: "mt-2 text-xs text-slate-500 dark:text-slate-400", children: query.data.note })] }));
}
function DeviceRow({ server, device, onMessage }) {
    const canAct = useCan("server_management");
    const queryClient = useQueryClient();
    const remove = useMutation({
        mutationFn: () => api.removeDevice(server.id, device.id, server.kind === "silo" ? device.userID : undefined),
        onSuccess: async (result) => {
            onMessage(result.message);
            await queryClient.invalidateQueries({ queryKey: ["server-devices", server.id] });
        },
    });
    const who = device.user && server.kind === "silo" ? `${device.user}'s ` : "";
    return (_jsxs("li", { className: "flex items-start gap-3 py-2.5", children: [_jsx(Smartphone, { className: "mt-0.5 size-4 shrink-0 text-slate-400", "aria-hidden": "true" }), _jsxs("div", { className: "min-w-0 flex-1", children: [_jsxs("p", { className: "flex flex-wrap items-center gap-2 text-sm font-medium", children: [_jsx("span", { className: "truncate", children: device.name }), device.current && _jsx("span", { className: "rounded-full bg-sky-100 px-2 py-0.5 text-xs font-medium text-sky-900 dark:bg-sky-500/20 dark:text-sky-200", children: "Stark" })] }), _jsx("p", { className: "text-xs text-slate-500 dark:text-slate-400", children: [device.user, device.product, device.platform, device.version ? `v${device.version}` : undefined, device.address].filter(Boolean).join(" · ") }), device.lastSeenAt && _jsxs("p", { className: "text-xs text-slate-500", children: ["Last seen ", ago(device.lastSeenAt)] }), _jsx(ErrorText, { error: remove.error })] }), device.removable && canAct && (_jsxs(Button, { variant: "danger", className: "min-h-9 shrink-0 px-3", disabled: remove.isPending, onClick: () => window.confirm(server.kind === "plex"
                    ? `Sign ${device.name} out of your Plex account? It has to sign in again to use Plex.`
                    : `Sign ${who}${device.name} out of ${server.name}? They can sign in again unless you also remove their access in Manage users.`) && remove.mutate(), children: [_jsx(LogOut, { className: "size-4", "aria-hidden": "true" }), " Remove"] }))] }));
}
function DevicesPanel({ server }) {
    const [message, setMessage] = useState();
    const [filter, setFilter] = useState("");
    const query = useQuery({ queryKey: ["server-devices", server.id], queryFn: () => api.serverDevices(server.id) });
    const needle = filter.trim().toLowerCase();
    const matches = (device) => !needle || [device.name, device.user, device.product, device.platform, device.address].some((value) => value?.toLowerCase().includes(needle));
    return (_jsxs("div", { children: [_jsx(ErrorText, { error: query.error }), message && _jsx(Notice, { tone: "success", children: message }), query.isPending && _jsx("p", { className: "py-3 text-sm text-slate-500", children: "Loading\u2026" }), query.data && (_jsx("input", { type: "search", value: filter, onChange: (event) => setFilter(event.target.value), placeholder: "Search devices or people", "aria-label": "Search devices", className: "mt-2 min-h-11 w-full rounded-lg border border-slate-300 bg-white px-3 text-sm dark:border-slate-700 dark:bg-slate-950" })), query.data?.groups.map((group) => {
                const devices = group.devices.filter(matches);
                return (_jsxs("details", { open: true, className: "mt-3", children: [_jsxs("summary", { className: "cursor-pointer select-none py-1 text-xs font-semibold uppercase tracking-wide text-slate-500", children: [group.title, " (", group.devices.length, ")"] }), group.help && _jsx("p", { className: "mb-1 text-xs text-slate-500 dark:text-slate-400", children: group.help }), group.problem && _jsx(Notice, { tone: "warning", children: group.problem }), !group.problem && devices.length === 0 && _jsx("p", { className: "py-2 text-sm text-slate-500", children: needle ? "No matches." : "None yet." }), _jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: devices.map((device) => (_jsx(DeviceRow, { server: server, device: device, onMessage: setMessage }, `${group.id}-${device.userID ?? ""}-${device.id}`))) })] }, group.id));
            })] }));
}
/// Activity, Tasks and Devices for one server, as tabs inside its card.
export function ServerManage({ server }) {
    const [tab, setTab] = useState("activity");
    if (server.kind !== "plex" && server.kind !== "silo")
        return null;
    if (server.health === "offline" || server.health === "unauthorized" || server.health === "unknown")
        return null;
    const tabs = [
        { id: "activity", label: "Activity", icon: Activity },
        { id: "tasks", label: "Tasks", icon: ListChecks },
        { id: "devices", label: "Devices", icon: Smartphone },
    ];
    return (_jsxs("div", { className: "mt-4 border-t border-slate-200 pt-3 dark:border-slate-800", children: [_jsx("div", { role: "tablist", "aria-label": `Manage ${server.name}`, className: "grid grid-cols-3 gap-1 rounded-lg bg-slate-100 p-1 dark:bg-slate-800/70", children: tabs.map(({ id, label, icon: Icon }) => (_jsxs("button", { role: "tab", "aria-selected": tab === id, onClick: () => setTab(tab === id ? null : id), className: `inline-flex min-h-10 items-center justify-center gap-1.5 rounded-md text-sm font-medium ${tab === id
                        ? "bg-white text-slate-900 shadow-sm dark:bg-slate-950 dark:text-slate-100"
                        : "text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-100"}`, children: [_jsx(Icon, { className: "size-4", "aria-hidden": "true" }), " ", label] }, id))) }), _jsxs("div", { role: "tabpanel", className: "mt-2", children: [tab === "activity" && _jsx(ActivityPanel, { server: server }), tab === "tasks" && _jsx(TasksPanel, { server: server }), tab === "devices" && _jsx(DevicesPanel, { server: server })] })] }));
}
