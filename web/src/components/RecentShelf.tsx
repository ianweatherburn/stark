import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { ChevronDown } from "lucide-react";
import { api, type AddedItem, type ServerStatus } from "../lib/api";
import { suggestionsOpenKey, useFlag } from "../lib/preferences";
import { MediaDialog } from "../pages/Library";
import { Poster } from "../pages/WatchStats";

// "Just added" at the end of Now Playing: the newest shows and movies on each server
// shown. Read only while the section is open, and kept 10 minutes, so an idle Now Playing page
// asks each server for its newest titles at most every 10 minutes.

const shelfSize = 10;

/// The newest 10 movies, or the 10 shows with the newest episodes (each show once).
export function shelfItems(items: AddedItem[], kind: "movie" | "show"): AddedItem[] {
  if (kind === "movie") return items.filter((item) => item.kind === "movie").slice(0, shelfSize);
  const seen = new Set<string>();
  const shows: AddedItem[] = [];
  for (const item of items) {
    if (item.kind !== "episode") continue;
    const show = item.show ?? item.title;
    if (seen.has(show)) continue;
    seen.add(show);
    shows.push(item);
    if (shows.length === shelfSize) break;
  }
  return shows;
}

export function RecentShelf({ servers }: { servers: ServerStatus[] }) {
  const [open, setOpen] = useFlag(suggestionsOpenKey, true);
  const [opened, setOpened] = useState<{ serverId: string; itemId: string } | null>(null);
  const online = servers.filter((server) => server.health !== "offline" && (server.kind === "plex" || server.kind === "silo"));
  if (online.length === 0) return null;
  return (
    <section aria-label="Just added" className="space-y-4">
      <button
        type="button"
        onClick={() => setOpen(!open)}
        aria-expanded={open}
        className="group flex min-h-11 w-full items-center gap-3 text-left"
      >
        <span className="h-px flex-1 bg-slate-300 dark:bg-slate-700" aria-hidden="true" />
        <span className="text-sm font-semibold text-slate-700 group-hover:text-slate-950 dark:text-slate-300 dark:group-hover:text-white">Just added</span>
        <ChevronDown className={`size-4 text-slate-500 transition ${open ? "" : "-rotate-90"}`} aria-hidden="true" />
        <span className="h-px flex-1 bg-slate-300 dark:bg-slate-700" aria-hidden="true" />
      </button>
      {open &&
        online.map((server) => (
          <div key={server.id} className="space-y-4">
            <Shelf server={server} kind="show" onOpen={(itemId) => setOpened({ serverId: server.id, itemId })} />
            <Shelf server={server} kind="movie" onOpen={(itemId) => setOpened({ serverId: server.id, itemId })} />
          </div>
        ))}
      {opened && <MediaDialog serverId={opened.serverId} itemId={opened.itemId} onClose={() => setOpened(null)} />}
    </section>
  );
}

function Shelf({ server, kind, onOpen }: { server: ServerStatus; kind: "movie" | "show"; onOpen: (itemId: string) => void }) {
  // The same reads as Insights > Library > Recently Added, so the two share Stark's cache.
  const query = useQuery({
    queryKey: ["features", "recent", server.id, kind],
    queryFn: () => api.recentlyAdded(server.id, kind),
    staleTime: 10 * 60_000,
    refetchInterval: 10 * 60_000,
    refetchIntervalInBackground: false,
    retry: false,
  });
  const items = shelfItems(query.data?.items ?? [], kind);
  if (query.isSuccess && items.length === 0) return null;
  if (query.isError) return null;
  const heading = `New ${kind === "show" ? "shows" : "movies"}`;
  return (
    <div>
      <h3 className="mb-2 text-sm font-semibold">
        {heading} <span className="font-normal text-slate-500">· {server.name}</span>
      </h3>
      <ul className="-mx-4 flex snap-x gap-3 overflow-x-auto px-4 pb-2 lg:mx-0 lg:px-0" aria-label={`${heading} on ${server.name}`}>
        {query.isPending &&
          Array.from({ length: 6 }, (_, index) => (
            <li key={index} className="w-24 shrink-0 sm:w-28" aria-hidden="true">
              <span className="block aspect-[2/3] animate-pulse rounded-lg bg-slate-200 dark:bg-slate-800" />
            </li>
          ))}
        {items.map((item) => {
          const title = kind === "show" ? item.show ?? item.title : item.title;
          const detail =
            kind === "show"
              ? item.season !== undefined && item.episode !== undefined ? `New: S${item.season} · E${item.episode}` : undefined
              : item.year?.toString();
          return (
            <li key={item.id} className="w-24 shrink-0 snap-start sm:w-28">
              <button type="button" onClick={() => onOpen(item.id)} className="block w-full text-left" title={title}>
                <Poster src={item.posterPath} title={title} />
                <span className="mt-1 block truncate text-xs font-medium">{title}</span>
                {detail && <span className="block truncate text-[11px] text-slate-500">{detail}</span>}
                {item.libraries && (
                  <span className="block truncate text-[11px] text-slate-500" title={`In ${item.libraries.join(", ")}`}>{item.libraries.join(" · ")}</span>
                )}
              </button>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
