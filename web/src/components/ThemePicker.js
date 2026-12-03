import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { Monitor, Moon, Sun } from "lucide-react";
import { setTheme, useTheme } from "../lib/theme";
const options = [
    { value: "auto", label: "Auto", icon: Monitor },
    { value: "light", label: "Light", icon: Sun },
    { value: "dark", label: "Dark", icon: Moon },
];
/// Segmented Auto / Light / Dark control, used in Settings.
export function ThemePicker() {
    const { choice } = useTheme();
    return (_jsx("div", { role: "radiogroup", "aria-label": "Appearance", className: "inline-flex rounded-lg border border-slate-200 bg-slate-100 p-1 dark:border-slate-800 dark:bg-slate-950", children: options.map(({ value, label, icon: Icon }) => (_jsxs("button", { role: "radio", "aria-checked": choice === value, onClick: () => setTheme(value), className: `inline-flex min-h-10 items-center gap-2 rounded-md px-3 text-sm font-medium ${choice === value
                ? "bg-white text-slate-950 shadow-sm dark:bg-slate-800 dark:text-white"
                : "text-slate-600 hover:text-slate-950 dark:text-slate-400 dark:hover:text-white"}`, children: [_jsx(Icon, { className: "size-4", "aria-hidden": "true" }), label] }, value))) }));
}
/// One-tap header button that cycles Auto → Light → Dark.
export function ThemeCycleButton() {
    const { choice } = useTheme();
    const index = options.findIndex((option) => option.value === choice);
    const next = options[(index + 1) % options.length];
    const Icon = options[index].icon;
    return (_jsx("button", { onClick: () => setTheme(next.value), title: `Appearance: ${options[index].label}. Switch to ${next.label}.`, "aria-label": `Appearance: ${options[index].label}. Switch to ${next.label}.`, className: "inline-flex size-11 shrink-0 items-center justify-center rounded-lg text-slate-600 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800", children: _jsx(Icon, { className: "size-5", "aria-hidden": "true" }) }));
}
