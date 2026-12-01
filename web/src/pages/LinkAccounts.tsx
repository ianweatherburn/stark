import { useState, type ReactNode } from "react";
import { Link } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, Link2, Pencil, Unlink } from "lucide-react";
import { api, type ServerStatus, type StatsPeriod, type StatsPerson } from "../lib/api";
import { ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { linkClass, personHref, useServerOptions, whenFormat, duration } from "./WatchStats";

/// Users > Link accounts: which Plex and Silo accounts are the same person, and their aliases.
/// Plays and watch time here are for all time.
export function LinkAccountsPage() {
  const { byID } = useServerOptions();
  return (
    <div className="space-y-4">
      <div className="flex items-center gap-3">
        <Link
          to="/users"
          className="inline-flex size-11 shrink-0 items-center justify-center rounded-lg border border-slate-300 text-slate-600 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800"
          aria-label="Back to Users"
        >
          <ArrowLeft className="size-5" aria-hidden="true" />
        </Link>
        <h1 className="text-xl font-semibold">Link accounts</h1>
      </div>
      <LinkList servers={byID} />
    </div>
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

function LinkList({ servers }: { servers: Map<string, ServerStatus> }) {
  const period: StatsPeriod = "all";
  const server = "all";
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

