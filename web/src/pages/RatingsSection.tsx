import { useEffect, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { api, type CastMember, type RatedTitle, type StatsMedia, type StatsPeriod, type StatsWho } from "../lib/api";
import { ChartCard } from "../components/StatsCharts";
import { ErrorText } from "../components/Form";
import { MediaDetailsView, PersonView } from "../components/MediaPanels";
import { Sheet } from "../components/Sheet";
import { KindMark } from "../components/ServerBits";
import { useServers } from "../lib/hooks";
import { Stars, starsLabel } from "../components/StarRating";
import { Poster, Tile } from "./WatchStats";

/// Insights > Stats > Ratings: how titles are rated, and the titles behind each rating.
/// Reads only Stark's own record of ratings.
export function RatingsBody({ period, server, who, media }: { period: StatsPeriod; server: string; who: StatsWho; media: StatsMedia }) {
  const [selected, setSelected] = useState<number | undefined>(undefined);
  // The title list's own Movies / TV choice. It starts from the page's filter and follows it
  // when that changes, and works with or without a star rating picked.
  const [listMedia, setListMedia] = useState<StatsMedia>(media);
  useEffect(() => setListMedia(media), [media]);
  const summary = useQuery({
    queryKey: ["stats", "ratings", period, server, who, media],
    queryFn: () => api.statsRatings(period, server, who, media),
  });
  const titles = useQuery({
    queryKey: ["stats", "ratings", "titles", period, server, who, listMedia, selected],
    queryFn: () => api.statsRatedTitles(period, server, who, listMedia, selected),
  });
  const data = summary.data;
  if (summary.error) return <ErrorText error={summary.error} />;
  if (!data) return <p className="text-sm text-slate-500">Loading ratings…</p>;
  const rows = [...data.buckets.keys()].reverse();
  const count = (index: number) => (media === "movie" ? data.buckets[index].movies : media === "tv" ? data.buckets[index].tv : data.buckets[index].movies + data.buckets[index].tv);
  const max = Math.max(1, ...rows.map(count));

  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
        <Tile label="Ratings" value={data.total.toLocaleString()} />
        <Tile label="Average" value={data.average ? `${(data.average / 2).toFixed(1)} ★` : "–"} />
        <Tile label={data.people === 1 ? "Person rating" : "People rating"} value={data.people.toLocaleString()} />
      </div>
      <div className="grid gap-4 xl:grid-cols-2">
        <ChartCard
          title="Ratings"
          action={<Legend media={media} />}
          note="Tap a rating to see its titles. Your own ratings come from Plex and Silo; other people's only from Plex's rating webhook, as Silo doesn't share them."
        >
          {data.total === 0 ? (
            <p className="text-sm text-slate-500">No ratings in this period. Rate a title with the stars on Now Playing or in Media details.</p>
          ) : (
            <ul className="space-y-1">
              {rows.map((index) => {
                const rating = index + 1;
                const bucket = data.buckets[index];
                const movies = media === "tv" ? 0 : bucket.movies;
                const tv = media === "movie" ? 0 : bucket.tv;
                const active = selected === rating;
                return (
                  <li key={rating}>
                    <button
                      type="button"
                      onClick={() => setSelected(active ? undefined : rating)}
                      aria-pressed={active}
                      aria-label={`${starsLabel(rating)}: ${movies + tv} ${movies + tv === 1 ? "title" : "titles"}`}
                      className={`grid min-h-10 w-full grid-cols-[6.5rem_1fr_2.5rem] items-center gap-3 rounded-lg px-2 text-left text-sm ${
                        active ? "bg-sky-50 ring-1 ring-sky-300 dark:bg-sky-500/10 dark:ring-sky-500/40" : "hover:bg-slate-50 dark:hover:bg-slate-800/60"
                      }`}
                    >
                      <Stars value={rating} size="size-4" />
                      <span className="flex h-2.5 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
                        <span className="block h-full" style={{ width: `${(movies / max) * 100}%`, background: "var(--media-movies)" }} />
                        <span className="block h-full" style={{ width: `${(tv / max) * 100}%`, background: "var(--media-tv)" }} />
                      </span>
                      <span className="text-right text-xs tabular-nums text-slate-600 dark:text-slate-400">{movies + tv}</span>
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </ChartCard>
        <ChartCard
          title={selected ? `Rated ${starsLabel(selected)}` : "Best rated"}
          action={
            <span className="flex items-center gap-3">
              {selected && (
                <button type="button" onClick={() => setSelected(undefined)} className="min-h-9 text-xs font-medium text-sky-600 dark:text-sky-400">All ratings</button>
              )}
              <ListMediaFilter value={listMedia} onChange={setListMedia} />
            </span>
          }
        >
          {titles.error && <ErrorText error={titles.error} />}
          {titles.data && <RatedList titles={titles.data.titles} />}
        </ChartCard>
      </div>
    </div>
  );
}

const listMediaOptions: { value: StatsMedia; label: string }[] = [
  { value: "all", label: "All" },
  { value: "movie", label: "Movies" },
  { value: "tv", label: "TV" },
];

/// All / Movies / TV for the list of rated titles.
function ListMediaFilter({ value, onChange }: { value: StatsMedia; onChange: (value: StatsMedia) => void }) {
  return (
    <div role="radiogroup" aria-label="Show movies or TV" className="inline-flex rounded-lg border border-slate-300 p-0.5 dark:border-slate-700">
      {listMediaOptions.map((option) => {
        const active = value === option.value;
        return (
          <button
            key={option.value}
            type="button"
            role="radio"
            aria-checked={active}
            onClick={() => onChange(option.value)}
            className={`min-h-9 rounded-md px-3 text-xs font-medium ${
              active ? "bg-sky-600 text-white dark:bg-sky-500 dark:text-slate-950" : "text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
            }`}
          >
            {option.label}
          </button>
        );
      })}
    </div>
  );
}

function Legend({ media }: { media: StatsMedia }) {
  return (
    <span className="flex gap-3 text-xs text-slate-600 dark:text-slate-400">
      {media !== "tv" && <span className="inline-flex items-center gap-1"><span className="size-2.5 rounded-sm" style={{ background: "var(--media-movies)" }} /> Movies</span>}
      {media !== "movie" && <span className="inline-flex items-center gap-1"><span className="size-2.5 rounded-sm" style={{ background: "var(--media-tv)" }} /> TV</span>}
    </span>
  );
}

type View = { kind: "media"; title: RatedTitle; itemId?: string } | { kind: "person"; title: RatedTitle; member: CastMember };

function RatedList({ titles }: { titles: RatedTitle[] }) {
  const servers = useServers();
  const byID = new Map((servers.data?.servers ?? []).map((s) => [s.id, s]));
  const [view, setView] = useState<View | null>(null);
  if (titles.length === 0) return <p className="text-sm text-slate-500">No titles.</p>;
  return (
    <>
      <ul className="max-h-[32rem] divide-y divide-slate-100 overflow-y-auto dark:divide-slate-800">
        {titles.map((title) => {
          const kind = byID.get(title.serverID)?.kind;
          return (
            <li key={`${title.serverID}|${title.itemID}|${title.user}`}>
              <button
                type="button"
                onClick={() => setView({ kind: "media", title })}
                className="flex w-full items-center gap-3 py-2 text-left hover:bg-slate-50 dark:hover:bg-slate-800/60"
              >
                <span className="w-10 shrink-0"><Poster src={title.poster} title={title.title} /></span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-sm font-medium">{title.title}</span>
                  {title.subtitle && <span className="block truncate text-xs text-slate-600 dark:text-slate-400">{title.subtitle}</span>}
                  <span className="flex items-center gap-1.5 text-xs text-slate-500">
                    {kind && <KindMark kind={kind} />}
                    <span className="truncate">{title.user} · {new Date(title.ratedAt).toLocaleDateString([], { day: "numeric", month: "short", year: "numeric" })}</span>
                  </span>
                </span>
                <span className="shrink-0" title={starsLabel(title.rating)}><Stars value={title.rating} size="size-3.5" /></span>
              </button>
            </li>
          );
        })}
      </ul>
      {view && (
        <Sheet
          title={view.kind === "media" ? "Media details" : view.member.name}
          onClose={() => setView(null)}
          onBack={view.kind === "person" ? () => setView({ kind: "media", title: view.title }) : undefined}
        >
          {view.kind === "media" ? (
            <MediaDetailsView serverId={view.title.serverID} itemId={view.itemId ?? view.title.itemID} onPerson={(member) => setView({ kind: "person", title: view.title, member })} />
          ) : (
            <PersonView serverId={view.title.serverID} member={view.member} onItem={(itemId) => setView({ kind: "media", title: view.title, itemId })} />
          )}
        </Sheet>
      )}
    </>
  );
}
