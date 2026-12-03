import { useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { CalendarClock, ChevronDown, ChevronsDownUp, ChevronsUpDown, Clapperboard, Film, LayoutDashboard, MonitorPlay, Star, Link2, SlidersHorizontal, Users as UsersIcon } from "lucide-react";
import {
  api,
  type ServerStatus,
  type StatsCount,
  type StatsMedia,
  type StatsOverview,
  type StatsPeriod,
  type StatsPlay,
  type StatsSplit,
  type StatsTitle,
  type StatsTitleType,
  type StatsWho,
} from "../lib/api";
import { setServerChoice, useCan, useServerChoice, useServers } from "../lib/hooks";
import { useFlag } from "../lib/preferences";
import { ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { RatingsBody } from "./RatingsSection";
import { BarChart, BucketChart, ChartCard, Heatmap, RankedBars, StackedBarChart, StackedRows } from "../components/StatsCharts";

// Insights > Stats: every watch statistic, worked out from Stark's own history, in five
// sections. Opening it asks no Plex or Silo server for anything.

export const periods: { value: StatsPeriod; label: string }[] = [
  { value: "day", label: "24h" },
  { value: "week", label: "7d" },
  { value: "month", label: "30d" },
  { value: "quarter", label: "90d" },
  { value: "year", label: "Year" },
  { value: "all", label: "All" },
];

export const mediaOptions: { value: StatsMedia; label: string }[] = [
  { value: "all", label: "Movies & TV" },
  { value: "movie", label: "Movies" },
  { value: "tv", label: "TV" },
];

export const whoOptions: { value: StatsWho; label: string }[] = [
  { value: "everyone", label: "Everyone" },
  { value: "others", label: "Others" },
  { value: "me", label: "Me" },
];

const measureOptions: { value: Measure; label: string }[] = [
  { value: "plays", label: "Plays" },
  { value: "time", label: "Duration" },
];

export const colors = {
  plays: "var(--series-1)",
  watch: "var(--chart-cpu-silo)",
  streams: "var(--chart-net-wan)",
  transcodes: "var(--chart-net-lan)",
  directPlay: "var(--chart-ram-silo)",
  directStream: "var(--chart-net-wan)",
  transcode: "var(--chart-net-lan)",
  busiest: "var(--chart-gpu-busy)",
  local: "var(--chart-net-lan)",
  remote: "var(--chart-net-wan)",
};

export function duration(seconds: number): string {
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.floor(minutes / 60);
  if (hours < 48) return `${hours}h ${minutes % 60}m`;
  return `${Math.floor(hours / 24)}d ${hours % 24}h`;
}

export function hoursLabel(hours: number): string {
  return hours >= 10 || Number.isInteger(hours) ? `${Math.round(hours)}h` : `${hours.toFixed(1)}h`;
}

export function bits(value: number): string {
  if (value >= 1e9) return `${(value / 1e9).toFixed(1)} Gbps`;
  if (value >= 1e6) return `${(value / 1e6).toFixed(value >= 1e7 ? 0 : 1)} Mbps`;
  if (value >= 1e3) return `${Math.round(value / 1e3)} kbps`;
  return `${Math.round(value)} bps`;
}

export const whenFormat = (ms: number) =>
  new Date(ms).toLocaleString([], { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

export function Segmented<T extends string>({ value, options, onChange, label }: { value: T; options: { value: T; label: string }[]; onChange: (value: T) => void; label: string }) {
  return (
    <div className="inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700" role="group" aria-label={label}>
      {options.map((option) => (
        <button
          key={option.value}
          onClick={() => onChange(option.value)}
          aria-pressed={value === option.value}
          className={`min-h-10 rounded-md px-3 font-medium ${
            value === option.value ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"
          }`}
        >
          {option.label}
        </button>
      ))}
    </div>
  );
}

export type Measure = "plays" | "time";

/// The period, Movies or TV, whose plays and plays-or-time a stats page shows, kept in the address so Back and links keep them.
/// The server is the shared Server control's choice, like every other page.
export function useStatsFilters() {
  const [params, setParams] = useSearchParams();
  const period = (periods.some((p) => p.value === params.get("period")) ? params.get("period") : "week") as StatsPeriod;
  const server = useServerChoice(useServers().data?.servers);
  const media = (["movie", "tv"].includes(params.get("media") ?? "") ? params.get("media") : "all") as StatsMedia;
  const who = (["me", "others"].includes(params.get("who") ?? "") ? params.get("who") : "everyone") as StatsWho;
  const measure = (params.get("measure") === "time" ? "time" : "plays") as Measure;
  const set = (key: string, value: string, fallback: string) =>
    setParams((current) => {
      const next = new URLSearchParams(current);
      if (value === fallback) next.delete(key);
      else next.set(key, value);
      return next;
    }, { replace: true });
  return {
    period,
    server,
    media,
    who,
    measure,
    params,
    setPeriod: (value: StatsPeriod) => set("period", value, "week"),
    setServer: setServerChoice,
    set,
  };
}

export function useServerOptions() {
  const servers = useServers();
  const list = servers.data?.servers ?? [];
  return { byID: new Map(list.map((s) => [s.id, s])) };
}

/// Spaces as %20, not "+", so a title reads back exactly as it was written.
function queryString(values: Record<string, string | undefined>) {
  return Object.entries(values)
    .filter((entry): entry is [string, string] => entry[1] !== undefined)
    .map(([key, value]) => `${key}=${encodeURIComponent(value)}`)
    .join("&");
}

// The server isn't in links any more: every page follows the shared Server control.
function filterValues(period: StatsPeriod, _server: string) {
  return { period: period !== "week" ? period : undefined };
}

/// A title's own statistics page.
export function titleHref(type: StatsTitleType, title: string, year: number | undefined, period: StatsPeriod, server: string) {
  return `/insights/title?${queryString({ ...filterValues(period, server), type, title, year: year !== undefined ? String(year) : undefined })}`;
}

/// A person's own statistics page.
export function personHref(id: number, period: StatsPeriod, server: string) {
  const query = queryString(filterValues(period, server));
  return `/insights/user/${id}${query ? `?${query}` : ""}`;
}

export const linkClass = "underline decoration-slate-300 underline-offset-2 hover:text-sky-700 hover:decoration-sky-500 dark:decoration-slate-600 dark:hover:text-sky-300";

export function Tile({ label, value }: { label: string; value: string }) {
  return (
    <div className="rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900">
      <p className="text-2xl font-semibold tabular-nums">{value}</p>
      <p className="text-xs text-slate-500">{label}</p>
    </div>
  );
}

export function Poster({ src, title }: { src?: string; title: string }) {
  const [failed, setFailed] = useState(false);
  if (!src || failed) {
    return (
      <span className="flex aspect-[2/3] w-full items-center justify-center rounded-md bg-slate-100 text-slate-400 dark:bg-slate-800" aria-hidden="true">
        <Film className="size-5" />
      </span>
    );
  }
  return <img src={src} alt={`Poster for ${title}`} loading="lazy" onError={() => setFailed(true)} className="aspect-[2/3] w-full rounded-md object-cover" />;
}

/// The top titles, with the first one's poster. Each title opens its own statistics.
export function TopTitles({ title, items, metric, period, server }: { title: string; items: StatsTitle[]; metric: "plays" | "users"; period: StatsPeriod; server: string }) {
  return (
    <ChartCard title={title} action={<span className="text-xs text-slate-500">{metric === "plays" ? "Plays" : "Users"}</span>}>
      {items.length === 0 ? (
        <p className="text-sm text-slate-500">Nothing yet</p>
      ) : (
        <div className="grid grid-cols-[4.5rem_1fr] gap-4">
          <Link to={titleHref(items[0].type, items[0].title, items[0].year, period, server)} tabIndex={-1} aria-hidden="true">
            <Poster src={items[0].poster} title={items[0].title} />
          </Link>
          <ol className="min-w-0 space-y-1.5 text-sm">
            {items.map((item, index) => (
              <li key={`${item.title}-${item.year ?? ""}`} className={`flex items-baseline gap-2 ${index === 0 ? "text-base" : ""}`}>
                <span className="w-4 shrink-0 text-xs tabular-nums text-slate-500">{index + 1}</span>
                <span className={`min-w-0 flex-1 truncate ${index === 0 ? "font-semibold" : ""}`} title={item.title}>
                  <Link to={titleHref(item.type, item.title, item.year, period, server)} className={linkClass}>{item.title}</Link>
                  {item.subtitle && <span className="text-slate-500"> ({item.subtitle})</span>}
                </span>
                <span className={`tabular-nums ${index === 0 ? "font-semibold text-sky-700 dark:text-sky-300" : "text-slate-600 dark:text-slate-400"}`}>
                  {metric === "plays" ? item.plays : item.users}
                </span>
              </li>
            ))}
          </ol>
        </div>
      )}
    </ChartCard>
  );
}

const decisionLabel: Record<string, string> = { directPlay: "Direct play", directStream: "Direct stream", transcode: "Transcode" };

export function DecisionBadge({ decision }: { decision?: string }) {
  if (!decision || !decisionLabel[decision]) return null;
  const tone =
    decision === "transcode"
      ? "bg-orange-100 text-orange-900 dark:bg-orange-500/15 dark:text-orange-200"
      : decision === "directStream"
        ? "bg-sky-100 text-sky-900 dark:bg-sky-500/15 dark:text-sky-200"
        : "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200";
  return <span className={`rounded-full px-2 py-0.5 text-[11px] font-medium ${tone}`}>{decisionLabel[decision]}</span>;
}

export function Quality({ counts }: { counts: StatsCount[] }) {
  const total = counts.reduce((sum, c) => sum + c.count, 0);
  const parts = [
    { key: "directPlay", label: "Direct play", color: colors.directPlay },
    { key: "directStream", label: "Direct stream", color: colors.directStream },
    { key: "transcode", label: "Transcode", color: colors.transcode },
  ].map((part) => ({ ...part, count: counts.find((c) => c.name === part.key)?.count ?? 0 }));
  return (
    <div>
      <div className="flex h-3 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800" role="img" aria-label={parts.map((p) => `${p.label} ${p.count}`).join(", ")}>
        {total > 0 && parts.map((part) => part.count > 0 && <span key={part.key} style={{ width: `${(part.count / total) * 100}%`, background: part.color }} />)}
      </div>
      <div className="mt-3 grid grid-cols-3 gap-3">
        {parts.map((part) => (
          <div key={part.key}>
            <p className="flex items-center gap-1.5 text-xs text-slate-600 dark:text-slate-400">
              <span className="inline-block size-2 rounded-sm" style={{ background: part.color }} aria-hidden="true" /> {part.label}
            </p>
            <p className="text-xl font-semibold tabular-nums">{total ? Math.round((part.count / total) * 100) : 0}%</p>
            <p className="text-xs text-slate-500">{part.count} {part.count === 1 ? "play" : "plays"}</p>
          </div>
        ))}
      </div>
    </div>
  );
}

export function bucketLabels(data: StatsOverview) {
  return data.buckets.map((bucket) =>
    data.granularity === "hour"
      ? new Date(bucket.start).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
      : new Date(bucket.start).toLocaleDateString([], data.monthly ? { month: "short", year: "2-digit" } : { day: "numeric", month: "short" }),
  );
}

/// Each bucket's full name for the legend: the day and hour, the date, or the month.
export function bucketNames(data: StatsOverview) {
  return data.buckets.map((bucket) =>
    data.granularity === "hour"
      ? whenFormat(bucket.start)
      : new Date(bucket.start).toLocaleDateString([], data.monthly ? { month: "long", year: "numeric" } : { weekday: "short", day: "numeric", month: "short", year: "numeric" }),
  );
}

export const sum = (values: number[]) => values.reduce((a, b) => a + b, 0);

/// Plays with poster, a link to the title and to the person, how far they got and how it played.
export function PlayList({ plays, period, server, showUser = true }: { plays: StatsPlay[]; period: StatsPeriod; server: string; showUser?: boolean }) {
  if (plays.length === 0) return <p className="text-sm text-slate-500">Nothing yet</p>;
  return (
    <ul className="divide-y divide-slate-100 dark:divide-slate-800">
      {plays.map((play) => {
        const href = play.type ? titleHref(play.type, play.title, play.year, period, server) : undefined;
        return (
          <li key={play.id} className="flex items-center gap-3 py-2">
            <span className="w-11 shrink-0">
              {href ? (
                <Link to={href} tabIndex={-1} aria-hidden="true"><Poster src={play.poster} title={play.title} /></Link>
              ) : (
                <Poster src={play.poster} title={play.title} />
              )}
            </span>
            <div className="min-w-0 flex-1 text-sm">
              <p className="truncate font-semibold">{href ? <Link to={href} className={linkClass}>{play.title}</Link> : play.title}</p>
              {play.subtitle && <p className="truncate">{play.subtitle}</p>}
              <p className="truncate text-xs text-slate-500">
                {showUser && (play.personID !== undefined ? <Link to={personHref(play.personID, period, server)} className={linkClass}>{play.user}</Link> : play.user)}
                {[showUser ? "" : undefined, play.player, whenFormat(play.startedAt)].filter((part) => part !== undefined).join(" · ")}
              </p>
            </div>
            <div className="flex shrink-0 flex-col items-end gap-1">
              <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-semibold tabular-nums text-slate-700 dark:bg-slate-800 dark:text-slate-300">
                {play.active ? "Watching" : play.percent !== undefined ? `${play.percent}%` : "Unknown"}
              </span>
              <DecisionBadge decision={play.decision} />
            </div>
          </li>
        );
      })}
    </ul>
  );
}


/// Movies and TV as two stacked parts, by plays or by time watched.
const mediaParts = [
  { key: "movies", label: "Movies", color: "var(--media-movies)" },
  { key: "tv", label: "TV", color: "var(--media-tv)" },
];

function splitValues(splits: StatsSplit[], measure: Measure, media: StatsMedia) {
  return mediaParts
    .filter((part) => media === "all" || (media === "movie") === (part.key === "movies"))
    .map((part) => ({
      ...part,
      values: splits.map((split) =>
        measure === "plays" ? (part.key === "movies" ? split.movies : split.tv) : part.key === "movies" ? split.movieSeconds : split.tvSeconds,
      ),
    }));
}

function measureFormat(measure: Measure) {
  return measure === "plays" ? (value: number) => Math.round(value).toLocaleString() : (value: number) => timeLabel(value);
}

/// Seconds as hours for an axis or legend: "12h", "1.5h", or minutes under an hour.
function timeLabel(seconds: number) {
  if (seconds <= 0) return "0";
  const hours = seconds / 3600;
  return hours >= 10 ? `${Math.round(hours).toLocaleString()}h` : hours >= 1 ? `${hours.toFixed(1)}h` : duration(seconds);
}

// Each section's icon shows on its jump-bar chip and its heading, so the two are easy to match up.
const sections = [
  { id: "overview", label: "Overview", icon: LayoutDashboard },
  { id: "activity", label: "Activity", icon: CalendarClock },
  { id: "titles", label: "Titles", icon: Clapperboard },
  { id: "people", label: "People", icon: UsersIcon },
  { id: "playback", label: "Playback", icon: MonitorPlay },
  { id: "ratings", label: "Ratings", icon: Star },
] as const;
type SectionID = (typeof sections)[number]["id"];

/// Every section's open state, for Collapse all / Expand all and for opening a section the jump bar points at.
function useSectionFolds() {
  // sections is a fixed list, so the hooks run in the same order on every render.
  const flags = sections.map((section) => useFlag(`stark.insights.${section.id}`, true));
  return {
    anyOpen: flags.some(([open]) => open),
    setAll: (open: boolean) => flags.forEach(([, set]) => set(open)),
    open: (id: SectionID) => flags[sections.findIndex((section) => section.id === id)][1](true),
  };
}

/// One section of the stats: a heading that folds it away, remembered per browser.
function StatsSection({ id, title, summary, children }: { id: SectionID; title: string; summary?: string; children: ReactNode }) {
  const [open, setOpen] = useFlag(`stark.insights.${id}`, true);
  const Icon = sections.find((section) => section.id === id)!.icon;
  return (
    <section id={`stats-${id}`} aria-labelledby={`stats-${id}-title`} className="scroll-mt-32 space-y-3">
      <h2 id={`stats-${id}-title`}>
        <button
          onClick={() => setOpen(!open)}
          aria-expanded={open}
          aria-controls={`stats-${id}-body`}
          className="flex min-h-11 w-full items-center gap-2 border-b border-slate-200 text-left dark:border-slate-800"
        >
          <Icon className="size-5 shrink-0 text-sky-600 dark:text-sky-400" aria-hidden="true" />
          <span className="text-base font-semibold">{title}</span>
          {summary && <span className="min-w-0 flex-1 truncate text-sm text-slate-500">{summary}</span>}
          <ChevronDown className={`ml-auto size-5 shrink-0 text-slate-500 transition-transform ${open ? "rotate-180" : ""}`} aria-hidden="true" />
        </button>
      </h2>
      <div id={`stats-${id}-body`} hidden={!open}>
        {open && children}
      </div>
    </section>
  );
}

/// Insights > Stats: filters, a jump bar, and the six sections.
export function StatsView() {
  const admin = useCan("everyone_stats");
  const filters = useStatsFilters();
  const { period, server, media, who, measure, set, setPeriod } = filters;
  const { byID } = useServerOptions();
  const query = useQuery({
    queryKey: ["stats", "overview", period, server, who, media],
    queryFn: () => api.statsOverview(period, server, who, media),
    refetchInterval: 60_000,
  });
  const libraries = useQuery({
    queryKey: ["stats", "libraries", period, server, who, media],
    queryFn: () => api.statsLibraries(period, server, who, media),
  });
  const data = query.data;
  const [filtersOpen, setFiltersOpen] = useState(false);
  const folds = useSectionFolds();
  const filterSummary = [
    server === "all" ? "All servers" : (byID.get(server)?.name ?? server),
    mediaOptions.find((o) => o.value === media)!.label,
    whoOptions.find((o) => o.value === who)!.label,
    measureOptions.find((o) => o.value === measure)!.label,
  ].join(" · ");

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Segmented value={period} options={periods} onChange={setPeriod} label="Time period" />
        {/* Phones fold the other filters behind one button, so the charts start near the top. */}
        <button
          onClick={() => setFiltersOpen(!filtersOpen)}
          aria-expanded={filtersOpen}
          aria-controls="stats-filters"
          className="inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-slate-300 px-3 text-sm sm:hidden dark:border-slate-700"
        >
          <SlidersHorizontal className="size-4 shrink-0" aria-hidden="true" />
          <span className="truncate">{filterSummary}</span>
          <ChevronDown className={`size-4 shrink-0 transition-transform ${filtersOpen ? "rotate-180" : ""}`} aria-hidden="true" />
        </button>
        <div id="stats-filters" className={`${filtersOpen ? "flex" : "hidden"} flex-wrap items-center gap-2 sm:flex`}>
          <Segmented value={media} options={mediaOptions} onChange={(value) => set("media", value, "all")} label="Movies or TV" />
          {admin && <Segmented value={who} options={whoOptions} onChange={(value) => set("who", value, "everyone")} label="Whose plays" />}
          <Segmented value={measure} options={measureOptions} onChange={(value) => set("measure", value, "plays")} label="Measure charts by" />
        </div>
      </div>
      <div className="flex items-center gap-2">
        {/* The chips scroll on a phone; the fold button stays put at the end of the row. */}
        <nav aria-label="Stats sections" className="-ml-4 flex min-w-0 flex-1 gap-2 overflow-x-auto pl-4 lg:ml-0 lg:pl-0">
          {sections.map((section) => (
            <a
              key={section.id}
              href={`#stats-${section.id}`}
              onClick={(event) => {
                event.preventDefault();
                folds.open(section.id);
                // Let an opened section render before scrolling to it.
                requestAnimationFrame(() => document.getElementById(`stats-${section.id}`)?.scrollIntoView({ behavior: "smooth", block: "start" }));
              }}
              className="inline-flex min-h-10 shrink-0 items-center gap-1.5 rounded-full border border-slate-300 px-3 text-sm font-medium text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800"
            >
              <section.icon className="size-4 shrink-0 text-sky-600 dark:text-sky-400" aria-hidden="true" />
              {section.label}
            </a>
          ))}
        </nav>
        <button
          onClick={() => folds.setAll(!folds.anyOpen)}
          aria-label={folds.anyOpen ? "Collapse all sections" : "Expand all sections"}
          title={folds.anyOpen ? "Collapse all" : "Expand all"}
          className="inline-flex size-10 shrink-0 items-center justify-center rounded-full border border-slate-300 text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800"
        >
          {folds.anyOpen ? <ChevronsDownUp className="size-5" aria-hidden="true" /> : <ChevronsUpDown className="size-5" aria-hidden="true" />}
        </button>
      </div>
      {query.error && <ErrorText error={query.error} />}
      {!data && !query.error && <p className="text-sm text-slate-500">Loading statistics…</p>}
      {data && (
        <>
          <OverviewSection data={data} filters={filters} servers={byID} />
          <ActivitySection data={data} filters={filters} />
          <TitlesSection data={data} filters={filters} libraries={libraries.data?.libraries} servers={byID} />
          <PeopleSection data={data} filters={filters} />
          <PlaybackSection data={data} filters={filters} />
          <StatsSection id="ratings" title="Ratings" summary={admin ? "How titles are rated" : "How everyone on your servers rates titles"}>
            <RatingsBody period={period} server={server} who={who} media={media} />
          </StatsSection>
        </>
      )}
    </div>
  );
}

type Filters = ReturnType<typeof useStatsFilters>;

const periodWords: Record<StatsPeriod, string> = {
  day: "Last 24 hours",
  week: "Last 7 days",
  month: "Last 30 days",
  quarter: "Last 90 days",
  year: "Last year",
  all: "All time",
};

function OverviewSection({ data, filters, servers }: { data: StatsOverview; filters: Filters; servers: Map<string, ServerStatus> }) {
  const { period, server, media, who, measure } = filters;
  const labels = bucketLabels(data);
  const names = bucketNames(data);
  const step = Math.max(1, Math.ceil(labels.length / 6));
  const plexSince = [...servers.values()]
    .filter((s) => s.kind === "plex" && (server === "all" || server === "plex" || server === s.id))
    .map((s) => data.recordingSince[s.id])
    .filter((value): value is number => value !== undefined);
  const notes: string[] = [];
  const { estimatedPlays, untimedPlays } = data.totals;
  if (estimatedPlays > 0) {
    notes.push(`${estimatedPlays.toLocaleString()} ${estimatedPlays === 1 ? "play" : "plays"} imported from Plex's own history count as the full length of what was watched, because Plex keeps no watch time.`);
  }
  if (untimedPlays > 0) {
    notes.push(`${untimedPlays.toLocaleString()} imported ${untimedPlays === 1 ? "play has" : "plays have"} no watch time yet: Stark looks lengths up from Plex a few hundred at a time, and Plex no longer has some items.`);
  }
  if (plexSince.length) {
    notes.push(`Stark has recorded Plex plays in full since ${new Date(Math.min(...plexSince)).toLocaleDateString([], { day: "numeric", month: "long", year: "numeric" })}.`);
  }
  const everyStream = media !== "all" || who !== "everyone";
  const overTime = measure === "plays" ? "Plays over time" : "Watch time over time";
  return (
    <StatsSection id="overview" title="Overview" summary={periodWords[period]}>
      <div className="space-y-4">
        <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          <Tile label="Plays" value={data.totals.plays.toLocaleString()} />
          <Tile label="Watch time" value={duration(data.totals.watchSeconds)} />
          <Tile label="Users" value={String(data.totals.users)} />
          <Tile label="Titles" value={data.totals.titles.toLocaleString()} />
        </div>
        {notes.length > 0 && <p className="text-xs text-slate-500">{notes.join(" ")}</p>}
        <div className="grid gap-4 xl:grid-cols-2">
          <ChartCard title={`${overTime}, by ${data.granularity}`}>
            <StackedBarChart
              labels={labels}
              hoverLabel={(index) => names[index]}
              parts={splitValues(data.buckets.map((b) => b.split), measure, media)}
              format={measureFormat(measure)}
              label={`${overTime}, movies and TV`}
              tick={(index) => index % step === 0}
            />
          </ChartCard>
          <ChartCard
            title="Concurrent streams"
            note={
              (data.peakStreams
                ? `Peak ${data.peakStreams.value} ${data.peakStreams.value === 1 ? "stream" : "streams"}, ${whenFormat(data.peakStreams.at)}, ${data.peakStreams.transcodes ?? 0} transcoding.`
                : "No streams recorded yet in this period.") + (everyStream ? " Counts every stream, whoever watched what." : "")
            }
          >
            <BucketChart labels={labels} label="Concurrent streams" format={(v) => String(Math.round(v))} idle={(s) => String(Math.max(0, ...s.values))}
              series={[
                { key: "streams", label: "Streams", color: colors.streams, values: data.buckets.map((b) => b.streams) },
                { key: "transcodes", label: "Transcodes", color: colors.transcodes, values: data.buckets.map((b) => b.transcodes) },
              ]} />
          </ChartCard>
        </div>
      </div>
    </StatsSection>
  );
}

const weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

function ActivitySection({ data, filters }: { data: StatsOverview; filters: Filters }) {
  const { media, measure } = filters;
  return (
    <StatsSection id="activity" title="Activity" summary="When people watch">
      <div className="grid gap-4 xl:grid-cols-2">
        <ChartCard title={measure === "plays" ? "Plays by day of week" : "Watch time by day of week"}>
          <StackedBarChart labels={weekdayNames} parts={splitValues(data.weekdays, measure, media)} format={measureFormat(measure)} label="Movies and TV by day of the week" />
        </ChartCard>
        <ChartCard title="Peak hours">
          <BarChart labels={data.byHour.map((_, hour) => String(hour).padStart(2, "0"))} values={data.byHour} color={colors.plays} label="Plays by hour" tick={(hour) => hour % 6 === 0} />
        </ChartCard>
        <ChartCard title="When users are active" note="Plays by day and hour, in this browser's time.">
          <Heatmap values={data.heatmap} />
        </ChartCard>
      </div>
    </StatsSection>
  );
}

function TitlesSection({ data, filters, libraries, servers }: {
  data: StatsOverview;
  filters: Filters;
  libraries?: { serverID: string; name: string; plays: number; watchSeconds: number; users: number; topTitle?: string }[];
  servers: Map<string, ServerStatus>;
}) {
  const { period, server, media } = filters;
  return (
    <StatsSection id="titles" title="Titles" summary="What people watch">
      <div className="space-y-4">
        <div className="grid gap-4 xl:grid-cols-2">
          {media !== "tv" && <TopTitles title="Most watched movies" items={data.topMovies} metric="plays" period={period} server={server} />}
          {media !== "tv" && <TopTitles title="Most popular movies" items={data.popularMovies} metric="users" period={period} server={server} />}
          {media !== "movie" && <TopTitles title="Most watched shows" items={data.topShows} metric="plays" period={period} server={server} />}
          {media !== "movie" && <TopTitles title="Most popular shows" items={data.popularShows} metric="users" period={period} server={server} />}
          <ChartCard title="By library" action={<span className="text-xs text-slate-500">Plays</span>}>
            <LibraryRows libraries={libraries} servers={servers} />
          </ChartCard>
        </div>
        <ChartCard title="Recently watched">
          <PlayList plays={data.recent} period={period} server={server} />
        </ChartCard>
      </div>
    </StatsSection>
  );
}

function LibraryRows({ libraries, servers }: {
  libraries?: { serverID: string; name: string; plays: number; watchSeconds: number; users: number; topTitle?: string }[];
  servers: Map<string, ServerStatus>;
}) {
  if (!libraries) return <p className="text-sm text-slate-500">Loading libraries…</p>;
  if (!libraries.length) return <p className="text-sm text-slate-500">No plays in this period.</p>;
  const max = Math.max(1, ...libraries.map((l) => l.plays));
  return (
    <ol className="space-y-2.5">
      {libraries.slice(0, 10).map((library) => {
        const owner = servers.get(library.serverID);
        return (
          <li key={`${library.serverID}-${library.name}`} className="text-sm">
            <div className="flex items-baseline gap-2">
              <span className="flex min-w-0 flex-1 items-center gap-1.5 truncate">
                {owner && <KindMark kind={owner.kind} />}
                <span className="truncate font-medium">{library.name}</span>
                <span className="truncate text-xs text-slate-500">{owner?.name ?? "Removed server"}</span>
              </span>
              <span className="shrink-0 text-xs tabular-nums text-slate-500">{duration(library.watchSeconds)}</span>
              <span className="w-10 shrink-0 text-right font-semibold tabular-nums">{library.plays.toLocaleString()}</span>
            </div>
            <div className="mt-1 h-2 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
              <div className="h-full rounded-full" style={{ width: `${(library.plays / max) * 100}%`, background: colors.plays }} />
            </div>
            {library.topTitle && <p className="mt-0.5 truncate text-xs text-slate-500">Most watched: {library.topTitle}</p>}
          </li>
        );
      })}
    </ol>
  );
}

function PeopleSection({ data, filters }: { data: StatsOverview; filters: Filters }) {
  const { period, server, media, measure } = filters;
  const parts = splitValues([], measure, media);
  const rows = data.topUsers.map((user) => ({
    name: user.name,
    href: personHref(user.personID, period, server),
    values: splitValues([user.split], measure, media).map((part) => part.values[0]),
  }));
  if (measure === "time") rows.sort((a, b) => sum(b.values) - sum(a.values));
  return (
    <StatsSection id="people" title="People" summary="Who watches most">
      <ChartCard
        title={measure === "plays" ? "Most active users, by plays" : "Most active users, by watch time"}
        action={
          <span className="flex gap-3 text-sm">
            <Link to="/users" className="inline-flex min-h-10 items-center gap-1.5 font-medium text-sky-700 dark:text-sky-300">
              <UsersIcon className="size-4" aria-hidden="true" /> All users
            </Link>
            <Link to="/users/link" className="inline-flex min-h-10 items-center gap-1.5 font-medium text-sky-700 dark:text-sky-300">
              <Link2 className="size-4" aria-hidden="true" /> Link accounts
            </Link>
          </span>
        }
      >
        <StackedRows rows={rows} parts={parts} format={measureFormat(measure)} empty="Nobody watched anything in this period." />
      </ChartCard>
    </StatsSection>
  );
}

function PlaybackSection({ data, filters }: { data: StatsOverview; filters: Filters }) {
  const admin = useCan("everyone_stats");
  const everyStream = filters.media !== "all" || filters.who !== "everyone";
  const labels = bucketLabels(data);
  return (
    <StatsSection id="playback" title="Playback" summary={admin ? "How streams play" : "How everyone's streams play on your servers"}>
      <ChartCard
        title="Most concurrent streams"
        note={`The most streams playing at the same moment in this period, and when it first happened.${everyStream ? " Counts only the streams these filters include." : ""} Plays imported from Plex's own history have no start and end, so they aren't counted.`}
      >
        <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          {(
            [
              ["Streams", data.concurrency?.streams],
              ["Transcodes", data.concurrency?.transcodes],
              ["Direct streams", data.concurrency?.directStreams],
              ["Direct plays", data.concurrency?.directPlays],
            ] as const
          ).map(([label, peak]) => (
            <div key={label} className="rounded-lg bg-slate-50 p-3 dark:bg-slate-800/60">
              <p className="text-2xl font-semibold tabular-nums">{peak ? peak.value : 0}</p>
              <p className="text-xs font-medium text-slate-700 dark:text-slate-300">Concurrent {label.toLowerCase()}</p>
              <p className="mt-0.5 text-xs text-slate-500">{peak ? whenFormat(peak.at) : "None in this period"}</p>
            </div>
          ))}
        </div>
      </ChartCard>
      <div className="grid gap-4 xl:grid-cols-2">
        <ChartCard title="Stream quality">
          <Quality counts={data.quality} />
        </ChartCard>
        <ChartCard title="Why streams transcode">
          <RankedBars items={data.reasons} color={colors.transcode} unit="stream" empty="No transcodes in this period." />
        </ChartCard>
        <ChartCard title="Direct play by device">
          <RankedBars
            items={data.devices.map((d) => ({ name: d.name, count: d.direct ?? 0, detail: `${Math.round(((d.direct ?? 0) / Math.max(1, d.count)) * 100)}% of ${d.count}` }))}
            color={colors.directPlay}
            unit="stream"
            empty="No streams in this period."
          />
        </ChartCard>
        <ChartCard title="Resolution changes">
          <RankedBars items={data.resolutions} color={colors.transcode} unit="stream" empty="No resolution changes in this period." />
        </ChartCard>
        <ChartCard title="Top platforms">
          <RankedBars items={data.platforms} color={colors.plays} unit="play" empty="No plays in this period." />
        </ChartCard>
        <ChartCard
          title="Bandwidth"
          note={(data.peakBandwidth ? `Peak ${bits(data.peakBandwidth.value)}, ${whenFormat(data.peakBandwidth.at)}.` : "No streams recorded yet in this period.") + (everyStream ? " Counts every stream, whoever watched what." : "")}
        >
          <BucketChart labels={labels} label="Bandwidth" format={bits} idle={(s) => bits(Math.max(0, ...s.values))}
            series={[
              { key: "peak", label: "Busiest minute", color: colors.busiest, values: data.buckets.map((b) => b.peakBps) },
              { key: "lan", label: "Local (average)", color: colors.local, values: data.buckets.map((b) => b.lanBps) },
              { key: "wan", label: "Remote (average)", color: colors.remote, values: data.buckets.map((b) => b.wanBps) },
            ]} />
        </ChartCard>
      </div>
    </StatsSection>
  );
}
