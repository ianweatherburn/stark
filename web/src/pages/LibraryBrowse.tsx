import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useInfiniteQuery, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowDownWideNarrow, ArrowLeft, ArrowUpDown, ArrowUpNarrowWide, Check, ChevronRight, Filter, RefreshCw, Search } from "lucide-react";
import { api, type BrowseFilter, type BrowseItem, type BrowsePage } from "../lib/api";
import { useServers } from "../lib/hooks";
import { ErrorText } from "../components/Form";
import { MenuButton, MenuChoice, MenuHeading, Sheet, iconButton } from "../components/Sheet";
import { librarySortFields, librarySortKey, librarySortLabels, librarySorts, useChoice, type LibrarySort, type LibrarySortField } from "../lib/preferences";
import { MediaDialog, libraryHref } from "./Library";
import { Poster } from "./WatchStats";
import { TitleRating, canRate } from "../components/StarRating";
import { TitleListActions } from "../components/TitleLists";

// Insights > Library > a library: its titles (A to Z, with filters), its collections, and a
// chart of its resolutions. Titles open shows, seasons and episodes, then Media details. Each
// page asks the server only while it is open, 100 titles at a time; Statistics asks nothing.

type LibraryKind = "movie" | "show" | "mixed";

function useLibraryParams() {
  const { server = "", library = "" } = useParams();
  const [params] = useSearchParams();
  const kind = (["movie", "show", "mixed"].includes(params.get("kind") ?? "") ? params.get("kind") : "movie") as LibraryKind;
  const libraries = useQuery({ queryKey: ["features", "libraries", server], queryFn: () => api.libraries(server), staleTime: 60_000, enabled: server !== "" });
  const card = libraries.data?.libraries.find((l) => l.id === library);
  const servers = useServers();
  const serverName = servers.data?.servers.find((s) => s.id === server)?.name;
  const serverKind = servers.data?.servers.find((s) => s.id === server)?.kind;
  return { server, library, kind, card, libraries, serverName, serverKind };
}

/// Back to where the person came from, or to Insights > Library when opened directly.
function BackButton() {
  const navigate = useNavigate();
  const location = useLocation();
  return (
    <button
      onClick={() => (location.key !== "default" ? navigate(-1) : navigate("/insights?tab=library"))}
      className="inline-flex size-11 shrink-0 items-center justify-center rounded-lg border border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800"
      aria-label="Back"
    >
      <ArrowLeft className="size-5" aria-hidden="true" />
    </button>
  );
}

function Header({ title, subtitle, action }: { title: string; subtitle?: string; action?: React.ReactNode }) {
  return (
    <div className="flex items-center gap-3">
      <BackButton />
      <div className="min-w-0 flex-1">
        <h1 className="truncate text-xl font-semibold">{title}</h1>
        {subtitle && <p className="truncate text-sm text-slate-500">{subtitle}</p>}
      </div>
      {action}
    </div>
  );
}

function plural(count: number, one: string, many: string) {
  return `${count.toLocaleString()} ${count === 1 ? one : many}`;
}

function subtitle(item: BrowseItem, libraryKind: LibraryKind) {
  switch (item.kind) {
    case "movie":
      return item.year ? String(item.year) : undefined;
    case "show":
      return item.count !== undefined ? plural(item.count, "season", "seasons") : item.year ? String(item.year) : undefined;
    case "season":
      return item.count !== undefined ? plural(item.count, "episode", "episodes") : undefined;
    case "episode":
      return item.index !== undefined ? `Episode ${item.index}` : undefined;
    case "collection":
      return item.count !== undefined
        ? plural(item.count, libraryKind === "show" ? "show" : libraryKind === "movie" ? "movie" : "title", libraryKind === "show" ? "shows" : libraryKind === "movie" ? "movies" : "titles")
        : undefined;
  }
}

/// The letter a title files under: A to Z, or # for anything else. Leading articles are
/// skipped when the server gives no sort title.
export function letterFor(item: BrowseItem) {
  const name = (item.sortTitle ?? item.title.replace(/^(the|a|an)\s+/i, "")).trim();
  const first = name.normalize("NFD").charAt(0).toUpperCase();
  return first >= "A" && first <= "Z" ? first : "#";
}

/// The page header's height, so letter headings stick just below it.
function useHeaderHeight() {
  const [height, setHeight] = useState(0);
  useEffect(() => {
    const header = document.querySelector("header");
    if (!header) return;
    // On phones the header sits above the scrolling <main>, so letters stick at its top edge.
    const update = () => setHeight(getComputedStyle(header).position === "sticky" ? header.getBoundingClientRect().height : 0);
    update();
    const observer = new ResizeObserver(update);
    observer.observe(header);
    return () => observer.disconnect();
  }, []);
  return height;
}

/// Loads the next page when the end of the list comes into view.
function LoadMore({ onVisible, active }: { onVisible: () => void; active: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  const callback = useRef(onVisible);
  callback.current = onVisible;
  useEffect(() => {
    if (!active || !ref.current) return;
    const observer = new IntersectionObserver((entries) => entries.some((e) => e.isIntersecting) && callback.current(), { rootMargin: "600px" });
    observer.observe(ref.current);
    return () => observer.disconnect();
  }, [active]);
  return <div ref={ref} className="h-1" aria-hidden="true" />;
}

function ItemRow({ item, libraryKind, serverId, online, onOpen }: { item: BrowseItem; libraryKind: LibraryKind; serverId: string; online: boolean; onOpen: () => void }) {
  const wide = item.kind === "episode";
  const sub = subtitle(item, libraryKind);
  const drills = item.kind === "show" || item.kind === "season" || item.kind === "collection";
  // Movies and shows get the heart; a season row only Add to Collection, as its heart would be the show's.
  const lists = item.kind === "movie" || item.kind === "show" || item.kind === "season";
  return (
    <div className="flex items-center rounded-xl border border-slate-200 bg-white shadow-sm hover:border-sky-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-sky-500">
    <button
      onClick={onOpen}
      className="flex min-w-0 flex-1 items-center gap-3 rounded-xl p-2.5 text-left"
    >
      <span className={wide ? "w-28 shrink-0" : "w-14 shrink-0"}>
        {wide ? (
          item.posterPath ? (
            <img src={item.posterPath} alt="" loading="lazy" className="aspect-video w-full rounded-md object-cover" />
          ) : (
            <span className="block aspect-video w-full rounded-md bg-slate-100 dark:bg-slate-800" aria-hidden="true" />
          )
        ) : (
          <Poster src={item.posterPath} title={item.title} />
        )}
      </span>
      <span className="min-w-0 flex-1">
        <span className="block truncate text-base font-medium">{item.title}</span>
        {sub && <span className="block text-sm text-slate-600 dark:text-slate-400">{sub}</span>}
      </span>
      {drills && <ChevronRight className="size-5 shrink-0 text-slate-400" aria-hidden="true" />}
    </button>
    {lists && <TitleListActions serverId={serverId} itemId={item.id} online={online} heart={item.kind !== "season"} className="pr-1.5" />}
    </div>
  );
}

/// A list of titles: rows under sticky letter headings when `letters`, loading more as it scrolls.
function ItemList({ pages, letters, libraryKind, onOpen, fetchNext, hasNext, loadingNext }: {
  pages: BrowsePage[];
  letters: boolean;
  libraryKind: LibraryKind;
  onOpen: (item: BrowseItem) => void;
  fetchNext: () => void;
  hasNext: boolean;
  loadingNext: boolean;
}) {
  const top = useHeaderHeight();
  const { server = "" } = useParams();
  const online = useServers().data?.servers.find((s) => s.id === server)?.health !== "offline";
  const items = pages.flatMap((page) => page.items);
  const groups = useMemo(() => {
    if (!letters) return [{ letter: "", items }];
    const result: { letter: string; items: BrowseItem[] }[] = [];
    for (const item of items) {
      const letter = letterFor(item);
      if (result.at(-1)?.letter === letter) result.at(-1)!.items.push(item);
      else result.push({ letter, items: [item] });
    }
    return result;
  }, [items, letters]);
  return (
    <div>
      {groups.map((group, index) => (
        <section key={`${group.letter}-${index}`} aria-label={group.letter ? `Titles under ${group.letter}` : undefined}>
          {group.letter && (
            <h2
              style={{ top }}
              className="sticky z-[5] -mx-4 border-y border-slate-200 bg-white/90 px-4 py-1 text-sm font-semibold backdrop-blur lg:mx-0 lg:rounded-lg lg:border dark:border-slate-800 dark:bg-slate-900/90"
            >
              {group.letter}
            </h2>
          )}
          <ul className="grid gap-2 py-2 lg:grid-cols-2">
            {group.items.map((item) => (
              <li key={`${item.kind}-${item.id}`}>
                <ItemRow item={item} libraryKind={libraryKind} serverId={server} online={online} onOpen={() => onOpen(item)} />
              </li>
            ))}
          </ul>
        </section>
      ))}
      <LoadMore onVisible={fetchNext} active={hasNext && !loadingNext} />
      {loadingNext && <p className="py-2 text-sm text-slate-500">Loading more…</p>}
    </div>
  );
}

function childrenHref(server: string, library: string, libraryKind: LibraryKind, item: BrowseItem, show?: string) {
  const query = `kind=${libraryKind}&of=${item.kind}&title=${encodeURIComponent(item.title)}${item.kind === "season" && show ? `&show=${encodeURIComponent(show)}` : ""}${item.kind === "season" && item.index !== undefined ? `&season=${item.index}` : ""}`;
  return `/insights/library/${encodeURIComponent(server)}/${encodeURIComponent(library)}/children/${encodeURIComponent(item.id)}?${query}`;
}

/// Opens a title: shows, seasons and collections list what's in them; movies and episodes
/// show Media details over the page.
function useOpener(server: string, library: string, libraryKind: LibraryKind, show?: string) {
  const navigate = useNavigate();
  const [details, setDetails] = useState<string | null>(null);
  const open = (item: BrowseItem) => {
    if (item.kind === "movie" || item.kind === "episode") setDetails(item.id);
    else navigate(childrenHref(server, library, libraryKind, item, show));
  };
  const dialog = details ? <MediaDialog serverId={server} itemId={details} onClose={() => setDetails(null)} /> : null;
  return { open, dialog };
}

// MARK: Titles

/// Insights > Library > a library > Library: every movie or show, A to Z, with filters.
export function LibraryTitlesPage() {
  const { server, library, kind, card, serverName } = useLibraryParams();
  const [params, setParams] = useSearchParams();
  const filter = params.get("filter") && params.get("value") ? { key: params.get("filter")!, value: params.get("value")! } : undefined;
  const filterLabel = params.get("label") ?? undefined;
  const [choosing, setChoosing] = useState(false);
  const queryClient = useQueryClient();
  const [sort, setSort] = useChoice<LibrarySort>(librarySortKey(kind), librarySorts(kind), "title:asc");
  const [sortField, sortOrder] = sort.split(":") as [LibrarySortField, "asc" | "desc"];
  const key = ["browse", server, library, kind, filter?.key ?? "", filter?.value ?? "", sort];
  const query = useInfiniteQuery({
    queryKey: key,
    queryFn: ({ pageParam }) => api.browse(server, library, kind, filter, pageParam, sortField, sortOrder).then((r) => r.page),
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (last) => last.next,
    staleTime: 5 * 60_000,
  });
  const { open, dialog } = useOpener(server, library, kind);
  const total = query.data?.pages[0]?.total;
  const noun = kind === "show" ? ["show", "shows"] : kind === "movie" ? ["movie", "movies"] : ["title", "titles"];
  const setFilter = (next?: { key: string; value: string; label: string }) => {
    setParams((current) => {
      const updated = new URLSearchParams(current);
      for (const name of ["filter", "value", "label"]) updated.delete(name);
      if (next) {
        updated.set("filter", next.key);
        updated.set("value", next.value);
        updated.set("label", next.label);
      }
      return updated;
    }, { replace: true });
    setChoosing(false);
  };

  return (
    <div className="space-y-3">
      <Header
        title={card?.name ?? "Library"}
        subtitle={[serverName, total !== undefined ? plural(total, noun[0], noun[1]) : undefined, filterLabel, sort === "title:asc" ? undefined : sortLabel(sortField, sortOrder)]
          .filter(Boolean).join(" · ")}
        action={
          <div className="flex shrink-0 items-center rounded-full border border-slate-300 dark:border-slate-700">
            <SortMenu kind={kind} sort={sort} onChange={setSort} />
            <button onClick={() => setChoosing(true)} className={`${iconButton} rounded-full ${filter ? "text-sky-600 dark:text-sky-400" : ""}`} aria-label="Filter" title="Filter">
              <Filter className="size-5" aria-hidden="true" />
            </button>
            <button
              onClick={() => queryClient.resetQueries({ queryKey: key })}
              className={`${iconButton} rounded-full`}
              aria-label="Refresh"
              title="Refresh"
            >
              <RefreshCw className={`size-5 ${query.isFetching ? "animate-spin" : ""}`} aria-hidden="true" />
            </button>
          </div>
        }
      />
      {filter && (
        <p className="flex flex-wrap items-center gap-2 text-sm">
          <span className="rounded-full bg-sky-100 px-3 py-1 font-medium text-sky-900 dark:bg-sky-500/15 dark:text-sky-200">{filterLabel ?? filter.value}</span>
          <button onClick={() => setFilter()} className="min-h-11 font-medium text-sky-700 dark:text-sky-300">Clear filter</button>
        </p>
      )}
      <ErrorText error={query.error} />
      {query.isPending && <p className="text-sm text-slate-500">Reading {serverName ?? "the server"}…</p>}
      {query.data && query.data.pages[0].items.length === 0 && <p className="text-sm text-slate-500">{filter ? "Nothing matches this filter." : "This library is empty."}</p>}
      {query.data && (
        <ItemList
          pages={query.data.pages}
          letters={sortField === "title"}
          libraryKind={kind}
          onOpen={open}
          fetchNext={() => query.fetchNextPage()}
          hasNext={query.hasNextPage}
          loadingNext={query.isFetchingNextPage}
        />
      )}
      {choosing && <FilterSheet server={server} library={library} kind={kind} current={filter} onClose={() => setChoosing(false)} onChoose={setFilter} />}
      {dialog}
    </div>
  );
}

function orderWords(field: LibrarySortField, order: "asc" | "desc"): string {
  if (field === "title") return order === "asc" ? "A to Z" : "Z to A";
  if (field === "rating") return order === "desc" ? "highest first" : "lowest first";
  return order === "desc" ? "newest first" : "oldest first";
}

function sortLabel(field: LibrarySortField, order: "asc" | "desc"): string {
  return `${librarySortLabels[field]}, ${orderWords(field, order)}`;
}

/// The library's sort: a field (Title, Last episode added for shows, Date added, Release date,
/// Rating) and a direction, remembered per kind of library in this browser.
function SortMenu({ kind, sort, onChange }: { kind: string; sort: LibrarySort; onChange: (sort: LibrarySort) => void }) {
  const [field, order] = sort.split(":") as [LibrarySortField, "asc" | "desc"];
  const OrderIcon = order === "desc" ? ArrowDownWideNarrow : ArrowUpNarrowWide;
  const defaultOrder = (option: LibrarySortField) => (option === "title" ? "asc" : "desc");
  return (
    <MenuButton label={`Sort: ${sortLabel(field, order)}`} icon={<ArrowUpDown className="size-5" aria-hidden="true" />} bare badge={sort !== "title:asc"} width="w-60">
      {(close) => (
        <div role="menu" aria-label="Sort">
          <MenuHeading>Sort by</MenuHeading>
          {librarySortFields(kind).map((option) => (
            <MenuChoice key={option} selected={field === option} onSelect={() => { onChange(`${option}:${field === option ? order : defaultOrder(option)}`); close(); }}>
              {librarySortLabels[option]}
            </MenuChoice>
          ))}
          <MenuHeading>Order</MenuHeading>
          {(["asc", "desc"] as const).map((option) => (
            <MenuChoice key={option} selected={order === option} onSelect={() => { onChange(`${field}:${option}`); close(); }}>
              <span className="inline-flex items-center gap-2">
                {option === order && <OrderIcon className="size-4" aria-hidden="true" />}
                {orderWords(field, option).replace(/^./, (c) => c.toUpperCase())}
              </span>
            </MenuChoice>
          ))}
        </div>
      )}
    </MenuButton>
  );
}

/// The library's filters, then a filter's values. Boolean filters (such as HDR) apply at once.
function FilterSheet({ server, library, kind, current, onClose, onChoose }: {
  server: string;
  library: string;
  kind: LibraryKind;
  current?: { key: string; value: string };
  onClose: () => void;
  onChoose: (filter?: { key: string; value: string; label: string }) => void;
}) {
  const [picked, setPicked] = useState<BrowseFilter | null>(null);
  const [search, setSearch] = useState("");
  const filters = useQuery({ queryKey: ["browse-filters", server, library, kind], queryFn: () => api.browseFilters(server, library, kind), staleTime: 10 * 60_000 });
  const values = useQuery({
    queryKey: ["browse-filter-values", server, library, kind, picked?.key],
    queryFn: () => api.browseFilterValues(server, library, kind, picked!.key),
    enabled: picked !== null,
    staleTime: 10 * 60_000,
  });
  const row = "flex min-h-12 w-full items-center gap-3 px-4 text-left text-base hover:bg-slate-50 dark:hover:bg-slate-800/60";
  const shown = (values.data?.values ?? []).filter((v) => v.title.toLowerCase().includes(search.trim().toLowerCase()));
  return (
    <Sheet
      title={picked ? picked.title : "Filters"}
      onClose={onClose}
      onBack={picked ? () => { setPicked(null); setSearch(""); } : undefined}
      scrollKey={picked?.key ?? "filters"}
    >
      {!picked && (
        <>
          <ErrorText error={filters.error} />
          {filters.isPending && <p className="px-4 py-3 text-sm text-slate-500">Reading filters…</p>}
          <ul className="divide-y divide-slate-100 dark:divide-slate-800">
            <li>
              <button className={row} onClick={() => onChoose()}>
                <span className="flex-1">No filters</span>
                {!current && <Check className="size-5 text-sky-600 dark:text-sky-400" aria-label="Selected" />}
              </button>
            </li>
            {(filters.data?.filters ?? []).map((filter) => (
              <li key={filter.key}>
                <button
                  className={row}
                  onClick={() => (filter.kind === "boolean" ? onChoose({ key: filter.key, value: "1", label: filter.title }) : setPicked(filter))}
                >
                  <span className="flex-1">{filter.title}</span>
                  {current?.key === filter.key && <Check className="size-5 text-sky-600 dark:text-sky-400" aria-label="In use" />}
                  {filter.kind === "list" && <ChevronRight className="size-5 text-slate-400" aria-hidden="true" />}
                </button>
              </li>
            ))}
          </ul>
        </>
      )}
      {picked && (
        <>
          <label className="relative mx-4 my-2 block">
            <span className="sr-only">Search {picked.title}</span>
            <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden="true" />
            <input
              type="search"
              value={search}
              onChange={(event) => setSearch(event.target.value)}
              placeholder={`Search ${picked.title.toLowerCase()}`}
              className="min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-base dark:border-slate-700 dark:bg-slate-950"
            />
          </label>
          <ErrorText error={values.error} />
          {values.isPending && <p className="px-4 py-3 text-sm text-slate-500">Reading {picked.title.toLowerCase()}…</p>}
          {values.data && shown.length === 0 && <p className="px-4 py-3 text-sm text-slate-500">Nothing to choose.</p>}
          <ul className="divide-y divide-slate-100 dark:divide-slate-800">
            {shown.slice(0, 500).map((value) => (
              <li key={value.value}>
                <button className={row} onClick={() => onChoose({ key: picked.key, value: value.value, label: `${picked.title}: ${value.title}` })}>
                  <span className="flex-1">{value.title}</span>
                  {current?.key === picked.key && current.value === value.value && <Check className="size-5 text-sky-600 dark:text-sky-400" aria-label="Selected" />}
                </button>
              </li>
            ))}
          </ul>
          {shown.length > 500 && <p className="px-4 py-3 text-sm text-slate-500">Showing 500 of {shown.length.toLocaleString()}. Search to narrow it down.</p>}
        </>
      )}
    </Sheet>
  );
}

// MARK: Collections and children

/// Insights > Library > a library > Collections.
export function LibraryCollectionsPage() {
  const { server, library, kind, card, serverName } = useLibraryParams();
  const query = useInfiniteQuery({
    queryKey: ["browse-collections", server, library],
    queryFn: ({ pageParam }) => api.browseCollections(server, library, pageParam).then((r) => r.page),
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (last) => last.next,
    staleTime: 5 * 60_000,
  });
  const { open, dialog } = useOpener(server, library, kind);
  const count = query.data?.pages.reduce((sum, page) => sum + page.items.length, 0);
  return (
    <div className="space-y-3">
      <Header title={`${card?.name ?? "Library"} collections`} subtitle={[serverName, query.hasNextPage ? undefined : count !== undefined ? plural(count, "collection", "collections") : undefined].filter(Boolean).join(" · ")} />
      <ErrorText error={query.error} />
      {query.isPending && <p className="text-sm text-slate-500">Reading {serverName ?? "the server"}…</p>}
      {query.data && count === 0 && <p className="text-sm text-slate-500">No collections in this library.</p>}
      {query.data && (
        <ItemList pages={query.data.pages} letters={false} libraryKind={kind} onOpen={open} fetchNext={() => query.fetchNextPage()} hasNext={query.hasNextPage} loadingNext={query.isFetchingNextPage} />
      )}
      {dialog}
    </div>
  );
}

/// What's in a collection, a show's seasons, or a season's episodes.
export function LibraryChildrenPage() {
  const { server, library, kind, serverName, serverKind } = useLibraryParams();
  const { id = "" } = useParams();
  const [params] = useSearchParams();
  const of = (["collection", "show", "season"].includes(params.get("of") ?? "") ? params.get("of") : "collection") as "collection" | "show" | "season";
  const title = params.get("title") ?? "";
  const query = useInfiniteQuery({
    queryKey: ["browse-children", server, library, of, id],
    queryFn: ({ pageParam }) => api.browseChildren(server, library, id, of, pageParam).then((r) => r.page),
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (last) => last.next,
    staleTime: 5 * 60_000,
  });
  const { open, dialog } = useOpener(server, library, kind, of === "show" ? title : undefined);
  const items = query.data?.pages.flatMap((page) => page.items) ?? [];
  const show = params.get("show") ?? undefined;
  const seasonNumber = params.get("season") ? Number(params.get("season")) : undefined;
  const what = of === "show" ? ["season", "seasons"] : of === "season" ? ["episode", "episodes"] : kind === "show" ? ["show", "shows"] : kind === "movie" ? ["movie", "movies"] : ["title", "titles"];
  return (
    <div className="space-y-3">
      <Header
        title={title || "Library"}
        subtitle={[of === "season" ? show : undefined, serverName, query.hasNextPage ? undefined : query.data ? plural(items.length, what[0], what[1]) : undefined].filter(Boolean).join(" · ")}
        action={(of === "show" || of === "season") && <TitleListActions serverId={server} itemId={id} heart={of === "show"} className="-mr-2" />}
      />
      {(of === "show" || of === "season") && canRate(serverKind, of) && (
        <div className="flex flex-wrap items-center gap-x-3">
          <span className="text-sm font-medium text-slate-600 dark:text-slate-400">{of === "show" ? "Your rating of the show" : "Your rating of this season"}</span>
          <TitleRating
            serverId={server}
            itemId={id}
            context={of === "show" ? { kind: "show", title } : { kind: "season", title, showTitle: show, season: Number.isFinite(seasonNumber) ? seasonNumber : undefined }}
            label={of === "show" ? `Your rating of ${title}` : `Your rating of ${[show, title].filter(Boolean).join(", ")}`}
          />
        </div>
      )}
      <ErrorText error={query.error} />
      {query.isPending && <p className="text-sm text-slate-500">Reading {serverName ?? "the server"}…</p>}
      {query.data && items.length === 0 && <p className="text-sm text-slate-500">Nothing here.</p>}
      {query.data && (
        <ItemList pages={query.data.pages} letters={false} libraryKind={kind} onOpen={open} fetchNext={() => query.fetchNextPage()} hasNext={query.hasNextPage} loadingNext={query.isFetchingNextPage} />
      )}
      {dialog}
    </div>
  );
}

// MARK: Statistics

const resolutionOrder = ["4K", "2K", "1080p", "720p", "576p", "480p", "SD"];
const resolutionColors = ["#f0a050", "#e85a7d", "#4aa8e0", "#4fd1a5", "#b086d8", "#e3c84a", "#8b97a8"];

/// Insights > Library > a library > Statistics: how many titles are in each resolution. It
/// comes from Stark's daily count of the library, so it asks the server nothing.
export function LibraryStatsPage() {
  const { server, card, libraries, serverName } = useLibraryParams();
  const episodes = card?.kind === "show";
  const entries = Object.entries(card?.resolutions ?? {}).sort(
    ([a, x], [b, y]) => (resolutionOrder.indexOf(a) + 1 || 99) - (resolutionOrder.indexOf(b) + 1 || 99) || y - x,
  );
  const total = entries.reduce((sum, [, count]) => sum + count, 0);
  const sorted = [...entries].sort(([, x], [, y]) => y - x);
  return (
    <div className="space-y-4">
      <Header title={`Statistics: ${card?.name ?? "Library"}`} subtitle={serverName} />
      <ErrorText error={libraries.error} />
      {libraries.isPending && <p className="text-sm text-slate-500">Loading…</p>}
      {libraries.data && !card && <p className="text-sm text-slate-500">That library isn't on this server any more.</p>}
      {card && total === 0 && (
        <p className="text-sm text-slate-500">
          {libraries.data?.counting
            ? "Stark is counting this library now. The chart appears when it's done."
            : "Stark hasn't counted resolutions for this library yet. They're worked out with the daily count from 4 AM, or press the refresh button at the top of "}
          {!libraries.data?.counting && <Link to="/insights?tab=library" className="font-medium text-sky-700 dark:text-sky-300">Insights, Library</Link>}
          {!libraries.data?.counting && "."}
        </p>
      )}
      {card && total > 0 && (
        <div className="mx-auto max-w-xl rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900">
          <Donut entries={sorted.map(([label, count]) => ({ label, count, color: colorFor(label, entries) }))} total={total} noun={episodes ? "episodes" : card.kind === "movie" ? "movies" : "titles"} />
          <ul className="mt-4 flex flex-wrap justify-center gap-x-4 gap-y-1 text-sm">
            {sorted.map(([label, count]) => (
              <li key={label} className="inline-flex items-center gap-1.5">
                <span className="inline-block h-1.5 w-3 rounded-full" style={{ background: colorFor(label, entries) }} aria-hidden="true" />
                {label} <span className="tabular-nums text-slate-500">({percent(count, total)}, {count.toLocaleString()})</span>
              </li>
            ))}
          </ul>
          <p className="mt-3 text-center text-xs text-slate-500">
            {episodes ? "Each episode" : "Each movie"} counts once, by its first file.
            {libraries.data?.countedAt && ` Counted ${new Date(libraries.data.countedAt).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}.`}
          </p>
        </div>
      )}
      {card && (
        <p className="text-center text-sm">
          <Link to={libraryHref(server, card)} className="font-medium text-sky-700 dark:text-sky-300">Browse {card.name}</Link>
        </p>
      )}
    </div>
  );
}

function colorFor(label: string, entries: [string, number][]) {
  const index = resolutionOrder.indexOf(label);
  if (index >= 0) return resolutionColors[index];
  return resolutionColors[(entries.findIndex(([l]) => l === label) % resolutionColors.length) || 0];
}

function percent(count: number, total: number) {
  const value = (count / total) * 100;
  return `${value >= 1 || value === 0 ? Math.round(value) : value.toFixed(1)}%`;
}

/// A ring with one arc per resolution, the count on each big enough arc.
function Donut({ entries, total, noun }: { entries: { label: string; count: number; color: string }[]; total: number; noun: string }) {
  const size = 280;
  const radius = 104; // outer edge 136 of 140, so the stroke is never clipped
  const width = 64;
  const center = size / 2;
  let angle = -Math.PI / 2;
  const arcs = entries.map((entry) => {
    const sweep = (entry.count / total) * Math.PI * 2;
    const start = angle;
    angle += sweep;
    return { ...entry, start, end: angle, sweep };
  });
  const point = (a: number, r: number) => [center + r * Math.cos(a), center + r * Math.sin(a)];
  return (
    <svg viewBox={`0 0 ${size} ${size}`} className="mx-auto block w-full max-w-xs" role="img" aria-label={entries.map((e) => `${e.label} ${e.count}`).join(", ")}>
      {arcs.map((arc) => {
        if (arc.sweep >= Math.PI * 2 - 0.0001) {
          return <circle key={arc.label} cx={center} cy={center} r={radius} fill="none" stroke={arc.color} strokeWidth={width} />;
        }
        const [x1, y1] = point(arc.start, radius);
        const [x2, y2] = point(arc.end, radius);
        return (
          <path
            key={arc.label}
            d={`M ${x1} ${y1} A ${radius} ${radius} 0 ${arc.sweep > Math.PI ? 1 : 0} 1 ${x2} ${y2}`}
            fill="none"
            stroke={arc.color}
            strokeWidth={width}
            className="stroke-linecap-butt"
          />
        );
      })}
      {arcs
        .filter((arc) => arc.sweep > 0.35)
        .map((arc) => {
          const [x, y] = point(arc.start + arc.sweep / 2, radius);
          return (
            <text key={`${arc.label}-n`} x={x} y={y} textAnchor="middle" dominantBaseline="central" className="fill-slate-950 text-[13px] font-medium tabular-nums">
              {arc.count.toLocaleString()}
            </text>
          );
        })}
      <text x={center} y={center - 10} textAnchor="middle" className="fill-slate-500 text-[12px]"># of</text>
      <text x={center} y={center + 14} textAnchor="middle" className="fill-slate-900 text-[22px] font-semibold dark:fill-white">{noun}</text>
    </svg>
  );
}


