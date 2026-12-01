import { useState } from "react";
import { Link, useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, Pencil } from "lucide-react";
import { api, type StatsOverview, type StatsPeriod, type StatsTitleType } from "../lib/api";
import { ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { BarChart, BucketChart, ChartCard, Heatmap, RankedBars } from "../components/StatsCharts";
import {
  PlayList,
  Poster,
  Quality,
  Segmented,
  Tile,
  TopTitles,
  bucketLabels,
  colors,
  duration,
  hoursLabel,
  linkClass,
  periods,
  personHref,
  sum,
  useServerOptions,
  useStatsFilters,
  whenFormat,
} from "./WatchStats";

function ago(ms: number): string {
  const minutes = Math.max(0, Math.round((Date.now() - ms) / 60_000));
  if (minutes < 1) return "Just now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} ${hours === 1 ? "hour" : "hours"} ago`;
  const days = Math.floor(hours / 24);
  return `${days} ${days === 1 ? "day" : "days"} ago`;
}

/// Back to where the person came from, or to the watch stats when this page was opened directly.
function BackButton({ period, server }: { period: StatsPeriod; server: string }) {
  const navigate = useNavigate();
  const location = useLocation();
  const fallback = () => {
    const query = new URLSearchParams({ tab: "stats" });
    if (period !== "week") query.set("period", period);
    if (server !== "all") query.set("server", server);
    navigate(`/monitor?${query}`);
  };
  return (
    <button
      onClick={() => (location.key !== "default" ? navigate(-1) : fallback())}
      className="inline-flex size-11 shrink-0 items-center justify-center rounded-lg border border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800"
      aria-label="Back"
    >
      <ArrowLeft className="size-5" aria-hidden="true" />
    </button>
  );
}

function Filters() {
  const { period, server, setPeriod, setServer } = useStatsFilters();
  const { options } = useServerOptions();
  return (
    <div className="flex flex-wrap items-center gap-2">
      <Segmented value={period} options={periods} onChange={setPeriod} label="Time period" />
      {options.length > 2 && <Segmented value={server} options={options} onChange={setServer} label="Servers" />}
    </div>
  );
}

function PlaysOverTime({ data }: { data: StatsOverview }) {
  return (
    <ChartCard title="Plays over time">
      <BucketChart labels={bucketLabels(data)} label="Plays over time" format={(v) => String(Math.round(v))} idle={(s) => String(sum(s.values))}
        series={[{ key: "plays", label: "Plays", color: colors.plays, values: data.buckets.map((b) => b.plays), area: true }]} />
    </ChartCard>
  );
}

/// One movie's or show's statistics: who watched, when, which episodes, and how it played.
export function TitleStatsPage() {
  const [params] = useSearchParams();
  const { period, server } = useStatsFilters();
  const type = (params.get("type") === "movie" ? "movie" : "show") as StatsTitleType;
  const title = params.get("title") ?? "";
  const year = params.get("year") ? Number(params.get("year")) : undefined;
  const query = useQuery({
    queryKey: ["stats", "title", type, title, year, period, server],
    queryFn: () => api.statsTitle(period, server, type, title, year),
    enabled: title !== "",
  });
  const data = query.data;

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-3">
        <BackButton period={period} server={server} />
        <span className="w-12 shrink-0"><Poster src={data?.poster} title={title} /></span>
        <div className="min-w-0">
          <h1 className="truncate text-xl font-semibold">{data?.title ?? title}{data?.year ? ` (${data.year})` : ""}</h1>
          <p className="text-sm text-slate-500">{type === "movie" ? "Movie" : "Show"}</p>
        </div>
      </div>
      <Filters />
      <ErrorText error={query.error} />
      {!data && !query.error && <p className="text-sm text-slate-500">Loading statistics…</p>}
      {data && (
        <>
          <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <Tile label="Plays" value={String(data.stats.totals.plays)} />
            <Tile label="Watch time" value={duration(data.stats.totals.watchSeconds)} />
            <Tile label="Viewers" value={String(data.viewers.length)} />
            <Tile label="Rewatches" value={String(data.rewatches)} />
          </div>
          <ChartCard title="Who watched">
            {data.viewers.length === 0 ? (
              <p className="text-sm text-slate-500">Nobody in this period.</p>
            ) : (
              <ul className="divide-y divide-slate-100 dark:divide-slate-800">
                {data.viewers.map((viewer) => {
                  const finished = type === "show"
                    ? viewer.finished === 0 ? "No episodes finished" : `${viewer.finished} ${viewer.finished === 1 ? "episode" : "episodes"} finished`
                    : viewer.finished > 0 ? "Finished" : "Not finished";
                  return (
                    <li key={`${viewer.personID ?? viewer.name}`} className="flex items-center justify-between gap-3 py-2">
                      <div className="min-w-0">
                        <p className="truncate text-sm font-semibold">
                          {viewer.personID !== undefined ? <Link to={personHref(viewer.personID, period, server)} className={linkClass}>{viewer.name}</Link> : viewer.name}
                        </p>
                        <p className="truncate text-xs text-slate-500">
                          {[finished, viewer.lastEpisode && `last ${viewer.lastEpisode}`, `${viewer.plays} ${viewer.plays === 1 ? "play" : "plays"}`, viewer.watchSeconds > 0 && duration(viewer.watchSeconds)]
                            .filter(Boolean)
                            .join(" · ")}
                        </p>
                      </div>
                      <span className="shrink-0 text-xs text-slate-500" title={whenFormat(viewer.lastPlayed)}>{ago(viewer.lastPlayed)}</span>
                    </li>
                  );
                })}
              </ul>
            )}
          </ChartCard>
          <div className="grid gap-4 xl:grid-cols-2">
            <PlaysOverTime data={data.stats} />
            {type === "show" && (
              <ChartCard title="Most watched episodes">
                <RankedBars items={data.episodes} color={colors.plays} unit="play" empty="No episodes in this period." />
              </ChartCard>
            )}
            <ChartCard title="Stream quality">
              <Quality counts={data.stats.quality} />
            </ChartCard>
          </div>
          <ChartCard title="Plays">
            <PlayList plays={data.stats.recent} period={period} server={server} />
          </ChartCard>
        </>
      )}
    </div>
  );
}

/// One person's statistics across their linked Plex and Silo accounts.
export function PersonStatsPage() {
  const id = Number(useParams().id);
  const { period, server } = useStatsFilters();
  const { byID } = useServerOptions();
  const queryClient = useQueryClient();
  const query = useQuery({
    queryKey: ["stats", "person", id, period, server],
    queryFn: () => api.statsPerson(period, server, id),
    enabled: Number.isInteger(id),
  });
  const rename = useMutation({
    mutationFn: (alias: string) => api.setAlias(id, alias),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["stats"] });
      await queryClient.invalidateQueries({ queryKey: ["users"] });
      await queryClient.invalidateQueries({ queryKey: ["history"] });
    },
  });
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState("");
  const data = query.data;
  const stats = data?.stats;
  const labels = stats ? bucketLabels(stats) : [];
  const name = data?.person.name ?? "";

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-3">
        <BackButton period={period} server={server} />
        <span className="flex size-12 shrink-0 items-center justify-center rounded-full bg-slate-200 text-lg font-semibold dark:bg-slate-800" aria-hidden="true">
          {name.slice(0, 1).toUpperCase()}
        </span>
        {editing ? (
          <form
            className="flex min-w-0 flex-1 gap-2"
            onSubmit={(event) => {
              event.preventDefault();
              rename.mutate(draft.trim());
              setEditing(false);
            }}
          >
            <input
              value={draft}
              onChange={(event) => setDraft(event.target.value)}
              aria-label="Alias"
              placeholder={data?.person.accountName ?? name}
              autoFocus
              maxLength={60}
              className="min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950"
            />
            <button type="submit" className="min-h-11 rounded-lg bg-slate-900 px-3 text-sm font-semibold text-white dark:bg-slate-100 dark:text-slate-900">Save</button>
            <button type="button" onClick={() => setEditing(false)} className="min-h-11 rounded-lg border border-slate-300 px-3 text-sm font-medium dark:border-slate-700">Cancel</button>
          </form>
        ) : (
          <div className="flex min-w-0 flex-1 items-center justify-between gap-2">
            <div className="min-w-0">
              <h1 className="truncate text-xl font-semibold">{name}</h1>
              {data?.person.alias && data.person.accountName && (
                <p className="truncate text-sm text-slate-500 dark:text-slate-400">Alias for {data.person.accountName}</p>
              )}
            </div>
            {data && (
              <button
                onClick={() => {
                  setDraft(data.person.alias ?? "");
                  setEditing(true);
                }}
                className="inline-flex min-h-11 shrink-0 items-center gap-1.5 rounded-lg border border-slate-300 px-3 text-sm font-medium dark:border-slate-700"
                title="An alias is shown everywhere in Stark instead of the Plex or Silo username: Now Playing, History, Users, statistics and alerts."
              >
                <Pencil className="size-3.5" aria-hidden="true" /> {data.person.alias ? "Change alias" : "Set alias"}
              </button>
            )}
          </div>
        )}
      </div>
      <Filters />
      <ErrorText error={query.error ?? rename.error} />
      {!data && !query.error && <p className="text-sm text-slate-500">Loading statistics…</p>}
      {data && stats && (
        <>
          <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <Tile label="Plays" value={String(stats.totals.plays)} />
            <Tile label="Watch time" value={duration(stats.totals.watchSeconds)} />
            <Tile label="Titles" value={String(stats.totals.titles)} />
            <Tile label="Devices" value={String(data.deviceList.length)} />
          </div>
          <ChartCard title="Accounts">
            <ul className="space-y-2">
              {data.person.accounts.map((account) => {
                const owner = byID.get(account.serverID);
                return (
                  <li key={account.id} className="flex items-center gap-2 text-sm">
                    {owner && <KindMark kind={owner.kind} />}
                    <span className="font-medium">{account.name ?? "Unknown"}</span>
                    <span className="text-slate-500">on {owner?.name ?? "a removed server"}</span>
                  </li>
                );
              })}
            </ul>
            <p className="mt-2 text-xs text-slate-500">
              Link or unlink accounts on the <Link to="/monitor?tab=stats&view=users" className={linkClass}>Users</Link> view.
            </p>
          </ChartCard>
          <div className="grid gap-4 xl:grid-cols-2">
            <PlaysOverTime data={stats} />
            <ChartCard title="Watch time">
              <BucketChart labels={labels} label="Watch time in hours" format={hoursLabel} idle={(s) => duration(sum(s.values) * 3600)}
                series={[{ key: "watch", label: "Watch time", color: colors.watch, values: stats.buckets.map((b) => b.watchSeconds / 3600), area: true }]} />
            </ChartCard>
            <ChartCard title="Plays by day">
              <BarChart labels={["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]} values={stats.byWeekday} color={colors.plays} label="Plays by weekday" />
            </ChartCard>
            <ChartCard title="Peak hours">
              <BarChart labels={stats.byHour.map((_, hour) => String(hour).padStart(2, "0"))} values={stats.byHour} color={colors.plays} label="Plays by hour" tick={(hour) => hour % 6 === 0} />
            </ChartCard>
            <ChartCard title="When they watch">
              <Heatmap values={stats.heatmap} color={colors.plays} />
            </ChartCard>
            <ChartCard title="Stream quality">
              <Quality counts={stats.quality} />
            </ChartCard>
            <ChartCard title="Why streams transcode">
              <RankedBars items={stats.reasons} color={colors.transcode} unit="stream" empty="No transcodes in this period." />
            </ChartCard>
            <ChartCard title="Direct play by device">
              <RankedBars
                items={stats.devices.map((d) => ({ name: d.name, count: d.direct ?? 0, detail: `${Math.round(((d.direct ?? 0) / Math.max(1, d.count)) * 100)}% of ${d.count}` }))}
                color={colors.directPlay}
                unit="stream"
                empty="No streams in this period."
              />
            </ChartCard>
            <ChartCard title="Resolution changes">
              <RankedBars items={stats.resolutions} color={colors.transcode} unit="stream" empty="No resolution changes in this period." />
            </ChartCard>
            <ChartCard title="Platforms">
              <RankedBars items={stats.platforms} color={colors.plays} unit="play" empty="No plays in this period." />
            </ChartCard>
            <TopTitles title="Most watched shows" items={stats.topShows} metric="plays" period={period} server={server} />
            <TopTitles title="Most watched movies" items={stats.topMovies} metric="plays" period={period} server={server} />
            <ChartCard title="Devices">
              {data.deviceList.length === 0 ? (
                <p className="text-sm text-slate-500">No devices in this period.</p>
              ) : (
                <ul className="divide-y divide-slate-100 dark:divide-slate-800">
                  {data.deviceList.map((device) => (
                    <li key={device.name} className="flex items-center justify-between gap-3 py-2">
                      <div className="min-w-0">
                        <p className="truncate text-sm font-semibold">{device.name}</p>
                        <p className="truncate text-xs text-slate-500">
                          {[device.platform, device.serverKind === "plex" ? "Plex" : device.serverKind === "silo" ? "Silo" : undefined, `${device.plays} ${device.plays === 1 ? "play" : "plays"}`]
                            .filter(Boolean)
                            .join(" · ")}
                        </p>
                      </div>
                      <span className="shrink-0 text-xs text-slate-500" title={whenFormat(device.lastPlayed)}>{ago(device.lastPlayed)}</span>
                    </li>
                  ))}
                </ul>
              )}
            </ChartCard>
            <ChartCard title="IP addresses">
              {data.addresses.length === 0 ? (
                <p className="text-sm text-slate-500">No addresses recorded in this period.</p>
              ) : (
                <ul className="divide-y divide-slate-100 dark:divide-slate-800">
                  {data.addresses.map((address) => (
                    <li key={address.address} className="flex items-center justify-between gap-3 py-2">
                      <div className="min-w-0">
                        <p className="truncate font-mono text-sm font-semibold">{address.address}</p>
                        <p className="truncate text-xs text-slate-500">
                          {[address.location === "lan" ? "LAN" : address.location === "wan" ? "Remote" : address.location, `${address.plays} ${address.plays === 1 ? "play" : "plays"}`]
                            .filter(Boolean)
                            .join(" · ")}
                        </p>
                      </div>
                      <span className="shrink-0 text-xs text-slate-500" title={whenFormat(address.lastPlayed)}>{ago(address.lastPlayed)}</span>
                    </li>
                  ))}
                </ul>
              )}
            </ChartCard>
          </div>
          <ChartCard title="Recent plays">
            <PlayList plays={stats.recent} period={period} server={server} showUser={false} />
          </ChartCard>
        </>
      )}
    </div>
  );
}
