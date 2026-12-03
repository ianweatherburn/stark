import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useEffect, useId, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, ChevronDown, Copy, KeyRound, Send } from "lucide-react";
import { api } from "../lib/api";
import { Navigate } from "react-router";
import { Button, ErrorText, Field, Toggle } from "../components/Form";
import { useFlag } from "../lib/preferences";
/// One group in Settings > Notifications that opens and closes, remembered in this browser.
function Fold({ id, title, summary, children }) {
    const [open, setOpen] = useFlag(`stark.settings.notifications.${id}`, false);
    const panel = useId();
    return (_jsxs("section", { className: "rounded-lg border border-slate-200 dark:border-slate-800", children: [_jsx("h3", { children: _jsxs("button", { type: "button", onClick: () => setOpen(!open), "aria-expanded": open, "aria-controls": panel, className: "flex min-h-12 w-full items-center gap-3 rounded-lg px-3 py-2 text-left hover:bg-slate-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500 dark:hover:bg-slate-800/60", children: [_jsxs("span", { className: "min-w-0 flex-1", children: [_jsx("span", { className: "block text-sm font-semibold", children: title }), summary && _jsx("span", { className: "block truncate text-xs text-slate-500", children: summary })] }), _jsx(ChevronDown, { className: `size-4 shrink-0 text-slate-500 transition-transform ${open ? "rotate-180" : ""}`, "aria-hidden": "true" })] }) }), open && (_jsx("div", { id: panel, className: "border-t border-slate-200 px-3 py-3 dark:border-slate-800", children: children }))] }));
}
const sourceInfo = {
    streams: { title: "Streams", help: "Plex and Silo. Stark sees these from Now Playing, so they need no Plex Pass." },
    health: { title: "Servers", help: "Plex and Silo. From Stark's own check of each server every minute." },
    resources: { title: "Server resources", help: "Plex (Plex Pass) and Silo. While one of these is on, Stark reads the server's CPU, memory and disks every 30 seconds on Silo and every minute on Plex, even with nobody looking." },
    plexWebhook: { title: "Plex webhooks", help: "Plex only. Needs Plex Pass and the webhook set up below." },
    ratings: {
        title: "Ratings, hearts and collections",
        help: "Plex and Silo. Sent when you rate a title, tap the heart (Plex Watchlist or Silo Favorites) or add a title to or remove it from a collection in Stark. These start on. Other people's Plex ratings come from Plex webhooks below.",
    },
    maintenance: {
        title: "Scans and tasks",
        help: "Plex and Silo. Plex reports these on the live connection Stark already has open. For Silo, Stark reads its task list once a minute while one of these is on.",
    },
};
function AlertRow({ alert, appriseConfigured, onChange, saving }) {
    return (_jsxs("div", { className: "flex flex-col gap-1 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-4", children: [_jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "font-medium", children: alert.label }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: alert.help })] }), _jsxs("div", { className: "flex shrink-0 gap-4", children: [_jsx(Toggle, { label: "Apprise", checked: alert.apprise, disabled: saving || (!appriseConfigured && !alert.apprise), onChange: (apprise) => onChange({ apprise, events: alert.events }) }), _jsx(Toggle, { label: "Events", checked: alert.events, disabled: saving, onChange: (events) => onChange({ apprise: alert.apprise, events }) })] })] }));
}
function AlertChoices() {
    const queryClient = useQueryClient();
    const settings = useQuery({ queryKey: ["alertSettings"], queryFn: api.alertSettings });
    const update = useMutation({
        mutationFn: (changes) => api.updateAlerts(changes),
        onSuccess: (data) => queryClient.setQueryData(["alertSettings"], data),
    });
    const alerts = settings.data?.alerts ?? [];
    const appriseConfigured = settings.data?.appriseConfigured ?? false;
    function setAll(source, route) {
        update.mutate(Object.fromEntries(alerts.filter((alert) => alert.source === source).map((alert) => [alert.kind, route])));
    }
    return (_jsxs("div", { className: "space-y-2", children: [_jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: ["Most alerts are off until you turn them on; ratings, hearts and collections start on. Send each to Apprise, list it under Logs, Events, or both.", !appriseConfigured && " Apprise isn't set up, so only Events is available."] }), _jsx(ErrorText, { error: settings.error ?? update.error }), ["streams", "health", "resources", "maintenance", "ratings", "plexWebhook"].map((source) => {
                const group = alerts.filter((alert) => alert.source === source);
                if (group.length === 0)
                    return null;
                const on = group.filter((alert) => alert.apprise || alert.events).length;
                return (_jsxs(Fold, { id: source, title: sourceInfo[source].title, summary: on === 0 ? "All off" : `${on} of ${group.length} on`, children: [_jsxs("div", { className: "flex flex-wrap items-baseline justify-between gap-2", children: [_jsx("p", { className: "min-w-0 flex-1 text-xs text-slate-500", children: sourceInfo[source].help }), _jsxs("div", { className: "flex gap-3 text-xs", children: [_jsx("button", { className: "min-h-8 font-medium text-sky-600 dark:text-sky-400", onClick: () => setAll(source, { apprise: appriseConfigured, events: true }), children: "All on" }), _jsx("button", { className: "min-h-8 font-medium text-sky-600 dark:text-sky-400", onClick: () => setAll(source, { apprise: false, events: false }), children: "All off" })] })] }), _jsx("div", { className: "divide-y divide-slate-200 dark:divide-slate-800", children: group.map((alert) => (_jsx(AlertRow, { alert: alert, appriseConfigured: appriseConfigured, saving: update.isPending, onChange: (route) => update.mutate({ [alert.kind]: route }) }, alert.kind))) })] }, source));
            })] }));
}
function AppriseSettings() {
    const queryClient = useQueryClient();
    const settings = useQuery({ queryKey: ["notificationSettings"], queryFn: api.notifications });
    const [key, setKey] = useState("");
    const [tag, setTag] = useState("");
    useEffect(() => {
        if (settings.data) {
            setKey(settings.data.appriseKey);
            setTag(settings.data.appriseTag ?? "");
        }
    }, [settings.data]);
    const save = useMutation({
        mutationFn: () => api.updateNotifications(key.trim(), tag.trim() || null),
        onSuccess: (data) => queryClient.setQueryData(["notificationSettings"], data),
    });
    const posters = useMutation({
        mutationFn: (attachPosters) => api.setAttachPosters(attachPosters),
        onSuccess: (data) => queryClient.setQueryData(["notificationSettings"], data),
    });
    const test = useMutation({ mutationFn: api.testNotification });
    function submit(event) {
        event.preventDefault();
        test.reset();
        save.mutate();
    }
    if (settings.data && !settings.data.appriseConfigured) {
        return (_jsx(Fold, { id: "apprise", title: "Apprise", summary: "Not set up", children: _jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: ["Apprise is optional. To send alerts to your phone or chat apps, run the Apprise API container, set", " ", _jsx("code", { className: "rounded bg-slate-100 px-1 dark:bg-slate-800", children: "STARK_APPRISE_URL" }), " (for example", " ", _jsx("code", { className: "rounded bg-slate-100 px-1 dark:bg-slate-800", children: "http://apprise:8000" }), ") and restart Stark. The deployment guide explains each step."] }) }));
    }
    return (_jsxs(Fold, { id: "apprise", title: "Apprise", summary: settings.data ? `Key ${settings.data.appriseKey}${settings.data.appriseTag ? `, tag ${settings.data.appriseTag}` : ""}${settings.data.attachPosters ? ", with posters" : ""}` : undefined, children: [_jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: ["Stark sends alerts to ", _jsx("span", { className: "font-mono", children: settings.data?.appriseUrl ?? "…" }), " using the notification services saved in Apprise under the key below."] }), _jsxs("form", { onSubmit: submit, className: "mt-4 space-y-4", children: [_jsx(Field, { label: "Apprise configuration key", value: key, onChange: (event) => setKey(event.target.value), autoCapitalize: "none", spellCheck: false, required: true, hint: _jsxs(_Fragment, { children: ["The key you saved your services under in Apprise, the last part of ", _jsx("span", { className: "font-mono", children: "/notify/<key>" }), ". Apprise's own default is ", _jsx("span", { className: "font-mono", children: "apprise" }), "."] }) }), _jsx(Field, { label: "Tag (optional)", value: tag, onChange: (event) => setTag(event.target.value), autoCapitalize: "none", spellCheck: false, hint: "Only notify the services with this Apprise tag. Leave it empty to notify all of them." }), _jsx(ErrorText, { error: save.error ?? test.error }), test.data && (_jsx("p", { className: `text-sm ${test.data.sent ? "text-emerald-700 dark:text-emerald-300" : "text-amber-800 dark:text-amber-200"}`, children: test.data.message })), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Button, { type: "submit", disabled: save.isPending, children: save.isPending ? "Saving…" : save.isSuccess ? _jsxs(_Fragment, { children: [_jsx(Check, { className: "size-4", "aria-hidden": "true" }), " Saved"] }) : "Save" }), _jsxs(Button, { type: "button", variant: "secondary", disabled: test.isPending, onClick: () => test.mutate(), children: [_jsx(Send, { className: "size-4", "aria-hidden": "true" }), " ", test.isPending ? "Sending…" : "Send a test"] })] })] }), _jsxs("div", { className: "mt-4 border-t border-slate-200 pt-4 dark:border-slate-800", children: [_jsx(Toggle, { label: "Attach posters", checked: settings.data?.attachPosters ?? false, disabled: posters.isPending || !settings.data, onChange: (value) => posters.mutate(value) }), _jsx("p", { className: "mt-1 text-sm text-slate-600 dark:text-slate-400", children: "Adds the title's poster to Apprise messages about a movie or show: streams starting, pausing, resuming and stopping, and Plex's new in library, On Deck, watched and rated. Stark fetches the poster from your server and sends the image itself, so Apprise needs no access to Plex or Silo. Services that can't show images still get the text." }), _jsx(ErrorText, { error: posters.error })] })] }));
}
/// Copies text. `navigator.clipboard` needs HTTPS, so plain-HTTP LAN use falls back to the
/// selected text field.
async function copyText(text, input) {
    try {
        if (window.isSecureContext && navigator.clipboard) {
            await navigator.clipboard.writeText(text);
            return true;
        }
    }
    catch {
        // Fall through to the older method.
    }
    if (!input)
        return false;
    input.focus();
    input.select();
    try {
        return document.execCommand("copy");
    }
    catch {
        return false;
    }
}
function PlexWebhookSetup() {
    const queryClient = useQueryClient();
    const settings = useQuery({ queryKey: ["plexWebhook"], queryFn: api.plexWebhook, refetchInterval: 15_000 });
    const regenerate = useMutation({
        mutationFn: api.regeneratePlexWebhook,
        onSuccess: (data) => {
            queryClient.setQueryData(["plexWebhook"], data);
            setConfirming(false);
        },
    });
    const [copied, setCopied] = useState(null);
    const [confirming, setConfirming] = useState(false);
    const inputRef = useRef(null);
    const urlId = useId();
    const origin = settings.data?.publicOrigin ?? window.location.origin;
    const url = settings.data ? `${origin}${settings.data.path}` : "";
    const host = window.location.hostname;
    const localOnly = !settings.data?.publicOrigin && (host === "localhost" || host === "127.0.0.1" || host === "::1");
    const servers = settings.data?.servers ?? [];
    return (_jsxs(Fold, { id: "plexWebhook", title: "Plex webhook", summary: servers.some((server) => server.lastReceivedAt) ? "Receiving webhooks" : "No webhook received yet", children: [_jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "Plex webhooks are a Plex Pass feature. Plex sends them from your Plex server to this address, which contains a secret. Keep it private." }), _jsx("label", { htmlFor: urlId, className: "mt-4 mb-1 block text-sm font-medium", children: "Webhook URL" }), _jsxs("div", { className: "flex gap-2", children: [_jsx("input", { id: urlId, ref: inputRef, readOnly: true, value: url, onFocus: (event) => event.target.select(), className: "block min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-slate-50 px-3 font-mono text-sm dark:border-slate-700 dark:bg-slate-950" }), _jsxs(Button, { type: "button", variant: "secondary", disabled: !url, onClick: async () => setCopied(await copyText(url, inputRef.current)), "aria-label": "Copy webhook URL", children: [copied ? _jsx(Check, { className: "size-4", "aria-hidden": "true" }) : _jsx(Copy, { className: "size-4", "aria-hidden": "true" }), _jsx("span", { className: "hidden sm:inline", children: copied ? "Copied" : "Copy" })] })] }), copied === false && _jsx("p", { className: "mt-1 text-xs text-amber-800 dark:text-amber-200", children: "Your browser blocked copying. The address is selected; copy it yourself." }), localOnly && (_jsxs("p", { className: "mt-2 rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200", children: ["You opened Stark at ", host, ", which your Plex server can't reach. Open Stark at its network address (such as http://192.168.1.50:8080) and copy the URL from there."] })), _jsxs("ol", { className: "mt-4 list-decimal space-y-1 pl-5 text-sm text-slate-700 dark:text-slate-300", children: [_jsx("li", { children: "Copy the URL above." }), _jsx("li", { children: "In Plex Web, signed in as the server owner, open the user menu at the top right, choose Account, then Webhooks." }), _jsx("li", { children: "Choose Add Webhook, paste the URL and choose Save Changes." }), _jsx("li", { children: "Play something for a moment. The server below shows when Stark received its first webhook." })] }), servers.length > 0 && (_jsx("dl", { className: "mt-4 divide-y divide-slate-200 text-sm dark:divide-slate-800", children: servers.map((server) => (_jsxs("div", { className: "flex flex-wrap justify-between gap-2 py-2", children: [_jsx("dt", { className: "font-medium", children: server.name }), _jsxs("dd", { className: "text-right text-slate-600 dark:text-slate-400", children: [!server.hasPlexPass && _jsx("span", { className: "mr-2 rounded-full bg-amber-100 px-2 py-0.5 text-xs font-medium text-amber-900 dark:bg-amber-500/20 dark:text-amber-200", children: "Needs Plex Pass" }), server.lastReceivedAt
                                    ? `Last webhook ${new Date(server.lastReceivedAt).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })} (${server.lastEvent})`
                                    : "No webhook received yet"] })] }, server.id))) })), _jsxs("div", { className: "mt-4 border-t border-slate-200 pt-4 dark:border-slate-800", children: [confirming ? (_jsxs("div", { className: "space-y-2", children: [_jsx("p", { className: "text-sm", children: "The current URL stops working at once. You'll need to paste the new one into Plex." }), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Button, { variant: "danger", onClick: () => regenerate.mutate(), disabled: regenerate.isPending, children: regenerate.isPending ? "Changing…" : "Change the secret" }), _jsx(Button, { variant: "secondary", onClick: () => setConfirming(false), children: "Cancel" })] })] })) : (_jsxs(Button, { variant: "secondary", onClick: () => setConfirming(true), children: [_jsx(KeyRound, { className: "size-4", "aria-hidden": "true" }), " New secret"] })), _jsx(ErrorText, { error: settings.error ?? regenerate.error })] })] }));
}
/// Settings > Notifications: alerts, Apprise and the Plex webhook in one place.
export function NotificationSettings() {
    return (_jsxs("div", { className: "space-y-4", children: [_jsx(AlertChoices, {}), _jsx(AppriseSettings, {}), _jsx(PlexWebhookSetup, {})] }));
}
/// The old Alerts page now lives in Settings > Notifications; old links open it there.
export function AlertsPage() {
    const [, setOpen] = useFlag("stark.settings.notifications", false);
    useEffect(() => setOpen(true), []); // eslint-disable-line react-hooks/exhaustive-deps
    return _jsx(Navigate, { to: "/settings", replace: true });
}
