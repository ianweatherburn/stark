import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useState } from "react";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Button, ErrorText, Field, PageTitle, Toggle } from "../components/Form";
import { Section } from "../components/Section";
import { NotificationSettings } from "./Alerts";
import { useCan, useServers } from "../lib/hooks";
import { PinForm, PlexProfileForm, StarkUsersSettings } from "./StarkUsers";
import { clearAllSearchHistory, searchHistoryLimitKey, searchHistoryLimits, streamDetailsKey, suggestionsKey, useChoice, useFlag } from "../lib/preferences";
import { ThemePicker } from "../components/ThemePicker";
import { KindMark } from "../components/ServerBits";
import { UpdateBadge } from "../components/UpdateBadge";
import { LinkSettingsForm } from "../components/ExternalLinks";
import { Loader2, RefreshCw } from "lucide-react";
/// "all up to date", or how many servers have an update, after Check now.
function checkSummary(updates) {
    const behind = updates.filter((u) => u.upToDate === false).length;
    const failed = updates.filter((u) => u.problem).length;
    if (failed > 0 && behind === 0)
        return `${failed} ${failed === 1 ? "check" : "checks"} failed, see below`;
    if (behind === 0)
        return "everything is up to date";
    return `${behind} ${behind === 1 ? "server has" : "servers have"} an update`;
}
/// Settings > Update monitoring: whether Stark checks for new Plex and Silo versions.
function UpdateMonitoring() {
    const queryClient = useQueryClient();
    const servers = useServers();
    const report = useQuery({ queryKey: ["updates"], queryFn: api.updates });
    const save = useMutation({
        mutationFn: (settings) => api.saveUpdateSettings(settings),
        onSuccess: (data) => queryClient.setQueryData(["updates"], data),
    });
    const check = useMutation({ mutationFn: api.checkUpdates, onSuccess: (data) => queryClient.setQueryData(["updates"], data) });
    const settings = report.data?.settings ?? { enabled: false, plexChannel: "public" };
    const hasPlex = servers.data?.servers.some((s) => s.kind === "plex") ?? false;
    const byID = new Map((servers.data?.servers ?? []).map((s) => [s.id, s]));
    const busy = save.isPending || check.isPending;
    return (_jsxs("div", { className: "space-y-3", children: [_jsx(Toggle, { label: "Check for media server updates", checked: settings.enabled, disabled: busy, onChange: (enabled) => save.mutate({ ...settings, enabled }) }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "Once a day, Stark checks plex.tv for a newer Plex Media Server and compares Silo's build with the newest Silo image published on GitHub. Neither check asks your servers anything. Turn on the Update available alert to hear about it." }), hasPlex && (_jsxs("fieldset", { disabled: !settings.enabled || busy, className: "disabled:opacity-50", children: [_jsx("legend", { className: "mb-1 text-sm font-medium", children: "Plex release channel" }), _jsx("div", { className: "inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700", role: "group", children: ["public", "beta"].map((channel) => (_jsx("button", { type: "button", "aria-pressed": settings.plexChannel === channel, onClick: () => save.mutate({ ...settings, plexChannel: channel }), className: `min-h-10 rounded-md px-3 font-medium ${settings.plexChannel === channel ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"}`, children: channel === "public" ? "Public" : "Beta (Plex Pass)" }, channel))) })] })), settings.enabled && (_jsxs(_Fragment, { children: [_jsx("ul", { className: "space-y-2", children: (report.data?.servers ?? []).map((update) => {
                            const server = byID.get(update.serverID);
                            return (_jsxs("li", { className: "flex flex-wrap items-center gap-2 text-sm", children: [server && _jsx(KindMark, { kind: server.kind }), _jsx("span", { className: "font-medium", children: server?.name ?? "Server" }), _jsx("span", { className: "text-slate-500", children: update.current }), _jsx(UpdateBadge, { update: update, serverName: server?.name }), server?.kind === "silo" && update.latest && _jsxs("span", { className: "text-xs text-slate-500", children: ["Newest image: ", update.latest] }), server?.kind === "silo" && (update.pendingCommits ?? 0) > 0 && (_jsxs("span", { className: "w-full text-xs text-slate-500", children: ["Silo's main branch has ", update.pendingCommits, " newer ", update.pendingCommits === 1 ? "commit" : "commits", " without an image yet."] })), update.problem && _jsx("span", { className: "w-full text-xs text-amber-700 dark:text-amber-300", children: update.problem })] }, update.serverID));
                        }) }), _jsxs("div", { className: "flex flex-wrap items-center gap-3", children: [_jsx(Button, { variant: "secondary", onClick: () => check.mutate(), disabled: busy, children: check.isPending ? _jsxs(_Fragment, { children: [_jsx(Loader2, { className: "size-4 animate-spin", "aria-hidden": "true" }), " Checking\u2026"] }) : _jsxs(_Fragment, { children: [_jsx(RefreshCw, { className: "size-4", "aria-hidden": "true" }), " Check now"] }) }), _jsx("span", { className: "text-xs text-slate-500", role: "status", "aria-live": "polite", children: check.isPending
                                    ? "Asking plex.tv and GitHub…"
                                    : check.isSuccess && report.data?.lastCheck
                                        ? `Checked just now: ${checkSummary(report.data.servers)}`
                                        : report.data?.lastCheck
                                            ? `Last checked ${new Date(report.data.lastCheck).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}`
                                            : "" })] })] })), _jsx(ErrorText, { error: report.error ?? save.error ?? check.error })] }));
}
export function SettingsPage() {
    const me = useQuery({ queryKey: ["me"], queryFn: api.me });
    const admin = useCan("admin");
    const queryClient = useQueryClient();
    const navigate = useNavigate();
    const [current, setCurrent] = useState("");
    const [next, setNext] = useState("");
    const [confirm, setConfirm] = useState("");
    const [localError, setLocalError] = useState(null);
    const [done, setDone] = useState(false);
    const change = useMutation({
        mutationFn: () => api.changePassword(current, next),
        onSuccess: () => {
            setDone(true);
            setCurrent("");
            setNext("");
            setConfirm("");
        },
    });
    function submit(event) {
        event.preventDefault();
        setLocalError(null);
        setDone(false);
        if (next.length < 12)
            return setLocalError("Use a password of at least 12 characters.");
        if (next !== confirm)
            return setLocalError("The new passwords don't match.");
        change.mutate();
    }
    async function signOut() {
        await api.logout().catch(() => undefined);
        queryClient.clear();
        navigate("/login", { replace: true });
    }
    const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });
    const servers = useServers();
    const [showDetails, setShowDetails] = useFlag(streamDetailsKey, true);
    const [showSuggestions, setShowSuggestions] = useFlag(suggestionsKey, true);
    const [historyLimit, setHistoryLimit] = useChoice(searchHistoryLimitKey, searchHistoryLimits, "10");
    const [historyCleared, setHistoryCleared] = useState(false);
    const serverCount = servers.data?.servers.length ?? 0;
    return (_jsxs("div", { className: "mx-auto max-w-2xl space-y-3", children: [_jsx(PageTitle, { children: "Settings" }), _jsxs(Section, { id: "appearance", title: "Appearance", summary: "Light, dark or auto", defaultOpen: true, children: [_jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "Auto follows your device's light or dark setting. Saved for this browser." }), _jsx(ThemePicker, {})] }), _jsxs(Section, { id: "playing", title: "Playing", summary: "What Now Playing shows", children: [_jsxs("div", { children: [_jsx(Toggle, { label: "Show stream details", checked: showDetails, onChange: setShowDetails }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "Video, audio, container, stream and address under each stream's progress bar. The arrow under any stream opens or closes them on every stream until you leave Stark. Saved for this browser." })] }), _jsxs("div", { children: [_jsx(Toggle, { label: "Show Just added", checked: showSuggestions, onChange: setShowSuggestions }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "The 10 newest shows and movies on each server, under the streams on Now Playing. Its line closes and opens it. Read from each server at most every 10 minutes, and not at all while it's closed or turned off. Saved for this browser." })] })] }), _jsxs(Section, { id: "search", title: "Search", summary: historyLimit === "0" ? "History off" : `Remembers ${historyLimit} searches`, children: [_jsx("label", { className: "block text-sm font-medium", htmlFor: "search-history-limit", children: "Search history" }), _jsx("select", { id: "search-history-limit", value: historyLimit, onChange: (event) => {
                            setHistoryLimit(event.target.value);
                            if (event.target.value === "0")
                                clearAllSearchHistory();
                        }, className: "min-h-11 w-full max-w-xs rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950", children: searchHistoryLimits.map((limit) => (_jsx("option", { value: limit, children: limit === "0" ? "Off" : `Last ${limit} searches` }, limit))) }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "The clock in the search field lists your recent searches; tap one to search for it again. A search is remembered when you press Enter or open one of its results. Saved for this browser, separately for each person using Stark on it. Off forgets them all." }), _jsxs("div", { className: "flex items-center gap-3", children: [_jsx(Button, { type: "button", variant: "secondary", onClick: () => { clearAllSearchHistory(); setHistoryCleared(true); }, children: "Clear search history" }), historyCleared && _jsx("span", { className: "text-sm text-slate-500", role: "status", children: "Cleared." })] })] }), admin && (_jsxs(_Fragment, { children: [_jsx(Section, { id: "links", title: "Links", summary: "IMDb, TMDb, TVDB, Rotten Tomatoes, Open in Plex or Silo", children: _jsx(LinkSettingsForm, {}) }), _jsx(Section, { id: "notifications", title: "Notifications", summary: "Alerts, Apprise and the Plex webhook", children: _jsx(NotificationSettings, {}) }), _jsx(Section, { id: "updates", title: "Update monitoring", summary: "Check for new Plex and Silo versions", children: _jsx(UpdateMonitoring, {}) }), _jsx(Section, { id: "starkUsers", title: "Stark users", summary: "Who can use Stark, admins, admin-only functions", children: _jsx(StarkUsersSettings, {}) })] })), _jsxs(Section, { id: "account", title: "Account", summary: me.data?.localNetwork ? "Local network, no sign-in" : `${me.data?.name ?? me.data?.username ?? "…"}${me.data?.owner ? " (owner)" : me.data?.admin ? " (admin)" : ""}`, children: [me.data?.localNetwork ? (_jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: ["This device is on your local network, so it uses Stark as ", _jsx("strong", { children: me.data.username ?? "the owner" }), " without signing in. Devices elsewhere still sign in. Change the networks with ", _jsx("code", { children: "STARK_LOCAL_NETWORKS" }), ". Once you allow anyone else in Stark users, devices here pick a profile instead."] })) : (_jsxs("div", { children: [_jsxs("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: ["Signed in as ", _jsx("strong", { children: me.data?.name ?? me.data?.username ?? "…" }), me.data?.owner ? " (owner)" : me.data?.admin ? " (admin)" : "", "."] }), _jsxs("div", { className: "mt-3 flex flex-wrap gap-2", children: [_jsx(Button, { variant: "secondary", onClick: signOut, children: "Switch user" }), _jsx(Button, { variant: "secondary", onClick: signOut, children: "Sign out" })] })] })), _jsx(PlexProfileForm, {}), _jsx(PinForm, {}), me.data?.owner && _jsxs("form", { onSubmit: submit, className: "space-y-4", children: [_jsx("h3", { className: "text-sm font-semibold", children: "Change password" }), _jsx(Field, { label: "Current password", type: "password", value: current, onChange: (event) => setCurrent(event.target.value), autoComplete: "current-password", required: true }), _jsx(Field, { label: "New password", type: "password", value: next, onChange: (event) => setNext(event.target.value), autoComplete: "new-password", minLength: 12, required: true, hint: "At least 12 characters." }), _jsx(Field, { label: "Confirm new password", type: "password", value: confirm, onChange: (event) => setConfirm(event.target.value), autoComplete: "new-password", required: true }), _jsx(ErrorText, { error: localError ?? change.error }), done && _jsx("p", { className: "text-sm text-emerald-700 dark:text-emerald-300", children: "Password changed. Other signed-in browsers were signed out." }), _jsx(Button, { type: "submit", disabled: change.isPending, children: change.isPending ? "Saving…" : "Change password" })] })] }), _jsxs(Section, { id: "system", title: "System", summary: version.data ? `Stark ${version.data.version}${version.data.build ? ` build ${version.data.build}` : ""}` : "Version and servers", children: [_jsxs("dl", { className: "space-y-1 text-sm", children: [_jsxs("div", { className: "flex gap-3", children: [_jsx("dt", { className: "w-28 shrink-0 text-slate-500", children: "Version" }), _jsx("dd", { children: version.data ? `${version.data.version}${version.data.build ? ` build ${version.data.build}` : ""}` : "…" })] }), _jsxs("div", { className: "flex gap-3", children: [_jsx("dt", { className: "w-28 shrink-0 text-slate-500", children: "Servers" }), _jsx("dd", { children: serverCount === 1 ? "1 server" : `${serverCount} servers` })] }), me.data?.address && (_jsxs("div", { className: "flex gap-3", children: [_jsx("dt", { className: "w-28 shrink-0 text-slate-500", children: "This device" }), _jsxs("dd", { children: [_jsx("code", { children: me.data.address }), me.data.localNetwork ? " (local network)" : ""] })] }))] }), _jsxs("div", { className: "flex flex-wrap gap-4 text-sm font-medium", children: [_jsx(Link, { to: "/servers", className: "inline-flex min-h-11 items-center text-sky-600 dark:text-sky-400", children: "Servers" }), _jsx(Link, { to: "/about", className: "inline-flex min-h-11 items-center text-sky-600 dark:text-sky-400", children: "About and changelog" })] })] })] }));
}
