import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowDown, ArrowLeft, ArrowUp, BarChart3, Clock3, Eye, EyeOff, Library, MoreHorizontal, Search, SlidersHorizontal, Trophy, X } from "lucide-react";
import {
  api,
  type AddedItem,
  type CastMember,
  type FeaturePeriod,
  type GraphBucket,
  type LibraryCard,
  type LibraryAction,
  type LibraryLayout,
  type ServerStatus,
  type TopUsers,
} from "../lib/api";
import { useActiveServer, useServers } from "../lib/hooks";
import { Button, Card, ErrorText, PageTitle } from "../components/Form";
import { MediaDetailsView, PersonView } from "../components/MediaPanels";
import { KindMark } from "../components/ServerBits";
import { ChartCard, StackedBarChart, StackedRows } from "../components/StatsCharts";
import { Poster, Segmented, duration } from "./WatchStats";

// Features: Graphs, Libraries, Recently Added and Top Played for the server in the header.
// Each asks that server only while its tab is open.

const tabs = [
  { id: "graphs", label: "Graphs", icon: BarChart3 },
  { id: "libraries", label: "Libraries", icon: Library },
  { id: "recent", label: "Recently Added", icon: Clock3 },
  { id: "top", label: "Top Played", icon: Trophy },
] as const;
type Tab = (typeof tabs)[number]["id"];

const parts = [
  { key: "movies", label: "Movies", color: "var(--media-movies)" },
  { key: "tv", label: "TV", color: "var(--media-tv)" },
];

export function FeaturesPage() {
  const servers = useServers();
  const active = useActiveServer(servers.data?.servers);
  const [params, setParams] = useSearchParams();
  const tab: Tab = tabs.some((t) => t.id === params.get("tab")) ? (params.get("tab") as Tab) : "graphs";
  return (
    <div className="space-y-4">
      <PageTitle>Features</PageTitle>
      <div role="tablist" aria-label="Features" className="-mx-4 flex gap-1 overflow-x-auto border-b border-slate-200 px-4 lg:mx-0 lg:px-0 dark:border-slate-800">
        {tabs.map(({ id, label, icon: Icon }) => (
          <button
            key={id}
            role="tab"
            id={`features-tab-${id}`}
            aria-selected={tab === id}
            aria-controls={`features-panel-${id}`}
            onClick={() => setParams(id === "graphs" ? {} : { tab: id }, { replace: true })}
            className={`-mb-px inline-flex min-h-11 shrink-0 items-center gap-2 border-b-2 px-3 text-sm font-medium ${
              tab === id
                ? "border-sky-600 text-slate-950 dark:border-sky-400 dark:text-white"
                : "border-transparent text-slate-600 hover:text-slate-950 dark:text-slate-400 dark:hover:text-white"
            }`}
          >
            <Icon className="size-4" aria-hidden="true" /> {label}
          </button>
        ))}
      </div>
      <div role="tabpanel" id={`features-panel-${tab}`} aria-labelledby={`features-tab-${tab}`}>
        {servers.isSuccess && !active && (
          <Card>
            <p className="text-sm">No servers yet. <Link to="/servers" className="font-medium text-sky-600 dark:text-sky-400">Add a Plex or Silo server</Link> first.</p>
          </Card>
        )}
        {active && active.health === "offline" && (
          <Card><p className="text-sm">{active.name} is offline, so Stark can't read it right now.</p></Card>
        )}
        {active && active.health !== "offline" && (
          <>
            {tab === "graphs" && <GraphsView key={active.id} server={active} />}
            {tab === "libraries" && <LibrariesView key={active.id} server={active} />}
            {tab === "recent" && <RecentlyAddedView key={active.id} server={active} />}
            {tab === "top" && <TopPlayedView key={active.id} server={active} />}
          </>
        )}
      </div>
    </div>
  );
}

function ServerNote({ server, children }: { server: ServerStatus; children: ReactNode }) {
  return (
    <p className="flex items-center gap-2 text-xs text-slate-500">
      <KindMark kind={server.kind} />
      <span>{children}</span>
    </p>
  );
}

function clock(iso?: string) {
  return iso ? new Date(iso).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }) : "";
}

// MARK: Graphs

type Metric = "plays" | "time";

function GraphsView({ server }: { server: ServerStatus }) {
  const [period, setPeriod] = useState<FeaturePeriod>("30d");
  const [metric, setMetric] = useState<Metric>("plays");
  const query = useQuery({ queryKey: ["features", "graphs", server.id, period], queryFn: () => api.graphs(server.id, period), staleTime: 5 * 60_000 });
  const data = query.data;
  const values = (buckets: GraphBucket[]) =>
    parts.map((part) => ({
      ...part,
      values: buckets.map((bucket) => (metric === "plays" ? (part.key === "movies" ? bucket.movies : bucket.tv) : part.key === "movies" ? bucket.movieSeconds : bucket.tvSeconds)),
    }));
  const format = metric === "plays" ? (value: number) => Math.round(value).toLocaleString() : (value: number) => hoursLabel(value);
  const dayLabels = (data?.days ?? []).map((bucket) => new Date(`${bucket.label}T12:00:00`).toLocaleDateString([], { day: "numeric", month: "short" }));
  const dayStep = Math.max(1, Math.ceil(dayLabels.length / 6));
  const monthLabels = (data?.months ?? []).map((bucket) => new Date(`${bucket.label}-15T12:00:00`).toLocaleDateString([], { month: "short", year: "numeric" }));
  const monthStep = Math.max(1, Math.ceil(monthLabels.length / 6));
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Segmented label="Period" value={period} onChange={setPeriod} options={[{ value: "30d", label: "30 days" }, { value: "90d", label: "90 days" }, { value: "year", label: "Year" }]} />
        <Segmented label="Measure" value={metric} onChange={setMetric} options={[{ value: "plays", label: "Plays" }, { value: "time", label: "Duration" }]} />
      </div>
      <ErrorText error={query.error} />
      {query.isPending && <p className="text-sm text-slate-500">Reading {server.name}'s history…</p>}
      {data && (
        <>
          <div className="grid gap-4 lg:grid-cols-2">
            <ChartCard title="By date">
              <StackedBarChart labels={dayLabels} parts={values(data.days)} format={format} label="Movies and TV by date" tick={(index) => index % dayStep === 0} />
            </ChartCard>
            <ChartCard title="By month">
              <StackedBarChart labels={monthLabels} parts={values(data.months)} format={format} label="Movies and TV by month" tick={(index) => index % monthStep === 0} />
            </ChartCard>
            <ChartCard title="By day of week">
              <StackedBarChart labels={data.weekdays.map((bucket) => bucket.label)} parts={values(data.weekdays)} format={format} label="Movies and TV by day of the week" />
            </ChartCard>
            <ChartCard title="Top users">
              <StackedRows
                rows={data.users
                  .map((bucket) => ({ name: bucket.label, values: metric === "plays" ? [bucket.movies, bucket.tv] : [bucket.movieSeconds, bucket.tvSeconds] }))
                  .sort((a, b) => b.values[0] + b.values[1] - (a.values[0] + a.values[1]))}
                parts={parts}
                format={format}
                empty="Nobody watched anything in this period."
              />
            </ChartCard>
          </div>
          <ServerNote server={server}>
            From {server.name}'s own history, read at {clock(data.readAt)}. Stark keeps it for 10 minutes.
            {data.durationsEstimated && metric === "time" && " Plex keeps no watch time, so each play counts as the full length of what was watched."}
          </ServerNote>
        </>
      )}
    </div>
  );
}

function hoursLabel(seconds: number) {
  if (seconds <= 0) return "0";
  const hours = seconds / 3600;
  return hours >= 10 ? `${Math.round(hours).toLocaleString()}h` : hours >= 1 ? `${hours.toFixed(1)}h` : duration(seconds);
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
  const days = (Date.now() - since.getTime()) / 86_400_000;
  const span = days >= 365 ? plural(Math.floor(days / 365), "year", "years") : days >= 30 ? plural(Math.floor(days / 30), "month", "months") : plural(Math.max(0, Math.floor(days)), "day", "days");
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

function LibrariesView({ server }: { server: ServerStatus }) {
  const query = useLibraries(server);
  const queryClient = useQueryClient();
  const [search, setSearch] = useState("");
  const count = useMutation({
    mutationFn: () => api.countLibraries(server.id),
    onSuccess: () => setTimeout(() => queryClient.invalidateQueries({ queryKey: ["features", "libraries", server.id] }), 500),
  });
  const shown = (query.data?.libraries ?? []).filter((library) => !library.hidden && library.name.toLowerCase().includes(search.trim().toLowerCase()));
  const hiddenCount = (query.data?.libraries ?? []).filter((library) => library.hidden).length;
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
        <Link
          to="/features/libraries/edit"
          className="inline-flex min-h-11 items-center gap-2 rounded-lg border border-slate-300 px-3 text-sm font-medium hover:bg-slate-50 dark:border-slate-700 dark:hover:bg-slate-800"
        >
          <SlidersHorizontal className="size-4" aria-hidden="true" /> Order and hide
        </Link>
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
      {query.data && (
        <div className="space-y-2">
          <ServerNote server={server}>
            {query.data.counting
              ? `Counting ${server.name}'s libraries. This reads every title once, so it can take a few minutes.`
              : query.data.countedAt
                ? `Counts and sizes from ${new Date(query.data.countedAt).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}. Stark counts again each day from 4 AM.`
                : "Not counted yet."}
            {hiddenCount > 0 && ` ${plural(hiddenCount, "library", "libraries")} hidden.`}
          </ServerNote>
          {!query.data.counting && (
            <Button variant="secondary" onClick={() => count.mutate()} disabled={count.isPending}>Count now</Button>
          )}
        </div>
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

/// Scan, refresh and clean up one library, from the "…" on its card.
function LibraryMenu({ server, library, onMessage }: { server: ServerStatus; library: LibraryCard; onMessage: (text: string, failed?: boolean) => void }) {
  const [open, setOpen] = useState(false);
  const run = useMutation({
    mutationFn: (action: LibraryAction) => api.libraryAction(server.id, library.id, action),
    onSuccess: (result) => onMessage(result.message),
    onError: (error) => onMessage(error instanceof Error ? error.message : String(error), true),
  });
  return (
    <div className="relative -mr-2 -mt-2 shrink-0">
      <button
        className="inline-flex size-10 items-center justify-center rounded-lg text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
        aria-label={`Actions for ${library.name}`}
        aria-expanded={open}
        onClick={() => setOpen(!open)}
      >
        <MoreHorizontal className="size-5" aria-hidden="true" />
      </button>
      {open && (
        <>
          <div className="fixed inset-0 z-10" onClick={() => setOpen(false)} aria-hidden="true" />
          <ul role="menu" className="absolute right-0 z-20 mt-1 w-56 overflow-hidden rounded-lg border border-slate-200 bg-white py-1 shadow-lg dark:border-slate-700 dark:bg-slate-900">
            {libraryActions
              .filter((action) => !action.plexOnly || server.kind === "plex")
              .map((action) => (
                <li key={action.id} role="none">
                  <button
                    role="menuitem"
                    className={`block min-h-11 w-full px-4 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800 ${action.id === "emptyTrash" ? "text-rose-700 dark:text-rose-300" : ""}`}
                    disabled={run.isPending}
                    onClick={() => {
                      setOpen(false);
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
  return (
    <article className="relative isolate rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900">
      {library.backdrop && !failed && (
        <div className="absolute inset-0 -z-10 overflow-hidden rounded-xl" aria-hidden="true">
          <img src={library.backdrop} alt="" loading="lazy" onError={() => setFailed(true)} className="size-full object-cover opacity-15 dark:opacity-20" />
        </div>
      )}
      <div className="flex items-start gap-2">
        <h3 className="min-w-0 flex-1 text-base font-semibold">{library.name}</h3>
        <LibraryMenu server={server} library={library} onMessage={(text, failed) => setMessage({ text, failed })} />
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

/// Features > Libraries > Order and hide. Saved in Stark for this server.
export function LibraryLayoutPage() {
  const servers = useServers();
  const active = useActiveServer(servers.data?.servers);
  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <Link to="/features?tab=libraries" className="inline-flex min-h-11 items-center gap-2 text-sm font-medium text-sky-600 dark:text-sky-400">
        <ArrowLeft className="size-4" aria-hidden="true" /> Libraries
      </Link>
      <PageTitle>Order and hide libraries</PageTitle>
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
        {server.name}'s movie and TV libraries. The order and what's hidden apply to Features in Stark only, not to {server.kind === "plex" ? "Plex" : "Silo"}.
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

function RecentlyAddedView({ server }: { server: ServerStatus }) {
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
        <span className="mt-0.5 block text-xs text-slate-500">Added {ago(item.addedAt)}</span>
      </span>
    </button>
  );
}

// MARK: Top Played

const topPeriods: { value: FeaturePeriod; label: string }[] = [
  { value: "7d", label: "7d" },
  { value: "30d", label: "30d" },
  { value: "90d", label: "90d" },
  { value: "year", label: "Year" },
  { value: "all", label: "All" },
];

function TopPlayedView({ server }: { server: ServerStatus }) {
  const [type, setType] = useState<"movie" | "show">("movie");
  const [users, setUsers] = useState<TopUsers>("everyone");
  const [period, setPeriod] = useState<FeaturePeriod>("30d");
  const [open, setOpen] = useState<string | null>(null);
  const query = useQuery({
    queryKey: ["features", "top", server.id, type, users, period],
    queryFn: () => api.topPlayed(server.id, type, users, period),
    staleTime: 5 * 60_000,
  });
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Segmented label="Type" value={type} onChange={setType} options={[{ value: "movie", label: "Movies" }, { value: "show", label: "TV" }]} />
        <Segmented label="Who" value={users} onChange={setUsers} options={[{ value: "everyone", label: "Everyone" }, { value: "others", label: "Others" }, { value: "me", label: "Me" }]} />
        <Segmented label="Period" value={period} onChange={setPeriod} options={topPeriods} />
      </div>
      <ErrorText error={query.error} />
      {query.isPending && <p className="text-sm text-slate-500">Reading {server.name}'s history…</p>}
      {query.data && query.data.items.length === 0 && <p className="text-sm text-slate-500">Nothing played in this period.</p>}
      <ol className="grid gap-2 lg:grid-cols-2">
        {(query.data?.items ?? []).map((item, index) => (
          <li key={item.key}>
            <button
              onClick={() => setOpen(item.itemID)}
              className="flex w-full items-center gap-3 rounded-xl border border-slate-200 bg-white p-2.5 text-left shadow-sm hover:border-sky-400 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-sky-500"
            >
              <span className="w-7 shrink-0 text-center text-sm font-semibold tabular-nums text-slate-500">{index + 1}</span>
              <span className="w-11 shrink-0"><Poster src={item.poster} title={item.title} /></span>
              <span className="min-w-0 flex-1">
                <span className="block truncate font-medium">{item.title}</span>
                <span className="block text-sm text-slate-600 dark:text-slate-400">
                  {plural(item.plays, "play", "plays")} · {plural(item.users, "user", "users")}
                </span>
              </span>
            </button>
          </li>
        ))}
      </ol>
      {query.data && (
        <ServerNote server={server}>
          From {server.name}'s own history, read at {clock(query.data.readAt)}. Stark keeps it for 10 minutes.
          {users !== "everyone" && ` Me is ${server.name}'s owner account.`}
          {server.kind === "plex" && " Plex lists only plays watched to the end."}
        </ServerNote>
      )}
      {open && <MediaDialog serverId={server.id} itemId={open} onClose={() => setOpen(null)} />}
    </div>
  );
}

// MARK: Media details

/// Media details over the page, with the cast's other titles; Back returns.
function MediaDialog({ serverId, itemId, onClose }: { serverId: string; itemId: string; onClose: () => void }) {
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
