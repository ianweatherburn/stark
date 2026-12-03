import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { AlertTriangle, CheckCircle2, CircleDashed, Lock, WifiOff } from "lucide-react";
import { healthLabel, kindLabel, scopeHelp, scopeLabel } from "../lib/labels";
/// The server's brand logo, the same size and rounded shape for every kind. Jellyfin has no logo yet.
const kindLogo = {
    plex: "/brands/plex.png",
    silo: "/brands/silo.png",
};
export function KindMark({ kind, className = "" }) {
    const logo = kindLogo[kind];
    if (logo) {
        return (_jsx("img", { src: logo, alt: "", "aria-hidden": "true", draggable: false, className: `inline-block size-7 shrink-0 rounded-[27%] ring-1 ring-black/10 dark:ring-white/15 ${className}` }));
    }
    return (_jsx("span", { className: `inline-flex size-7 shrink-0 items-center justify-center rounded-[27%] bg-violet-400 text-xs font-bold text-slate-950 ${className}`, "aria-hidden": "true", children: kindLabel[kind].slice(0, 1) }));
}
export function HealthIcon({ health, className = "size-4" }) {
    switch (health) {
        case "online":
            return _jsx(CheckCircle2, { className: `${className} text-emerald-500`, "aria-label": healthLabel[health] });
        case "degraded":
            return _jsx(AlertTriangle, { className: `${className} text-amber-500`, "aria-label": healthLabel[health] });
        case "offline":
            return _jsx(WifiOff, { className: `${className} text-rose-500`, "aria-label": healthLabel[health] });
        case "unauthorized":
            return _jsx(Lock, { className: `${className} text-rose-500`, "aria-label": healthLabel[health] });
        default:
            return _jsx(CircleDashed, { className: `${className} text-slate-400`, "aria-label": healthLabel[health] });
    }
}
/// "Local · 4 ms": how Stark reaches the server. Relay is highlighted as a warning.
export function ConnectionBadge({ server }) {
    const connection = server.activeConnection;
    if (!connection) {
        return (_jsx("span", { className: "rounded-full bg-slate-200 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300", children: "Not connected" }));
    }
    const relay = connection.scope === "relay";
    return (_jsxs("span", { title: scopeHelp[connection.scope], className: `rounded-full px-2 py-0.5 text-xs font-medium ${relay
            ? "bg-amber-100 text-amber-900 dark:bg-amber-500/20 dark:text-amber-200"
            : "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200"}`, children: [scopeLabel[connection.scope], server.latencyMilliseconds !== undefined ? ` · ${server.latencyMilliseconds} ms` : ""] }));
}
