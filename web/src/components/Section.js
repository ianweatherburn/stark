import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useId } from "react";
import { ChevronDown } from "lucide-react";
import { useFlag } from "../lib/preferences";
/// A settings group that opens and closes, remembered per browser.
export function Section({ id, title, summary, defaultOpen = false, children }) {
    const [open, setOpen] = useFlag(`stark.settings.${id}`, defaultOpen);
    const panel = useId();
    return (_jsxs("section", { className: "rounded-xl border border-slate-200 bg-white shadow-sm dark:border-slate-800 dark:bg-slate-900", children: [_jsx("h2", { children: _jsxs("button", { onClick: () => setOpen(!open), "aria-expanded": open, "aria-controls": panel, className: "flex min-h-14 w-full items-center gap-3 rounded-xl px-4 py-3 text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500", children: [_jsxs("span", { className: "min-w-0 flex-1", children: [_jsx("span", { className: "block text-base font-semibold", children: title }), summary && _jsx("span", { className: "block truncate text-sm font-normal text-slate-500", children: summary })] }), _jsx(ChevronDown, { className: `size-5 shrink-0 text-slate-500 transition-transform ${open ? "rotate-180" : ""}`, "aria-hidden": "true" })] }) }), _jsx("div", { id: panel, hidden: !open, className: "space-y-4 border-t border-slate-200 px-4 py-4 dark:border-slate-800", children: open && children })] }));
}
