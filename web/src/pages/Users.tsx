import { useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { CalendarRange, Film, Search, Tv, UserCog } from "lucide-react";
import { api, type ServerStatus, type UserCard, type UsersPeriod } from "../lib/api";
import { useServers } from "../lib/hooks";
import { Card, ErrorText, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { MenuButton, MenuChoice, MenuHeading, iconButton } from "../components/Sheet";
import { duration, personHref } from "./WatchStats";

// Users: everyone on the servers with their Movies and TV watch time. Reads Stark's own history.

export const usersPeriods: { value: UsersPeriod; label: string }[] = [
  { value: "day", label: "Last 24 hours" },
  { value: "week", label: "Last 7 days" },
  { value: "month", label: "Last 30 days" },
  { value: "quarter", label: "Last 90 days" },
  { value: "year", label: "Last year" },
  { value: "all", label: "All time" },
];

export function UsersPage() {
  const [params, setParams] = useSearchParams();
  const period = (usersPeriods.some((p) => p.value === params.get("period")) ? params.get("period") : "month") as UsersPeriod;
  const server = params.get("server") || "all";
  const [search, setSearch] = useState("");
  const servers = useServers();
  const list = servers.data?.servers ?? [];
  const byID = new Map(list.map((s) => [s.id, s]));
  const query = useQuery({ queryKey: ["users", period, server], queryFn: () => api.users(period, server) });

  const set = (key: string, value: string, fallback: string) =>
    setParams((current) => {
      const next = new URLSearchParams(current);
      if (value === fallback) next.delete(key);
      else next.set(key, value);
      return next;
    }, { replace: true });

  const needle = search.trim().toLowerCase();
  const users = (query.data?.users ?? []).filter(
    (user) => !needle || user.name.toLowerCase().includes(needle) || user.accounts.some((account) => account.name?.toLowerCase().includes(needle)),
  );
  const periodLabel = usersPeriods.find((p) => p.value === period)!.label;

  return (
    <div className="space-y-4">
      <PageTitle
        action={
          <div className="flex items-center gap-2">
            <MenuButton label={`Period: ${periodLabel}`} icon={<CalendarRange className="size-5" aria-hidden="true" />} badge={period !== "month" || server !== "all"}>
              {(close) => (
                <div role="menu" aria-label="Period">
                  <MenuHeading>Watched in</MenuHeading>
                  {usersPeriods.map((option) => (
                    <MenuChoice key={option.value} selected={period === option.value} onSelect={() => { set("period", option.value, "month"); close(); }}>
                      {option.label}
                    </MenuChoice>
                  ))}
                  {list.length > 1 && (
                    <>
                      <MenuHeading>Server</MenuHeading>
                      <MenuChoice selected={server === "all"} onSelect={() => { set("server", "all", "all"); close(); }}>All servers</MenuChoice>
                      {list.map((s) => (
                        <MenuChoice key={s.id} selected={server === s.id} onSelect={() => { set("server", s.id, "all"); close(); }}>
                          <KindMark kind={s.kind} className="size-5!" /> {s.name}
                        </MenuChoice>
                      ))}
                    </>
                  )}
                </div>
              )}
            </MenuButton>
            <Link to="/users/manage" className={`${iconButton} border border-slate-300 dark:border-slate-700`} aria-label="Manage users" title="Manage users">
              <UserCog className="size-5" aria-hidden="true" />
            </Link>
          </div>
        }
      >
        Users
      </PageTitle>

      <div className="-mt-3 flex flex-wrap items-center gap-2">
        <label className="relative min-w-0 flex-1 sm:max-w-sm">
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
          {periodLabel}{server !== "all" ? ` · ${byID.get(server)?.name ?? server}` : ""}
        </span>
      </div>

      <ErrorText error={query.error} />
      {query.isPending && <p className="text-sm text-slate-500">Loading users…</p>}
      {query.data && users.length === 0 && (
        <Card><p className="text-sm text-slate-500">{needle ? "No user matches that search." : "No users yet. Stark lists everyone with an account on your servers."}</p></Card>
      )}
      {users.length > 0 && (
        <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
          {users.map((user) => <UserTile key={user.id} user={user} servers={byID} period={period} server={server} />)}
        </ul>
      )}

      {query.data && (
        <section aria-label="Summary" className="rounded-xl border border-slate-200 bg-white p-4 dark:border-slate-800 dark:bg-slate-900">
          <dl className="grid grid-cols-3 gap-2 text-center">
            <Summary label="Users" value={String(query.data.users.length)} />
            <Summary label="Total plays" value={query.data.totalPlays.toLocaleString()} />
            <Summary label="Total duration" value={duration(query.data.totalSeconds)} />
          </dl>
          <p className="mt-3 text-center text-xs text-slate-500">
            Movies and TV, {periodLabel.toLowerCase()}.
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

const statsPeriod = { day: "week", week: "week", month: "month", quarter: "year", year: "year", all: "all" } as const;

function UserTile({ user, servers, period, server }: { user: UserCard; servers: Map<string, ServerStatus>; period: UsersPeriod; server: string }) {
  const kinds = [...new Set(user.accounts.map((a) => servers.get(a.serverID)).filter((s): s is ServerStatus => Boolean(s)).map((s) => s.id))]
    .map((id) => servers.get(id)!)
    .sort((a, b) => a.name.localeCompare(b.name));
  return (
    <li>
      <Link
        to={personHref(user.id, statsPeriod[period], server === "all" || server === "plex" || server === "silo" ? server : "all")}
        className="block h-full rounded-xl border border-slate-200 bg-white p-4 shadow-sm hover:border-sky-300 dark:border-slate-800 dark:bg-slate-900 dark:hover:border-sky-500/50"
      >
        <div className="flex items-center gap-3">
          <span className="flex size-10 shrink-0 items-center justify-center rounded-full bg-slate-100 text-base font-semibold text-slate-700 dark:bg-slate-800 dark:text-slate-200" aria-hidden="true">
            {user.name.trim().charAt(0).toUpperCase() || "?"}
          </span>
          <div className="min-w-0 flex-1">
            <p className="truncate font-semibold">
              {user.name}
              {user.alias && user.accountName && <span className="ml-2 text-xs font-normal text-slate-500">{user.accountName}</span>}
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
