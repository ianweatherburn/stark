import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useQuery } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Card, ErrorText, PageTitle } from "../components/Form";
export function ChangelogPage() {
    const changelog = useQuery({ queryKey: ["changelog"], queryFn: api.changelog, staleTime: Infinity });
    const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });
    return (_jsxs("div", { className: "mx-auto max-w-3xl", children: [_jsx(PageTitle, { children: "Changelog" }), _jsx(ErrorText, { error: changelog.error }), changelog.isPending && _jsx("p", { className: "text-sm text-slate-500", children: "Loading\u2026" }), _jsx("div", { className: "space-y-4", children: changelog.data?.releases.filter((release) => release.sections.length > 0).map((release) => {
                    const current = release.version === version.data?.version;
                    return (_jsxs(Card, { children: [_jsxs("div", { className: "flex flex-wrap items-baseline gap-2", children: [_jsx("h2", { className: "text-lg font-semibold", children: release.version }), release.date && _jsx("span", { className: "text-sm text-slate-500", children: release.date }), current && _jsx("span", { className: "rounded-full bg-sky-100 px-2 py-0.5 text-xs font-medium text-sky-900 dark:bg-sky-500/20 dark:text-sky-200", children: "This version" })] }), release.sections.map((section) => (_jsxs("div", { className: "mt-3", children: [_jsx("h3", { className: "text-sm font-semibold text-slate-600 dark:text-slate-400", children: section.title }), _jsx("ul", { className: "mt-1 list-disc space-y-1 pl-5 text-sm", children: section.items.map((item, index) => (_jsx("li", { children: item }, index))) })] }, section.title)))] }, release.version));
                }) })] }));
}
