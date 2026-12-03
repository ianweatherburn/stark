import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useState } from "react";
import { Link } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, Link2, Pencil, Unlink } from "lucide-react";
import { api } from "../lib/api";
import { ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { linkClass, personHref, useServerOptions, whenFormat, duration } from "./WatchStats";
/// Users > Link accounts: which Plex and Silo accounts are the same person, and their aliases.
/// Plays and watch time here are for all time.
export function LinkAccountsPage() {
    const { byID } = useServerOptions();
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "flex items-center gap-3", children: [_jsx(Link, { to: "/users", className: "inline-flex size-11 shrink-0 items-center justify-center rounded-lg border border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800", "aria-label": "Back to Users", children: _jsx(ArrowLeft, { className: "size-5", "aria-hidden": "true" }) }), _jsx("h1", { className: "text-xl font-semibold", children: "Link accounts" })] }), _jsx(LinkList, { servers: byID })] }));
}
function ServerChip({ server, children }) {
    return (_jsxs("span", { className: "inline-flex items-center gap-1.5 rounded-full border border-slate-200 px-2 py-0.5 text-xs dark:border-slate-700", children: [server && _jsx(KindMark, { kind: server.kind }), children] }));
}
function LinkList({ servers }) {
    const period = "all";
    const server = "all";
    const query = useQuery({ queryKey: ["stats", "people", period, server], queryFn: () => api.statsPeople(period, server) });
    const queryClient = useQueryClient();
    const refresh = () => queryClient.invalidateQueries({ queryKey: ["stats"] });
    const link = useMutation({ mutationFn: ({ account, person }) => api.linkAccount(account, person), onSuccess: refresh });
    const rename = useMutation({ mutationFn: ({ person, name }) => api.setAlias(person, name), onSuccess: refresh });
    const [editing, setEditing] = useState(null);
    const [draft, setDraft] = useState("");
    const people = query.data?.people ?? [];
    if (query.error)
        return _jsx(ErrorText, { error: query.error });
    if (!query.data)
        return _jsx("p", { className: "text-sm text-slate-500", children: "Loading users\u2026" });
    return (_jsxs("div", { className: "space-y-3", children: [_jsx("p", { className: "text-xs text-slate-500", children: "Stark counts a person's Plex and Silo accounts as one user when they share an email address or a name. Link or unlink accounts here when it gets that wrong." }), _jsx(ErrorText, { error: link.error ?? rename.error }), people.length === 0 && _jsx("p", { className: "text-sm text-slate-500", children: "No users yet." }), _jsx("ul", { className: "grid gap-3 xl:grid-cols-2", children: people.map((person) => (_jsxs("li", { className: "rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900", children: [_jsxs("div", { className: "flex flex-wrap items-start justify-between gap-2", children: [editing === person.id ? (_jsxs("form", { className: "flex min-w-0 flex-1 gap-2", onSubmit: (event) => {
                                        event.preventDefault();
                                        rename.mutate({ person: person.id, name: draft.trim() });
                                        setEditing(null);
                                    }, children: [_jsx("input", { value: draft, onChange: (event) => setDraft(event.target.value), "aria-label": "Alias", placeholder: person.accountName ?? person.name, autoFocus: true, maxLength: 60, className: "min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950" }), _jsx("button", { type: "submit", className: "min-h-11 rounded-lg bg-slate-900 px-3 text-sm font-semibold text-white dark:bg-slate-100 dark:text-slate-900", children: "Save" })] })) : (_jsxs("div", { className: "flex min-w-0 items-center gap-1", children: [_jsxs("h3", { className: "truncate text-base font-semibold", children: [_jsx(Link, { to: personHref(person.id, period, server), className: linkClass, children: person.name }), person.alias && person.accountName && _jsx("span", { className: "ml-2 text-xs font-normal text-slate-500", children: person.accountName })] }), _jsx("button", { onClick: () => {
                                                setEditing(person.id);
                                                setDraft(person.alias ?? "");
                                            }, className: "inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800", "aria-label": `Set an alias for ${person.name}`, title: "Set an alias, shown everywhere instead of the username", children: _jsx(Pencil, { className: "size-3.5", "aria-hidden": "true" }) })] })), _jsxs("p", { className: "text-sm tabular-nums text-slate-600 dark:text-slate-400", children: [_jsx("span", { className: "font-semibold text-slate-900 dark:text-slate-100", children: person.plays }), " ", person.plays === 1 ? "play" : "plays", " \u00B7 ", duration(person.watchSeconds)] })] }), _jsx("p", { className: "mt-1 text-xs text-slate-500", children: [person.lastPlayed ? `Last played ${whenFormat(person.lastPlayed)}` : "No plays in this period", person.platform, person.topTitle && `Most watched: ${person.topTitle}`]
                                .filter(Boolean)
                                .join(" · ") }), _jsx("div", { className: "mt-3 flex flex-wrap items-center gap-2", children: person.accounts.map((account) => (_jsxs("span", { className: "inline-flex items-center gap-1", children: [_jsxs(ServerChip, { server: servers.get(account.serverID), children: [account.name ?? "Unknown", " ", _jsxs("span", { className: "text-slate-500", children: ["on ", servers.get(account.serverID)?.name ?? "a removed server"] })] }), person.accounts.length > 1 && (_jsx("button", { onClick: () => link.mutate({ account: account.id, person: null }), className: "inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800", "aria-label": `Unlink ${account.name ?? "this account"} from ${person.name}`, title: "Unlink", children: _jsx(Unlink, { className: "size-3.5", "aria-hidden": "true" }) }))] }, account.id))) }), people.length > 1 && (_jsxs("label", { className: "mt-3 flex items-center gap-2 text-sm", children: [_jsx(Link2, { className: "size-4 shrink-0 text-slate-500", "aria-hidden": "true" }), _jsxs("span", { className: "sr-only", children: ["Link ", person.name, "'s accounts to another user"] }), _jsxs("select", { value: "", onChange: (event) => {
                                        const target = Number(event.target.value);
                                        if (!target)
                                            return;
                                        for (const account of person.accounts)
                                            link.mutate({ account: account.id, person: target });
                                    }, className: "min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-sm dark:border-slate-700 dark:bg-slate-950", children: [_jsx("option", { value: "", children: "Same person as\u2026" }), people.filter((other) => other.id !== person.id).map((other) => (_jsx("option", { value: other.id, children: other.name }, other.id)))] })] }))] }, person.id))) })] }));
}
