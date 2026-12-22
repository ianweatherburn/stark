import { useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Button, ErrorText, Field, PageTitle, Toggle } from "../components/Form";
import { FoldAllButton, Section } from "../components/Section";
import { NotificationSettings } from "./Alerts";
import { useCan, useServers } from "../lib/hooks";
import { PinForm, PlexProfileForm, StarkUsersSettings } from "./StarkUsers";
import {
  clearAllSearchHistory, mediaCountKey, mediaCounts, mediaSortFields, mediaSortLabels, searchHistoryLimitKey, searchHistoryLimits, streamDetailsKey, suggestionsKey,
  useChoice, useFlag, useFlagGroup, useMediaDefaultSort, type MediaKind, type MediaSort,
} from "../lib/preferences";
import { orderLabel } from "../components/MediaShelf";
import { ThemePicker } from "../components/ThemePicker";
import { KindMark } from "../components/ServerBits";
import { UpdateBadge } from "../components/UpdateBadge";
import { LinkSettingsForm } from "../components/ExternalLinks";
import type { ServerUpdate, UpdateSettings } from "../lib/api";
import { Loader2, RefreshCw } from "lucide-react";

/// "all up to date", or how many servers have an update, after Check now.
function checkSummary(updates: ServerUpdate[]): string {
  const behind = updates.filter((u) => u.upToDate === false).length;
  const failed = updates.filter((u) => u.problem).length;
  if (failed > 0 && behind === 0) return `${failed} ${failed === 1 ? "check" : "checks"} failed, see below`;
  if (behind === 0) return "everything is up to date";
  return `${behind} ${behind === 1 ? "server has" : "servers have"} an update`;
}

/// Settings > Update monitoring: whether Stark checks for new Plex and Silo versions.
function UpdateMonitoring() {
  const queryClient = useQueryClient();
  const servers = useServers();
  const report = useQuery({ queryKey: ["updates"], queryFn: api.updates });
  const save = useMutation({
    mutationFn: (settings: UpdateSettings) => api.saveUpdateSettings(settings),
    onSuccess: (data) => queryClient.setQueryData(["updates"], data),
  });
  const check = useMutation({ mutationFn: api.checkUpdates, onSuccess: (data) => queryClient.setQueryData(["updates"], data) });
  const settings = report.data?.settings ?? { enabled: false, plexChannel: "public" as const };
  const hasPlex = servers.data?.servers.some((s) => s.kind === "plex") ?? false;
  const byID = new Map((servers.data?.servers ?? []).map((s) => [s.id, s]));
  const busy = save.isPending || check.isPending;
  return (
    <div className="space-y-3">
      <Toggle label="Check for media server updates" checked={settings.enabled} disabled={busy} onChange={(enabled) => save.mutate({ ...settings, enabled })} />
      <p className="text-sm text-slate-600 dark:text-slate-400">
        Once a day, Stark checks plex.tv for a newer Plex Media Server and compares Silo's build with the newest Silo image published on GitHub.
        Neither check asks your servers anything. Turn on the Update available alert to hear about it.
      </p>
      {hasPlex && (
        <fieldset disabled={!settings.enabled || busy} className="disabled:opacity-50">
          <legend className="mb-1 text-sm font-medium">Plex release channel</legend>
          <div className="inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700" role="group">
            {(["public", "beta"] as const).map((channel) => (
              <button
                key={channel}
                type="button"
                aria-pressed={settings.plexChannel === channel}
                onClick={() => save.mutate({ ...settings, plexChannel: channel })}
                className={`min-h-10 rounded-md px-3 font-medium ${settings.plexChannel === channel ? "bg-sky-600 text-white dark:bg-sky-500 dark:text-white" : "text-slate-600 dark:text-slate-400"}`}
              >
                {channel === "public" ? "Public" : "Beta (Plex Pass)"}
              </button>
            ))}
          </div>
        </fieldset>
      )}
      {settings.enabled && (
        <>
          <ul className="space-y-2">
            {(report.data?.servers ?? []).map((update) => {
              const server = byID.get(update.serverID);
              return (
                <li key={update.serverID} className="flex flex-wrap items-center gap-2 text-sm">
                  {server && <KindMark kind={server.kind} />}
                  <span className="font-medium">{server?.name ?? "Server"}</span>
                  <span className="text-slate-500">{update.current}</span>
                  <UpdateBadge update={update} serverName={server?.name} />
                  {server?.kind === "silo" && update.latest && <span className="text-xs text-slate-500">Newest image: {update.latest}</span>}
                  {server?.kind === "silo" && (update.pendingCommits ?? 0) > 0 && (
                    <span className="w-full text-xs text-slate-500">
                      Silo's main branch has {update.pendingCommits} newer {update.pendingCommits === 1 ? "commit" : "commits"} without an image yet.
                    </span>
                  )}
                  {update.problem && <span className="w-full text-xs text-amber-700 dark:text-amber-300">{update.problem}</span>}
                </li>
              );
            })}
          </ul>
          <div className="flex flex-wrap items-center gap-3">
            <Button variant="secondary" onClick={() => check.mutate()} disabled={busy}>
              {check.isPending ? <><Loader2 className="size-4 animate-spin" aria-hidden="true" /> Checking…</> : <><RefreshCw className="size-4" aria-hidden="true" /> Check now</>}
            </Button>
            <span className="text-xs text-slate-500" role="status" aria-live="polite">
              {check.isPending
                ? "Asking plex.tv and GitHub…"
                : check.isSuccess && report.data?.lastCheck
                  ? `Checked just now: ${checkSummary(report.data.servers)}`
                  : report.data?.lastCheck
                    ? `Last checked ${new Date(report.data.lastCheck).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}`
                    : ""}
            </span>
          </div>
        </>
      )}
      <ErrorText error={report.error ?? save.error ?? check.error} />
    </div>
  );
}

const selectClass = "min-h-11 w-full max-w-xs rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950";

/// Media rows: how many posters, and the default sort of each row.
function MediaSettings() {
  const [count, setCount] = useChoice(mediaCountKey, mediaCounts, "10");
  return (
    <div className="space-y-3 border-l-2 border-slate-200 pl-3 dark:border-slate-800">
      <div>
        <label className="block text-sm font-medium" htmlFor="media-count">Posters in each row</label>
        <select id="media-count" value={count} onChange={(event) => setCount(event.target.value as (typeof mediaCounts)[number])} className={selectClass}>
          {mediaCounts.map((value) => <option key={value} value={value}>{value}</option>)}
        </select>
      </div>
      <MediaDefaultSort kind="show" />
      <MediaDefaultSort kind="movie" />
      <p className="text-sm text-slate-600 dark:text-slate-400">
        The arrows beside each row change its sort, and Stark remembers your last choice. Changing a default here puts that row back to it. Plex sorts by audience rating,
        Silo by its TMDB rating. Saved for this browser.
      </p>
    </div>
  );
}

function MediaDefaultSort({ kind }: { kind: MediaKind }) {
  const [sort, setSort] = useMediaDefaultSort(kind);
  const id = `media-sort-${kind}`;
  return (
    <div>
      <label className="block text-sm font-medium" htmlFor={id}>{kind === "show" ? "Shows" : "Movies"}: default sort</label>
      <select id={id} value={sort} onChange={(event) => setSort(event.target.value as MediaSort)} className={selectClass}>
        {mediaSortFields[kind].flatMap((field) =>
          (["desc", "asc"] as const).map((order) => (
            <option key={`${field}:${order}`} value={`${field}:${order}`}>{mediaSortLabels[field]}, {orderLabel(field, order).toLowerCase()}</option>
          )),
        )}
      </select>
    </div>
  );
}

export function SettingsPage() {
  const me = useQuery({ queryKey: ["me"], queryFn: api.me });
  const admin = useCan("admin");
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [confirm, setConfirm] = useState("");
  const [localError, setLocalError] = useState<string | null>(null);
  const [done, setDone] = useState(false);

  const change = useMutation({
    mutationFn: () => api.changePassword(current, next),
    onSuccess: () => {
      setDone(true);
      setCurrent("");
      setNext("");
      setConfirm("");
    },
  });

  function submit(event: FormEvent) {
    event.preventDefault();
    setLocalError(null);
    setDone(false);
    if (next.length < 12) return setLocalError("Use a password of at least 12 characters.");
    if (next !== confirm) return setLocalError("The new passwords don't match.");
    change.mutate();
  }

  async function signOut() {
    await api.logout().catch(() => undefined);
    queryClient.clear();
    navigate("/login", { replace: true });
  }

  const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });
  const servers = useServers();
  const [showDetails, setShowDetails] = useFlag(streamDetailsKey, true);
  const [showSuggestions, setShowSuggestions] = useFlag(suggestionsKey, true);
  const [historyLimit, setHistoryLimit] = useChoice(searchHistoryLimitKey, searchHistoryLimits, "10");
  const [historyCleared, setHistoryCleared] = useState(false);
  const serverCount = servers.data?.servers.length ?? 0;
  const folds = useFlagGroup(
    ["appearance", "playing", "search", ...(admin ? ["links", "notifications", "updates", "starkUsers"] : []), "account", "system"].map((id) => ({
      key: `stark.settings.${id}`, fallback: id === "appearance",
    })),
  );

  return (
    <div className="mx-auto max-w-2xl space-y-3">
      <PageTitle action={<FoldAllButton anyOpen={folds.anyOpen} onToggle={folds.setAll} />}>Settings</PageTitle>
      <Section id="appearance" title="Appearance" summary="Light, dark or auto" defaultOpen>
        <p className="text-sm text-slate-600 dark:text-slate-400">Auto follows your device's light or dark setting. Saved for this browser.</p>
        <ThemePicker />
      </Section>
      <Section id="playing" title="Playing" summary="What Now Playing shows">
        <div>
          <Toggle label="Show stream details" checked={showDetails} onChange={setShowDetails} />
          <p className="text-sm text-slate-600 dark:text-slate-400">
            Video, audio, container, stream and address under each stream's progress bar. The arrow under any stream opens or closes them on every stream until you leave Stark.
            Saved for this browser.
          </p>
        </div>
        <div>
          <Toggle label="Show Media" checked={showSuggestions} onChange={setShowSuggestions} />
          <p className="text-sm text-slate-600 dark:text-slate-400">
            A row of shows and a row of movies for each server, under the streams on Now Playing. Its line closes and opens it. Read from each server at most every 10 minutes,
            and not at all while it's closed or turned off. Saved for this browser.
          </p>
        </div>
        {showSuggestions && <MediaSettings />}
      </Section>
      <Section id="search" title="Search" summary={historyLimit === "0" ? "History off" : `Remembers ${historyLimit} searches`}>
        <label className="block text-sm font-medium" htmlFor="search-history-limit">Search history</label>
        <select
          id="search-history-limit"
          value={historyLimit}
          onChange={(event) => {
            setHistoryLimit(event.target.value as (typeof searchHistoryLimits)[number]);
            if (event.target.value === "0") clearAllSearchHistory();
          }}
          className="min-h-11 w-full max-w-xs rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950"
        >
          {searchHistoryLimits.map((limit) => (
            <option key={limit} value={limit}>{limit === "0" ? "Off" : `Last ${limit} searches`}</option>
          ))}
        </select>
        <p className="text-sm text-slate-600 dark:text-slate-400">
          The clock in the search field lists your recent searches; tap one to search for it again. A search is remembered when you press Enter or open one of its
          results. Saved for this browser, separately for each person using Stark on it. Off forgets them all.
        </p>
        <div className="flex items-center gap-3">
          <Button type="button" variant="secondary" onClick={() => { clearAllSearchHistory(); setHistoryCleared(true); }}>Clear search history</Button>
          {historyCleared && <span className="text-sm text-slate-500" role="status">Cleared.</span>}
        </div>
      </Section>
      {admin && (
        <>
          <Section id="links" title="Links" summary="IMDb, TMDb, TVDB, Rotten Tomatoes, Open in Plex or Silo">
            <LinkSettingsForm />
          </Section>
          <Section id="notifications" title="Notifications" summary="Alerts, Apprise and the Plex webhook">
            <NotificationSettings />
          </Section>
          <Section id="updates" title="Update monitoring" summary="Check for new Plex and Silo versions">
            <UpdateMonitoring />
          </Section>
          <Section id="starkUsers" title="Stark users" summary="Who can use Stark, admins, admin-only functions">
            <StarkUsersSettings />
          </Section>
        </>
      )}
      <Section
        id="account" title="Account"
        summary={me.data?.localNetwork ? "Local network, no sign-in" : `${me.data?.name ?? me.data?.username ?? "…"}${me.data?.owner ? " (owner)" : me.data?.admin ? " (admin)" : ""}`}
      >
        {me.data?.localNetwork ? (
          <p className="text-sm text-slate-600 dark:text-slate-400">
            This device is on your local network, so it uses Stark as <strong>{me.data.username ?? "the owner"}</strong> without
            signing in. Devices elsewhere still sign in. Change the networks with <code>STARK_LOCAL_NETWORKS</code>. Once you allow
            anyone else in Stark users, devices here pick a profile instead.
          </p>
        ) : (
          <div>
            <p className="text-sm text-slate-600 dark:text-slate-400">
              Signed in as <strong>{me.data?.name ?? me.data?.username ?? "…"}</strong>
              {me.data?.owner ? " (owner)" : me.data?.admin ? " (admin)" : ""}.
            </p>
            <div className="mt-3 flex flex-wrap gap-2">
              <Button variant="secondary" onClick={signOut}>Switch user</Button>
              <Button variant="secondary" onClick={signOut}>Sign out</Button>
            </div>
          </div>
        )}
        <PlexProfileForm />
        <PinForm />
        {me.data?.owner && <form onSubmit={submit} className="space-y-4">
          <h3 className="text-sm font-semibold">Change password</h3>
          <Field label="Current password" type="password" value={current} onChange={(event) => setCurrent(event.target.value)} autoComplete="current-password" required />
          <Field label="New password" type="password" value={next} onChange={(event) => setNext(event.target.value)} autoComplete="new-password" minLength={12} required hint="At least 12 characters." />
          <Field label="Confirm new password" type="password" value={confirm} onChange={(event) => setConfirm(event.target.value)} autoComplete="new-password" required />
          <ErrorText error={localError ?? change.error} />
          {done && <p className="text-sm text-emerald-700 dark:text-emerald-300">Password changed. Other signed-in browsers were signed out.</p>}
          <Button type="submit" disabled={change.isPending}>
            {change.isPending ? "Saving…" : "Change password"}
          </Button>
        </form>}
      </Section>
      <Section id="system" title="System" summary={version.data ? `Stark ${version.data.version}${version.data.build ? ` build ${version.data.build}` : ""}` : "Version and servers"}>
        <dl className="space-y-1 text-sm">
          <div className="flex gap-3">
            <dt className="w-28 shrink-0 text-slate-500">Version</dt>
            <dd>{version.data ? `${version.data.version}${version.data.build ? ` build ${version.data.build}` : ""}` : "…"}</dd>
          </div>
          <div className="flex gap-3">
            <dt className="w-28 shrink-0 text-slate-500">Servers</dt>
            <dd>{serverCount === 1 ? "1 server" : `${serverCount} servers`}</dd>
          </div>
          {me.data?.address && (
            <div className="flex gap-3">
              <dt className="w-28 shrink-0 text-slate-500">This device</dt>
              <dd><code>{me.data.address}</code>{me.data.localNetwork ? " (local network)" : ""}</dd>
            </div>
          )}
        </dl>
        <div className="flex flex-wrap gap-4 text-sm font-medium">
          <Link to="/servers" className="inline-flex min-h-11 items-center text-sky-600 dark:text-sky-400">Servers</Link>
          <Link to="/about" className="inline-flex min-h-11 items-center text-sky-600 dark:text-sky-400">About and changelog</Link>
        </div>
      </Section>
    </div>
  );
}
