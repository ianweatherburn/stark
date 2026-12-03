import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { Link } from "react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { AlertOctagon, AlertTriangle, BellOff, CheckCircle2, Info, Send, SlidersHorizontal } from "lucide-react";
import { api } from "../lib/api";
import { useCan, useEvents, useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Button, Card, ErrorText } from "../components/Form";
function SeverityIcon({ severity }) {
    const className = "mt-0.5 size-5 shrink-0";
    switch (severity) {
        case "failure":
            return _jsx(AlertOctagon, { className: `${className} text-rose-500`, "aria-label": "Problem" });
        case "warning":
            return _jsx(AlertTriangle, { className: `${className} text-amber-500`, "aria-label": "Warning" });
        case "success":
            return _jsx(CheckCircle2, { className: `${className} text-emerald-500`, "aria-label": "Good" });
        default:
            return _jsx(Info, { className: `${className} text-sky-500`, "aria-label": "Information" });
    }
}
function appriseNote(value) {
    if (value === "sent")
        return { text: "Sent to Apprise", problem: false };
    if (value === "throttled")
        return { text: "Not sent to Apprise: too many in 10 minutes", problem: true };
    if (value === "no_apprise")
        return { text: "Not sent: Apprise isn't set up", problem: true };
    if (value.startsWith("failed: "))
        return { text: `Apprise failed: ${value.slice(8)}`, problem: true };
    return undefined;
}
function dayLabel(date) {
    const today = new Date();
    const yesterday = new Date();
    yesterday.setDate(today.getDate() - 1);
    if (date.toDateString() === today.toDateString())
        return "Today";
    if (date.toDateString() === yesterday.toDateString())
        return "Yesterday";
    return date.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long" });
}
/// The Events tab of the Logs page: alerts sent to the Events list, newest first.
export function EventsPanel() {
    const servers = useServers();
    const list0 = servers.data?.servers ?? [];
    const choice = useServerChoice(list0);
    const scope = choice === "all" || list0.length < 2 ? undefined : choice;
    const active = list0.find((server) => server.id === scope);
    const events = useEvents(scope);
    const admin = useCan("admin");
    const queryClient = useQueryClient();
    const clear = useMutation({
        mutationFn: () => api.clearEvents(scope),
        onSuccess: () => queryClient.invalidateQueries({ queryKey: ["events"] }),
    });
    const list = events.data?.events ?? [];
    const groups = [];
    for (const event of list) {
        const day = dayLabel(new Date(event.at));
        const last = groups[groups.length - 1];
        if (last?.day === day)
            last.items.push(event);
        else
            groups.push({ day, items: [event] });
    }
    return (_jsxs("div", { className: "max-w-3xl space-y-4", children: [_jsxs("div", { className: "flex flex-wrap items-center justify-end gap-2", children: [_jsx("span", { className: "mr-auto", children: _jsx(ServerPicker, { allowAll: true }) }), admin && _jsxs(Link, { to: "/alerts", className: "inline-flex min-h-11 items-center gap-2 rounded-lg border border-slate-300 bg-white px-4 text-sm font-semibold hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:hover:bg-slate-800", children: [_jsx(SlidersHorizontal, { className: "size-4", "aria-hidden": "true" }), " Choose alerts"] }), admin && list.length > 0 && (_jsx(Button, { variant: "secondary", onClick: () => {
                            if (window.confirm(scope ? `Clear ${active?.name}'s events?` : "Clear every event?"))
                                clear.mutate();
                        }, disabled: clear.isPending, children: "Clear" }))] }), _jsx(ErrorText, { error: events.error ?? clear.error }), events.isSuccess && list.length === 0 && (_jsx(Card, { children: _jsxs("div", { className: "flex gap-3", children: [_jsx(BellOff, { className: "size-5 shrink-0 text-slate-400", "aria-hidden": "true" }), _jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: [scope ? `No events from ${active?.name} yet. ` : "No events yet. ", admin ? (_jsxs(_Fragment, { children: ["Alerts appear here only when you turn on \"Events\" for them under", " ", _jsx(Link, { to: "/alerts", className: "font-medium text-sky-600 dark:text-sky-400", children: "Settings, Notifications" }), "."] })) : "Alerts about your own streams, ratings and hearts appear here."] })] }) })), _jsx("div", { className: "space-y-5", children: groups.map((group) => (_jsxs("section", { children: [_jsx("h2", { className: "mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500", children: group.day }), _jsx(Card, { className: "divide-y divide-slate-200 p-0! dark:divide-slate-800", children: group.items.map((event) => {
                                const note = appriseNote(event.apprise);
                                return (_jsxs("article", { className: "flex gap-3 px-4 py-3", children: [_jsx(SeverityIcon, { severity: event.severity }), _jsxs("div", { className: "min-w-0 flex-1", children: [_jsxs("div", { className: "flex flex-wrap items-baseline justify-between gap-x-3", children: [_jsx("p", { className: "font-medium", children: event.title }), _jsx("time", { dateTime: event.at, className: "text-xs text-slate-500", children: new Date(event.at).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }) })] }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: event.body }), note && (_jsxs("p", { className: `mt-1 inline-flex items-center gap-1 text-xs ${note.problem ? "text-amber-700 dark:text-amber-300" : "text-slate-500"}`, children: [_jsx(Send, { className: "size-3", "aria-hidden": "true" }), " ", note.text] }))] })] }, event.id));
                            }) })] }, group.day))) })] }));
}
