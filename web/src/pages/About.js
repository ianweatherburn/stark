import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { Link } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Card, PageTitle } from "../components/Form";
function formatDate(value) {
    if (!value)
        return undefined;
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? value : date.toLocaleString([], { dateStyle: "medium", timeStyle: "short" });
}
export function AboutPage() {
    const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });
    const rows = [
        ["Version", version.data?.version],
        ["Build", version.data?.build],
        ["Commit", version.data?.commit],
        ["Built", formatDate(version.data?.buildDate)],
    ];
    return (_jsxs("div", { className: "mx-auto max-w-2xl", children: [_jsx(PageTitle, { children: "About Stark" }), _jsxs(Card, { children: [_jsxs("div", { className: "flex items-center gap-3", children: [_jsx("img", { src: "/icon.svg", alt: "", className: "size-12" }), _jsxs("div", { children: [_jsxs("p", { className: "text-lg font-semibold", children: ["Stark ", version.data?.version ?? "", version.data?.build && _jsxs("span", { className: "font-normal text-slate-500", children: [" build ", version.data.build] })] }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "Monitor and manage your Plex and Silo servers." })] })] }), _jsx("dl", { className: "mt-5 divide-y divide-slate-200 text-sm dark:divide-slate-800", children: rows.map(([label, value]) => (_jsxs("div", { className: "flex justify-between gap-4 py-2", children: [_jsx("dt", { className: "text-slate-500", children: label }), _jsx("dd", { className: "break-all text-right font-mono", children: value ?? "Not set" })] }, label))) }), _jsx(Link, { to: "/changelog", className: "mt-4 inline-flex min-h-11 items-center text-sm font-medium text-sky-600 dark:text-sky-400", children: "See what's changed" })] })] }));
}
