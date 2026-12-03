import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useState } from "react";
import { createPortal } from "react-dom";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, Heart, Plus, SquareStack } from "lucide-react";
import { api } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { Sheet } from "./Sheet";
import { useCan } from "../lib/hooks";
const queues = new Map();
function lookup(serverId, itemId) {
    return new Promise((resolve, reject) => {
        let queue = queues.get(serverId);
        if (!queue) {
            queue = {
                waiters: new Map(),
                timer: setTimeout(() => {
                    const batch = queues.get(serverId);
                    queues.delete(serverId);
                    if (!batch)
                        return;
                    const ids = [...batch.waiters.keys()];
                    api.listLookup(serverId, ids).then((response) => {
                        const found = new Map(response.items.map((item) => [item.itemID, item]));
                        for (const [id, waiters] of batch.waiters) {
                            for (const waiter of waiters)
                                waiter.resolve({ list: response.list, item: found.get(id) ?? null });
                        }
                    }, (error) => {
                        for (const waiters of batch.waiters.values())
                            for (const waiter of waiters)
                                waiter.reject(error);
                    });
                }, 30),
            };
            queues.set(serverId, queue);
        }
        const waiters = queue.waiters.get(itemId) ?? [];
        waiters.push({ resolve, reject });
        queue.waiters.set(itemId, waiters);
    });
}
export function useTitleLists(serverId, itemId, enabled = true) {
    return useQuery({
        queryKey: ["lists", serverId, itemId],
        queryFn: () => lookup(serverId, itemId),
        enabled: Boolean(serverId && itemId && enabled),
        staleTime: 5 * 60_000,
        retry: false,
    });
}
export function listName(list) {
    return list === "watchlist" ? "Watchlist" : "Favorites";
}
const stop = (event) => event.stopPropagation();
/// The heart and the collection button for a title, stacked with the heart on top, the same on
/// every page and screen size. Nothing shows for a title the server can't put on the list or in a
/// collection.
export function TitleListActions({ serverId, itemId, online = true, heart = true, collect = true, size = "size-5", className = "" }) {
    const state = useTitleLists(serverId, itemId, online);
    const canCollect = useCan("collections");
    const [choosing, setChoosing] = useState(false);
    const data = state.data;
    if (!data?.item)
        return null;
    const showHeart = heart && data.item.favorite;
    const showCollect = canCollect && collect && data.item.collect.length > 0;
    if (!showHeart && !showCollect)
        return null;
    return (
    // Taps here never reach the row or card behind the buttons.
    _jsxs("span", { className: `inline-flex shrink-0 flex-col items-center ${className}`, onClick: stop, onKeyDown: stop, children: [showHeart && _jsx(HeartButton, { serverId: serverId, itemId: itemId, state: data, size: size }), showCollect && (_jsx("button", { type: "button", onClick: () => setChoosing(true), className: "inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-800 dark:text-slate-400 dark:hover:bg-slate-800 dark:hover:text-slate-100", "aria-label": `Add ${data.item.collect[0].title} to a collection`, title: "Add to collection", children: _jsx(SquareStack, { className: size, "aria-hidden": "true" }) })), choosing &&
                createPortal(_jsx("span", { onClick: stop, onKeyDown: stop, children: _jsx(CollectionSheet, { serverId: serverId, targets: data.item.collect, onClose: () => setChoosing(false) }) }), document.body)] }));
}
function HeartButton({ serverId, itemId, state, size }) {
    const queryClient = useQueryClient();
    const target = state.item.favorite;
    const on = state.item.isFavorite;
    const name = listName(state.list);
    // Every title on the page that stands for the same movie or show changes with it.
    const setEverywhere = (value) => queryClient.setQueriesData({ queryKey: ["lists", serverId] }, (current) => current?.item?.favorite?.id === target.id ? { ...current, item: { ...current.item, isFavorite: value } } : current);
    const save = useMutation({
        mutationFn: (value) => api.setFavorite(serverId, target.id, value),
        onMutate: (value) => setEverywhere(value),
        onError: () => setEverywhere(on),
    });
    const what = target.id === itemId ? "" : ` ${target.title}`;
    const label = on ? `Remove${what} from your ${name}` : `Add${what} to your ${name}`;
    return (_jsx("button", { type: "button", onClick: () => save.mutate(!on), disabled: save.isPending, "aria-pressed": on, "aria-label": label, title: save.isError ? `Couldn't change your ${name}${save.error instanceof Error && save.error.message ? `: ${save.error.message}` : "."}` : label, className: `inline-flex size-9 items-center justify-center rounded-lg hover:bg-slate-100 disabled:cursor-wait dark:hover:bg-slate-800 ${save.isError ? "ring-1 ring-red-400" : ""}`, children: _jsx(Heart, { className: `${size} transition ${on ? "fill-rose-500 text-rose-500 dark:fill-rose-400 dark:text-rose-400" : "text-slate-400 hover:text-rose-500 dark:text-slate-500 dark:hover:text-rose-400"}`, "aria-hidden": "true" }) }));
}
const kindLabel = { movie: "Movie", show: "Show", season: "Season" };
/// The regular collections in the title's library: tap one to add the title or take it out, or
/// make a new one.
export function CollectionSheet({ serverId, targets, onClose }) {
    const [index, setIndex] = useState(0);
    const target = targets[Math.min(index, targets.length - 1)];
    const queryClient = useQueryClient();
    const key = ["collections", serverId, target.id];
    const query = useQuery({ queryKey: key, queryFn: () => api.collections(serverId, target.id), staleTime: 0, retry: false });
    const [pending, setPending] = useState(null);
    const toggle = useMutation({
        mutationFn: ({ id, on }) => api.setInCollection(serverId, target.id, id, on),
        onMutate: ({ id }) => setPending(id),
        onSuccess: (data) => queryClient.setQueryData(key, data),
        onSettled: () => {
            setPending(null);
            queryClient.invalidateQueries({ queryKey: ["browse-collections"] });
        },
    });
    const [naming, setNaming] = useState(false);
    const [name, setName] = useState("");
    const create = useMutation({
        mutationFn: (title) => api.createCollection(serverId, target.id, title),
        onSuccess: (data) => {
            queryClient.setQueryData(key, data);
            setNaming(false);
            setName("");
            queryClient.invalidateQueries({ queryKey: ["browse-collections"] });
        },
    });
    const data = query.data;
    const inCount = data?.collections.filter((c) => c.member).length ?? 0;
    let body;
    if (query.isPending)
        body = _jsx("p", { className: "p-4 text-sm text-slate-500", children: "Reading collections\u2026" });
    else if (query.error)
        body = _jsx("div", { className: "p-4", children: _jsx(ErrorText, { error: query.error }) });
    else if (data && data.collections.length === 0) {
        body = _jsx("p", { className: "p-4 text-sm text-slate-500", children: "This library has no regular collections yet. Make one below." });
    }
    else if (data) {
        body = (_jsx("ul", { className: "divide-y divide-slate-100 dark:divide-slate-800", "aria-label": "Collections", children: data.collections.map((collection) => {
                const busy = pending === collection.id;
                return (_jsx("li", { children: _jsxs("button", { type: "button", onClick: () => toggle.mutate({ id: collection.id, on: !collection.member }), disabled: toggle.isPending, "aria-pressed": collection.member, className: "flex w-full items-center gap-3 px-4 py-2.5 text-left hover:bg-slate-50 disabled:cursor-wait dark:hover:bg-slate-800/60", children: [_jsx("span", { className: "h-15 w-10 shrink-0 overflow-hidden rounded-md bg-slate-100 dark:bg-slate-800", children: collection.poster ? (_jsx("img", { src: collection.poster, alt: "", loading: "lazy", className: "h-full w-full object-cover" })) : (_jsx(SquareStack, { className: "m-auto mt-4 size-5 text-slate-400", "aria-hidden": "true" })) }), _jsxs("span", { className: "min-w-0 flex-1", children: [_jsx("span", { className: "block truncate font-medium", children: collection.title }), collection.count !== undefined && (_jsx("span", { className: "block text-xs text-slate-500", children: collection.count === 1 ? "1 title" : `${collection.count} titles` }))] }), _jsx("span", { className: `flex size-7 shrink-0 items-center justify-center rounded-full border ${collection.member
                                    ? "border-sky-600 bg-sky-600 text-white dark:border-sky-400 dark:bg-sky-400 dark:text-slate-950"
                                    : "border-slate-300 text-transparent dark:border-slate-600"} ${busy ? "animate-pulse" : ""}`, "aria-hidden": "true", children: _jsx(Check, { className: "size-4" }) })] }) }, collection.id));
            }) }));
    }
    return (_jsxs(Sheet, { title: "Add to collection", onClose: onClose, footer: naming ? (_jsxs("form", { className: "flex items-center gap-2", onSubmit: (event) => {
                event.preventDefault();
                if (name.trim())
                    create.mutate(name.trim());
            }, children: [_jsx("input", { autoFocus: true, value: name, onChange: (event) => setName(event.target.value), maxLength: 200, placeholder: "New collection name", "aria-label": "New collection name", className: "min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950" }), _jsx(Button, { type: "submit", disabled: !name.trim() || create.isPending, children: create.isPending ? "Making…" : "Create" })] })) : (_jsxs("button", { type: "button", onClick: () => setNaming(true), className: "inline-flex min-h-11 items-center gap-2 font-medium text-sky-700 dark:text-sky-300", disabled: !data, children: [_jsx(Plus, { className: "size-5", "aria-hidden": "true" }), " New collection"] })), children: [_jsxs("div", { className: "space-y-3 px-4 pt-3", children: [targets.length > 1 && (_jsx("div", { className: "inline-flex rounded-lg border border-slate-300 p-0.5 dark:border-slate-700", role: "group", "aria-label": "What to add", children: targets.map((option, position) => (_jsx("button", { type: "button", onClick: () => {
                                setIndex(position);
                                setNaming(false);
                            }, "aria-pressed": position === index, className: `min-h-9 rounded-md px-3 text-sm font-medium ${position === index ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-300"}`, children: kindLabel[option.kind] }, option.id))) })), _jsxs("div", { children: [_jsx("p", { className: "truncate font-semibold", children: data?.title ?? target.title }), _jsx("p", { className: "text-sm text-slate-500", children: data ? (inCount === 0 ? "Not in any collection" : inCount === 1 ? "In 1 collection" : `In ${inCount} collections`) : kindLabel[target.kind] })] }), _jsx(ErrorText, { error: toggle.error ?? create.error })] }), _jsx("div", { className: "pt-2", children: body })] }));
}
