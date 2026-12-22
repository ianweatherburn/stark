import { useState } from "react";
import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { ArrowDownWideNarrow, ArrowUpNarrowWide, ArrowUpDown, ChevronDown } from "lucide-react";
import { api, type ServerStatus, type ShelfItem } from "../lib/api";
import {
  mediaCountKey, mediaCounts, mediaSortFields, mediaSortLabels, suggestionsOpenKey, useChoice, useFlag, useMediaDefaultSort, useMediaSort,
  type MediaKind, type MediaSort, type MediaSortField,
} from "../lib/preferences";
import { MediaDialog } from "../pages/Library";
import { Poster } from "../pages/WatchStats";
import { MenuButton, MenuChoice, MenuHeading, iconButton } from "./Sheet";

// "Media" at the end of Now Playing: a row of shows and a row of movies for each server shown,
// sorted as each row's menu says. Read only while the section is open, and kept 10 minutes, so
// an idle Now Playing page asks each server for each row at most every 10 minutes.

export function MediaShelf({ servers }: { servers: ServerStatus[] }) {
  const [open, setOpen] = useFlag(suggestionsOpenKey, true);
  const [opened, setOpened] = useState<{ serverId: string; itemId: string } | null>(null);
  const online = servers.filter((server) => server.health !== "offline" && (server.kind === "plex" || server.kind === "silo"));
  if (online.length === 0) return null;
  return (
    <section aria-label="Media" className="space-y-4">
      <button
        type="button"
        onClick={() => setOpen(!open)}
        aria-expanded={open}
        className="group flex min-h-11 w-full items-center gap-3 text-left"
      >
        <span className="h-px flex-1 bg-slate-300 dark:bg-slate-700" aria-hidden="true" />
        <span className="text-sm font-semibold text-slate-700 group-hover:text-slate-950 dark:text-slate-300 dark:group-hover:text-white">Media</span>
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

export function splitSort(sort: MediaSort): [MediaSortField, "desc" | "asc"] {
  const [field, order] = sort.split(":") as [MediaSortField, "desc" | "asc"];
  return [field, order];
}

/// Words for each direction of a sort: dates newest/oldest, ratings highest/lowest.
export function orderLabel(field: MediaSortField, order: "desc" | "asc"): string {
  if (field === "rating") return order === "desc" ? "Highest first" : "Lowest first";
  return order === "desc" ? "Newest first" : "Oldest first";
}

const monthDay = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short" });
const fullDate = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short", year: "numeric" });

function shortDate(iso: string | undefined): string | undefined {
  if (!iso) return undefined;
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return undefined;
  return date.getFullYear() === new Date().getFullYear() ? monthDay.format(date) : fullDate.format(date);
}

function releaseLabel(item: ShelfItem): string | undefined {
  const match = item.releaseDate?.match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (match) return fullDate.format(new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  return item.year?.toString();
}

/// The line under a poster: the value the row is sorted on.
export function shelfDetail(item: ShelfItem, field: MediaSortField): string | undefined {
  switch (field) {
    case "lastEpisode": {
      const code = item.lastSeason !== undefined && item.lastEpisode !== undefined ? `S${item.lastSeason} · E${item.lastEpisode}` : undefined;
      const when = shortDate(item.lastEpisodeAt);
      return code && when ? `${code} · ${when}` : code ? `New: ${code}` : when ? `Added ${when}` : undefined;
    }
    case "added": {
      const when = shortDate(item.addedAt);
      return when ? `Added ${when}` : undefined;
    }
    case "released":
      return releaseLabel(item);
    case "rating":
      return item.rating !== undefined && item.rating !== null ? `★ ${item.rating.toFixed(1)}` : "No rating";
  }
}

function Shelf({ server, kind, onOpen }: { server: ServerStatus; kind: MediaKind; onOpen: (itemId: string) => void }) {
  const [sort, setSort] = useMediaSort(kind);
  const [defaultSort] = useMediaDefaultSort(kind);
  const [countText] = useChoice(mediaCountKey, mediaCounts, "10");
  const count = Number(countText);
  const [field, order] = splitSort(sort);
  const query = useQuery({
    queryKey: ["features", "shelf", server.id, kind, sort, count],
    queryFn: () => api.shelf(server.id, kind, field, order, count),
    staleTime: 10 * 60_000,
    refetchInterval: 10 * 60_000,
    refetchIntervalInBackground: false,
    placeholderData: keepPreviousData,
    retry: false,
  });
  const items = query.data?.items ?? [];
  if (query.isSuccess && !query.isPlaceholderData && items.length === 0 && sort === defaultSort) return null;
  const heading = kind === "show" ? "Shows" : "Movies";
  const OrderIcon = order === "desc" ? ArrowDownWideNarrow : ArrowUpNarrowWide;
  return (
    <div>
      <div className="mb-1 flex items-center gap-1">
        <h3 className="min-w-0 flex-1 text-sm font-semibold">
          {heading} <span className="font-normal text-slate-500">· {server.name}</span>
          <span className="block truncate text-xs font-normal text-slate-500 sm:ml-2 sm:inline">
            {mediaSortLabels[field]}, {orderLabel(field, order).toLowerCase()}
          </span>
        </h3>
        <MenuButton label={`Sort ${heading.toLowerCase()}: ${mediaSortLabels[field]}`} icon={<ArrowUpDown className="size-4" aria-hidden="true" />} bare badge={sort !== defaultSort} width="w-60">
          {(close) => (
            <div role="menu" aria-label={`Sort ${heading.toLowerCase()}`}>
              <MenuHeading>Sort {heading.toLowerCase()} by</MenuHeading>
              {mediaSortFields[kind].map((option) => (
                <MenuChoice key={option} selected={field === option} onSelect={() => { setSort(`${option}:${order}`); close(); }}>
                  {mediaSortLabels[option]}
                </MenuChoice>
              ))}
              <MenuHeading>Order</MenuHeading>
              {(["desc", "asc"] as const).map((option) => (
                <MenuChoice key={option} selected={order === option} onSelect={() => { setSort(`${field}:${option}`); close(); }}>
                  {orderLabel(field, option)}
                </MenuChoice>
              ))}
            </div>
          )}
        </MenuButton>
        <button
          type="button"
          onClick={() => setSort(`${field}:${order === "desc" ? "asc" : "desc"}`)}
          className={`${iconButton} text-slate-500`}
          aria-label={`${orderLabel(field, order)}. Switch to ${orderLabel(field, order === "desc" ? "asc" : "desc").toLowerCase()}`}
          title={`${orderLabel(field, order)} (tap to reverse)`}
        >
          <OrderIcon className="size-4" aria-hidden="true" />
        </button>
      </div>
      {query.isError && <p className="text-sm text-slate-500">{server.name} couldn't sort {heading.toLowerCase()} this way. Try another sort.</p>}
      {query.isSuccess && items.length === 0 && <p className="text-sm text-slate-500">No {heading.toLowerCase()} yet.</p>}
      <ul
        className={`-mx-4 flex snap-x gap-3 overflow-x-auto px-4 pb-2 transition-opacity lg:mx-0 lg:px-0 ${query.isPlaceholderData ? "opacity-60" : ""}`}
        aria-label={`${heading} on ${server.name}`}
        aria-busy={query.isFetching}
      >
        {query.isPending &&
          Array.from({ length: Math.min(count, 6) }, (_, index) => (
            <li key={index} className="w-24 shrink-0 sm:w-28" aria-hidden="true">
              <span className="block aspect-[2/3] animate-pulse rounded-lg bg-slate-200 dark:bg-slate-800" />
            </li>
          ))}
        {items.map((item) => {
          const detail = shelfDetail(item, field);
          return (
            <li key={item.id} className="w-24 shrink-0 snap-start sm:w-28">
              <button type="button" onClick={() => onOpen(item.id)} className="block w-full text-left" title={item.title}>
                <Poster src={item.posterPath} title={item.title} />
                <span className="mt-1 block truncate text-xs font-medium">{item.title}</span>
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
