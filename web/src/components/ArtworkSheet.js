import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, ImageOff, Upload } from "lucide-react";
import { api } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { Sheet } from "./Sheet";
import { Segmented } from "../pages/WatchStats";
// Edit artwork: the posters and backgrounds the server offers for a title, and an upload. Nothing
// changes until a choice is confirmed with the button at the bottom.
const maxBytes = 10 * 1024 * 1024;
function readBase64(file) {
    return new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => {
            const result = String(reader.result ?? "");
            resolve(result.slice(result.indexOf(",") + 1));
        };
        reader.onerror = () => reject(reader.error ?? new Error("Couldn't read the file."));
        reader.readAsDataURL(file);
    });
}
export function ArtworkSheet({ serverId, itemId, title, showTitle, episode, onClose }) {
    const [kind, setKind] = useState("poster");
    const [forShow, setForShow] = useState(episode);
    const [picked, setPicked] = useState(null);
    const [upload, setUpload] = useState(null);
    const [done, setDone] = useState(null);
    const fileRef = useRef(null);
    const queryClient = useQueryClient();
    const list = useQuery({
        queryKey: ["artwork", serverId, itemId, kind, forShow],
        queryFn: () => api.artwork(serverId, itemId, kind, forShow),
        staleTime: 60_000,
    });
    const target = list.data?.itemID;
    const reset = () => {
        setPicked(null);
        if (upload)
            URL.revokeObjectURL(upload.url);
        setUpload(null);
    };
    const finished = (message) => {
        reset();
        setDone(message);
        queryClient.invalidateQueries({ queryKey: ["artwork", serverId] });
        queryClient.invalidateQueries({ queryKey: ["activity"] });
    };
    const apply = useMutation({
        mutationFn: () => api.useArtwork(serverId, target, kind, picked),
        onSuccess: (result) => finished(result.message),
    });
    const send = useMutation({
        mutationFn: async () => api.uploadArtwork(serverId, target, kind, await readBase64(upload.file)),
        onSuccess: (result) => finished(result.message),
    });
    const [fileProblem, setFileProblem] = useState(null);
    const choose = (file) => {
        setFileProblem(null);
        if (!file)
            return;
        if (!["image/jpeg", "image/png", "image/webp"].includes(file.type))
            return setFileProblem("Use a JPEG, PNG or WebP image.");
        if (file.size > maxBytes)
            return setFileProblem("Images can be at most 10 MB.");
        reset();
        setDone(null);
        setUpload({ file, url: URL.createObjectURL(file) });
    };
    const word = kind === "poster" ? "poster" : "background";
    const aspect = kind === "poster" ? "aspect-[2/3]" : "aspect-video";
    const busy = apply.isPending || send.isPending;
    return (_jsx(Sheet, { title: "Edit artwork", onClose: onClose, footer: (picked || upload) && (_jsxs("div", { className: "flex gap-2", children: [_jsx(Button, { variant: "secondary", onClick: reset, disabled: busy, children: "Cancel" }), _jsx(Button, { onClick: () => (upload ? send.mutate() : apply.mutate()), disabled: busy || !target, className: "flex-1", children: busy ? "Saving…" : upload ? `Upload and use this ${word}` : `Use this ${word}` })] })), children: _jsxs("div", { className: "space-y-4 p-4", children: [_jsxs("div", { children: [_jsx("p", { className: "font-semibold", children: forShow && showTitle ? showTitle : title }), forShow && showTitle && _jsx("p", { className: "text-xs text-slate-500", children: "The show's artwork, used for every episode" })] }), _jsxs("div", { className: "flex flex-wrap gap-2", children: [_jsx(Segmented, { value: kind, options: [{ value: "poster", label: "Poster" }, { value: "backdrop", label: "Background" }], onChange: (value) => { setKind(value); reset(); setDone(null); }, label: "Artwork" }), episode && (_jsx(Segmented, { value: forShow ? "show" : "episode", options: [{ value: "show", label: "Show" }, { value: "episode", label: "Episode" }], onChange: (value) => { setForShow(value === "show"); reset(); setDone(null); }, label: "Artwork for" }))] }), done && _jsx("p", { role: "status", className: "rounded-lg bg-emerald-50 px-3 py-2 text-sm text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200", children: done }), _jsx(ErrorText, { error: list.error ?? apply.error ?? send.error }), fileProblem && _jsx("p", { className: "text-sm text-rose-700 dark:text-rose-300", children: fileProblem }), _jsxs("div", { children: [_jsx("input", { ref: fileRef, type: "file", accept: "image/jpeg,image/png,image/webp", className: "sr-only", onChange: (event) => { choose(event.target.files?.[0]); event.target.value = ""; }, "aria-label": `Upload a ${word}` }), _jsxs(Button, { variant: "secondary", onClick: () => fileRef.current?.click(), disabled: busy || !target, children: [_jsx(Upload, { className: "size-4", "aria-hidden": "true" }), " Upload a ", word] }), _jsx("p", { className: "mt-1 text-xs text-slate-500", children: "JPEG, PNG or WebP, up to 10 MB." })] }), upload && (_jsx("div", { className: `w-40 overflow-hidden rounded-lg ring-2 ring-sky-500 ${aspect}`, children: _jsx("img", { src: upload.url, alt: `New ${word}`, className: "size-full object-cover" }) })), list.isPending && _jsxs("p", { className: "text-sm text-slate-500", children: ["Asking the server for ", word, "s\u2026"] }), list.data && list.data.choices.length === 0 && _jsxs("p", { className: "text-sm text-slate-500", children: ["The server offers no other ", word, "s for this title."] }), list.data && list.data.choices.length > 0 && (_jsx("ul", { className: `grid gap-3 ${kind === "poster" ? "grid-cols-3 sm:grid-cols-4" : "grid-cols-2 sm:grid-cols-3"}`, "aria-label": `${word}s`, children: list.data.choices.map((choice) => (_jsx(ChoiceTile, { choice: choice, aspect: aspect, picked: picked === choice.id, onPick: () => { if (upload)
                            URL.revokeObjectURL(upload.url); setUpload(null); setDone(null); setPicked(choice.selected ? null : choice.id); } }, choice.id))) }))] }) }));
}
function ChoiceTile({ choice, aspect, picked, onPick }) {
    const [failed, setFailed] = useState(false);
    const source = choice.provider?.split(".").pop()?.replace(/^agents$/, "") || undefined;
    return (_jsxs("li", { children: [_jsxs("button", { type: "button", onClick: onPick, "aria-pressed": picked || choice.selected, className: `relative block w-full overflow-hidden rounded-lg bg-slate-100 dark:bg-slate-800 ${aspect} ${picked ? "ring-2 ring-sky-500" : choice.selected ? "ring-2 ring-emerald-500" : "ring-1 ring-slate-200 dark:ring-slate-700"}`, "aria-label": choice.selected ? "In use" : "Choose this one", children: [choice.previewURL && !failed ? (_jsx("img", { src: choice.previewURL, alt: "", loading: "lazy", onError: () => setFailed(true), className: "size-full object-cover" })) : (_jsx("span", { className: "flex size-full items-center justify-center text-slate-400", children: _jsx(ImageOff, { className: "size-6", "aria-hidden": "true" }) })), choice.selected && (_jsxs("span", { className: "absolute left-1 top-1 inline-flex items-center gap-1 rounded-full bg-emerald-600 px-1.5 py-0.5 text-[10px] font-semibold text-white", children: [_jsx(Check, { className: "size-3", "aria-hidden": "true" }), " In use"] }))] }), (source || (choice.width && choice.height)) && (_jsx("p", { className: "mt-1 truncate text-[11px] text-slate-500", children: [source, choice.width && choice.height ? `${choice.width}×${choice.height}` : undefined].filter(Boolean).join(" · ") }))] }));
}
