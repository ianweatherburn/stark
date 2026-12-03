import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { ThemeCycleButton } from "./ThemePicker";
/// Centered card used by setup and sign-in, before the main layout exists.
export function AuthShell({ title, subtitle, children }) {
    return (_jsxs("div", { className: "relative flex min-h-dvh items-center justify-center px-4 py-[max(2rem,env(safe-area-inset-top))]", children: [_jsx("div", { className: "absolute right-3 top-[max(0.75rem,env(safe-area-inset-top))]", children: _jsx(ThemeCycleButton, {}) }), _jsxs("div", { className: "w-full max-w-sm", children: [_jsxs("div", { className: "mb-6 flex flex-col items-center gap-3 text-center", children: [_jsx("img", { src: "/icon.svg", alt: "", className: "size-12" }), _jsx("h1", { className: "text-2xl font-semibold", children: title }), subtitle && _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: subtitle })] }), _jsx("div", { className: "rounded-xl border border-slate-200 bg-white p-5 shadow-sm dark:border-slate-800 dark:bg-slate-900", children: children })] })] }));
}
