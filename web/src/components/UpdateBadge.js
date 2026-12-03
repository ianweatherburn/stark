import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { useState } from "react";
import { ArrowUpCircle, CheckCircle2, ExternalLink, ScrollText } from "lucide-react";
import { Sheet } from "./Sheet";
/// "Up to date" or "Update available", for a server Stark has checked. With release notes, the
/// badge opens them.
export function UpdateBadge({ update, serverName }) {
    const [open, setOpen] = useState(false);
    if (!update || update.upToDate === undefined)
        return null;
    if (update.upToDate) {
        return (_jsxs("span", { className: "inline-flex items-center gap-1 rounded-full bg-emerald-100 px-2 py-0.5 text-xs font-medium text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200", children: [_jsx(CheckCircle2, { className: "size-3.5", "aria-hidden": "true" }), " Up to date"] }));
    }
    const detail = update.behindBy !== undefined
        ? `${update.behindBy} ${update.behindBy === 1 ? "commit" : "commits"} behind`
        : update.latest;
    const hasNotes = (update.notes?.length ?? 0) > 0 || Boolean(update.notesURL);
    const className = "inline-flex items-center gap-1 rounded-full bg-amber-100 px-2 py-0.5 text-xs font-medium text-amber-900 dark:bg-amber-500/15 dark:text-amber-200";
    if (!hasNotes) {
        return (_jsxs("span", { className: className, children: [_jsx(ArrowUpCircle, { className: "size-3.5", "aria-hidden": "true" }), " Update available", detail ? `: ${detail}` : ""] }));
    }
    return (_jsxs(_Fragment, { children: [_jsxs("button", { type: "button", onClick: () => setOpen(true), className: `${className} hover:bg-amber-200 dark:hover:bg-amber-500/25`, title: "Release notes", children: [_jsx(ArrowUpCircle, { className: "size-3.5", "aria-hidden": "true" }), " Update available", detail ? `: ${detail}` : "", _jsx(ScrollText, { className: "size-3.5", "aria-hidden": "true" })] }), open && _jsx(ReleaseNotes, { update: update, serverName: serverName, onClose: () => setOpen(false) })] }));
}
function ReleaseNotes({ update, serverName, onClose }) {
    const silo = update.behindBy !== undefined;
    return (_jsx(Sheet, { title: "Release notes", onClose: onClose, children: _jsxs("div", { className: "space-y-4 p-4 text-sm", children: [_jsxs("div", { children: [_jsx("p", { className: "font-semibold", children: serverName ?? "Server" }), _jsx("p", { className: "text-slate-600 dark:text-slate-400", children: silo
                                ? `This server runs ${update.current ?? "an unknown build"}. Silo's newest image is ${update.latest ?? "newer"}, with ${update.behindBy} ${update.behindBy === 1 ? "change" : "changes"} since, newest first.`
                                : `This server runs ${update.current ?? "an older version"}. Plex Media Server ${update.latest ?? ""} is out${update.releasedAt ? `, released ${new Date(update.releasedAt).toLocaleDateString([], { day: "numeric", month: "short", year: "numeric" })}` : ""}.` })] }), (update.notes ?? []).map((section) => (_jsxs("section", { children: [_jsx("h3", { className: "mb-1 text-xs font-semibold uppercase tracking-wide text-slate-500", children: section.title }), _jsx("ul", { className: "list-disc space-y-1 pl-5", children: section.items.map((item, index) => _jsx("li", { children: item }, index)) })] }, section.title))), (update.notes?.length ?? 0) === 0 && _jsx("p", { className: "text-slate-500", children: "The release didn't list its changes." }), update.notesURL && (_jsxs("a", { href: update.notesURL, target: "_blank", rel: "noreferrer noopener", className: "inline-flex min-h-11 items-center gap-2 font-medium text-sky-600 dark:text-sky-400", children: [_jsx(ExternalLink, { className: "size-4", "aria-hidden": "true" }), " ", silo ? "All changes on GitHub" : "Plex's release announcements"] })), silo && (update.pendingCommits ?? 0) > 0 && (_jsxs("p", { className: "text-xs text-slate-500", children: ["Silo's main branch has ", update.pendingCommits, " newer ", update.pendingCommits === 1 ? "commit" : "commits", " that no image includes yet. They arrive in a later image."] })), !silo && _jsx("p", { className: "text-xs text-slate-500", children: "These are the notes for the newest release only. Releases in between have their own notes in Plex's announcements." })] }) }));
}
