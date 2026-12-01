import { useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Film, Link2, Pencil, Unlink } from "lucide-react";
import { api, type ServerStatus, type StatsCount, type StatsOverview, type StatsPeriod, type StatsPerson, type StatsPlay, type StatsTitle, type StatsTitleType } from "../lib/api";
import { useServers } from "../lib/hooks";
import { ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { BarChart, BucketChart, ChartCard, Heatmap, RankedBars } from "../components/StatsCharts";

type View = "overview" | "users" | "libraries";

const views: { value: View; label: string }[] = [
  { value: "overview", label: "Overview" },
  { value: "users", label: "Users" },
  { value: "libraries", label: "Libraries" },
];
export const periods: { value: StatsPeriod; label: string }[] = [
  { value: "week", label: "Week" },
  { value: "month", label: "Month" },
  { value: "year", label: "Year" },
  { value: "all", label: "All" },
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

/// The period and servers a stats page shows, kept in the address so Back and links keep them.
export function useStatsFilters() {
  const [params, setParams] = useSearchParams();
  const period = (periods.some((p) => p.value === params.get("period")) ? params.get("period") : "week") as StatsPeriod;
  const server = params.get("server") || "all";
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
    params,
    setPeriod: (value: StatsPeriod) => set("period", value, "week"),
    setServer: (value: string) => set("server", value, "all"),
    set,
  };
}

export function useServerOptions() {
  const servers = useServers();
  const list = servers.data?.servers ?? [];
  const kinds = new Set(list.map((s) => s.kind));
  const options = [
    { value: "all", label: "All" },
    ...(kinds.has("silo") ? [{ value: "silo", label: "Silo" }] : []),
    ...(kinds.has("plex") ? [{ value: "plex", label: "Plex" }] : []),
  ];
  return { options, byID: new Map(list.map((s) => [s.id, s])) };
}

/// Spaces as %20, not "+", so a title reads back exactly as it was written.
function queryString(values: Record<string, string | undefined>) {
  return Object.entries(values)
    .filter((entry): entry is [string, string] => entry[1] !== undefined)
    .map(([key, value]) => `${key}=${encodeURIComponent(value)}`)
    .join("&");
}

function filterValues(period: StatsPeriod, server: string) {
  return { period: period !== "week" ? period : undefined, server: server !== "all" ? server : undefined };
}

/// A title's own statistics page.
export function titleHref(type: StatsTitleType, title: string, year: number | undefined, period: StatsPeriod, server: string) {
  return `/monitor/stats/title?${queryString({ ...filterValues(period, server), type, title, year: year !== undefined ? String(year) : undefined })}`;
}

/// A person's own statistics page.
export function personHref(id: number, period: StatsPeriod, server: string) {
  const query = queryString(filterValues(period, server));
  return `/monitor/stats/user/${id}${query ? `?${query}` : ""}`;
}

export const linkClass = "underline decoration-slate-300 underline-offset-2 hover:text-sky-700 hover:decoration-sky-500 dark:decoration-slate-600 dark:hover:text-sky-300";

/// Watch statistics for all servers, or for Plex or Silo, worked out from Stark's own history.
export function WatchStatsView() {
  const { period, server, params, setPeriod, setServer, set } = useStatsFilters();
  const view = (views.some((v) => v.value === params.get("view")) ? params.get("view") : "overview") as View;
  const { options: serverOptions, byID } = useServerOptions();

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Segmented value={view} options={views} onChange={(value) => set("view", value, "overview")} label="Statistics shown" />
        <Segmented value={period} options={periods} onChange={setPeriod} label="Time period" />
        {serverOptions.length > 2 && <Segmented value={server} options={serverOptions} onChange={setServer} label="Servers" />}
      </div>
      {view === "overview" && <Overview period={period} server={server} servers={byID} />}
      {view === "users" && <Users period={period} server={server} servers={byID} />}
      {view === "libraries" && <Libraries period={period} server={server} servers={byID} />}
    </div>
  );
}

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

/// The top five titles, with the first one's poster. Each title opens its own statistics.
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
    new Date(bucket.start).toLocaleDateString([], data.monthly ? { month: "short", year: "2-digit" } : { day: "numeric", month: "short" }),
  );
}

export const sum = (values: number[]) => values.reduce((a, b) => a + b, 0);

function Overview({ period, server, servers }: { period: StatsPeriod; server: string; servers: Map<string, ServerStatus> }) {
  const query = useQuery({ queryKey: ["stats", "overview", period, server], queryFn: () => api.statsOverview(period, server), refetchInterval: 60_000 });
  const data = query.data;
  if (query.error) return <ErrorText error={query.error} />;
  if (!data) return <p className="text-sm text-slate-500">Loading statistics…</p>;
  const labels = bucketLabels(data);
  const plexSince = [...servers.values()]
    .filter((s) => s.kind === "plex" && (server === "all" || server === "plex" || server === s.id))
    .map((s) => data.recordingSince[s.id])
    .filter((value): value is number => value !== undefined);
  const notes: string[] = [];
  if (data.totals.untimedPlays > 0) {
    notes.push(`${data.totals.untimedPlays} ${data.totals.untimedPlays === 1 ? "play" : "plays"} imported from Plex's own history have no watch time, player or quality, because Plex doesn't record them.`);
  }
  if (plexSince.length) {
    notes.push(`Stark has recorded Plex plays in full since ${new Date(Math.min(...plexSince)).toLocaleDateString([], { day: "numeric", month: "long", year: "numeric" })}.`);
  }

  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <Tile label="Plays" value={String(data.totals.plays)} />
        <Tile label="Watch time" value={duration(data.totals.watchSeconds)} />
        <Tile label="Users" value={String(data.totals.users)} />
        <Tile label="Titles" value={String(data.totals.titles)} />
      </div>
      {notes.length > 0 && <p className="text-xs text-slate-500">{notes.join(" ")}</p>}
      <div className="grid gap-4 xl:grid-cols-2">
        <ChartCard title="Plays over time">
          <BucketChart labels={labels} label="Plays over time" format={(v) => String(Math.round(v))} idle={(s) => String(sum(s.values))}
            series={[{ key: "plays", label: "Plays", color: colors.plays, values: data.buckets.map((b) => b.plays), area: true }]} />
        </ChartCard>
        <ChartCard title="Watch time">
          <BucketChart labels={labels} label="Watch time in hours" format={hoursLabel} idle={(s) => duration(sum(s.values) * 3600)}
            series={[{ key: "watch", label: "Watch time", color: colors.watch, values: data.buckets.map((b) => b.watchSeconds / 3600), area: true }]} />
        </ChartCard>
        <ChartCard
          title="Concurrent streams"
          note={data.peakStreams ? `Peak ${data.peakStreams.value} ${data.peakStreams.value === 1 ? "stream" : "streams"}, ${whenFormat(data.peakStreams.at)}, ${data.peakStreams.transcodes ?? 0} transcoding.` : "No streams recorded yet in this period."}
        >
          <BucketChart labels={labels} label="Concurrent streams" format={(v) => String(Math.round(v))} idle={(s) => String(Math.max(0, ...s.values))}
            series={[
              { key: "streams", label: "Streams", color: colors.streams, values: data.buckets.map((b) => b.streams) },
              { key: "transcodes", label: "Transcodes", color: colors.transcodes, values: data.buckets.map((b) => b.transcodes) },
            ]} />
        </ChartCard>
        <ChartCard
          title="Bandwidth"
          note={data.peakBandwidth ? `Peak ${bits(data.peakBandwidth.value)}, ${whenFormat(data.peakBandwidth.at)}.` : "No streams recorded yet in this period."}
        >
          <BucketChart labels={labels} label="Bandwidth" format={bits} idle={(s) => bits(Math.max(0, ...s.values))}
            series={[
              { key: "peak", label: "Busiest minute", color: colors.busiest, values: data.buckets.map((b) => b.peakBps) },
              { key: "lan", label: "Local (average)", color: colors.local, values: data.buckets.map((b) => b.lanBps) },
              { key: "wan", label: "Remote (average)", color: colors.remote, values: data.buckets.map((b) => b.wanBps) },
            ]} />
        </ChartCard>
        <ChartCard title="Plays by day">
          <BarChart labels={["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]} values={data.byWeekday} color={colors.plays} label="Plays by weekday" />
        </ChartCard>
        <ChartCard title="Peak hours">
          <BarChart labels={data.byHour.map((_, hour) => String(hour).padStart(2, "0"))} values={data.byHour} color={colors.plays} label="Plays by hour" tick={(hour) => hour % 6 === 0} />
        </ChartCard>
        <ChartCard title="When users are active">
          <Heatmap values={data.heatmap} color={colors.plays} />
        </ChartCard>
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
        <TopTitles title="Most watched movies" items={data.topMovies} metric="plays" period={period} server={server} />
        <TopTitles title="Most popular movies" items={data.popularMovies} metric="users" period={period} server={server} />
        <TopTitles title="Most watched shows" items={data.topShows} metric="plays" period={period} server={server} />
        <TopTitles title="Most popular shows" items={data.popularShows} metric="users" period={period} server={server} />
        <ChartCard title="Most active users" action={<span className="text-xs text-slate-500">Plays</span>}>
          {data.topUsers.length === 0 ? (
            <p className="text-sm text-slate-500">Nothing yet</p>
          ) : (
            <ol className="space-y-1.5 text-sm">
              {data.topUsers.map((user, index) => (
                <li key={user.personID} className="flex items-baseline gap-2">
                  <span className="w-4 shrink-0 text-xs tabular-nums text-slate-500">{index + 1}</span>
                  <span className={`min-w-0 flex-1 truncate ${index === 0 ? "text-base font-semibold" : ""}`}>
                    <Link to={personHref(user.personID, period, server)} className={linkClass}>{user.name}</Link>
                  </span>
                  <span className="text-xs tabular-nums text-slate-500">{duration(user.watchSeconds)}</span>
                  <span className={`w-8 text-right tabular-nums ${index === 0 ? "font-semibold text-sky-700 dark:text-sky-300" : "text-slate-600 dark:text-slate-400"}`}>{user.plays}</span>
                </li>
              ))}
            </ol>
          )}
        </ChartCard>
      </div>
      <ChartCard title="Recently watched">
        <PlayList plays={data.recent} period={period} server={server} />
      </ChartCard>
      <p className="text-xs text-slate-500">
        Stark records every play as it happens, imports each server's own history, and keeps it all. Opening this page doesn't ask Plex or Silo for anything.
      </p>
    </div>
  );
}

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

function ServerChip({ server, children }: { server?: ServerStatus; children: ReactNode }) {
  return (
    <span className="inline-flex items-center gap-1.5 rounded-full border border-slate-200 px-2 py-0.5 text-xs dark:border-slate-700">
      {server && <KindMark kind={server.kind} />}
      {children}
    </span>
  );
}

function Users({ period, server, servers }: { period: StatsPeriod; server: string; servers: Map<string, ServerStatus> }) {
  const query = useQuery({ queryKey: ["stats", "people", period, server], queryFn: () => api.statsPeople(period, server) });
  const queryClient = useQueryClient();
  const refresh = () => queryClient.invalidateQueries({ queryKey: ["stats"] });
  const link = useMutation({ mutationFn: ({ account, person }: { account: number; person: number | null }) => api.linkAccount(account, person), onSuccess: refresh });
  const rename = useMutation({ mutationFn: ({ person, name }: { person: number; name: string }) => api.setAlias(person, name), onSuccess: refresh });
  const [editing, setEditing] = useState<number | null>(null);
  const [draft, setDraft] = useState("");
  const people = query.data?.people ?? [];
  if (query.error) return <ErrorText error={query.error} />;
  if (!query.data) return <p className="text-sm text-slate-500">Loading users…</p>;

  return (
    <div className="space-y-3">
      <p className="text-xs text-slate-500">
        Stark counts a person's Plex and Silo accounts as one user when they share an email address or a name. Link or unlink accounts here when it gets that wrong.
      </p>
      <ErrorText error={link.error ?? rename.error} />
      {people.length === 0 && <p className="text-sm text-slate-500">No users yet.</p>}
      <ul className="grid gap-3 xl:grid-cols-2">
        {people.map((person: StatsPerson) => (
          <li key={person.id} className="rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900">
            <div className="flex flex-wrap items-start justify-between gap-2">
              {editing === person.id ? (
                <form
                  className="flex min-w-0 flex-1 gap-2"
                  onSubmit={(event) => {
                    event.preventDefault();
                    rename.mutate({ person: person.id, name: draft.trim() });
                    setEditing(null);
                  }}
                >
                  <input
                    value={draft}
                    onChange={(event) => setDraft(event.target.value)}
                    aria-label="Alias"
                    placeholder={person.accountName ?? person.name}
                    autoFocus
                    maxLength={60}
                    className="min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950"
                  />
                  <button type="submit" className="min-h-11 rounded-lg bg-slate-900 px-3 text-sm font-semibold text-white dark:bg-slate-100 dark:text-slate-900">Save</button>
                </form>
              ) : (
                <div className="flex min-w-0 items-center gap-1">
                  <h3 className="truncate text-base font-semibold">
                    <Link to={personHref(person.id, period, server)} className={linkClass}>{person.name}</Link>
                    {person.alias && person.accountName && <span className="ml-2 text-xs font-normal text-slate-500">{person.accountName}</span>}
                  </h3>
                  <button
                    onClick={() => {
                      setEditing(person.id);
                      setDraft(person.alias ?? "");
                    }}
                    className="inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800"
                    aria-label={`Set an alias for ${person.name}`}
                    title="Set an alias, shown everywhere instead of the username"
                  >
                    <Pencil className="size-3.5" aria-hidden="true" />
                  </button>
                </div>
              )}
              <p className="text-sm tabular-nums text-slate-600 dark:text-slate-400">
                <span className="font-semibold text-slate-900 dark:text-slate-100">{person.plays}</span> {person.plays === 1 ? "play" : "plays"} · {duration(person.watchSeconds)}
              </p>
            </div>
            <p className="mt-1 text-xs text-slate-500">
              {[person.lastPlayed ? `Last played ${whenFormat(person.lastPlayed)}` : "No plays in this period", person.platform, person.topTitle && `Most watched: ${person.topTitle}`]
                .filter(Boolean)
                .join(" · ")}
            </p>
            <div className="mt-3 flex flex-wrap items-center gap-2">
              {person.accounts.map((account) => (
                <span key={account.id} className="inline-flex items-center gap-1">
                  <ServerChip server={servers.get(account.serverID)}>
                    {account.name ?? "Unknown"} <span className="text-slate-500">on {servers.get(account.serverID)?.name ?? "a removed server"}</span>
                  </ServerChip>
                  {person.accounts.length > 1 && (
                    <button
                      onClick={() => link.mutate({ account: account.id, person: null })}
                      className="inline-flex size-9 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800"
                      aria-label={`Unlink ${account.name ?? "this account"} from ${person.name}`}
                      title="Unlink"
                    >
                      <Unlink className="size-3.5" aria-hidden="true" />
                    </button>
                  )}
                </span>
              ))}
            </div>
            {people.length > 1 && (
              <label className="mt-3 flex items-center gap-2 text-sm">
                <Link2 className="size-4 shrink-0 text-slate-500" aria-hidden="true" />
                <span className="sr-only">Link {person.name}'s accounts to another user</span>
                <select
                  value=""
                  onChange={(event) => {
                    const target = Number(event.target.value);
                    if (!target) return;
                    for (const account of person.accounts) link.mutate({ account: account.id, person: target });
                  }}
                  className="min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-sm dark:border-slate-700 dark:bg-slate-950"
                >
                  <option value="">Same person as…</option>
                  {people.filter((other) => other.id !== person.id).map((other) => (
                    <option key={other.id} value={other.id}>{other.name}</option>
                  ))}
                </select>
              </label>
            )}
          </li>
        ))}
      </ul>
    </div>
  );
}

function Libraries({ period, server, servers }: { period: StatsPeriod; server: string; servers: Map<string, ServerStatus> }) {
  const query = useQuery({ queryKey: ["stats", "libraries", period, server], queryFn: () => api.statsLibraries(period, server) });
  if (query.error) return <ErrorText error={query.error} />;
  if (!query.data) return <p className="text-sm text-slate-500">Loading libraries…</p>;
  const libraries = query.data.libraries;
  if (!libraries.length) return <p className="text-sm text-slate-500">No plays in this period.</p>;
  const max = Math.max(...libraries.map((l) => l.plays));
  return (
    <ul className="grid gap-3 xl:grid-cols-2">
      {libraries.map((library) => {
        const owner = servers.get(library.serverID);
        return (
          <li key={`${library.serverID}-${library.name}`} className="rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <h3 className="flex items-center gap-2 text-base font-semibold">
                {owner && <KindMark kind={owner.kind} />}
                {library.name}
                <span className="text-xs font-normal text-slate-500">{owner?.name ?? "Removed server"}</span>
              </h3>
              <p className="text-sm tabular-nums text-slate-600 dark:text-slate-400">
                <span className="font-semibold text-slate-900 dark:text-slate-100">{library.plays}</span> {library.plays === 1 ? "play" : "plays"} · {duration(library.watchSeconds)}
              </p>
            </div>
            <div className="mt-2 h-2 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
              <div className="h-full rounded-full" style={{ width: `${(library.plays / max) * 100}%`, background: colors.plays }} />
            </div>
            <p className="mt-2 text-xs text-slate-500">
              {[`${library.users} ${library.users === 1 ? "user" : "users"}`, library.topTitle && `Most watched: ${library.topTitle}`, library.lastPlayed && `Last played ${whenFormat(library.lastPlayed)}`]
                .filter(Boolean)
                .join(" · ")}
            </p>
          </li>
        );
      })}
    </ul>
  );
}
