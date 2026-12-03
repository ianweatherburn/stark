import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useEffect, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { EllipsisVertical, Star, StarHalf, X } from "lucide-react";
import { MenuButton } from "./Sheet";
import { api } from "../lib/api";
/// "3.5 stars" from Stark's 1 to 10 scale.
export function starsLabel(rating) {
    const stars = rating / 2;
    return `${stars} ${stars === 1 ? "star" : "stars"}`;
}
/// Five stars, each with a half: 1 to 10, like Plex and Silo.
export function Stars({ value, size = "size-4" }) {
    const rating = value ?? 0;
    return (_jsx("span", { className: "inline-flex items-center", "aria-hidden": "true", children: [1, 2, 3, 4, 5].map((star) => {
            const full = rating >= star * 2;
            const half = !full && rating === star * 2 - 1;
            return (_jsxs("span", { className: `relative inline-block ${size}`, children: [_jsx(Star, { className: `absolute inset-0 ${size} text-slate-300 dark:text-slate-600`, strokeWidth: 1.75 }), full && _jsx(Star, { className: `absolute inset-0 ${size} fill-amber-400 text-amber-500 dark:fill-amber-300 dark:text-amber-300`, strokeWidth: 1.75 }), half && _jsx(StarHalf, { className: `absolute inset-0 ${size} fill-amber-400 text-amber-500 dark:fill-amber-300 dark:text-amber-300`, strokeWidth: 1.75 })] }, star));
        }) }));
}
/// Tap or click a star to rate: the left half of a star gives half a star. Arrow keys move by
/// half a star. Taps never reach the card behind the stars.
export function StarInput({ value, onChange, disabled, size = "size-6", label }) {
    const [hover, setHover] = useState(null);
    const ref = useRef(null);
    const current = value ?? 0;
    function ratingAt(event) {
        const box = ref.current?.getBoundingClientRect();
        if (!box || box.width === 0)
            return current;
        const fraction = Math.min(0.9999, Math.max(0, (event.clientX - box.left) / box.width));
        return Math.max(1, Math.ceil(fraction * 10));
    }
    function onKey(event) {
        let next = null;
        if (event.key === "ArrowRight" || event.key === "ArrowUp")
            next = Math.min(10, current + 1);
        else if (event.key === "ArrowLeft" || event.key === "ArrowDown")
            next = Math.max(1, current - 1);
        else if (event.key === "Home")
            next = 1;
        else if (event.key === "End")
            next = 10;
        else if (event.key === "Delete" || event.key === "Backspace") {
            event.preventDefault();
            event.stopPropagation();
            if (current)
                onChange(null);
            return;
        }
        if (next === null)
            return;
        event.preventDefault();
        event.stopPropagation();
        onChange(next);
    }
    return (_jsxs("span", { className: "inline-flex items-center gap-1", onClick: (event) => event.stopPropagation(), children: [_jsx("div", { ref: ref, role: "slider", tabIndex: disabled ? -1 : 0, "aria-label": label, "aria-valuemin": 0, "aria-valuemax": 10, "aria-valuenow": current, "aria-valuetext": current ? starsLabel(current) : "Not rated", "aria-disabled": disabled, onPointerMove: (event) => !disabled && event.pointerType === "mouse" && setHover(ratingAt(event)), onPointerLeave: () => setHover(null), onClick: (event) => {
                    event.stopPropagation();
                    event.preventDefault();
                    if (disabled)
                        return;
                    onChange(ratingAt(event));
                }, onKeyDown: onKey, className: `-my-1 rounded-md py-1 outline-none focus-visible:ring-2 focus-visible:ring-sky-500 ${disabled ? "cursor-wait opacity-60" : "cursor-pointer"}`, children: _jsx(Stars, { value: hover ?? current, size: size }) }), current > 0 && !disabled && (_jsx("button", { type: "button", onClick: (event) => {
                    event.stopPropagation();
                    onChange(null);
                }, className: "flex size-8 items-center justify-center rounded-md text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800 dark:hover:text-slate-200", "aria-label": "Clear rating", title: "Clear rating", children: _jsx(X, { className: "size-3.5", "aria-hidden": "true" }) }))] }));
}
/// Your rating of a title on a server: read from Stark (no server is asked) and set on the server.
export function TitleRating({ serverId, itemId, initial, size, compact, context, label = "Your rating" }) {
    const queryClient = useQueryClient();
    const key = ["rating", serverId, itemId];
    // Read from Stark only, so it's cheap to ask again each time a title opens.
    const query = useQuery({
        queryKey: key,
        queryFn: () => api.rating(serverId, itemId),
        staleTime: 0,
        enabled: initial === undefined,
    });
    const save = useMutation({
        mutationFn: (rating) => api.setRating(serverId, itemId, rating, context),
        onMutate: (rating) => queryClient.setQueryData(key, { serverID: serverId, itemID: itemId, rating: rating ?? undefined }),
        onSuccess: (data) => {
            queryClient.setQueryData(key, data);
            queryClient.invalidateQueries({ queryKey: ["stats", "ratings"] });
        },
        onError: () => queryClient.invalidateQueries({ queryKey: key }),
    });
    // Each new report from the server (Media details) wins over what was remembered; a rating set
    // here afterwards wins until the server reports again.
    useEffect(() => {
        if (initial === undefined)
            return;
        queryClient.setQueryData(["rating", serverId, itemId], { serverID: serverId, itemID: itemId, rating: initial ?? undefined });
    }, [initial, queryClient, serverId, itemId]);
    const value = query.data !== undefined ? query.data.rating : initial;
    return (_jsxs("span", { className: "inline-flex flex-wrap items-center gap-x-2", children: [_jsx(StarInput, { value: value, onChange: (rating) => save.mutate(rating), disabled: save.isPending, size: size, label: label }), (!compact || save.isError) && (_jsx("span", { className: "text-xs text-slate-500", "aria-live": "polite", children: save.isError ? `Couldn't save the rating${save.error instanceof Error && save.error.message ? `: ${save.error.message}` : "."}` : save.isPending ? "Saving…" : value ? starsLabel(value) : "Not rated" }))] }));
}
/// What a server lets you rate. Silo rates movies and shows only: not seasons or episodes.
export function canRate(serverKind, mediaType) {
    if (!mediaType)
        return false;
    if (serverKind === "silo")
        return mediaType === "movie" || mediaType === "show" || mediaType === "series";
    return ["movie", "show", "series", "season", "episode"].includes(mediaType);
}
/// An episode's stars, with a ⋮ menu to rate its season and its show. Where the server can't rate
/// episodes (Silo), the show's stars stand in their place.
export function EpisodeRatings({ serverId, serverKind, itemId, initial, parents, size = "size-5", compact }) {
    if (!canRate(serverKind, "episode")) {
        const show = parents.find((parent) => parent.kind === "show");
        if (!show)
            return null;
        return (_jsxs("span", { className: "inline-flex flex-wrap items-center gap-x-2", children: [_jsx("span", { className: "text-xs font-medium text-slate-500", children: "Show" }), _jsx(TitleRating, { serverId: serverId, itemId: show.id, initial: initial !== undefined ? (show.userRating ?? null) : undefined, size: size, compact: compact, context: { kind: "show", title: show.title }, label: `Your rating of ${show.title}` })] }));
    }
    parents = parents.filter((parent) => canRate(serverKind, parent.kind));
    if (parents.length === 0)
        return _jsx(TitleRating, { serverId: serverId, itemId: itemId, initial: initial, size: size, compact: compact, label: "Your rating of this episode" });
    return (_jsxs("span", { className: "inline-flex flex-wrap items-center gap-x-1", children: [_jsx(TitleRating, { serverId: serverId, itemId: itemId, initial: initial, size: size, compact: compact, label: "Your rating of this episode" }), _jsx(MenuButton, { label: "Rate the season or show", icon: _jsx(EllipsisVertical, { className: "size-5", "aria-hidden": "true" }), bare: true, children: () => (_jsx("div", { className: "space-y-2 p-1", children: parents.map((parent) => {
                        const name = parent.kind === "season" ? (parent.season !== undefined ? `Season ${parent.season}` : parent.title) : parent.title;
                        return (_jsxs("div", { children: [_jsx("p", { className: "px-1 text-xs font-semibold uppercase tracking-wide text-slate-500", children: parent.kind === "season" ? "Rate the season" : "Rate the show" }), _jsx("p", { className: "truncate px-1 text-sm font-medium", children: name }), _jsx(TitleRating, { serverId: serverId, itemId: parent.id, 
                                    // The show's rating comes with Media details; a season's is Stark's copy.
                                    initial: parent.kind === "show" && initial !== undefined ? (parent.userRating ?? null) : undefined, size: "size-5", context: { kind: parent.kind, title: parent.title, showTitle: parent.showTitle, season: parent.season }, label: `Your rating of ${parent.kind === "season" && parent.showTitle ? `${parent.showTitle}, ${name}` : name}` })] }, parent.kind));
                    }) })) })] }));
}
