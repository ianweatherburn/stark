import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useEffect, useRef } from "react";
import { ArrowLeft, X } from "lucide-react";
export const iconButton = "inline-flex size-11 shrink-0 items-center justify-center rounded-lg hover:bg-slate-100 dark:hover:bg-slate-800";
/// A panel over the page: a sheet from the bottom on phones, a dialog on wider screens. Escape
/// and the backdrop close it; `onBack` shows a Back button; `action` sits at the top right.
export function Sheet({ title, onClose, onBack, action, children, footer, scrollKey, }) {
    const closeRef = useRef(null);
    const scrollRef = useRef(null);
    const onCloseRef = useRef(onClose);
    onCloseRef.current = onClose;
    useEffect(() => {
        closeRef.current?.focus();
        const onKey = (event) => event.key === "Escape" && onCloseRef.current();
        window.addEventListener("keydown", onKey);
        const overflow = document.body.style.overflow;
        document.body.style.overflow = "hidden";
        return () => {
            window.removeEventListener("keydown", onKey);
            document.body.style.overflow = overflow;
        };
    }, []);
    useEffect(() => {
        scrollRef.current?.scrollTo({ top: 0 });
    }, [scrollKey]);
    return (_jsx("div", { className: "fixed inset-0 z-30 flex items-end justify-center bg-slate-950/60 sm:items-center sm:p-6", onClick: onClose, children: _jsxs("div", { role: "dialog", "aria-modal": "true", "aria-label": title, onClick: (event) => event.stopPropagation(), className: "flex max-h-[92dvh] w-full max-w-xl flex-col overflow-hidden rounded-t-2xl bg-white shadow-xl sm:rounded-2xl dark:bg-slate-900", children: [_jsxs("div", { className: "flex shrink-0 items-center gap-1 border-b border-slate-200 bg-white/95 px-2 py-1.5 backdrop-blur dark:border-slate-800 dark:bg-slate-900/95", children: [onBack ? (_jsx("button", { onClick: onBack, className: iconButton, "aria-label": "Back", children: _jsx(ArrowLeft, { className: "size-5", "aria-hidden": "true" }) })) : (_jsx("span", { className: "size-11 shrink-0", "aria-hidden": "true" })), _jsx("h2", { className: "min-w-0 flex-1 truncate text-center text-base font-semibold", children: title }), action, _jsx("button", { ref: closeRef, onClick: onClose, className: iconButton, "aria-label": "Close", children: _jsx(X, { className: "size-5", "aria-hidden": "true" }) })] }), _jsx("div", { ref: scrollRef, className: "min-h-0 flex-1 overflow-y-auto", children: children }), footer && (_jsx("div", { className: "shrink-0 border-t border-slate-200 px-4 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 dark:border-slate-800", children: footer })), !footer && _jsx("div", { className: "shrink-0 pb-[env(safe-area-inset-bottom)]" })] }) }));
}
/// A small menu under a top-right icon button, for filters.
export function MenuButton({ label, icon, badge, bare, width = "w-64", children }) {
    const ref = useRef(null);
    useEffect(() => {
        const onDown = (event) => {
            if (ref.current?.open && !ref.current.contains(event.target))
                ref.current.open = false;
        };
        const onKey = (event) => {
            if (event.key === "Escape" && ref.current)
                ref.current.open = false;
        };
        document.addEventListener("mousedown", onDown);
        document.addEventListener("keydown", onKey);
        return () => {
            document.removeEventListener("mousedown", onDown);
            document.removeEventListener("keydown", onKey);
        };
    }, []);
    const close = () => {
        if (ref.current)
            ref.current.open = false;
    };
    return (_jsxs("details", { ref: ref, className: width.includes("fixed") ? "sm:relative" : "relative", children: [_jsxs("summary", { "aria-label": label, title: label, className: `${iconButton} relative cursor-pointer list-none ${bare ? "text-slate-500" : "border border-slate-300 dark:border-slate-700"} [&::-webkit-details-marker]:hidden`, children: [icon, badge && _jsx("span", { className: "absolute right-1.5 top-1.5 size-2 rounded-full bg-sky-600 dark:bg-sky-400", "aria-hidden": "true" })] }), _jsx("div", { className: `absolute right-0 z-20 mt-2 ${width} max-w-[calc(100vw-2rem)] rounded-xl border border-slate-200 bg-white p-2 shadow-lg dark:border-slate-700 dark:bg-slate-900`, children: children(close) })] }));
}
/// One action in a MenuButton list.
export function MenuAction({ icon, onSelect, disabled, danger, hint, children }) {
    return (_jsxs("button", { role: "menuitem", onClick: onSelect, disabled: disabled, title: hint, className: `flex min-h-11 w-full items-center gap-3 rounded-lg px-3 text-left text-sm disabled:opacity-40 ${danger ? "text-rose-700 hover:bg-rose-50 dark:text-rose-300 dark:hover:bg-rose-500/10" : "hover:bg-slate-50 dark:hover:bg-slate-800"}`, children: [_jsx("span", { className: "shrink-0 [&>svg]:size-4", "aria-hidden": "true", children: icon }), _jsxs("span", { className: "min-w-0 flex-1", children: [children, hint && disabled && _jsx("span", { className: "block text-xs text-slate-500", children: hint })] })] }));
}
/// One choice in a MenuButton list.
export function MenuChoice({ selected, onSelect, children }) {
    return (_jsxs("button", { role: "menuitemradio", "aria-checked": selected, onClick: onSelect, className: `flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm ${selected ? "bg-sky-50 font-semibold text-sky-800 dark:bg-sky-500/15 dark:text-sky-200" : "hover:bg-slate-50 dark:hover:bg-slate-800"}`, children: [_jsx("span", { className: `size-2 shrink-0 rounded-full ${selected ? "bg-sky-600 dark:bg-sky-400" : "bg-transparent"}`, "aria-hidden": "true" }), children] }));
}
export function MenuHeading({ children }) {
    return _jsx("p", { className: "px-3 pb-1 pt-2 text-xs font-semibold uppercase tracking-wide text-slate-500", children: children });
}
