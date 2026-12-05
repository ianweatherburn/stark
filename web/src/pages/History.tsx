import { useEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useInfiniteQuery, useQuery } from "@tanstack/react-query";
import { ChevronDown, Info, Search, SlidersHorizontal, X } from "lucide-react";
import { api, type CastMember, type HistoryPlayDetail, type HistoryWho, type ServerStatus, type StatsMedia, type StatsPeriod, type StatsPlay } from "../lib/api";
import { useCan, useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Button, Card, ErrorText, PageTitle } from "../components/Form";
import { FoldAllButton } from "../components/Section";
import { MediaDetailsView, PersonView } from "../components/MediaPanels";
import { KindMark } from "../components/ServerBits";
import { Sheet, iconButton } from "../components/Sheet";
import { EpisodeRatings, TitleRating, canRate } from "../components/StarRating";
import { TitleListActions } from "../components/TitleLists";
import { DecisionBadge, Poster, Segmented, duration, linkClass, mediaOptions, periods, personHref, whoOptions } from "./WatchStats";

// History: every play Stark has recorded, newest first. Reads Stark's own history, never a server.

export function HistoryPage() {
  const [params, setParams] = useSearchParams();
  const who = (whoOptions.some((o) => o.value === params.get("who")) ? params.get("who") : "everyone") as HistoryWho;
  // The same filters as Insights > Stats; History starts at All rather than the last 7 days.
  const period = (periods.some((p) => p.value === params.get("period")) ? params.get("period") : "all") as StatsPeriod;
  const media = (mediaOptions.some((o) => o.value === params.get("media")) ? params.get("media") : "all") as StatsMedia;
  const [filtersOpen, setFiltersOpen] = useState(false);
  const server = useServerChoice(useServers().data?.servers);
  // One person's plays, from "User history" on a Now Playing card.
  const personParam = Number(params.get("person"));
  const person = Number.isInteger(personParam) && personParam > 0 ? personParam : undefined;
  const personName = params.get("name") ?? undefined;
  const [search, setSearch] = useState("");
  const [query, setQuery] = useState("");
  const [open, setOpen] = useState<StatsPlay | null>(null);
  const servers = useServers();
  const list = servers.data?.servers ?? [];
  const byID = new Map(list.map((s) => [s.id, s]));

  useEffect(() => {
    const timer = setTimeout(() => setQuery(search.trim()), 300);
    return () => clearTimeout(timer);
  }, [search]);

  const set = (key: string, value: string, fallback: string) =>
    setParams((current) => {
      const next = new URLSearchParams(current);
      if (value === fallback) next.delete(key);
      else next.set(key, value);
      return next;
    }, { replace: true });

  const history = useInfiniteQuery({
    queryKey: ["history", who, server, query, person, period, media],
    queryFn: ({ pageParam }) => api.history(who, server, pageParam, query || undefined, person, period, media),
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (last) => last.next,
  });
  const plays = history.data?.pages.flatMap((page) => page.plays) ?? [];

  // Load the next page as the end of the list scrolls into view.
  const sentinel = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const element = sentinel.current;
    if (!element || !history.hasNextPage) return;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting) && !history.isFetchingNextPage) history.fetchNextPage();
    }, { rootMargin: "400px" });
    observer.observe(element);
    return () => observer.disconnect();
  }, [history.hasNextPage, history.isFetchingNextPage, history.fetchNextPage, plays.length]);

  // Someone who isn't an admin sees only their own plays unless an admin opened Everyone's history.
  const admin = useCan("admin");
  const [dayFolds, setDayFolds] = useState<DayFolds>({ open: true, flipped: new Set() });
  const everyone = useCan("everyone_history");
  const filtered = everyone && who !== "everyone";
  const filterLabel = whoOptions.find((o) => o.value === who)?.label ?? "Everyone";
  const filterSummary = [mediaOptions.find((o) => o.value === media)!.label, ...(everyone ? [filterLabel] : [])].join(" · ");
  const narrowed = period !== "all" || media !== "all" || filtered;

  return (
    <div className="space-y-4">
      <PageTitle
        action={
          <div className="flex items-center gap-2">
            {plays.length > 0 && (
              <FoldAllButton
                anyOpen={dayFolds.open || dayFolds.flipped.size > 0}
                onToggle={(open) => setDayFolds({ open, flipped: new Set() })}
                what="days"
              />
            )}
            <ServerPicker allowAll />
          </div>
        }
      >
        History
      </PageTitle>
      <div className="-mt-3 flex flex-wrap items-center gap-2">
        <Segmented value={period} options={periods} onChange={(value) => set("period", value, "all")} label="Time period" />
        {/* Phones fold the other filters behind one button, as Insights > Stats does. */}
        <button
          onClick={() => setFiltersOpen(!filtersOpen)}
          aria-expanded={filtersOpen}
          aria-controls="history-filters"
          className="inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-slate-300 px-3 text-sm sm:hidden dark:border-slate-700"
        >
          <SlidersHorizontal className="size-4 shrink-0" aria-hidden="true" />
          <span className="truncate">{filterSummary}</span>
          <ChevronDown className={`size-4 shrink-0 transition-transform ${filtersOpen ? "rotate-180" : ""}`} aria-hidden="true" />
        </button>
        <div id="history-filters" className={`${filtersOpen ? "flex" : "hidden"} flex-wrap items-center gap-2 sm:flex`}>
          <Segmented value={media} options={mediaOptions} onChange={(value) => set("media", value, "all")} label="Movies or TV" />
          {everyone && <Segmented value={who} options={whoOptions} onChange={(value) => set("who", value, "everyone")} label="Whose plays" />}
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <label className="relative min-w-0 flex-1 sm:max-w-sm">
          <span className="sr-only">Search history</span>
          <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden="true" />
          <input
            type="search"
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Search titles or people"
            className="block min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950"
          />
        </label>
        {person !== undefined && (
          <button
            type="button"
            onClick={() => setParams((current) => { const next = new URLSearchParams(current); next.delete("person"); next.delete("name"); return next; }, { replace: true })}
            className="inline-flex min-h-8 items-center gap-1.5 rounded-full bg-sky-50 px-3 text-xs font-medium text-sky-800 dark:bg-sky-500/15 dark:text-sky-200"
            aria-label={`Showing plays by ${personName ?? "one person"}. Show everyone's plays`}
          >
            {personName ?? "One person"} <X className="size-3.5" aria-hidden="true" />
          </button>
        )}
      </div>
      {filtered && admin && (
        <p className="text-xs text-slate-500">Me is the owner account on each server, together with any accounts linked to it under Users, Link accounts.</p>
      )}
      {!everyone && <p className="text-xs text-slate-500">Your own plays.</p>}

      <ErrorText error={history.error} />
      {history.isPending && <p className="text-sm text-slate-500">Loading history…</p>}
      {history.isSuccess && plays.length === 0 && (
        <Card><p className="text-sm text-slate-500">{query ? "Nothing matches that search." : narrowed ? "No plays match these filters." : "No plays yet. Stark records every play from now on, and imports what Plex and Silo already have."}</p></Card>
      )}
      {plays.length > 0 && <HistoryList plays={plays} servers={byID} onOpen={setOpen} folds={dayFolds} onFolds={setDayFolds} />}
      <div ref={sentinel} />
      {history.hasNextPage && (
        <div className="flex justify-center">
          <Button variant="secondary" onClick={() => history.fetchNextPage()} disabled={history.isFetchingNextPage}>
            {history.isFetchingNextPage ? "Loading…" : "Load more"}
          </Button>
        </div>
      )}
      {open && <HistoryDialog play={open} servers={byID} onClose={() => setOpen(null)} />}
    </div>
  );
}

function dayLabel(ms: number) {
  const date = new Date(ms);
  const today = new Date();
  const start = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const days = Math.round((start(today) - start(date)) / 86_400_000);
  if (days === 0) return "Today";
  if (days === 1) return "Yesterday";
  return date.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long", year: date.getFullYear() === today.getFullYear() ? undefined : "numeric" });
}

const timeFormat = (ms: number) => new Date(ms).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

/// Which days of History are open: all open or all closed, apart from the days tapped since.
/// Kept while History is open, so days loaded further down follow the last Expand or Collapse all.
export type DayFolds = { open: boolean; flipped: Set<string> };
const dayOpen = (folds: DayFolds, label: string) => folds.open !== folds.flipped.has(label);

function HistoryList({ plays, servers, onOpen, folds, onFolds }: {
  plays: StatsPlay[];
  servers: Map<string, ServerStatus>;
  onOpen: (play: StatsPlay) => void;
  folds: DayFolds;
  onFolds: (folds: DayFolds) => void;
}) {
  const groups: { label: string; plays: StatsPlay[] }[] = [];
  for (const play of plays) {
    const label = dayLabel(play.startedAt);
    if (groups.at(-1)?.label === label) groups.at(-1)!.plays.push(play);
    else groups.push({ label, plays: [play] });
  }
  return (
    <div className="space-y-4">
      {groups.map((group) => (
        <section key={group.label} aria-label={group.label}>
          <h2>
            <button
              type="button"
              onClick={() => {
                const flipped = new Set(folds.flipped);
                if (flipped.has(group.label)) flipped.delete(group.label);
                else flipped.add(group.label);
                onFolds({ open: folds.open, flipped });
              }}
              aria-expanded={dayOpen(folds, group.label)}
              className="mb-1 flex min-h-9 w-full items-center gap-2 text-left text-sm font-semibold text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
            >
              <ChevronDown className={`size-4 shrink-0 transition-transform ${dayOpen(folds, group.label) ? "" : "-rotate-90"}`} aria-hidden="true" />
              {group.label}
              <span className="font-normal text-slate-500">· {group.plays.length} {group.plays.length === 1 ? "play" : "plays"}</span>
            </button>
          </h2>
          {dayOpen(folds, group.label) && <ul className="divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
            {group.plays.map((play) => {
              const server = servers.get(play.serverID);
              return (
                <li key={play.id} className="flex items-center hover:bg-slate-50 dark:hover:bg-slate-800/60">
                  <button onClick={() => onOpen(play)} className="flex min-w-0 flex-1 items-center gap-3 py-2.5 pl-3 pr-1 text-left">
                    <span className="w-11 shrink-0"><Poster src={play.poster} title={play.title} /></span>
                    <span className="min-w-0 flex-1 text-sm">
                      <span className="block truncate font-semibold">{play.title}</span>
                      {play.subtitle && <span className="block truncate">{play.subtitle}</span>}
                      <span className="flex min-w-0 items-center gap-1.5 text-xs text-slate-500">
                        {server && <KindMark kind={server.kind} className="size-4!" />}
                        <span className="truncate">{[play.user, play.player, timeFormat(play.startedAt)].filter(Boolean).join(" · ")}</span>
                      </span>
                    </span>
                    <span className="flex shrink-0 flex-col items-end gap-1">
                      <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-semibold tabular-nums text-slate-700 dark:bg-slate-800 dark:text-slate-300">
                        {play.active ? "Watching" : play.percent !== undefined ? `${play.percent}%` : "Played"}
                      </span>
                      <DecisionBadge decision={play.decision} />
                    </span>
                  </button>
                  {play.itemID && server ? (
                    <TitleListActions serverId={server.id} itemId={play.itemID} online={server.health !== "offline"} className="pr-1" size="size-4" />
                  ) : null}
                </li>
              );
            })}
          </ul>}
        </section>
      ))}
    </div>
  );
}

// MARK: History Details

type View = { kind: "history" } | { kind: "media"; itemId: string } | { kind: "person"; member: CastMember };

/// History Details, with "i" for the title's Media details.
export function HistoryDialog({ play, servers, onClose }: { play: StatsPlay; servers: Map<string, ServerStatus>; onClose: () => void }) {
  const [stack, setStack] = useState<View[]>([{ kind: "history" }]);
  const view = stack[stack.length - 1];
  const detail = useQuery({ queryKey: ["history", "detail", play.id], queryFn: () => api.historyDetail(play.id) });
  const push = (next: View) => setStack((current) => [...current, next]);
  const itemID = detail.data?.itemID;
  const server = servers.get(play.serverID);
  const canOpenMedia = Boolean(itemID && server && server.health !== "offline");
  const title = view.kind === "history" ? "History details" : view.kind === "media" ? "Media details" : "Appears in";
  return (
    <Sheet
      title={title}
      onClose={onClose}
      onBack={stack.length > 1 ? () => setStack((current) => current.slice(0, -1)) : undefined}
      scrollKey={stack.length}
      action={
        view.kind === "history" ? (
          <button
            onClick={() => itemID && push({ kind: "media", itemId: itemID })}
            disabled={!canOpenMedia}
            className={`${iconButton} disabled:opacity-40`}
            aria-label="Media details"
            title={canOpenMedia ? "Media details" : `Media details need ${server?.name ?? "the server"} online`}
          >
            <Info className="size-5" aria-hidden="true" />
          </button>
        ) : undefined
      }
    >
      {view.kind === "history" && (
        <div className="space-y-4 p-4">
          <div className="flex gap-4">
            <span className="w-20 shrink-0"><Poster src={play.poster} title={play.title} /></span>
            <div className="min-w-0 flex-1 space-y-1">
              <p className="text-lg font-semibold leading-tight">{play.title}</p>
              {play.subtitle && <p className="text-sm">{play.subtitle}</p>}
              {itemID && server && detail.data?.mediaType === "movie" && <TitleRating serverId={server.id} itemId={itemID} size="size-5" />}
              {itemID && server && detail.data?.mediaType === "episode" && <HistoryEpisodeRatings serverId={server.id} serverKind={server.kind} itemId={itemID} online={server.health !== "offline"} />}
              {detail.data && (
                <p className="text-sm text-slate-500">
                  {detail.data.plays.length === 1 ? "Played once" : `Played ${detail.data.plays.length} times`}
                  {` by ${new Set(detail.data.plays.map((p) => p.personID ?? p.user)).size === 1 ? "1 person" : `${new Set(detail.data.plays.map((p) => p.personID ?? p.user)).size} people`}`}
                </p>
              )}
            </div>
            {itemID && server && <TitleListActions serverId={server.id} itemId={itemID} online={server.health !== "offline"} className="-mr-2 -mt-1.5 self-start" />}
          </div>
          <ErrorText error={detail.error} />
          {detail.isPending && <p className="text-sm text-slate-500">Loading plays…</p>}
          {detail.data && (
            <ul className="space-y-3">
              {detail.data.plays.map((entry) => (
                <PlayCard key={entry.id} play={entry} server={servers.get(entry.serverID)} highlighted={entry.id === play.id} onNavigate={onClose} />
              ))}
            </ul>
          )}
        </div>
      )}
      {view.kind === "media" && server && <MediaDetailsView serverId={server.id} itemId={view.itemId} onPerson={(member) => push({ kind: "person", member })} />}
      {view.kind === "person" && server && <PersonView serverId={server.id} member={view.member} onItem={(id) => push({ kind: "media", itemId: id })} />}
    </Sheet>
  );
}

/// An episode's stars, with its season's and show's once Stark knows them (asked of the server
/// once per episode, then remembered).
function HistoryEpisodeRatings({ serverId, serverKind, itemId, online }: { serverId: string; serverKind: string; itemId: string; online: boolean }) {
  const parents = useQuery({
    queryKey: ["rating-parents", serverId, itemId],
    queryFn: () => api.ratingParents(serverId, itemId).then((r) => r.parents),
    enabled: online,
    staleTime: Infinity,
    retry: false,
  });
  if (!parents.data?.length) return canRate(serverKind, "episode") ? <TitleRating serverId={serverId} itemId={itemId} size="size-5" /> : null;
  return <EpisodeRatings serverId={serverId} serverKind={serverKind} itemId={itemId} parents={parents.data} />;
}

const locationLabel = { lan: "On your network", wan: "Outside your network" } as const;

function PlayCard({ play, server, highlighted, onNavigate }: { play: HistoryPlayDetail; server?: ServerStatus; highlighted: boolean; onNavigate: () => void }) {
  const when = new Date(play.startedAt).toLocaleString([], { weekday: "short", day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
  const device = [play.device, play.product && play.product !== play.device ? play.product : undefined, play.platform && play.platform !== play.product ? play.platform : undefined]
    .filter(Boolean)
    .join(" · ");
  const resolution = play.sourceResolution
    ? play.outputResolution && play.outputResolution !== play.sourceResolution ? `${play.sourceResolution} → ${play.outputResolution}` : play.sourceResolution
    : undefined;
  return (
    <li className={`rounded-xl border p-3 text-sm ${highlighted ? "border-sky-300 bg-sky-50/60 dark:border-sky-500/40 dark:bg-sky-500/10" : "border-slate-200 dark:border-slate-800"}`}>
      <div className="flex items-start justify-between gap-2">
        <div className="min-w-0">
          <p className="font-semibold">
            {play.personID !== undefined ? (
              <Link to={personHref(play.personID, "month", "all")} onClick={onNavigate} className={linkClass}>{play.user}</Link>
            ) : (
              play.user
            )}
          </p>
          <p className="text-slate-600 dark:text-slate-400">{when}</p>
        </div>
        <span className="shrink-0 rounded-full bg-slate-100 px-2 py-0.5 text-xs font-semibold tabular-nums text-slate-700 dark:bg-slate-800 dark:text-slate-300">
          {play.active ? "Watching now" : play.percent !== undefined ? `${play.percent}% complete` : "Played"}
        </span>
      </div>
      <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-[13px]">
        <dt className="text-slate-500">Watched</dt>
        <dd>{play.watchSeconds !== undefined ? duration(play.watchSeconds) : "Not recorded"}{play.endedAt ? `, until ${timeFormat(play.endedAt)}` : ""}</dd>
        {device && (
          <>
            <dt className="text-slate-500">Device</dt>
            <dd className="min-w-0 break-words">{device}</dd>
          </>
        )}
        {play.decision && (
          <>
            <dt className="text-slate-500">Stream</dt>
            <dd className="flex flex-wrap items-center gap-1.5">
              <DecisionBadge decision={play.decision} />
              {resolution && <span>{resolution}</span>}
              {play.reasons.length > 0 && <span className="text-slate-500">({play.reasons.join(", ")})</span>}
            </dd>
          </>
        )}
        {play.location && (
          <>
            <dt className="text-slate-500">Where</dt>
            <dd>{locationLabel[play.location]}</dd>
          </>
        )}
        <dt className="text-slate-500">Server</dt>
        <dd className="flex items-center gap-1.5">{server && <KindMark kind={server.kind} className="size-4!" />}{server?.name ?? "Removed server"}</dd>
      </dl>
      {play.imported && <p className="mt-2 text-xs text-slate-500">Imported from Plex's own history, which keeps only who watched it and when.</p>}
    </li>
  );
}
