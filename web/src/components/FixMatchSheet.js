import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, ImageOff, Search } from "lucide-react";
import { api } from "../lib/api";
import { Button, ErrorText, Field } from "./Form";
import { Sheet } from "./Sheet";
// Fix match: the titles the server's agents find for a movie or show, and a search to look for
// another. An episode is matched through its show. Nothing changes until a result is confirmed.
export function FixMatchSheet({ serverId, itemId, title, kind, onClose }) {
    const queryClient = useQueryClient();
    const [search, setSearch] = useState({});
    const [titleField, setTitleField] = useState(null);
    const [yearField, setYearField] = useState(null);
    const [picked, setPicked] = useState(null);
    const [done, setDone] = useState(null);
    const list = useQuery({
        queryKey: ["match", serverId, itemId, search.title ?? "", search.year ?? 0],
        queryFn: () => api.matches(serverId, itemId, search.title, search.year),
        staleTime: 5 * 60_000,
        retry: false,
    });
    const target = list.data?.itemID;
    const apply = useMutation({
        mutationFn: () => api.applyMatch(serverId, target, picked.id),
        onSuccess: (result) => {
            setPicked(null);
            setDone(result.message);
            queryClient.invalidateQueries({ queryKey: ["media", serverId] });
            queryClient.invalidateQueries({ queryKey: ["activity"] });
        },
    });
    const shownTitle = titleField ?? list.data?.title ?? "";
    const shownYear = yearField ?? (list.data?.year ? String(list.data.year) : "");
    const submit = (event) => {
        event.preventDefault();
        const year = Number.parseInt(shownYear, 10);
        setPicked(null);
        setDone(null);
        setSearch({ title: shownTitle.trim() || undefined, year: Number.isFinite(year) && year > 1800 ? year : undefined });
    };
    return (_jsx(Sheet, { title: "Fix match", onClose: onClose, footer: picked && (_jsxs("div", { className: "flex gap-2", children: [_jsx(Button, { variant: "secondary", onClick: () => setPicked(null), disabled: apply.isPending, children: "Cancel" }), _jsx(Button, { onClick: () => apply.mutate(), disabled: apply.isPending || !target, className: "flex-1", children: apply.isPending ? "Matching…" : `Match to ${picked.title}${picked.year ? ` (${picked.year})` : ""}` })] })), children: _jsxs("div", { className: "space-y-4 p-4", children: [_jsxs("div", { children: [_jsx("p", { className: "font-semibold", children: title }), _jsxs("p", { className: "text-xs text-slate-500", children: ["Choose the right title and ", kind === "silo" ? "Silo" : kind === "plex" ? "Plex" : "the server", " downloads its metadata again. For an episode, this matches the whole show."] })] }), _jsxs("form", { onSubmit: submit, className: "grid grid-cols-[1fr_6rem] items-end gap-2", children: [_jsx(Field, { label: "Title", value: shownTitle, onChange: (event) => setTitleField(event.target.value), autoCapitalize: "none" }), _jsx(Field, { label: "Year", value: shownYear, onChange: (event) => setYearField(event.target.value.replace(/\D/g, "").slice(0, 4)), inputMode: "numeric" }), _jsxs(Button, { type: "submit", variant: "secondary", disabled: list.isFetching, className: "col-span-2", children: [_jsx(Search, { className: "size-4", "aria-hidden": "true" }), " ", list.isFetching ? "Searching…" : "Search"] })] }), done && _jsx("p", { role: "status", className: "rounded-lg bg-emerald-50 px-3 py-2 text-sm text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200", children: done }), _jsx(ErrorText, { error: list.error ?? apply.error }), list.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Asking the server's agents\u2026" }), list.data && list.data.choices.length === 0 && _jsx("p", { className: "text-sm text-slate-500", children: "No matches. Try another title or leave the year empty." }), list.data && list.data.choices.length > 0 && (_jsx("ul", { className: "space-y-2", "aria-label": "Matches", children: list.data.choices.map((choice) => (_jsx(MatchRow, { choice: choice, picked: picked?.id === choice.id, onPick: () => { setDone(null); setPicked(picked?.id === choice.id ? null : choice); } }, choice.id))) }))] }) }));
}
function MatchRow({ choice, picked, onPick }) {
    const [failed, setFailed] = useState(false);
    return (_jsx("li", { children: _jsxs("button", { type: "button", onClick: onPick, "aria-pressed": picked, className: `flex w-full gap-3 rounded-lg p-2 text-left ${picked ? "bg-sky-50 ring-2 ring-sky-500 dark:bg-sky-500/10" : "ring-1 ring-slate-200 hover:bg-slate-50 dark:ring-slate-700 dark:hover:bg-slate-800/60"}`, children: [_jsx("span", { className: "aspect-[2/3] w-14 shrink-0 overflow-hidden rounded bg-slate-100 dark:bg-slate-800", children: choice.previewURL && !failed ? (_jsx("img", { src: choice.previewURL, alt: "", loading: "lazy", onError: () => setFailed(true), className: "size-full object-cover" })) : (_jsx("span", { className: "flex size-full items-center justify-center text-slate-400", children: _jsx(ImageOff, { className: "size-5", "aria-hidden": "true" }) })) }), _jsxs("span", { className: "min-w-0 flex-1", children: [_jsxs("span", { className: "flex items-start justify-between gap-2", children: [_jsxs("span", { className: "font-medium", children: [choice.title, choice.year ? ` (${choice.year})` : ""] }), picked && _jsx(Check, { className: "size-4 shrink-0 text-sky-600 dark:text-sky-400", "aria-hidden": "true" })] }), _jsx("span", { className: "block text-xs text-slate-500", children: [choice.source, choice.score !== undefined ? `${choice.score}% match` : undefined].filter(Boolean).join(" · ") }), choice.summary && _jsx("span", { className: "mt-1 line-clamp-2 block text-xs text-slate-600 dark:text-slate-400", children: choice.summary })] })] }) }));
}
