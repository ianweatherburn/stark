import { useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, Heart, Plus, Search, SquareStack, X } from "lucide-react";
import { api, type CollectionsResponse, type ListLookupItem, type ListLookupResponse, type ListTarget } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { Sheet } from "./Sheet";
import { useCan } from "../lib/hooks";

// The heart (your Plex Watchlist or Silo Favorites) and Add to Collection, on any title.
//
// A page asks about all its titles at once: each heart joins a short queue and one request per
// server covers them, so a History page of 50 rows makes one call to Stark, not 50.

type ListKind = ListLookupResponse["list"];
export interface TitleListState {
  list: ListKind;
  item: ListLookupItem | null;
}

type Waiter = { resolve: (value: TitleListState) => void; reject: (error: unknown) => void };
const queues = new Map<string, { waiters: Map<string, Waiter[]>; timer: ReturnType<typeof setTimeout> }>();

function lookup(serverId: string, itemId: string): Promise<TitleListState> {
  return new Promise((resolve, reject) => {
    let queue = queues.get(serverId);
    if (!queue) {
      queue = {
        waiters: new Map(),
        timer: setTimeout(() => {
          const batch = queues.get(serverId);
          queues.delete(serverId);
          if (!batch) return;
          const ids = [...batch.waiters.keys()];
          api.listLookup(serverId, ids).then(
            (response) => {
              const found = new Map(response.items.map((item) => [item.itemID, item]));
              for (const [id, waiters] of batch.waiters) {
                for (const waiter of waiters) waiter.resolve({ list: response.list, item: found.get(id) ?? null });
              }
            },
            (error) => {
              for (const waiters of batch.waiters.values()) for (const waiter of waiters) waiter.reject(error);
            },
          );
        }, 30),
      };
      queues.set(serverId, queue);
    }
    const waiters = queue.waiters.get(itemId) ?? [];
    waiters.push({ resolve, reject });
    queue.waiters.set(itemId, waiters);
  });
}

export function useTitleLists(serverId: string | undefined, itemId: string | undefined, enabled = true) {
  return useQuery({
    queryKey: ["lists", serverId, itemId],
    queryFn: () => lookup(serverId!, itemId!),
    enabled: Boolean(serverId && itemId && enabled),
    staleTime: 5 * 60_000,
    retry: false,
  });
}

export function listName(list: ListKind) {
  return list === "watchlist" ? "Watchlist" : "Favorites";
}

const stop = (event: { stopPropagation: () => void }) => event.stopPropagation();

/// The heart and the collection button for a title, stacked with the heart on top, the same on
/// every page and screen size. Nothing shows for a title the server can't put on the list or in a
/// collection.
export function TitleListActions({ serverId, itemId, online = true, heart = true, collect = true, size = "size-5", className = "" }: {
  serverId: string;
  itemId: string;
  online?: boolean;
  heart?: boolean;
  collect?: boolean;
  size?: string;
  className?: string;
}) {
  const state = useTitleLists(serverId, itemId, online);
  const canCollect = useCan("collections");
  const [choosing, setChoosing] = useState(false);
  const data = state.data;
  if (!data?.item) return null;
  const showHeart = heart && data.item.favorite;
  const showCollect = canCollect && collect && data.item.collect.length > 0;
  if (!showHeart && !showCollect) return null;
  return (
    // Taps here never reach the row or card behind the buttons.
    <span className={`inline-flex shrink-0 flex-col items-center ${className}`} onClick={stop} onKeyDown={stop}>
      {showHeart && <HeartButton serverId={serverId} itemId={itemId} state={data} size={size} />}
      {showCollect && (
        <button
          type="button"
          onClick={() => setChoosing(true)}
          className="inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-800 dark:text-slate-400 dark:hover:bg-slate-800 dark:hover:text-slate-100"
          aria-label={`Add ${data.item.collect[0].title} to a collection`}
          title="Add to collection"
        >
          <SquareStack className={size} aria-hidden="true" />
        </button>
      )}
      {choosing &&
        createPortal(
          <span onClick={stop} onKeyDown={stop}>
            <CollectionSheet serverId={serverId} targets={data.item.collect} onClose={() => setChoosing(false)} />
          </span>,
          document.body,
        )}
    </span>
  );
}

function HeartButton({ serverId, itemId, state, size }: { serverId: string; itemId: string; state: TitleListState; size: string }) {
  const queryClient = useQueryClient();
  const target = state.item!.favorite!;
  const on = state.item!.isFavorite;
  const name = listName(state.list);
  // Every title on the page that stands for the same movie or show changes with it.
  const setEverywhere = (value: boolean) =>
    queryClient.setQueriesData<TitleListState>({ queryKey: ["lists", serverId] }, (current) =>
      current?.item?.favorite?.id === target.id ? { ...current, item: { ...current.item, isFavorite: value } } : current,
    );
  const save = useMutation({
    mutationFn: (value: boolean) => api.setFavorite(serverId, target.id, value),
    onMutate: (value) => setEverywhere(value),
    onError: () => setEverywhere(on),
  });
  const what = target.id === itemId ? "" : ` ${target.title}`;
  const label = on ? `Remove${what} from your ${name}` : `Add${what} to your ${name}`;
  return (
    <button
      type="button"
      onClick={() => save.mutate(!on)}
      disabled={save.isPending}
      aria-pressed={on}
      aria-label={label}
      title={save.isError ? `Couldn't change your ${name}${save.error instanceof Error && save.error.message ? `: ${save.error.message}` : "."}` : label}
      className={`inline-flex size-9 items-center justify-center rounded-lg hover:bg-slate-100 disabled:cursor-wait dark:hover:bg-slate-800 ${
        save.isError ? "ring-1 ring-red-400" : ""
      }`}
    >
      <Heart
        className={`${size} transition ${
          on ? "fill-rose-500 text-rose-500 dark:fill-rose-400 dark:text-rose-400" : "text-slate-400 hover:text-rose-500 dark:text-slate-500 dark:hover:text-rose-400"
        }`}
        aria-hidden="true"
      />
    </button>
  );
}

const kindLabel: Record<ListTarget["kind"], string> = { movie: "Movie", show: "Show", season: "Season" };

/// The regular collections in the title's library: tap one to add the title or take it out, or
/// make a new one.
/// A collection's poster, or a grey card with the collection glyph when it has none or it fails to load.
function CollectionPoster({ src }: { src?: string }) {
  const [failed, setFailed] = useState(false);
  return (
    <span className="flex h-15 w-10 shrink-0 items-center justify-center overflow-hidden rounded-md bg-slate-200 dark:bg-slate-800">
      {src && !failed ? (
        <img src={src} alt="" loading="lazy" onError={() => setFailed(true)} className="h-full w-full object-cover" />
      ) : (
        <SquareStack className="size-5 text-slate-500 dark:text-slate-400" aria-hidden="true" />
      )}
    </span>
  );
}

export function CollectionSheet({ serverId, targets, onClose }: { serverId: string; targets: ListTarget[]; onClose: () => void }) {
  const [index, setIndex] = useState(0);
  const target = targets[Math.min(index, targets.length - 1)];
  const queryClient = useQueryClient();
  const key = ["collections", serverId, target.id];
  const query = useQuery({ queryKey: key, queryFn: () => api.collections(serverId, target.id), staleTime: 0, retry: false });
  const [pending, setPending] = useState<string | null>(null);
  const toggle = useMutation({
    mutationFn: ({ id, on }: { id: string; on: boolean }) => api.setInCollection(serverId, target.id, id, on),
    onMutate: ({ id }) => setPending(id),
    onSuccess: (data) => queryClient.setQueryData(key, data),
    onSettled: () => {
      setPending(null);
      queryClient.invalidateQueries({ queryKey: ["browse-collections"] });
    },
  });
  const [naming, setNaming] = useState(false);
  const [name, setName] = useState("");
  const create = useMutation({
    mutationFn: (title: string) => api.createCollection(serverId, target.id, title),
    onSuccess: (data) => {
      queryClient.setQueryData(key, data);
      setNaming(false);
      setName("");
      queryClient.invalidateQueries({ queryKey: ["browse-collections"] });
    },
  });
  const data: CollectionsResponse | undefined = query.data;
  const inCount = data?.collections.filter((c) => c.member).length ?? 0;
  // Long collection lists filter as you type; matching ignores case and accents.
  const [search, setSearch] = useState("");
  const fold = (text: string) => text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
  const needle = fold(search.trim());
  const shown = data?.collections.filter((c) => !needle || fold(c.title).includes(needle)) ?? [];

  let body: ReactNode;
  if (query.isPending) body = <p className="p-4 text-sm text-slate-500">Reading collections…</p>;
  else if (query.error) body = <div className="p-4"><ErrorText error={query.error} /></div>;
  else if (data && data.collections.length === 0) {
    body = <p className="p-4 text-sm text-slate-500">This library has no regular collections yet. Make one below.</p>;
  } else if (data && shown.length === 0) {
    body = (
      <div className="space-y-2 p-4">
        <p className="text-sm text-slate-500">No collection matches "{search.trim()}".</p>
        <button
          type="button"
          onClick={() => {
            setName(search.trim());
            setNaming(true);
          }}
          className="inline-flex min-h-11 items-center gap-2 font-medium text-sky-700 dark:text-sky-300"
        >
          <Plus className="size-5" aria-hidden="true" /> Make a collection called "{search.trim()}"
        </button>
      </div>
    );
  } else if (data) {
    body = (
      <ul className="divide-y divide-slate-100 dark:divide-slate-800" aria-label="Collections">
        {shown.map((collection) => {
          const busy = pending === collection.id;
          return (
            <li key={collection.id}>
              <button
                type="button"
                onClick={() => toggle.mutate({ id: collection.id, on: !collection.member })}
                disabled={toggle.isPending}
                aria-pressed={collection.member}
                className="flex w-full items-center gap-3 px-4 py-2.5 text-left hover:bg-slate-50 disabled:cursor-wait dark:hover:bg-slate-800/60"
              >
                <CollectionPoster src={collection.poster} />
                <span className="min-w-0 flex-1">
                  <span className="block truncate font-medium">{collection.title}</span>
                  {collection.count !== undefined && (
                    <span className="block text-xs text-slate-500">{collection.count === 1 ? "1 title" : `${collection.count} titles`}</span>
                  )}
                </span>
                <span
                  className={`flex size-7 shrink-0 items-center justify-center rounded-full border ${
                    collection.member
                      ? "border-sky-600 bg-sky-600 text-white dark:border-sky-400 dark:bg-sky-400 dark:text-slate-950"
                      : "border-slate-300 text-transparent dark:border-slate-600"
                  } ${busy ? "animate-pulse" : ""}`}
                  aria-hidden="true"
                >
                  <Check className="size-4" />
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    );
  }

  return (
    <Sheet
      title="Add to collection"
      onClose={onClose}
      footer={
        naming ? (
          <form
            className="flex items-center gap-2"
            onSubmit={(event) => {
              event.preventDefault();
              if (name.trim()) create.mutate(name.trim());
            }}
          >
            <input
              autoFocus
              value={name}
              onChange={(event) => setName(event.target.value)}
              maxLength={200}
              placeholder="New collection name"
              aria-label="New collection name"
              className="min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950"
            />
            <Button type="submit" disabled={!name.trim() || create.isPending}>{create.isPending ? "Making…" : "Create"}</Button>
          </form>
        ) : (
          <button
            type="button"
            onClick={() => setNaming(true)}
            className="inline-flex min-h-11 items-center gap-2 font-medium text-sky-700 dark:text-sky-300"
            disabled={!data}
          >
            <Plus className="size-5" aria-hidden="true" /> New collection
          </button>
        )
      }
    >
      <div className="space-y-3 px-4 pt-3">
        {targets.length > 1 && (
          <div className="inline-flex rounded-lg border border-slate-300 p-0.5 dark:border-slate-700" role="group" aria-label="What to add">
            {targets.map((option, position) => (
              <button
                key={option.id}
                type="button"
                onClick={() => {
                  setIndex(position);
                  setNaming(false);
                }}
                aria-pressed={position === index}
                className={`min-h-9 rounded-md px-3 text-sm font-medium ${
                  position === index ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-300"
                }`}
              >
                {kindLabel[option.kind]}
              </button>
            ))}
          </div>
        )}
        <div>
          <p className="truncate font-semibold">{data?.title ?? target.title}</p>
          <p className="text-sm text-slate-500">
            {data ? (inCount === 0 ? "Not in any collection" : inCount === 1 ? "In 1 collection" : `In ${inCount} collections`) : kindLabel[target.kind]}
          </p>
        </div>
        {data && data.collections.length > 0 && (
          <label className="relative block">
            <span className="sr-only">Search collections</span>
            <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden="true" />
            <input
              type="text"
              value={search}
              onChange={(event) => setSearch(event.target.value)}
              placeholder={`Search ${data.collections.length} collections`}
              autoComplete="off"
              className="block min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-10 text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950"
            />
            {search && (
              <button
                type="button"
                onClick={() => setSearch("")}
                aria-label="Clear search"
                className="absolute right-1 top-1/2 inline-flex size-9 -translate-y-1/2 items-center justify-center rounded-md text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800"
              >
                <X className="size-4" aria-hidden="true" />
              </button>
            )}
          </label>
        )}
        <ErrorText error={toggle.error ?? create.error} />
      </div>
      <div className="pt-2">{body}</div>
    </Sheet>
  );
}
