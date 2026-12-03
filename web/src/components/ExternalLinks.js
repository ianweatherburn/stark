import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ExternalLink } from "lucide-react";
import { api } from "../lib/api";
import { ErrorText, Toggle } from "./Form";
// Outside links for a title: IMDb, TMDb, TVDB and Rotten Tomatoes, and Open in Plex or Silo.
// Each kind can be turned off in Settings > Links. The addresses are built here from the ids the
// server already returned, so showing them asks the media servers nothing more.
export const defaultLinks = { imdb: true, tmdb: true, tvdb: true, rottenTomatoes: true, openInServer: true };
export function useLinkSettings() {
    return useQuery({ queryKey: ["link-settings"], queryFn: api.linkSettings, staleTime: 5 * 60_000 });
}
/// The links a title can show, before Settings are applied.
export function externalLinks(details, kind) {
    const ids = details.externalIDs;
    const show = ids?.show ?? (details.mediaType === "show" || details.mediaType === "series" || details.mediaType === "episode");
    const links = [];
    if (details.openURL && (kind === "plex" || kind === "silo")) {
        links.push({ key: "openInServer", label: kind === "plex" ? "Open in Plex" : "Open in Silo", href: details.openURL });
    }
    if (ids?.imdb)
        links.push({ key: "imdb", label: "IMDb", href: `https://www.imdb.com/title/${encodeURIComponent(ids.imdb)}/` });
    if (ids?.tmdb)
        links.push({ key: "tmdb", label: "TMDb", href: `https://www.themoviedb.org/${show ? "tv" : "movie"}/${encodeURIComponent(ids.tmdb)}` });
    if (ids?.tvdb)
        links.push({ key: "tvdb", label: "TVDB", href: `https://www.thetvdb.com/dereferrer/${show ? "series" : "movie"}/${encodeURIComponent(ids.tvdb)}` });
    const isVideo = !details.mediaType || ["movie", "show", "series", "season", "episode"].includes(details.mediaType);
    if (isVideo && details.title) {
        // Rotten Tomatoes has no public id lookup, so this is a search for the title.
        links.push({ key: "rottenTomatoes", label: "Rotten Tomatoes", href: `https://www.rottentomatoes.com/search?search=${encodeURIComponent(details.title)}` });
    }
    return links;
}
export function ExternalLinks({ details, kind }) {
    const settings = useLinkSettings().data ?? defaultLinks;
    const links = externalLinks(details, kind).filter((link) => settings[link.key]);
    if (links.length === 0)
        return null;
    return (_jsx("ul", { className: "flex flex-wrap gap-2 px-4 pb-3", "aria-label": "Links", children: links.map((link) => (_jsx("li", { children: _jsxs("a", { href: link.href, target: "_blank", rel: "noreferrer noopener", className: `inline-flex min-h-9 items-center gap-1.5 rounded-full px-3 text-xs font-medium ${link.key === "openInServer"
                    ? "bg-sky-600 text-white hover:bg-sky-700 dark:bg-sky-500 dark:text-slate-950 dark:hover:bg-sky-400"
                    : "bg-slate-100 text-slate-800 hover:bg-slate-200 dark:bg-slate-800 dark:text-slate-200 dark:hover:bg-slate-700"}`, children: [link.label, _jsx(ExternalLink, { className: "size-3.5", "aria-hidden": "true" })] }) }, link.key))) }));
}
/// Settings > Links.
export function LinkSettingsForm() {
    const queryClient = useQueryClient();
    const query = useLinkSettings();
    const settings = query.data ?? defaultLinks;
    const save = useMutation({
        mutationFn: (next) => api.saveLinkSettings(next),
        onMutate: (next) => queryClient.setQueryData(["link-settings"], next),
        onSuccess: (data) => queryClient.setQueryData(["link-settings"], data),
        onError: () => queryClient.invalidateQueries({ queryKey: ["link-settings"] }),
    });
    const rows = [
        { key: "openInServer", label: "Open in Plex or Silo" },
        { key: "imdb", label: "IMDb" },
        { key: "tmdb", label: "TMDb (The Movie Database)" },
        { key: "tvdb", label: "TVDB" },
        { key: "rottenTomatoes", label: "Rotten Tomatoes" },
    ];
    return (_jsxs("div", { className: "space-y-1", children: [_jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "Links shown under a title in Media details. Rotten Tomatoes opens a search for the title, since neither server stores its id. Saved for every device." }), _jsx("div", { className: "flex flex-col", children: rows.map((row) => (_jsx(Toggle, { label: row.label, checked: settings[row.key], disabled: query.isPending, onChange: (value) => save.mutate({ ...settings, [row.key]: value }) }, row.key))) }), _jsx(ErrorText, { error: query.error ?? save.error })] }));
}
