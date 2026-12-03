import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useId } from "react";
export function Field({ label, hint, ...props }) {
    const id = useId();
    const hintId = `${id}-hint`;
    return (_jsxs("div", { children: [_jsx("label", { htmlFor: id, className: "mb-1 block text-sm font-medium", children: label }), _jsx("input", { ...props, id: id, "aria-describedby": hint ? hintId : undefined, className: "block min-h-11 w-full rounded-lg border border-slate-300 bg-white px-3 text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950" }), hint && (_jsx("p", { id: hintId, className: "mt-1 text-xs text-slate-500", children: hint }))] }));
}
export function Button({ children, variant = "primary", ...props }) {
    const styles = {
        primary: "bg-sky-600 text-white hover:bg-sky-500 disabled:bg-sky-600/50",
        secondary: "border border-slate-300 bg-white text-slate-900 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100 dark:hover:bg-slate-800",
        danger: "border border-rose-300 bg-white text-rose-700 hover:bg-rose-50 dark:border-rose-500/40 dark:bg-transparent dark:text-rose-300 dark:hover:bg-rose-500/10",
    };
    return (_jsx("button", { ...props, className: `inline-flex min-h-11 items-center justify-center gap-2 rounded-lg px-4 text-sm font-semibold disabled:cursor-not-allowed ${styles[variant]} ${props.className ?? ""}`, children: children }));
}
export function ErrorText({ error }) {
    if (!error)
        return null;
    const message = error instanceof Error ? error.message : String(error);
    return (_jsx("p", { role: "alert", className: "rounded-lg bg-rose-50 px-3 py-2 text-sm text-rose-800 dark:bg-rose-500/10 dark:text-rose-200", children: message }));
}
export function Card({ children, className = "" }) {
    return (_jsx("section", { className: `rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900 ${className}`, children: children }));
}
export function PageTitle({ children, action }) {
    return (_jsxs("div", { className: "mb-5 flex flex-wrap items-center justify-between gap-3", children: [_jsx("h1", { className: "text-xl font-semibold", children: children }), action] }));
}
/// An on/off switch with its label.
export function Toggle({ label, checked, disabled, onChange }) {
    return (_jsxs("label", { className: `inline-flex min-h-11 items-center gap-2 text-sm ${disabled ? "cursor-not-allowed opacity-50" : "cursor-pointer"}`, children: [_jsxs("span", { className: "relative inline-flex", children: [_jsx("input", { type: "checkbox", role: "switch", className: "peer sr-only", checked: checked, disabled: disabled, onChange: (event) => onChange(event.target.checked) }), _jsx("span", { className: "h-6 w-10 rounded-full bg-slate-300 transition peer-checked:bg-sky-600 peer-focus-visible:ring-2 peer-focus-visible:ring-sky-500 peer-focus-visible:ring-offset-2 dark:bg-slate-700 dark:peer-checked:bg-sky-500 dark:peer-focus-visible:ring-offset-slate-900" }), _jsx("span", { className: "absolute left-0.5 top-0.5 size-5 rounded-full bg-white shadow transition peer-checked:translate-x-4" })] }), label] }));
}
