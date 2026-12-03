import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { Link, useLocation } from "react-router";
import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, ChevronDown, KeyRound, MapPin, Minus, Pencil, RefreshCw, Trash2 } from "lucide-react";
import { api } from "../lib/api";
import { useActivity, useCan, useServers } from "../lib/hooks";
import { capabilityLabel, healthLabel, kindLabel, requirementLabel, scopeLabel } from "../lib/labels";
import { Button, Card, ErrorText, Field, PageTitle } from "../components/Form";
import { ConnectionBadge, HealthIcon, KindMark } from "../components/ServerBits";
import { UpdateBadge } from "../components/UpdateBadge";
import { ServerManage } from "../components/ServerManage";
import { useFlag } from "../lib/preferences";
function AddButtons() {
    return (_jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsxs(Link, { to: "/servers/add/plex", className: "inline-flex min-h-11 items-center gap-2 rounded-lg bg-amber-400 px-4 text-sm font-semibold text-slate-950 hover:bg-amber-300", children: [_jsx(KindMark, { kind: "plex", className: "size-5" }), " Add Plex"] }), _jsxs(Link, { to: "/servers/add/silo", className: "inline-flex min-h-11 items-center gap-2 rounded-lg bg-sky-500 px-4 text-sm font-semibold text-slate-950 hover:bg-sky-400", children: [_jsx(KindMark, { kind: "silo", className: "size-5" }), " Add Silo"] })] }));
}
/// Lets the person give Stark the Plex server's address on their network, so it doesn't fall
/// back to relay (common when Plex runs in Docker and reports an address Stark can't reach).
function PlexAddressForm({ server, onDone }) {
    const queryClient = useQueryClient();
    const current = server.probes.find((probe) => probe.connection.manual && probe.connection.url.startsWith("http:"))?.connection.url
        ?? server.probes.find((probe) => probe.connection.manual)?.connection.url;
    const [address, setAddress] = useState(current ?? "");
    const save = useMutation({
        mutationFn: (value) => api.setServerAddress(server.id, value),
        onSuccess: async () => {
            await queryClient.invalidateQueries({ queryKey: ["servers"] });
            onDone();
        },
    });
    function submit(event) {
        event.preventDefault();
        save.mutate(address.trim() || null);
    }
    return (_jsxs("form", { onSubmit: submit, className: "mt-4 space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800", children: [_jsx(Field, { label: "Address on your network", value: address, onChange: (event) => setAddress(event.target.value), placeholder: "192.168.1.50:32400", autoCapitalize: "none", spellCheck: false, inputMode: "url", hint: "The IP address or host name Stark can reach Plex at, with the port (32400 by default). Stark checks that this server answers there before saving." }), _jsx(ErrorText, { error: save.error }), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Button, { type: "submit", disabled: save.isPending, children: save.isPending ? "Checking…" : "Save address" }), current && (_jsx(Button, { type: "button", variant: "secondary", disabled: save.isPending, onClick: () => save.mutate(null), children: "Remove address" })), _jsx(Button, { type: "button", variant: "secondary", onClick: onDone, children: "Cancel" })] })] }));
}
/// Silo issues live-connection tickets only to keys with a monitoring scope, not to the
/// full-access key Stark uses for everything else, so a second, narrow key can be added.
function SiloEventsKeyForm({ server, keySet, onDone }) {
    const queryClient = useQueryClient();
    const [key, setKey] = useState("");
    const save = useMutation({
        mutationFn: (value) => api.setSiloEventsKey(server.id, value),
        onSuccess: async () => {
            await queryClient.invalidateQueries({ queryKey: ["live", server.id] });
            onDone();
        },
    });
    function submit(event) {
        event.preventDefault();
        if (key.trim())
            save.mutate(key.trim());
    }
    return (_jsxs("form", { onSubmit: submit, className: "mt-4 space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800", children: [_jsx(Field, { label: "Live events key", type: "password", value: key, onChange: (event) => setKey(event.target.value), autoComplete: "off", spellCheck: false, hint: "In Silo, open API keys, create a key with only the admin:monitor:read scope, and paste it here. Stark uses it only to open Silo's live connection, so Silo tells Stark about stream changes instead of Stark asking. Stark checks the key before saving." }), _jsx(ErrorText, { error: save.error }), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Button, { type: "submit", disabled: save.isPending || !key.trim(), children: save.isPending ? "Checking…" : "Save key" }), keySet && (_jsx(Button, { type: "button", variant: "secondary", disabled: save.isPending, onClick: () => save.mutate(null), children: "Remove key" })), _jsx(Button, { type: "button", variant: "secondary", onClick: onDone, children: "Cancel" })] })] }));
}
/// Sets or clears the friendly name shown everywhere instead of the server's own name.
function RenameForm({ server, onDone }) {
    const queryClient = useQueryClient();
    const hasFriendly = server.reportedName !== undefined;
    const [name, setName] = useState(hasFriendly ? server.name : "");
    const save = useMutation({
        mutationFn: (value) => api.setServerName(server.id, value),
        onSuccess: async () => {
            await queryClient.invalidateQueries({ queryKey: ["servers"] });
            onDone();
        },
    });
    function submit(event) {
        event.preventDefault();
        save.mutate(name.trim() || null);
    }
    return (_jsxs("form", { onSubmit: submit, className: "mt-4 space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800", children: [_jsx(Field, { label: "Friendly name", value: name, onChange: (event) => setName(event.target.value), maxLength: 60, placeholder: server.reportedName ?? server.name, hint: `Shown everywhere in Stark. Leave it empty to use the server's own name, ${server.reportedName ?? server.name}.` }), _jsx(ErrorText, { error: save.error }), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Button, { type: "submit", disabled: save.isPending, children: save.isPending ? "Saving…" : "Save name" }), hasFriendly && (_jsx(Button, { type: "button", variant: "secondary", disabled: save.isPending, onClick: () => save.mutate(null), children: "Use the server's own name" })), _jsx(Button, { type: "button", variant: "secondary", onClick: onDone, children: "Cancel" })] })] }));
}
function ServerCard({ server }) {
    const admin = useCan("admin");
    const canManage = useCan("server_management");
    const canSee = useCan("server_details");
    const [editingAddress, setEditingAddress] = useState(false);
    const [renaming, setRenaming] = useState(false);
    const [settingKey, setSettingKey] = useState(false);
    // Open or closed per server, remembered in this browser. A closed card stops its tabs asking.
    const [open, setOpen] = useFlag(`stark.servers.open.${server.id}`, true);
    // Opened from the header's Servers menu: open this card and bring it into view.
    const { hash } = useLocation();
    const target = hash === `#server-${encodeURIComponent(server.id)}`;
    useEffect(() => {
        if (!target)
            return;
        setOpen(true);
        document.getElementById(`server-${server.id}`)?.scrollIntoView({ behavior: "smooth", block: "start" });
        // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [target, hash]);
    const queryClient = useQueryClient();
    const live = useQuery({
        queryKey: ["live", server.id],
        queryFn: () => api.liveConnection(server.id),
        enabled: server.kind === "silo" || server.kind === "plex",
        refetchInterval: 30_000,
    });
    const updates = useQuery({ queryKey: ["updates"], queryFn: api.updates, staleTime: 5 * 60_000 });
    const update = updates.data?.servers.find((entry) => entry.serverID === server.id);
    const refresh = useMutation({
        mutationFn: () => api.refreshServer(server.id),
        onSuccess: () => queryClient.invalidateQueries({ queryKey: ["servers"] }),
    });
    const remove = useMutation({
        mutationFn: () => api.removeServer(server.id),
        onSuccess: () => queryClient.invalidateQueries({ queryKey: ["servers"] }),
    });
    function confirmRemove() {
        // A native confirm is fine here: it blocks only this tab, and removal cannot be undone.
        if (window.confirm(`Remove ${server.name} from Stark? Its stored credential is deleted.`))
            remove.mutate();
    }
    const checked = server.checkedAt ? new Date(server.checkedAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : null;
    return (_jsxs(Card, { children: [_jsxs("div", { className: "flex items-start gap-3", children: [_jsx(KindMark, { kind: server.kind, className: "size-10" }), _jsxs("div", { className: "min-w-0 flex-1", children: [_jsx("div", { className: "flex flex-wrap items-center gap-2", children: _jsx("h2", { className: "truncate text-base font-semibold", children: server.name }) }), _jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: [kindLabel[server.kind], server.reportedName ? ` · ${server.reportedName}` : ""] }), _jsxs("p", { className: "mt-1 flex flex-wrap items-center gap-2 text-sm", children: [_jsxs("span", { children: [_jsx("span", { className: "text-slate-500", children: "Version" }), " ", server.version ?? "unknown"] }), updates.data?.settings.enabled ? (_jsx(UpdateBadge, { update: update, serverName: server.name })) : (_jsx(Link, { to: "/settings", className: "text-xs text-slate-500 underline decoration-slate-300 underline-offset-2 dark:decoration-slate-600", children: "Update checks are off" }))] }), _jsxs("div", { className: "mt-2 flex flex-wrap items-center gap-2 text-sm", children: [_jsx(HealthIcon, { health: server.health }), _jsx("span", { children: healthLabel[server.health] }), _jsx(ConnectionBadge, { server: server }), checked && _jsxs("span", { className: "text-xs text-slate-500", children: ["Checked ", checked] })] })] }), _jsx("button", { type: "button", onClick: () => setOpen(!open), "aria-expanded": open, "aria-label": open ? `Close ${server.name}` : `Open ${server.name}`, title: open ? "Close" : "Open", className: "-mr-2 -mt-1 flex size-11 shrink-0 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500 dark:hover:bg-slate-800", children: _jsx(ChevronDown, { className: `size-5 transition-transform ${open ? "rotate-180" : ""}`, "aria-hidden": "true" }) })] }), server.message && _jsx("p", { className: "mt-3 rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200", children: server.message }), open && (_jsxs(_Fragment, { children: [server.capabilities.length > 0 && (_jsxs("details", { className: "mt-4", children: [_jsxs("summary", { className: "cursor-pointer select-none py-1 text-xs font-semibold uppercase tracking-wide text-slate-500", children: ["What Stark can do here (", server.capabilities.filter((c) => c.available).length, " of ", server.capabilities.length, ")"] }), _jsx("ul", { className: "mt-2 grid gap-x-4 gap-y-1.5 sm:grid-cols-2", children: server.capabilities.map((capability) => (_jsxs("li", { className: "flex items-start gap-2 text-sm", children: [capability.available ? (_jsx(Check, { className: "mt-0.5 size-4 shrink-0 text-emerald-500", "aria-label": "Available" })) : (_jsx(Minus, { className: "mt-0.5 size-4 shrink-0 text-slate-400", "aria-label": "Unavailable" })), _jsxs("span", { className: capability.available ? "" : "text-slate-500", children: [capabilityLabel[capability.capability] ?? capability.capability, !capability.available && capability.requirement && (_jsx("span", { className: `ml-2 rounded-full px-2 py-0.5 text-xs font-medium ${capability.requirement === "plexPass"
                                                        ? "bg-amber-100 text-amber-900 dark:bg-amber-500/20 dark:text-amber-200"
                                                        : "bg-slate-100 text-slate-700 dark:bg-slate-800 dark:text-slate-300"}`, children: requirementLabel[capability.requirement] }))] })] }, capability.capability))) })] })), (canManage || canSee) && _jsx(ServerManage, { server: server }), server.probes.length > 0 && (_jsxs("details", { className: "mt-4 text-sm", children: [_jsxs("summary", { className: "cursor-pointer select-none py-1 font-medium text-slate-600 dark:text-slate-400", children: ["Connections tried (", server.probes.length, ")"] }), _jsx("ul", { className: "mt-2 space-y-1.5", children: server.probes.map((probe) => (_jsxs("li", { className: "flex flex-wrap items-baseline gap-x-2 break-all", children: [_jsx("span", { className: "font-medium", children: probe.connection.manual ? "Your address" : scopeLabel[probe.connection.scope] }), _jsx("code", { className: "text-xs text-slate-600 dark:text-slate-400", children: probe.connection.url }), _jsx("span", { className: probe.latencyMilliseconds !== undefined ? "text-emerald-600 dark:text-emerald-400" : "text-rose-600 dark:text-rose-400", children: probe.latencyMilliseconds !== undefined ? `${probe.latencyMilliseconds} ms` : probe.failure ?? "Failed" })] }, probe.connection.url))) })] })), editingAddress && _jsx(PlexAddressForm, { server: server, onDone: () => setEditingAddress(false) }), renaming && _jsx(RenameForm, { server: server, onDone: () => setRenaming(false) }), live.data && (server.health === "online" || server.health === "degraded") && (_jsx("p", { className: `mt-3 text-sm ${live.data.refused ? "text-amber-800 dark:text-amber-200" : "text-slate-600 dark:text-slate-400"}`, children: live.data.live
                            ? "Live connection open: the server tells Stark about stream changes as they happen."
                            : live.data.refused
                                ? server.kind === "silo"
                                    ? "Silo refused Stark's live connection, so Stark checks for changes by polling. Add a live events key to fix this."
                                    : "Plex refused Stark's live connection, so Stark checks for changes by polling."
                                : "Live connection not open yet. Stark checks for changes by polling meanwhile." })), settingKey && _jsx(SiloEventsKeyForm, { server: server, keySet: live.data?.eventsKeySet ?? false, onDone: () => setSettingKey(false) }), _jsx(ErrorText, { error: refresh.error ?? remove.error }), _jsxs("div", { className: "mt-4 flex flex-wrap gap-2", children: [admin && server.kind === "plex" && !editingAddress && (_jsxs(Button, { variant: "secondary", onClick: () => setEditingAddress(true), children: [_jsx(MapPin, { className: "size-4", "aria-hidden": "true" }), " Set address"] })), admin && server.kind === "silo" && !settingKey && (_jsxs(Button, { variant: "secondary", onClick: () => setSettingKey(true), children: [_jsx(KeyRound, { className: "size-4", "aria-hidden": "true" }), " ", live.data?.eventsKeySet ? "Change live events key" : "Add live events key"] })), admin && !renaming && (_jsxs(Button, { variant: "secondary", onClick: () => setRenaming(true), children: [_jsx(Pencil, { className: "size-4", "aria-hidden": "true" }), " Rename"] })), _jsxs(Button, { variant: "secondary", onClick: () => refresh.mutate(), disabled: refresh.isPending, children: [_jsx(RefreshCw, { className: `size-4 ${refresh.isPending ? "animate-spin" : ""}`, "aria-hidden": "true" }), " Check now"] }), admin && (_jsxs(Button, { variant: "danger", onClick: confirmRemove, disabled: remove.isPending, children: [_jsx(Trash2, { className: "size-4", "aria-hidden": "true" }), " Remove"] }))] })] }))] }));
}
function bandwidth(kbps) {
    if (kbps >= 1000)
        return `${(kbps / 1000).toFixed(1)} Mbps`;
    return `${kbps} kbps`;
}
/// Plex's background transcodes (Optimize, Downloads, Sync), read every 30 seconds while this
/// page is open. Silo has none.
function Conversions({ server }) {
    const canSee = useCan("server_details");
    const canManage = useCan("server_management");
    const allowed = canSee || canManage;
    const query = useQuery({
        queryKey: ["conversions", server.id],
        queryFn: () => api.conversions(server.id),
        enabled: allowed && server.kind === "plex" && server.health !== "offline",
        refetchInterval: 30_000,
    });
    if (server.kind !== "plex")
        return _jsx("span", { className: "text-xs text-slate-500", title: "Silo has no background conversions", children: _jsx(Short, { full: "Not available", short: "N/A" }) });
    if (!query.data || query.data.problem)
        return _jsx("span", { title: query.data?.problem, children: "\u2013" });
    return _jsx("span", { title: query.data.items.map((item) => (item.progress !== undefined ? `${Math.round(item.progress)}%` : "")).filter(Boolean).join(", "), children: query.data.count });
}
/// What each server is doing now, from the Now Playing data Stark already has. Asks no server.
/// A column heading that shortens on phones so the overview fits without scrolling.
function Short({ full, short }) {
    return (_jsxs(_Fragment, { children: [_jsx("span", { className: "hidden sm:inline", children: full }), _jsx("abbr", { title: full, className: "no-underline sm:hidden", children: short })] }));
}
function ServersOverview({ servers }) {
    const activity = useActivity();
    const byServer = new Map((activity.data?.servers ?? []).map((entry) => [entry.serverID, entry]));
    return (_jsxs(Card, { className: "mb-4", children: [_jsx("h2", { className: "mb-3 text-xs font-semibold uppercase tracking-wide text-slate-500", children: "Overview" }), _jsx("div", { className: "overflow-x-auto", children: _jsxs("table", { className: "w-full text-sm", children: [_jsx("thead", { children: _jsxs("tr", { className: "text-left text-xs text-slate-500", children: [_jsx("th", { scope: "col", className: "pb-2 pr-3 font-medium", children: "Server" }), _jsx("th", { scope: "col", className: "pb-2 pr-3 text-right font-medium", children: "Streams" }), _jsx("th", { scope: "col", className: "pb-2 pr-3 text-right font-medium", children: _jsx(Short, { full: "Transcodes", short: "Transc." }) }), _jsx("th", { scope: "col", className: "pb-2 pr-3 text-right font-medium", children: _jsx(Short, { full: "Conversions", short: "Conv." }) }), _jsx("th", { scope: "col", className: "pb-2 text-right font-medium", children: "Bandwidth" })] }) }), _jsx("tbody", { className: "divide-y divide-slate-100 dark:divide-slate-800", children: servers.map((server) => {
                                const sessions = byServer.get(server.id)?.sessions ?? [];
                                const transcodes = sessions.filter((session) => session.decision === "transcode").length;
                                const kbps = sessions.reduce((total, session) => total + (session.bitrateKbps ?? 0), 0);
                                const known = byServer.has(server.id) && !byServer.get(server.id)?.problem;
                                return (_jsxs("tr", { children: [_jsx("th", { scope: "row", className: "py-2 pr-3 text-left font-medium", children: _jsxs("span", { className: "flex min-w-0 items-center gap-2", children: [_jsx(KindMark, { kind: server.kind }), _jsx("span", { className: "truncate", children: server.name })] }) }), _jsx("td", { className: "py-2 pr-3 text-right tabular-nums", children: known ? sessions.length : "–" }), _jsx("td", { className: "py-2 pr-3 text-right tabular-nums", children: known ? transcodes : "–" }), _jsx("td", { className: "py-2 pr-3 text-right tabular-nums", children: _jsx(Conversions, { server: server }) }), _jsx("td", { className: "py-2 text-right tabular-nums", children: known ? bandwidth(kbps) : "–" })] }, server.id));
                            }) })] }) })] }));
}
export function ServersPage() {
    const servers = useServers();
    const admin = useCan("admin");
    const list = servers.data?.servers ?? [];
    return (_jsxs("div", { className: "mx-auto max-w-5xl", children: [_jsx(PageTitle, { action: admin && list.length > 0 ? _jsx(AddButtons, {}) : undefined, children: "Servers" }), _jsx(ErrorText, { error: servers.error }), servers.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Loading servers\u2026" }), servers.isSuccess && list.length === 0 && (_jsxs(Card, { children: [_jsx("h2", { className: "text-base font-semibold", children: "Connect your first server" }), _jsx("p", { className: "mt-1 text-sm text-slate-600 dark:text-slate-400", children: "Stark watches Plex and Silo servers. For Plex, sign in with your Plex account; Stark then connects to your server directly on your network and only uses Plex's relay as a last resort. For Silo, you'll need an admin API key so Stark can read logs and CPU statistics." }), admin && (_jsx("div", { className: "mt-4", children: _jsx(AddButtons, {}) }))] })), list.length > 0 && _jsx(ServersOverview, { servers: list }), _jsx("div", { className: "grid items-start gap-4 xl:grid-cols-2", children: list.map((server) => (_jsx("div", { id: `server-${server.id}`, className: "scroll-mt-24", children: _jsx(ServerCard, { server: server }) }, server.id))) })] }));
}
