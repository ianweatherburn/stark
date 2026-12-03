import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useEffect, useState } from "react";
import { Link } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, BookUser, ChevronRight, Copy, KeyRound, Mail, Plus, Share2, Ticket, UserPlus } from "lucide-react";
import { api, } from "../lib/api";
import { useActiveServer, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Button, Card, ErrorText, Field, PageTitle, Toggle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { Sheet, iconButton } from "../components/Sheet";
// Manage Users: who each server is shared with, their libraries and restrictions, and invitations.
// Reads Plex (through plex.tv) or Silo only while this page is open.
export function ManageUsersPage() {
    const servers = useServers();
    const list = (servers.data?.servers ?? []).filter((s) => s.kind === "plex" || s.kind === "silo");
    const active = useActiveServer(list);
    const [editing, setEditing] = useState(null);
    const [inviting, setInviting] = useState(false);
    const query = useQuery({ queryKey: ["manage", active?.id], queryFn: () => api.manage(active.id), enabled: Boolean(active), staleTime: 30_000 });
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "flex items-center gap-2", children: [_jsx(Link, { to: "/users", className: `${iconButton} -ml-2`, "aria-label": "Back to Users", children: _jsx(ArrowLeft, { className: "size-5", "aria-hidden": "true" }) }), _jsx("div", { className: "min-w-0 flex-1", children: _jsx(PageTitle, { action: _jsxs("div", { className: "flex items-center gap-2", children: [_jsx(ServerPicker, { allowAll: false, servers: list }), active && query.data && (_jsx("button", { onClick: () => setInviting(true), className: `${iconButton} border border-slate-300 dark:border-slate-700`, "aria-label": "Invite friend", title: "Invite friend", children: _jsx(Plus, { className: "size-5", "aria-hidden": "true" }) }))] }), children: "Manage users" }) })] }), servers.isSuccess && list.length === 0 && (_jsx(Card, { children: _jsxs("p", { className: "text-sm", children: ["Add a Plex or Silo server first. ", _jsx(Link, { to: "/servers", className: "font-medium text-sky-600 dark:text-sky-400", children: "Servers" })] }) })), active && (_jsxs("p", { className: "flex items-center gap-1.5 text-sm text-slate-600 dark:text-slate-400", children: [_jsx(KindMark, { kind: active.kind, className: "size-5!" }), active.kind === "plex"
                        ? `Friends ${active.name} is shared with. Changes go to plex.tv with your Plex account.`
                        : `Accounts on ${active.name}. Changes go to Silo with Stark's admin key.`] })), _jsx(ErrorText, { error: query.error }), query.isPending && active && _jsx("p", { className: "text-sm text-slate-500", children: "Loading users\u2026" }), query.data && active && (_jsxs(_Fragment, { children: [query.data.invites.length > 0 && _jsx(Invites, { server: active, data: query.data }), _jsxs("section", { "aria-label": "Users", className: "space-y-2", children: [_jsxs("h2", { className: "text-sm font-semibold text-slate-600 dark:text-slate-400", children: [active.kind === "plex" ? "Friends" : "Accounts", " (", query.data.users.length, ")"] }), query.data.users.length === 0 ? (_jsx(Card, { children: _jsx("p", { className: "text-sm text-slate-500", children: active.kind === "plex" ? `${active.name} isn't shared with anyone yet. Use + to invite a friend.` : "No accounts yet." }) })) : (_jsx("ul", { className: "divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900", children: query.data.users.map((user) => (_jsx("li", { children: _jsxs("button", { onClick: () => setEditing(user), disabled: user.owner, className: "flex w-full items-center gap-3 px-3 py-2.5 text-left hover:bg-slate-50 disabled:cursor-default disabled:hover:bg-transparent dark:hover:bg-slate-800/60", children: [_jsx(Avatar, { name: user.name, thumb: user.thumb }), _jsxs("span", { className: "min-w-0 flex-1 text-sm", children: [_jsxs("span", { className: "block truncate font-semibold", children: [user.alias ?? user.name, user.alias && _jsx("span", { className: "ml-2 text-xs font-normal text-slate-500", children: user.name })] }), _jsx("span", { className: "block truncate text-xs text-slate-500", children: summaryLine(user, query.data) })] }), _jsx(StatusBadge, { user: user }), !user.owner && _jsx(ChevronRight, { className: "size-4 shrink-0 text-slate-400", "aria-hidden": "true" })] }) }, user.id))) }))] })] })), editing && active && query.data && _jsx(EditUser, { server: active, data: query.data, user: editing, onClose: () => setEditing(null) }), inviting && active && query.data && _jsx(InviteSheet, { server: active, data: query.data, onClose: () => setInviting(false) })] }));
}
function summaryLine(user, data) {
    return [
        user.detail,
        user.libraryCount === undefined ? "All libraries" : `${user.libraryCount} of ${data.libraries.length} libraries`,
        user.restricted ? "Restricted" : undefined,
        user.home ? "Plex Home" : undefined,
        user.admin && !user.owner ? "Admin" : undefined,
    ]
        .filter(Boolean)
        .join(" · ");
}
function Avatar({ name, thumb }) {
    const [failed, setFailed] = useState(false);
    // plex.tv avatars are public images on plex.tv; anything else shows initials.
    const safe = thumb && /^https:\/\/plex\.tv\//.test(thumb) && !failed;
    return safe ? (_jsx("img", { src: thumb, alt: "", referrerPolicy: "no-referrer", onError: () => setFailed(true), className: "size-10 shrink-0 rounded-full bg-slate-100 object-cover dark:bg-slate-800" })) : (_jsx("span", { className: "flex size-10 shrink-0 items-center justify-center rounded-full bg-slate-100 text-base font-semibold text-slate-700 dark:bg-slate-800 dark:text-slate-200", "aria-hidden": "true", children: name.trim().charAt(0).toUpperCase() || "?" }));
}
function StatusBadge({ user }) {
    const [label, tone] = user.owner
        ? ["Owner", "bg-sky-100 text-sky-800 dark:bg-sky-500/15 dark:text-sky-200"]
        : user.status === "pending"
            ? ["Invited", "bg-amber-100 text-amber-900 dark:bg-amber-500/15 dark:text-amber-200"]
            : user.status === "disabled"
                ? ["Disabled", "bg-slate-200 text-slate-700 dark:bg-slate-700 dark:text-slate-200"]
                : [null, ""];
    return label ? _jsx("span", { className: `shrink-0 rounded-full px-2 py-0.5 text-[11px] font-medium ${tone}`, children: label }) : null;
}
// MARK: Pending invitations
function Invites({ server, data }) {
    const queryClient = useQueryClient();
    const [confirm, setConfirm] = useState(null);
    const cancel = useMutation({
        mutationFn: (id) => api.cancelInvite(server.id, id),
        onSuccess: () => {
            setConfirm(null);
            queryClient.invalidateQueries({ queryKey: ["manage", server.id] });
        },
    });
    return (_jsxs("section", { "aria-label": "Pending invitations", className: "space-y-2", children: [_jsxs("h2", { className: "text-sm font-semibold text-slate-600 dark:text-slate-400", children: [server.kind === "plex" ? "Pending invitations" : "Open invite codes", " (", data.invites.length, ")"] }), _jsx(ErrorText, { error: cancel.error }), _jsx("ul", { className: "divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900", children: data.invites.map((invite) => (_jsxs("li", { className: "flex flex-wrap items-center gap-3 px-3 py-2.5", children: [_jsx("span", { className: "flex size-10 shrink-0 items-center justify-center rounded-full bg-amber-50 text-amber-700 dark:bg-amber-500/15 dark:text-amber-200", "aria-hidden": "true", children: invite.code ? _jsx(Ticket, { className: "size-5" }) : _jsx(Mail, { className: "size-5" }) }), _jsxs("span", { className: "min-w-0 flex-1 text-sm", children: [_jsx("span", { className: "block truncate font-semibold", children: invite.code ? _jsx("code", { className: "font-mono", children: invite.code }) : invite.name }), _jsx("span", { className: "block truncate text-xs text-slate-500", children: [
                                        invite.code ? invite.name : invite.detail,
                                        invite.maxUses !== undefined ? `Used ${invite.uses ?? 0} of ${invite.maxUses === 0 ? "unlimited" : invite.maxUses}` : undefined,
                                        invite.createdAt ? `Sent ${new Date(invite.createdAt).toLocaleDateString([], { day: "numeric", month: "short" })}` : undefined,
                                    ]
                                        .filter(Boolean)
                                        .join(" · ") })] }), confirm === invite.id ? (_jsxs("span", { className: "flex gap-2", children: [_jsx(Button, { variant: "secondary", onClick: () => setConfirm(null), children: "Keep" }), _jsx(Button, { variant: "danger", onClick: () => cancel.mutate(invite.id), disabled: cancel.isPending, children: cancel.isPending ? "Cancelling…" : server.kind === "plex" ? "Cancel invitation" : "Delete code" })] })) : (_jsx(Button, { variant: "secondary", onClick: () => setConfirm(invite.id), children: "Cancel" }))] }, invite.id))) })] }));
}
// MARK: Editing a user
function LibraryPicker({ libraries, all, selected, onAll, onSelected }) {
    return (_jsxs("fieldset", { className: "space-y-1", children: [_jsx("legend", { className: "mb-1 text-sm font-semibold", children: "Libraries" }), _jsx(Toggle, { label: "All libraries, including ones added later", checked: all, onChange: onAll }), !all && (_jsx("ul", { className: "divide-y divide-slate-100 rounded-lg border border-slate-200 dark:divide-slate-800 dark:border-slate-800", children: libraries.map((library) => (_jsx("li", { children: _jsxs("label", { className: "flex min-h-11 cursor-pointer items-center gap-3 px-3 text-sm", children: [_jsx("input", { type: "checkbox", className: "size-4 rounded border-slate-300 text-sky-600 dark:border-slate-600 dark:bg-slate-900", checked: selected.has(library.id), onChange: (event) => {
                                    const next = new Set(selected);
                                    if (event.target.checked)
                                        next.add(library.id);
                                    else
                                        next.delete(library.id);
                                    onSelected(next);
                                } }), _jsx("span", { className: "min-w-0 flex-1 truncate", children: library.name }), library.type && _jsx("span", { className: "text-xs text-slate-500", children: libraryType(library.type) })] }) }, library.id))) }))] }));
}
function libraryType(type) {
    return { movie: "Movies", movies: "Movies", show: "TV", series: "TV", artist: "Music", music: "Music", photo: "Photos", mixed: "Mixed" }[type] ?? type;
}
function EditUser({ server, data, user, onClose }) {
    const queryClient = useQueryClient();
    const detail = useQuery({ queryKey: ["manage", server.id, "user", user.id], queryFn: () => api.managedUser(server.id, user.id), staleTime: 0 });
    const [all, setAll] = useState(true);
    const [selected, setSelected] = useState(new Set());
    const [plex, setPlex] = useState();
    const [silo, setSilo] = useState();
    const [confirmRemove, setConfirmRemove] = useState(false);
    useEffect(() => {
        if (!detail.data)
            return;
        setAll(detail.data.libraryIDs === undefined);
        setSelected(new Set(detail.data.libraryIDs ?? []));
        setPlex(detail.data.plex);
        setSilo(detail.data.silo);
    }, [detail.data]);
    const done = () => {
        queryClient.invalidateQueries({ queryKey: ["manage", server.id] });
        onClose();
    };
    const save = useMutation({
        mutationFn: () => api.saveManagedUser(server.id, user.id, { allLibraries: all, libraryIDs: all ? undefined : [...selected], plex, silo }),
        onSuccess: done,
    });
    const remove = useMutation({ mutationFn: () => api.removeManagedUser(server.id, user.id), onSuccess: done });
    const busy = save.isPending || remove.isPending;
    return (_jsx(Sheet, { title: user.name, onClose: onClose, footer: detail.data && (_jsxs("div", { className: "flex justify-end gap-2", children: [_jsx(Button, { variant: "secondary", onClick: onClose, disabled: busy, children: "Cancel" }), _jsx(Button, { onClick: () => save.mutate(), disabled: busy || (!all && selected.size === 0), children: save.isPending ? "Saving…" : "Save" })] })), children: _jsxs("div", { className: "space-y-5 p-4", children: [_jsxs("div", { className: "flex items-center gap-3", children: [_jsx(Avatar, { name: user.name, thumb: user.thumb }), _jsxs("div", { className: "min-w-0 text-sm", children: [_jsx("p", { className: "truncate font-semibold", children: user.alias ?? user.name }), (user.alias || user.detail) && _jsx("p", { className: "truncate text-slate-500", children: [user.alias ? user.name : undefined, user.detail].filter(Boolean).join(" · ") })] }), _jsx(StatusBadge, { user: user })] }), _jsx(ErrorText, { error: detail.error ?? save.error ?? remove.error }), detail.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Loading\u2026" }), detail.data && (_jsxs(_Fragment, { children: [_jsx(LibraryPicker, { libraries: data.libraries, all: all, selected: selected, onAll: setAll, onSelected: setSelected }), !all && selected.size === 0 && _jsx("p", { className: "text-xs text-rose-700 dark:text-rose-300", children: "Choose at least one library, or remove access below." }), plex && _jsx(PlexRestrictionsForm, { value: plex, onChange: setPlex, serverName: server.name }), silo && _jsx(SiloRestrictionsForm, { value: silo, onChange: setSilo, detail: detail.data }), _jsxs("section", { className: "space-y-2 rounded-xl border border-rose-200 p-3 dark:border-rose-500/30", children: [_jsx("h3", { className: "text-sm font-semibold", children: server.kind === "plex" ? `Remove from ${server.name}` : "Delete account" }), _jsx("p", { className: "text-xs text-slate-600 dark:text-slate-400", children: server.kind === "plex"
                                        ? `Stops sharing ${server.name} with ${user.name}. Their Plex account, your friendship and any other servers you share with them stay.`
                                        : `Deletes ${user.name}'s Silo account and its profiles. Silo can't undo this. To pause access instead, turn off "Account enabled" above.` }), confirmRemove ? (_jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsxs(Button, { variant: "secondary", onClick: () => setConfirmRemove(false), disabled: busy, children: ["Keep ", user.name] }), _jsx(Button, { variant: "danger", onClick: () => remove.mutate(), disabled: busy, children: remove.isPending ? "Removing…" : server.kind === "plex" ? "Yes, stop sharing" : "Yes, delete the account" })] })) : (_jsx(Button, { variant: "danger", onClick: () => setConfirmRemove(true), disabled: busy, children: server.kind === "plex" ? "Remove access" : "Delete account" }))] })] }))] }) }));
}
function ListInput({ label, hint, values, onChange }) {
    const [text, setText] = useState(values.join(", "));
    useEffect(() => setText(values.join(", ")), [values.join("\u0000")]);
    return (_jsx(Field, { label: label, hint: hint, value: text, onChange: (event) => setText(event.target.value), onBlur: () => onChange(text.split(",").map((v) => v.trim()).filter(Boolean)), placeholder: "None", autoCapitalize: "off", autoCorrect: "off" }));
}
function FilterFields({ title, value, onChange }) {
    return (_jsxs("fieldset", { className: "space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800", children: [_jsx("legend", { className: "px-1 text-sm font-semibold", children: title }), _jsx(ListInput, { label: "Only these ratings", hint: "Content ratings, separated by commas, such as G, PG, PG-13. Empty allows every rating.", values: value.ratings, onChange: (ratings) => onChange({ ...value, ratings }) }), _jsx(ListInput, { label: "Only titles with these labels", values: value.labels, onChange: (labels) => onChange({ ...value, labels }) }), _jsx(ListInput, { label: "Hide titles with these labels", values: value.excludedLabels, onChange: (excludedLabels) => onChange({ ...value, excludedLabels }) }), value.other.length > 0 && _jsxs("p", { className: "text-xs text-slate-500", children: ["Plex also has other limits set (", value.other.join(", "), "). Stark keeps them."] })] }));
}
function PlexRestrictionsForm({ value, onChange, serverName }) {
    return (_jsxs("section", { className: "space-y-3", children: [_jsx("h3", { className: "text-sm font-semibold", children: "Restrictions" }), _jsxs("p", { className: "text-xs text-slate-500", children: ["Plex applies these to every server you share with this friend, not only ", serverName, "."] }), _jsxs("div", { className: "flex flex-col", children: [_jsx(Toggle, { label: "Allow downloads", checked: value.allowDownloads, onChange: (allowDownloads) => onChange({ ...value, allowDownloads }) }), _jsx(Toggle, { label: "Allow Live TV and DVR", checked: value.allowLiveTV, onChange: (allowLiveTV) => onChange({ ...value, allowLiveTV }) }), _jsx(Toggle, { label: "Allow camera upload", checked: value.allowCameraUpload, onChange: (allowCameraUpload) => onChange({ ...value, allowCameraUpload }) })] }), _jsx(FilterFields, { title: "Movies", value: value.movies, onChange: (movies) => onChange({ ...value, movies }) }), _jsx(FilterFields, { title: "TV", value: value.television, onChange: (television) => onChange({ ...value, television }) })] }));
}
function TriState({ label, value, fallback, onChange }) {
    const current = value === undefined ? "default" : value ? "yes" : "no";
    return (_jsxs("label", { className: "flex min-h-11 items-center justify-between gap-3 text-sm", children: [_jsx("span", { children: label }), _jsxs("select", { value: current, onChange: (event) => onChange(event.target.value === "default" ? undefined : event.target.value === "yes"), className: "min-h-11 rounded-lg border border-slate-300 bg-white px-2 text-sm dark:border-slate-700 dark:bg-slate-950", children: [_jsxs("option", { value: "default", children: ["Server default", fallback === undefined ? "" : fallback ? " (allowed)" : " (not allowed)"] }), _jsx("option", { value: "yes", children: "Allowed" }), _jsx("option", { value: "no", children: "Not allowed" })] })] }));
}
function NumberChoice({ label, value, fallback, options, unit, onChange }) {
    const show = unit ?? String;
    const all = value !== undefined && !options.includes(value) ? [...options, value].sort((a, b) => a - b) : options;
    return (_jsxs("label", { className: "flex min-h-11 items-center justify-between gap-3 text-sm", children: [_jsx("span", { children: label }), _jsxs("select", { value: value === undefined ? "" : String(value), onChange: (event) => onChange(event.target.value === "" ? undefined : Number(event.target.value)), className: "min-h-11 rounded-lg border border-slate-300 bg-white px-2 text-sm dark:border-slate-700 dark:bg-slate-950", children: [_jsxs("option", { value: "", children: ["Server default", fallback ? ` (${show(fallback)})` : ""] }), all.map((n) => _jsx("option", { value: n, children: show(n) }, n))] })] }));
}
function SiloRestrictionsForm({ value, onChange, detail }) {
    const defaults = value.defaults;
    return (_jsxs("section", { className: "space-y-2", children: [_jsx("h3", { className: "text-sm font-semibold", children: "Restrictions" }), _jsx(Toggle, { label: "Account enabled", checked: value.enabled, onChange: (enabled) => onChange({ ...value, enabled }) }), _jsx(TriState, { label: "Downloads", value: value.downloadAllowed, fallback: defaults?.downloadAllowed, onChange: (downloadAllowed) => onChange({ ...value, downloadAllowed }) }), _jsx(TriState, { label: "Transcoding", value: value.transcodeAllowed, fallback: defaults?.transcodeAllowed, onChange: (transcodeAllowed) => onChange({ ...value, transcodeAllowed }) }), _jsx(NumberChoice, { label: "Streams at once", value: value.maxStreams, fallback: defaults?.maxStreams, options: [1, 2, 3, 4, 5, 6, 8, 10], onChange: (maxStreams) => onChange({ ...value, maxStreams }) }), _jsx(NumberChoice, { label: "Transcodes at once", value: value.maxTranscodes, fallback: defaults?.maxTranscodes, options: [0, 1, 2, 3, 4, 5], onChange: (maxTranscodes) => onChange({ ...value, maxTranscodes }) }), _jsxs("label", { className: "flex min-h-11 items-center justify-between gap-3 text-sm", children: [_jsx("span", { children: "Highest quality" }), _jsxs("select", { value: value.maxQuality ?? "", onChange: (event) => onChange({ ...value, maxQuality: event.target.value || undefined }), className: "min-h-11 rounded-lg border border-slate-300 bg-white px-2 text-sm dark:border-slate-700 dark:bg-slate-950", children: [_jsxs("option", { value: "", children: ["Server default", defaults?.maxQuality ? ` (${defaults.maxQuality})` : " (no limit)"] }), _jsx("option", { value: "1080p", children: "1080p" }), _jsx("option", { value: "2160p", children: "4K (2160p)" })] })] }), _jsx(NumberChoice, { label: "Remote bitrate limit", value: value.maxRemoteBitrateKbps, fallback: defaults?.maxRemoteBitrateKbps, options: [2000, 4000, 8000, 12000, 20000, 40000], unit: (n) => `${n >= 1000 ? `${n / 1000} Mbps` : `${n} kbps`}`, onChange: (maxRemoteBitrateKbps) => onChange({ ...value, maxRemoteBitrateKbps }) }), value.profiles.length > 0 && (_jsxs("fieldset", { className: "space-y-1 rounded-lg border border-slate-200 p-3 dark:border-slate-800", children: [_jsx("legend", { className: "px-1 text-sm font-semibold", children: "Age rating per profile" }), value.profiles.map((profile, index) => (_jsx(NumberChoice, { label: `${profile.name}${profile.primary ? " (main)" : ""}`, value: profile.maxAge, options: [7, 10, 12, 13, 15, 16, 18], unit: (n) => `Up to age ${n}`, onChange: (maxAge) => onChange({ ...value, profiles: value.profiles.map((p, i) => (i === index ? { ...p, maxAge } : p)) }) }, profile.id))), _jsx("p", { className: "text-xs text-slate-500", children: "Server default here means no age limit." })] })), detail.user.admin && _jsx("p", { className: "text-xs text-amber-800 dark:text-amber-200", children: "This is an admin account. Silo may refuse some changes unless you're the server owner." })] }));
}
/// The Contact Picker API: Chrome on Android. Not in desktop browsers, and off by default in Safari.
function contactPicker() {
    const contacts = navigator.contacts;
    return contacts && "ContactsManager" in window ? contacts : undefined;
}
function InviteSheet({ server, data, onClose }) {
    const queryClient = useQueryClient();
    const [mode, setMode] = useState("choose");
    const [user, setUser] = useState("");
    const [all, setAll] = useState(true);
    const [selected, setSelected] = useState(new Set());
    const [downloads, setDownloads] = useState(false);
    const [label, setLabel] = useState("");
    const [uses, setUses] = useState("1");
    const [username, setUsername] = useState("");
    const [password, setPassword] = useState("");
    const [email, setEmail] = useState("");
    const [result, setResult] = useState(null);
    const [pickError, setPickError] = useState(null);
    const picker = contactPicker();
    const send = useMutation({
        mutationFn: (body) => api.invite(server.id, body),
        onSuccess: (response, body) => {
            queryClient.invalidateQueries({ queryKey: ["manage", server.id] });
            const shareText = body.kind === "plex"
                ? `I've shared my Plex server ${server.name} with you. Look for the invitation email from Plex, or open app.plex.tv and accept it there.`
                : body.kind === "code" && response.code
                    ? `Join my Silo server ${server.name}: open ${response.signupURL ?? "Silo"}, choose Sign up, and use invite code ${response.code}`
                    : undefined;
            setResult({ ...response, shareText });
        },
    });
    async function pickContact() {
        setPickError(null);
        try {
            const [contact] = await picker.select(["name", "email"], { multiple: false });
            const address = contact?.email?.[0];
            if (address) {
                setUser(address);
                setMode("manual");
            }
            else if (contact) {
                setPickError("That contact has no email address. Enter it by hand instead.");
            }
        }
        catch {
            setPickError("The contact list isn't available here. Enter the address by hand instead.");
        }
    }
    const libraries = { allLibraries: all, libraryIDs: all ? undefined : [...selected] };
    const librariesValid = all || selected.size > 0;
    const back = mode !== "choose" && !result ? () => { setMode("choose"); send.reset(); } : undefined;
    const title = result ? "Invitation" : server.kind === "plex" ? "Invite friend" : mode === "account" ? "Create account" : mode === "code" ? "Invite code" : "Invite someone";
    let footer = null;
    if (result) {
        footer = _jsx("div", { className: "flex justify-end", children: _jsx(Button, { onClick: onClose, children: "Done" }) });
    }
    else if (mode === "manual") {
        footer = (_jsxs("div", { className: "flex justify-end gap-2", children: [_jsx(Button, { variant: "secondary", onClick: onClose, children: "Cancel invitation" }), _jsx(Button, { onClick: () => send.mutate({ kind: "plex", user: user.trim(), allowDownloads: downloads, ...libraries }), disabled: send.isPending || user.trim().length < 2 || !librariesValid, children: send.isPending ? "Sending…" : "Send invitation" })] }));
    }
    else if (mode === "code") {
        footer = (_jsxs("div", { className: "flex justify-end gap-2", children: [_jsx(Button, { variant: "secondary", onClick: onClose, children: "Cancel" }), _jsx(Button, { onClick: () => send.mutate({ kind: "code", label: label.trim(), maxUses: Math.max(1, Math.min(100, Number(uses) || 1)) }), disabled: send.isPending, children: send.isPending ? "Creating…" : "Create code" })] }));
    }
    else if (mode === "account") {
        footer = (_jsxs("div", { className: "flex justify-end gap-2", children: [_jsx(Button, { variant: "secondary", onClick: onClose, children: "Cancel" }), _jsx(Button, { onClick: () => send.mutate({ kind: "account", username: username.trim(), password, email: email.trim() || undefined, ...libraries }), disabled: send.isPending || username.trim().length < 2 || password.length < 8 || !librariesValid, children: send.isPending ? "Creating…" : "Create account" })] }));
    }
    return (_jsx(Sheet, { title: title, onClose: onClose, onBack: back, footer: footer, scrollKey: mode + (result ? "done" : ""), children: _jsxs("div", { className: "space-y-4 p-4", children: [_jsx(ErrorText, { error: send.error }), result ? (_jsx(InviteResult, { result: result })) : mode === "choose" ? (_jsx("div", { className: "space-y-2", children: server.kind === "plex" ? (_jsxs(_Fragment, { children: [_jsx(Choice, { icon: _jsx(BookUser, { className: "size-5" }), title: "Select contact", detail: picker ? "Choose someone from this device's contacts." : "Not available in this browser. It works in Chrome on Android.", disabled: !picker, onClick: pickContact }), _jsx(Choice, { icon: _jsx(Mail, { className: "size-5" }), title: "Enter manually", detail: "Type their Plex username or email address.", onClick: () => setMode("manual") }), pickError && _jsx("p", { className: "text-sm text-rose-700 dark:text-rose-300", children: pickError })] })) : (_jsxs(_Fragment, { children: [_jsx(Choice, { icon: _jsx(Ticket, { className: "size-5" }), title: "Share an invite code", detail: data.signupEnabled === false ? "Sign-up with invite codes is off on this Silo. Turn it on in Silo's settings first." : "They sign up on Silo with the code and choose their own password.", disabled: data.signupEnabled === false, onClick: () => setMode("code") }), _jsx(Choice, { icon: _jsx(UserPlus, { className: "size-5" }), title: "Create the account", detail: "You choose a username and temporary password. Silo asks them to change it.", onClick: () => setMode("account") })] })) })) : mode === "manual" ? (_jsxs(_Fragment, { children: [_jsx(Field, { label: "Plex username or email", value: user, onChange: (event) => setUser(event.target.value), autoCapitalize: "off", autoCorrect: "off", inputMode: "email", autoFocus: true }), _jsx(LibraryPicker, { libraries: data.libraries, all: all, selected: selected, onAll: setAll, onSelected: setSelected }), _jsx(Toggle, { label: "Allow downloads", checked: downloads, onChange: setDownloads }), _jsx("p", { className: "text-xs text-slate-500", children: "Plex emails the invitation. Set other restrictions after they accept." })] })) : mode === "code" ? (_jsxs(_Fragment, { children: [_jsx(Field, { label: "Who it's for (optional)", value: label, onChange: (event) => setLabel(event.target.value), placeholder: "Invited from Stark" }), _jsx(Field, { label: "How many people can use it", type: "number", min: 1, max: 100, value: uses, onChange: (event) => setUses(event.target.value) }), _jsx("p", { className: "text-xs text-slate-500", children: "New Silo accounts get the server's default libraries and limits. Change them here once they've signed up." })] })) : (_jsxs(_Fragment, { children: [_jsx(Field, { label: "Username", value: username, onChange: (event) => setUsername(event.target.value), autoCapitalize: "off", autoCorrect: "off", autoComplete: "off", autoFocus: true }), _jsxs("div", { className: "flex items-end gap-2", children: [_jsx("div", { className: "min-w-0 flex-1", children: _jsx(Field, { label: "Temporary password", value: password, onChange: (event) => setPassword(event.target.value), autoComplete: "new-password", hint: "At least 8 characters." }) }), _jsx(Button, { variant: "secondary", className: "mb-5", onClick: () => setPassword(randomPassword()), "aria-label": "Make a password", children: _jsx(KeyRound, { className: "size-4", "aria-hidden": "true" }) })] }), _jsx(Field, { label: "Email (optional)", type: "email", value: email, onChange: (event) => setEmail(event.target.value), autoCapitalize: "off" }), _jsx(LibraryPicker, { libraries: data.libraries, all: all, selected: selected, onAll: setAll, onSelected: setSelected })] }))] }) }));
}
function randomPassword() {
    const alphabet = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789";
    const bytes = crypto.getRandomValues(new Uint8Array(14));
    return [...bytes].map((b) => alphabet[b % alphabet.length]).join("");
}
function Choice({ icon, title, detail, disabled, onClick }) {
    return (_jsxs("button", { onClick: onClick, disabled: disabled, className: "flex w-full items-center gap-3 rounded-xl border border-slate-200 px-3 py-3 text-left hover:border-sky-300 disabled:cursor-not-allowed disabled:opacity-60 disabled:hover:border-slate-200 dark:border-slate-800 dark:hover:border-sky-500/50", children: [_jsx("span", { className: "flex size-10 shrink-0 items-center justify-center rounded-full bg-sky-50 text-sky-700 dark:bg-sky-500/15 dark:text-sky-200", "aria-hidden": "true", children: icon }), _jsxs("span", { className: "min-w-0 flex-1 text-sm", children: [_jsx("span", { className: "block font-semibold", children: title }), _jsx("span", { className: "block text-xs text-slate-500", children: detail })] }), _jsx(ChevronRight, { className: "size-4 shrink-0 text-slate-400", "aria-hidden": "true" })] }));
}
function InviteResult({ result }) {
    const [copied, setCopied] = useState(false);
    const canShare = typeof navigator.share === "function";
    return (_jsxs("div", { className: "space-y-4", children: [_jsx("p", { className: "text-sm", children: result.message }), result.code && (_jsx("p", { className: "rounded-xl bg-slate-100 px-4 py-3 text-center font-mono text-2xl font-semibold tracking-wider dark:bg-slate-800", children: result.code })), result.shareText && (_jsxs("div", { className: "flex flex-wrap gap-2", children: [canShare && (_jsxs(Button, { onClick: () => navigator.share({ text: result.shareText }).catch(() => undefined), children: [_jsx(Share2, { className: "size-4", "aria-hidden": "true" }), " Share"] })), _jsxs(Button, { variant: "secondary", onClick: () => navigator.clipboard?.writeText(result.shareText).then(() => setCopied(true), () => undefined), children: [_jsx(Copy, { className: "size-4", "aria-hidden": "true" }), " ", copied ? "Copied" : "Copy message"] })] }))] }));
}
