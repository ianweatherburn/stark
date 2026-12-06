// Insights > Library: Libraries and Recently Added for the server chosen with the Server control. Each asks
// that server only while it shows.

import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowDown, ArrowLeft, ArrowUp, Eye, EyeOff, MoreHorizontal, RefreshCw, Search, SlidersHorizontal, X } from "lucide-react";
import {
  api,
  type AddedItem,
  type CastMember,
  type LibraryCard,
  type LibraryAction,
  type LibraryLayout,
  type ServerStatus,
} from "../lib/api";
import { useActiveServer, useCan, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { ErrorText, PageTitle } from "../components/Form";
import { MediaDetailsView, PersonView } from "../components/MediaPanels";
import { InfoTip } from "../components/InfoTip";
import { KindMark } from "../components/ServerBits";
import { Poster, Segmented } from "./WatchStats";

function ServerNote({ server, children }: { server: ServerStatus; children: ReactNode }) {
  return (
    <p className="flex items-center gap-2 text-xs text-slate-500">
      <KindMark kind={server.kind} />
      <span>{children}</span>
    </p>
  );
}

// MARK: Libraries

export function formatBytes(bytes?: number) {
  if (bytes === undefined) return undefined;
  if (bytes >= 1e12) return `${(bytes / 1e12).toFixed(bytes >= 1e13 ? 1 : 2)} TB`;
  if (bytes >= 1e9) return `${(bytes / 1e9).toFixed(bytes >= 1e11 ? 0 : 1)} GB`;
  return `${Math.round(bytes / 1e6)} MB`;
}

function plural(count: number, one: string, many: string) {
  return `${count.toLocaleString()} ${count === 1 ? one : many}`;
}

/// A library's own pages: its titles, collections and statistics.
export function libraryHref(serverId: string, library: LibraryCard) {
  return `/insights/library/${encodeURIComponent(serverId)}/${encodeURIComponent(library.id)}?kind=${library.kind}`;
}

export function libraryCounts(library: LibraryCard) {
  const shows = library.shows !== undefined ? `${plural(library.shows, "show", "shows")}${library.episodes !== undefined ? ` (${plural(library.episodes, "episode", "episodes")})` : ""}` : undefined;
  const movies = library.movies !== undefined ? plural(library.movies, "movie", "movies") : undefined;
  if (library.kind === "movie") return movies;
  if (library.kind === "show") return shows;
  return [movies, shows].filter(Boolean).join(" · ") || undefined;
}

function age(iso?: string) {
  if (!iso) return undefined;
  const since = new Date(iso);
  const now = new Date();
  // Whole calendar months since, then years and months: "1 year 6 months".
  let months = (now.getFullYear() - since.getFullYear()) * 12 + now.getMonth() - since.getMonth();
  if (now.getDate() < since.getDate()) months -= 1;
  const days = Math.max(0, Math.floor((now.getTime() - since.getTime()) / 86_400_000));
  const years = Math.floor(months / 12);
  const rest = months % 12;
  const span =
    months < 1
      ? plural(days, "day", "days")
      : [years > 0 ? plural(years, "year", "years") : undefined, rest > 0 ? plural(rest, "month", "months") : undefined].filter(Boolean).join(" ");
  return `${span} old (since ${since.toLocaleDateString([], { month: "short", year: "numeric" })})`;
}

function useLibraries(server: ServerStatus) {
  return useQuery({
    queryKey: ["features", "libraries", server.id],
    queryFn: () => api.libraries(server.id),
    staleTime: 60_000,
    refetchInterval: (query) => (query.state.data?.counting ? 5000 : false),
  });
}

/// What the ⓘ next to the server's name says on Insights > Library: when the counts were taken,
/// and how many libraries are hidden. Shares the libraries query, so it asks the server for nothing more.
export function LibrariesInfo({ server }: { server: ServerStatus }) {
  const query = useLibraries(server);
  if (!query.data) return null;
  const hiddenCount = query.data.libraries.filter((library) => library.hidden).length;
  return (
    <InfoTip label={`About ${server.name}'s libraries`}>
      <p>
        {query.data.counting
          ? `Counting ${server.name}'s libraries. This reads every title once, so it can take a few minutes.`
          : query.data.countedAt
            ? `Counts and sizes from ${new Date(query.data.countedAt).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}. Stark counts again each day from 4 AM, or now with the refresh button at the top.`
            : "Not counted yet."}
        {hiddenCount > 0 && ` ${plural(hiddenCount, "library", "libraries")} hidden.`}
      </p>
    </InfoTip>
  );
}

export function LibrariesView({ server }: { server: ServerStatus }) {
  const query = useLibraries(server);
  const isAdmin = useCan("admin");
  const queryClient = useQueryClient();
  const [search, setSearch] = useState("");
  const count = useMutation({
    mutationFn: () => api.countLibraries(server.id),
    onSuccess: () => setTimeout(() => queryClient.invalidateQueries({ queryKey: ["features", "libraries", server.id] }), 500),
  });
  const shown = (query.data?.libraries ?? []).filter((library) => !library.hidden && library.name.toLowerCase().includes(search.trim().toLowerCase()));
  const sized = shown.filter((library) => library.sizeBytes !== undefined);
  const totalBytes = sized.reduce((sum, library) => sum + (library.sizeBytes ?? 0), 0);
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <label className="relative min-w-0 flex-1 sm:max-w-xs">
          <span className="sr-only">Search libraries</span>
          <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden="true" />
          <input
            type="search"
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Search libraries"
            className="min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-sm dark:border-slate-700 dark:bg-slate-900"
          />
        </label>
        {isAdmin && <Link
          to="/insights/libraries/edit"
          className="inline-flex min-h-11 items-center gap-2 rounded-lg border border-slate-300 px-3 text-sm font-medium hover:bg-slate-50 dark:border-slate-700 dark:hover:bg-slate-800"
        >
          <SlidersHorizontal className="size-4" aria-hidden="true" /> Order and hide
        </Link>}
        {/* Counts every library again now (titles, sizes, resolutions), instead of waiting for 4 AM. */}
        <button
          type="button"
          onClick={() => count.mutate()}
          disabled={count.isPending || query.data?.counting}
          aria-label={query.data?.counting ? "Counting libraries" : "Count libraries now"}
          title={query.data?.counting ? "Counting libraries…" : "Count libraries now"}
          className="ml-auto inline-flex size-11 items-center justify-center rounded-lg border border-slate-300 text-slate-700 hover:bg-slate-50 disabled:opacity-60 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
        >
          <RefreshCw className={`size-4 ${count.isPending || query.data?.counting ? "animate-spin" : ""}`} aria-hidden="true" />
        </button>
      </div>
      <ErrorText error={query.error ?? count.error} />
      {query.isPending && <p className="text-sm text-slate-500">Reading {server.name}'s libraries…</p>}
      {query.data && shown.length === 0 && (
        <p className="text-sm text-slate-500">{search ? "No library matches that search." : "No movie or TV libraries to show."}</p>
      )}
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
        {shown.map((library) => (
          <LibraryTile key={library.id} server={server} library={library} counting={query.data?.counting ?? false} />
        ))}
      </div>
      {shown.length > 0 && (
        <section aria-label="Total space" className="flex flex-wrap items-baseline justify-between gap-2 rounded-xl border border-slate-200 bg-white px-4 py-3 dark:border-slate-800 dark:bg-slate-900">
          <span className="text-sm text-slate-600 dark:text-slate-400">
            Total space, {shown.length === 1 ? "1 library" : `${shown.length} libraries`}{search ? " matching the search" : " shown"}
            {sized.length < shown.length && sized.length > 0 && ` (${sized.length} counted)`}
          </span>
          <span className="text-xl font-semibold tabular-nums">{sized.length > 0 ? formatBytes(totalBytes) : "Not counted yet"}</span>
        </section>
      )}
    </div>
  );
}

const libraryActions: { id: LibraryAction; label: string; confirm: string; plexOnly?: boolean }[] = [
  { id: "scan", label: "Scan library files", confirm: "Scan {library} for new, changed and removed files?" },
  { id: "refresh", label: "Refresh all metadata", confirm: "Download metadata again for every item in {library}? On a big library this takes a while and uses the server's CPU." },
  { id: "analyze", label: "Analyse media", confirm: "Analyse every item's media in {library}? This reads every file and can take a long time.", plexOnly: true },
  { id: "emptyTrash", label: "Empty trash", confirm: "Remove items in {library} whose files are gone? This can't be undone.", plexOnly: true },
  { id: "cancel", label: "Stop scan", confirm: "Stop {library}'s scan or refresh?" },
];

/// The "…" on a library's card: open its titles, collections or statistics, or scan, refresh and
/// clean it up.
function LibraryMenu({
  server,
  library,
  open,
  onOpenChange,
  onMessage,
}: {
  server: ServerStatus;
  library: LibraryCard;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onMessage: (text: string, failed?: boolean) => void;
}) {
  // Opening a library is for everyone; scanning, refreshing and cleaning it up needs Server management.
  const canManage = useCan("server_management");
  const run = useMutation({
    mutationFn: (action: LibraryAction) => api.libraryAction(server.id, library.id, action),
    onSuccess: (result) => onMessage(result.message),
    onError: (error) => onMessage(error instanceof Error ? error.message : String(error), true),
  });
  const [path, query] = libraryHref(server.id, library).split("?");
  const views = [
    { to: `${path}?${query}`, label: "Library" },
    { to: `${path}/collections?${query}`, label: "Collections" },
    { to: `${path}/stats?${query}`, label: "Statistics" },
  ];
  const item = "flex min-h-11 w-full items-center px-4 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800";
  return (
    <div className="relative -mr-2 -mt-2 shrink-0">
      <button
        className="inline-flex size-10 items-center justify-center rounded-lg text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
        aria-label={`Actions for ${library.name}`}
        aria-haspopup="menu"
        aria-expanded={open}
        onClick={() => onOpenChange(!open)}
      >
        <MoreHorizontal className="size-5" aria-hidden="true" />
      </button>
      {open && (
        <>
          <div className="fixed inset-0 z-10" onClick={() => onOpenChange(false)} aria-hidden="true" />
          <ul role="menu" className="absolute right-0 z-20 mt-1 w-56 overflow-hidden rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-900">
            {views.map((view) => (
              <li key={view.label} role="none">
                <Link role="menuitem" to={view.to} className={`${item} font-medium`}>
                  {view.label}
                </Link>
              </li>
            ))}
            {canManage && <li role="separator" className="my-1 border-t border-slate-200 dark:border-slate-700" />}
            {libraryActions
              .filter((action) => canManage && (!action.plexOnly || server.kind === "plex"))
              .map((action) => (
                <li key={action.id} role="none">
                  <button
                    role="menuitem"
                    className={`${item} ${action.id === "emptyTrash" ? "text-rose-700 dark:text-rose-300" : ""}`}
                    disabled={run.isPending}
                    onClick={() => {
                      onOpenChange(false);
                      if (window.confirm(action.confirm.replace("{library}", library.name))) run.mutate(action.id);
                    }}
                  >
                    {action.label}
                  </button>
                </li>
              ))}
          </ul>
        </>
      )}
    </div>
  );
}

function LibraryTile({ server, library, counting }: { server: ServerStatus; library: LibraryCard; counting: boolean }) {
  const [failed, setFailed] = useState(false);
  const [message, setMessage] = useState<{ text: string; failed?: boolean }>();
  const counts = libraryCounts(library);
  const [menuOpen, setMenuOpen] = useState(false);
  return (
    // Raised while its menu is open, so the menu isn't covered by the next card.
    <article className={`relative isolate rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900 ${menuOpen ? "z-20" : ""}`}>
      {library.backdrop && !failed && (
        <div className="absolute inset-0 -z-10 overflow-hidden rounded-xl" aria-hidden="true">
          <img src={library.backdrop} alt="" loading="lazy" onError={() => setFailed(true)} className="size-full object-cover opacity-15 dark:opacity-20" />
        </div>
      )}
      <div className="flex items-start gap-2">
        <h3 className="min-w-0 flex-1 text-base font-semibold">{library.name}</h3>
        <LibraryMenu server={server} library={library} open={menuOpen} onOpenChange={setMenuOpen} onMessage={(text, failed) => setMessage({ text, failed })} />
      </div>
      <p className="mt-1 text-sm text-slate-700 dark:text-slate-300">{counts ?? (counting ? "Counting…" : "Not counted yet")}</p>
      <dl className="mt-3 flex flex-wrap gap-x-5 gap-y-1 text-sm">
        <div>
          <dt className="text-xs text-slate-500">Size</dt>
          <dd className="font-medium tabular-nums">{formatBytes(library.sizeBytes) ?? "–"}</dd>
        </div>
        <div>
          <dt className="text-xs text-slate-500">Age</dt>
          <dd className="font-medium">{age(library.since) ?? "–"}</dd>
        </div>
      </dl>
      {message && (
        <p
          role="status"
          className={`mt-3 rounded-lg px-3 py-2 text-xs ${
            message.failed ? "bg-rose-50 text-rose-800 dark:bg-rose-500/10 dark:text-rose-200" : "bg-emerald-50 text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200"
          }`}
        >
          {message.text}
        </p>
      )}
    </article>
  );
}

/// Insights > Library > Order and hide. Saved in Stark for this server.
export function LibraryLayoutPage() {
  const servers = useServers();
  const active = useActiveServer(servers.data?.servers);
  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <Link to="/insights?tab=library" className="inline-flex min-h-11 items-center gap-2 text-sm font-medium text-sky-600 dark:text-sky-400">
        <ArrowLeft className="size-4" aria-hidden="true" /> Libraries
      </Link>
      <PageTitle action={<ServerPicker allowAll={false} />}>Order and hide libraries</PageTitle>
      {active ? <LayoutEditor key={active.id} server={active} /> : <p className="text-sm text-slate-500">No server selected.</p>}
    </div>
  );
}

function LayoutEditor({ server }: { server: ServerStatus }) {
  const query = useLibraries(server);
  const queryClient = useQueryClient();
  const save = useMutation({
    mutationFn: (layout: LibraryLayout) => api.saveLibraryLayout(server.id, layout),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ["features", "libraries", server.id] }),
  });
  const [list, setList] = useState<LibraryCard[] | null>(null);
  const libraries = list ?? query.data?.libraries ?? [];
  function apply(next: LibraryCard[]) {
    setList(next);
    save.mutate({ order: next.map((library) => library.id), hidden: next.filter((library) => library.hidden).map((library) => library.id) });
  }
  function move(index: number, by: number) {
    const next = [...libraries];
    const [item] = next.splice(index, 1);
    next.splice(index + by, 0, item);
    apply(next);
  }
  return (
    <div className="space-y-3">
      <ServerNote server={server}>
        {server.name}'s movie and TV libraries. The order and what's hidden apply to Insights in Stark only, not to {server.kind === "plex" ? "Plex" : "Silo"}.
      </ServerNote>
      <ErrorText error={query.error ?? save.error} />
      <ol className="divide-y divide-slate-200 rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
        {libraries.map((library, index) => (
          <li key={library.id} className="flex items-center gap-2 px-3 py-2">
            <div className={`min-w-0 flex-1 ${library.hidden ? "opacity-50" : ""}`}>
              <p className="truncate font-medium">{library.name}</p>
              <p className="truncate text-xs text-slate-500">{library.hidden ? "Hidden" : libraryCounts(library) ?? (library.kind === "movie" ? "Movies" : library.kind === "show" ? "TV" : "Movies and TV")}</p>
            </div>
            <button onClick={() => move(index, -1)} disabled={index === 0} className={squareButton} aria-label={`Move ${library.name} up`}>
              <ArrowUp className="size-4" aria-hidden="true" />
            </button>
            <button onClick={() => move(index, 1)} disabled={index === libraries.length - 1} className={squareButton} aria-label={`Move ${library.name} down`}>
              <ArrowDown className="size-4" aria-hidden="true" />
            </button>
            <button
              onClick={() => apply(libraries.map((item) => (item.id === library.id ? { ...item, hidden: !item.hidden } : item)))}
              className={squareButton}
              aria-pressed={!library.hidden}
              aria-label={library.hidden ? `Show ${library.name}` : `Hide ${library.name}`}
              title={library.hidden ? "Show" : "Hide"}
            >
              {library.hidden ? <EyeOff className="size-4" aria-hidden="true" /> : <Eye className="size-4" aria-hidden="true" />}
            </button>
          </li>
        ))}
      </ol>
      {save.isSuccess && <p role="status" className="text-xs text-slate-500">Saved.</p>}
    </div>
  );
}

const squareButton = "inline-flex size-11 shrink-0 items-center justify-center rounded-lg border border-slate-300 hover:bg-slate-50 disabled:opacity-30 dark:border-slate-700 dark:hover:bg-slate-800";

// MARK: Recently Added

function ago(iso?: string) {
  if (!iso) return "";
  const seconds = (Date.now() - new Date(iso).getTime()) / 1000;
  const format = new Intl.RelativeTimeFormat([], { numeric: "auto" });
  if (seconds < 3600) return format.format(-Math.max(1, Math.round(seconds / 60)), "minute");
  if (seconds < 86_400) return format.format(-Math.round(seconds / 3600), "hour");
  if (seconds < 30 * 86_400) return format.format(-Math.round(seconds / 86_400), "day");
  if (seconds < 365 * 86_400) return format.format(-Math.round(seconds / (30 * 86_400)), "month");
  return format.format(-Math.round(seconds / (365 * 86_400)), "year");
}

export function RecentlyAddedView({ server }: { server: ServerStatus }) {
  const [type, setType] = useState<"all" | "movie" | "show">("all");
  const [open, setOpen] = useState<AddedItem | null>(null);
  const query = useQuery({ queryKey: ["features", "recent", server.id, type], queryFn: () => api.recentlyAdded(server.id, type), staleTime: 60_000 });
  return (
    <div className="space-y-4">
      <Segmented label="Show" value={type} onChange={setType} options={[{ value: "all", label: "All" }, { value: "movie", label: "Movies" }, { value: "show", label: "TV" }]} />
      <ErrorText error={query.error} />
      {query.isPending && <p className="text-sm text-slate-500">Reading {server.name}…</p>}
      {query.data && query.data.items.length === 0 && <p className="text-sm text-slate-500">Nothing added yet.</p>}
      <ul className="grid gap-3 lg:grid-cols-2">
        {(query.data?.items ?? []).map((item) => (
          <li key={item.id}>
            <AddedRow item={item} onOpen={() => setOpen(item)} />
          </li>
        ))}
      </ul>
      {query.data && <ServerNote server={server}>The newest {type === "movie" ? "movies" : type === "show" ? "episodes" : "movies and episodes"} on {server.name}, read while this tab is open.</ServerNote>}
      {open && <MediaDialog serverId={server.id} itemId={open.id} onClose={() => setOpen(null)} />}
    </div>
  );
}

function AddedRow({ item, onOpen }: { item: AddedItem; onOpen: () => void }) {
  const [failed, setFailed] = useState(false);
  const code = item.season !== undefined && item.episode !== undefined ? `S${item.season} · E${item.episode}` : undefined;
  const heading = item.kind === "episode" ? item.show ?? item.title : item.title;
  const detail = item.kind === "episode" ? [code, item.title].filter(Boolean).join(" – ") : item.year?.toString();
  return (
    <button
      onClick={onOpen}
      className="relative isolate flex w-full items-center gap-3 overflow-hidden rounded-xl border border-slate-200 bg-white p-2.5 text-left shadow-sm hover:border-sky-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-sky-500"
    >
      {item.backdropPath && !failed && (
        <img src={item.backdropPath} alt="" aria-hidden="true" loading="lazy" onError={() => setFailed(true)} className="absolute inset-0 -z-10 size-full object-cover opacity-15 dark:opacity-20" />
      )}
      <span className="w-14 shrink-0">
        <Poster src={item.posterPath} title={heading} />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block truncate font-medium">{heading}</span>
        {detail && <span className="block truncate text-sm text-slate-600 dark:text-slate-400">{detail}</span>}
        <span className="mt-0.5 block text-xs text-slate-500">
          Added {ago(item.addedAt)}
          {item.libraries && ` · In ${item.libraries.join(", ")}`}
        </span>
      </span>
    </button>
  );
}

// MARK: Media details

/// Media details over the page, with the cast's other titles; Back returns.
export function MediaDialog({ serverId, itemId, onClose }: { serverId: string; itemId: string; onClose: () => void }) {
  type View = { kind: "media"; itemId: string } | { kind: "person"; member: CastMember };
  const [stack, setStack] = useState<View[]>([{ kind: "media", itemId }]);
  const closeRef = useRef<HTMLButtonElement>(null);
  const scrollRef = useRef<HTMLDivElement>(null);
  const view = stack[stack.length - 1];
  const push = (next: View) => {
    setStack((current) => [...current, next]);
    scrollRef.current?.scrollTo({ top: 0 });
  };
  useEffect(() => {
    closeRef.current?.focus();
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && onClose();
    window.addEventListener("keydown", onKey);
    const overflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      window.removeEventListener("keydown", onKey);
      document.body.style.overflow = overflow;
    };
  }, [onClose]);
  return (
    <div className="fixed inset-0 z-30 flex items-end justify-center bg-slate-950/60 sm:items-center sm:p-6" onClick={onClose}>
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="media-dialog-title"
        onClick={(event) => event.stopPropagation()}
        ref={scrollRef}
        className="max-h-[92dvh] w-full max-w-xl overflow-y-auto rounded-t-2xl bg-white pb-[env(safe-area-inset-bottom)] shadow-xl sm:rounded-2xl dark:bg-slate-900"
      >
        <div className="sticky top-0 z-10 flex items-center gap-1 border-b border-slate-200 bg-white/95 px-2 py-1.5 backdrop-blur dark:border-slate-800 dark:bg-slate-900/95">
          {stack.length > 1 ? (
            <button onClick={() => setStack((current) => current.slice(0, -1))} className={iconButton} aria-label="Back">
              <ArrowLeft className="size-5" aria-hidden="true" />
            </button>
          ) : (
            <span className="size-11" aria-hidden="true" />
          )}
          <h2 id="media-dialog-title" className="min-w-0 flex-1 truncate text-center text-base font-semibold">
            {view.kind === "media" ? "Media details" : "Appears in"}
          </h2>
          <button ref={closeRef} onClick={onClose} className={iconButton} aria-label="Close">
            <X className="size-5" aria-hidden="true" />
          </button>
        </div>
        {view.kind === "media" && <MediaDetailsView serverId={serverId} itemId={view.itemId} onPerson={(member) => push({ kind: "person", member })} />}
        {view.kind === "person" && <PersonView serverId={serverId} member={view.member} onItem={(id) => push({ kind: "media", itemId: id })} />}
      </div>
    </div>
  );
}

const iconButton = "inline-flex size-11 shrink-0 items-center justify-center rounded-lg hover:bg-slate-100 dark:hover:bg-slate-800";
