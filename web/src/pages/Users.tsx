import { useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowUpDown, CalendarRange, Eye, EyeOff, Film, Search, Tv, UserCog, Link2 } from "lucide-react";
import { api, type ServerStatus, type UserCard, type UsersPeriod } from "../lib/api";
import { useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Card, ErrorText, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { MenuButton, MenuChoice, MenuHeading, iconButton } from "../components/Sheet";
import { duration, personHref } from "./WatchStats";
import { useChoice, useFlag } from "../lib/preferences";

// Users: everyone on the servers with their Movies and TV watch time. Reads Stark's own history.

export const usersPeriods: { value: UsersPeriod; label: string }[] = [
  { value: "day", label: "Last 24 hours" },
  { value: "week", label: "Last 7 days" },
  { value: "month", label: "Last 30 days" },
  { value: "quarter", label: "Last 90 days" },
  { value: "year", label: "Last year" },
  { value: "all", label: "All time" },
];

const userSorts = [
  { value: "time", label: "Most watch time" },
  { value: "plays", label: "Most plays" },
  { value: "recent", label: "Last watched" },
  { value: "name", label: "Alphabetical" },
] as const;
type UserSort = (typeof userSorts)[number]["value"];

/// Orders users. Ties fall back to the name, so the order never jumps between visits.
export function sortUsers(users: UserCard[], sort: UserSort): UserCard[] {
  const byName = (a: UserCard, b: UserCard) => a.name.localeCompare(b.name, undefined, { sensitivity: "base" });
  const compare: Record<UserSort, (a: UserCard, b: UserCard) => number> = {
    time: (a, b) => b.movieSeconds + b.tvSeconds - (a.movieSeconds + a.tvSeconds) || b.plays - a.plays || byName(a, b),
    plays: (a, b) => b.moviePlays + b.tvPlays - (a.moviePlays + a.tvPlays) || byName(a, b),
    recent: (a, b) => (b.lastPlayed ?? -1) - (a.lastPlayed ?? -1) || byName(a, b),
    name: byName,
  };
  return [...users].sort(compare[sort]);
}

export function UsersPage() {
  const [params, setParams] = useSearchParams();
  const period = (usersPeriods.some((p) => p.value === params.get("period")) ? params.get("period") : "month") as UsersPeriod;
  const server = useServerChoice(useServers().data?.servers);
  const [search, setSearch] = useState("");
  const servers = useServers();
  const list = servers.data?.servers ?? [];
  const byID = new Map(list.map((s) => [s.id, s]));
  const query = useQuery({ queryKey: ["users", period, server], queryFn: () => api.users(period, server) });
  const [showHidden, setShowHidden] = useFlag("stark.users.showHidden", false);
  const [sort, setSort] = useChoice<UserSort>("stark.users.sort", userSorts.map((o) => o.value), "time");
  const queryClient = useQueryClient();
  const hide = useMutation({
    mutationFn: ({ id, hidden }: { id: number; hidden: boolean }) => api.setPersonHidden(id, hidden),
    onSettled: () => queryClient.invalidateQueries({ queryKey: ["users"] }),
  });

  const set = (key: string, value: string, fallback: string) =>
    setParams((current) => {
      const next = new URLSearchParams(current);
      if (value === fallback) next.delete(key);
      else next.set(key, value);
      return next;
    }, { replace: true });

  const needle = search.trim().toLowerCase();
  const all = query.data?.users ?? [];
  const hiddenCount = all.filter((user) => user.hidden).length;
  const listed = all.filter((user) => showHidden || !user.hidden);
  const totalPlays = listed.reduce((sum, user) => sum + user.plays, 0);
  const totalSeconds = listed.reduce((sum, user) => sum + user.movieSeconds + user.tvSeconds, 0);
  const users = sortUsers(
    listed.filter((user) => !needle || user.name.toLowerCase().includes(needle) || user.accounts.some((account) => account.name?.toLowerCase().includes(needle))),
    sort,
  );
  const sortLabel = userSorts.find((o) => o.value === sort)!.label;
  const periodLabel = usersPeriods.find((p) => p.value === period)!.label;

  return (
    <div className="space-y-4">
      <PageTitle
        action={
          <div className="flex items-center gap-2">
            <ServerPicker allowAll />
            <MenuButton label={`Period: ${periodLabel}`} icon={<CalendarRange className="size-5" aria-hidden="true" />} badge={period !== "month"}>
              {(close) => (
                <div role="menu" aria-label="Period">
                  <MenuHeading>Watched in</MenuHeading>
                  {usersPeriods.map((option) => (
                    <MenuChoice key={option.value} selected={period === option.value} onSelect={() => { set("period", option.value, "month"); close(); }}>
                      {option.label}
                    </MenuChoice>
                  ))}
                </div>
              )}
            </MenuButton>
            <MenuButton label={`Sort: ${sortLabel}`} icon={<ArrowUpDown className="size-5" aria-hidden="true" />} badge={sort !== "time"}>
              {(close) => (
                <div role="menu" aria-label="Sort users">
                  <MenuHeading>Sort by</MenuHeading>
                  {userSorts.map((option) => (
                    <MenuChoice key={option.value} selected={sort === option.value} onSelect={() => { setSort(option.value); close(); }}>
                      {option.label}
                    </MenuChoice>
                  ))}
                </div>
              )}
            </MenuButton>
            <Link to="/users/link" className={`${iconButton} border border-slate-300 dark:border-slate-700`} aria-label="Link accounts" title="Link a person's Plex and Silo accounts, and set aliases">
              <Link2 className="size-5" aria-hidden="true" />
            </Link>
            <Link to="/users/manage" className={`${iconButton} border border-slate-300 dark:border-slate-700`} aria-label="Manage users" title="Manage users">
              <UserCog className="size-5" aria-hidden="true" />
            </Link>
          </div>
        }
      >
        Users
      </PageTitle>

      <div className="-mt-3 flex flex-wrap items-center gap-2">
        <label className="relative min-w-full flex-1 sm:min-w-0 sm:max-w-sm">
          <span className="sr-only">Search users</span>
          <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden="true" />
          <input
            type="search"
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Search users"
            className="block min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-3 text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950"
          />
        </label>
        <span className="rounded-full bg-slate-100 px-3 py-1 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300">
          {periodLabel}{server !== "all" ? ` · ${byID.get(server)?.name ?? server}` : ""} · {sortLabel}
        </span>
        {hiddenCount > 0 && (
          <button
            type="button"
            onClick={() => setShowHidden(!showHidden)}
            aria-pressed={showHidden}
            className={`inline-flex min-h-8 items-center gap-1.5 rounded-full border px-3 text-xs font-medium ${
              showHidden
                ? "border-sky-300 bg-sky-50 text-sky-900 dark:border-sky-500/40 dark:bg-sky-500/15 dark:text-sky-200"
                : "border-slate-300 text-slate-700 dark:border-slate-700 dark:text-slate-300"
            }`}
          >
            {showHidden ? <Eye className="size-3.5" aria-hidden="true" /> : <EyeOff className="size-3.5" aria-hidden="true" />}
            {showHidden ? `Showing ${hiddenCount} hidden` : `${hiddenCount} hidden`}
          </button>
        )}
      </div>

      <ErrorText error={query.error ?? hide.error} />
      {query.isPending && <p className="text-sm text-slate-500">Loading users…</p>}
      {query.data && users.length === 0 && (
        <Card><p className="text-sm text-slate-500">{needle ? "No user matches that search." : hiddenCount > 0 ? "Everyone here is hidden. Tap the hidden count above to show them." : "No users yet. Stark lists everyone with an account on your servers."}</p></Card>
      )}
      {users.length > 0 && (
        <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
          {users.map((user) => <UserTile key={user.id} user={user} servers={byID} period={period} server={server} onHide={(hidden) => hide.mutate({ id: user.id, hidden })} busy={hide.isPending} />)}
        </ul>
      )}

      {query.data && (
        <section aria-label="Summary" className="rounded-xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-900">
          <dl className="grid grid-cols-3 gap-2 text-center">
            <Summary label="Users" value={String(listed.length)} />
            <Summary label="Total plays" value={totalPlays.toLocaleString()} />
            <Summary label="Total duration" value={duration(totalSeconds)} />
          </dl>
          <p className="mt-3 text-center text-xs text-slate-500">
            Movies and TV, {periodLabel.toLowerCase()}.
            {hiddenCount > 0 && !showHidden && ` Leaves out ${hiddenCount === 1 ? "1 hidden person" : `${hiddenCount} hidden people`}.`}
            {query.data.untimedPlays > 0 && ` ${query.data.untimedPlays.toLocaleString()} plays imported from Plex's own history have no watch time, so durations leave them out.`}
          </p>
        </section>
      )}
    </div>
  );
}

function Summary({ label, value }: { label: string; value: string }) {
  return (
    <div>
      <dt className="text-xs text-slate-500">{label}</dt>
      <dd className="text-xl font-semibold tabular-nums">{value}</dd>
    </div>
  );
}


function UserTile({ user, servers, period, server, onHide, busy }: {
  user: UserCard;
  servers: Map<string, ServerStatus>;
  period: UsersPeriod;
  server: string;
  onHide: (hidden: boolean) => void;
  busy: boolean;
}) {
  const kinds = [...new Set(user.accounts.map((a) => servers.get(a.serverID)).filter((s): s is ServerStatus => Boolean(s)).map((s) => s.id))]
    .map((id) => servers.get(id)!)
    .sort((a, b) => a.name.localeCompare(b.name));
  return (
    <li className="relative">
      <button
        type="button"
        onClick={() => onHide(!user.hidden)}
        disabled={busy}
        aria-label={user.hidden ? `Show ${user.name} in Users` : `Hide ${user.name} from Users`}
        title={user.hidden ? "Show in Users" : "Hide from Users. Their plays still count in statistics and History."}
        className="absolute right-2 top-2 z-10 flex size-10 items-center justify-center rounded-lg text-slate-400 hover:bg-slate-100 hover:text-slate-700 disabled:opacity-50 dark:hover:bg-slate-800 dark:hover:text-slate-200"
      >
        {user.hidden ? <Eye className="size-4" aria-hidden="true" /> : <EyeOff className="size-4" aria-hidden="true" />}
      </button>
      <Link
        to={personHref(user.id, period, server)}
        className={`block h-full rounded-xl border border-slate-200 bg-white p-4 shadow-sm hover:border-sky-300 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-sky-500/50 ${user.hidden ? "opacity-60" : ""}`}
      >
        <div className="flex items-center gap-3 pr-8">
          <span className="flex size-10 shrink-0 items-center justify-center rounded-full bg-slate-100 text-base font-semibold text-slate-700 dark:bg-slate-800 dark:text-slate-200" aria-hidden="true">
            {user.name.trim().charAt(0).toUpperCase() || "?"}
          </span>
          <div className="min-w-0 flex-1">
            <p className="truncate font-semibold">
              {user.name}
              {user.alias && user.accountName && <span className="ml-2 text-xs font-normal text-slate-500">{user.accountName}</span>}
              {user.hidden && <span className="ml-2 rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300">Hidden</span>}
              {user.isOwner && <span className="ml-2 rounded-full bg-sky-100 px-2 py-0.5 text-[11px] font-medium text-sky-800 dark:bg-sky-500/15 dark:text-sky-200">Me</span>}
            </p>
            <p className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-slate-500">
              {kinds.map((s) => (
                <span key={s.id} className="inline-flex items-center gap-1"><KindMark kind={s.kind} className="size-4!" />{s.name}</span>
              ))}
            </p>
          </div>
        </div>
        <dl className="mt-3 grid grid-cols-2 gap-2 text-sm">
          <div className="rounded-lg bg-slate-50 px-3 py-2 dark:bg-slate-800/60">
            <dt className="flex items-center gap-1.5 text-xs text-slate-500"><Film className="size-3.5 text-[var(--media-movies)]" aria-hidden="true" /> Movies</dt>
            <dd className="font-semibold tabular-nums">{duration(user.movieSeconds)}</dd>
            <dd className="text-xs text-slate-500">{user.moviePlays === 1 ? "1 play" : `${user.moviePlays} plays`}</dd>
          </div>
          <div className="rounded-lg bg-slate-50 px-3 py-2 dark:bg-slate-800/60">
            <dt className="flex items-center gap-1.5 text-xs text-slate-500"><Tv className="size-3.5 text-[var(--media-tv)]" aria-hidden="true" /> TV</dt>
            <dd className="font-semibold tabular-nums">{duration(user.tvSeconds)}</dd>
            <dd className="text-xs text-slate-500">{user.tvPlays === 1 ? "1 play" : `${user.tvPlays} plays`}</dd>
          </div>
        </dl>
        <p className="mt-2 text-xs text-slate-500">
          {user.lastPlayed ? `Last watched ${new Date(user.lastPlayed).toLocaleDateString([], { day: "numeric", month: "short", year: "numeric" })}` : "Nothing watched in this period"}
        </p>
      </Link>
    </li>
  );
}
