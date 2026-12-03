import { Link, useLocation } from "react-router";
import { useEffect, useState, type FormEvent } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, ChevronDown, KeyRound, MapPin, Minus, Pencil, RefreshCw, Trash2 } from "lucide-react";
import { api, type ServerStatus } from "../lib/api";
import { useActivity, useCan, useServers } from "../lib/hooks";
import { capabilityLabel, healthLabel, kindLabel, requirementLabel, scopeLabel } from "../lib/labels";
import { Button, Card, ErrorText, Field, PageTitle } from "../components/Form";
import { ConnectionBadge, HealthIcon, KindMark } from "../components/ServerBits";
import { UpdateBadge } from "../components/UpdateBadge";
import { ServerManage } from "../components/ServerManage";
import { useFlag } from "../lib/preferences";

function AddButtons() {
  return (
    <div className="flex flex-wrap gap-2">
      <Link to="/servers/add/plex" className="inline-flex min-h-11 items-center gap-2 rounded-lg bg-amber-400 px-4 text-sm font-semibold text-slate-950 hover:bg-amber-300">
        <KindMark kind="plex" className="size-5" /> Add Plex
      </Link>
      <Link to="/servers/add/silo" className="inline-flex min-h-11 items-center gap-2 rounded-lg bg-sky-500 px-4 text-sm font-semibold text-slate-950 hover:bg-sky-400">
        <KindMark kind="silo" className="size-5" /> Add Silo
      </Link>
    </div>
  );
}

/// Lets the person give Stark the Plex server's address on their network, so it doesn't fall
/// back to relay (common when Plex runs in Docker and reports an address Stark can't reach).
function PlexAddressForm({ server, onDone }: { server: ServerStatus; onDone: () => void }) {
  const queryClient = useQueryClient();
  const current = server.probes.find((probe) => probe.connection.manual && probe.connection.url.startsWith("http:"))?.connection.url
    ?? server.probes.find((probe) => probe.connection.manual)?.connection.url;
  const [address, setAddress] = useState(current ?? "");
  const save = useMutation({
    mutationFn: (value: string | null) => api.setServerAddress(server.id, value),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["servers"] });
      onDone();
    },
  });

  function submit(event: FormEvent) {
    event.preventDefault();
    save.mutate(address.trim() || null);
  }

  return (
    <form onSubmit={submit} className="mt-4 space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800">
      <Field
        label="Address on your network"
        value={address}
        onChange={(event) => setAddress(event.target.value)}
        placeholder="192.168.1.50:32400"
        autoCapitalize="none"
        spellCheck={false}
        inputMode="url"
        hint="The IP address or host name Stark can reach Plex at, with the port (32400 by default). Stark checks that this server answers there before saving."
      />
      <ErrorText error={save.error} />
      <div className="flex flex-wrap gap-2">
        <Button type="submit" disabled={save.isPending}>
          {save.isPending ? "Checking…" : "Save address"}
        </Button>
        {current && (
          <Button type="button" variant="secondary" disabled={save.isPending} onClick={() => save.mutate(null)}>
            Remove address
          </Button>
        )}
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

/// Silo issues live-connection tickets only to keys with a monitoring scope, not to the
/// full-access key Stark uses for everything else, so a second, narrow key can be added.
function SiloEventsKeyForm({ server, keySet, onDone }: { server: ServerStatus; keySet: boolean; onDone: () => void }) {
  const queryClient = useQueryClient();
  const [key, setKey] = useState("");
  const save = useMutation({
    mutationFn: (value: string | null) => api.setSiloEventsKey(server.id, value),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["live", server.id] });
      onDone();
    },
  });

  function submit(event: FormEvent) {
    event.preventDefault();
    if (key.trim()) save.mutate(key.trim());
  }

  return (
    <form onSubmit={submit} className="mt-4 space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800">
      <Field
        label="Live events key"
        type="password"
        value={key}
        onChange={(event) => setKey(event.target.value)}
        autoComplete="off"
        spellCheck={false}
        hint="In Silo, open API keys, create a key with only the admin:monitor:read scope, and paste it here. Stark uses it only to open Silo's live connection, so Silo tells Stark about stream changes instead of Stark asking. Stark checks the key before saving."
      />
      <ErrorText error={save.error} />
      <div className="flex flex-wrap gap-2">
        <Button type="submit" disabled={save.isPending || !key.trim()}>
          {save.isPending ? "Checking…" : "Save key"}
        </Button>
        {keySet && (
          <Button type="button" variant="secondary" disabled={save.isPending} onClick={() => save.mutate(null)}>
            Remove key
          </Button>
        )}
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

/// Sets or clears the friendly name shown everywhere instead of the server's own name.
function RenameForm({ server, onDone }: { server: ServerStatus; onDone: () => void }) {
  const queryClient = useQueryClient();
  const hasFriendly = server.reportedName !== undefined;
  const [name, setName] = useState(hasFriendly ? server.name : "");
  const save = useMutation({
    mutationFn: (value: string | null) => api.setServerName(server.id, value),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["servers"] });
      onDone();
    },
  });

  function submit(event: FormEvent) {
    event.preventDefault();
    save.mutate(name.trim() || null);
  }

  return (
    <form onSubmit={submit} className="mt-4 space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800">
      <Field
        label="Friendly name"
        value={name}
        onChange={(event) => setName(event.target.value)}
        maxLength={60}
        placeholder={server.reportedName ?? server.name}
        hint={`Shown everywhere in Stark. Leave it empty to use the server's own name, ${server.reportedName ?? server.name}.`}
      />
      <ErrorText error={save.error} />
      <div className="flex flex-wrap gap-2">
        <Button type="submit" disabled={save.isPending}>
          {save.isPending ? "Saving…" : "Save name"}
        </Button>
        {hasFriendly && (
          <Button type="button" variant="secondary" disabled={save.isPending} onClick={() => save.mutate(null)}>
            Use the server's own name
          </Button>
        )}
        <Button type="button" variant="secondary" onClick={onDone}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

function ServerCard({ server }: { server: ServerStatus }) {
  const admin = useCan("admin");
  const canManage = useCan("server_management");
  const canSee = useCan("server_details");
  const [editingAddress, setEditingAddress] = useState(false);
  const [renaming, setRenaming] = useState(false);
  const [settingKey, setSettingKey] = useState(false);
  // Open or closed per server, remembered in this browser. A closed card stops its tabs asking.
  const [open, setOpen] = useFlag(`stark.servers.open.${server.id}`, true);
  // Opened from the header's Servers menu: open this card and bring it into view.
  const { hash } = useLocation();
  const target = hash === `#server-${encodeURIComponent(server.id)}`;
  useEffect(() => {
    if (!target) return;
    setOpen(true);
    document.getElementById(`server-${server.id}`)?.scrollIntoView({ behavior: "smooth", block: "start" });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [target, hash]);
  const queryClient = useQueryClient();
  const live = useQuery({
    queryKey: ["live", server.id],
    queryFn: () => api.liveConnection(server.id),
    enabled: server.kind === "silo" || server.kind === "plex",
    refetchInterval: 30_000,
  });
  const updates = useQuery({ queryKey: ["updates"], queryFn: api.updates, staleTime: 5 * 60_000 });
  const update = updates.data?.servers.find((entry) => entry.serverID === server.id);
  const refresh = useMutation({
    mutationFn: () => api.refreshServer(server.id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ["servers"] }),
  });
  const remove = useMutation({
    mutationFn: () => api.removeServer(server.id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ["servers"] }),
  });

  function confirmRemove() {
    // A native confirm is fine here: it blocks only this tab, and removal cannot be undone.
    if (window.confirm(`Remove ${server.name} from Stark? Its stored credential is deleted.`)) remove.mutate();
  }

  const checked = server.checkedAt ? new Date(server.checkedAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : null;

  return (
    <Card>
      <div className="flex items-start gap-3">
        <KindMark kind={server.kind} className="size-10" />
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <h2 className="truncate text-base font-semibold">{server.name}</h2>
          </div>
          <p className="text-sm text-slate-600 dark:text-slate-400">
            {kindLabel[server.kind]}
            {server.reportedName ? ` · ${server.reportedName}` : ""}
          </p>
          <p className="mt-1 flex flex-wrap items-center gap-2 text-sm">
            <span><span className="text-slate-500">Version</span> {server.version ?? "unknown"}</span>
            {updates.data?.settings.enabled ? (
              <UpdateBadge update={update} serverName={server.name} />
            ) : (
              <Link to="/settings" className="text-xs text-slate-500 underline decoration-slate-300 underline-offset-2 dark:decoration-slate-600">Update checks are off</Link>
            )}
          </p>
          <div className="mt-2 flex flex-wrap items-center gap-2 text-sm">
            <HealthIcon health={server.health} />
            <span>{healthLabel[server.health]}</span>
            <ConnectionBadge server={server} />
            {checked && <span className="text-xs text-slate-500">Checked {checked}</span>}
          </div>
        </div>
        <button
          type="button"
          onClick={() => setOpen(!open)}
          aria-expanded={open}
          aria-label={open ? `Close ${server.name}` : `Open ${server.name}`}
          title={open ? "Close" : "Open"}
          className="-mr-2 -mt-1 flex size-11 shrink-0 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500 dark:hover:bg-slate-800"
        >
          <ChevronDown className={`size-5 transition-transform ${open ? "rotate-180" : ""}`} aria-hidden="true" />
        </button>
      </div>

      {server.message && <p className="mt-3 rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200">{server.message}</p>}

      {open && (
      <>


      {server.capabilities.length > 0 && (
        <details className="mt-4">
          <summary className="cursor-pointer select-none py-1 text-xs font-semibold uppercase tracking-wide text-slate-500">
            What Stark can do here ({server.capabilities.filter((c) => c.available).length} of {server.capabilities.length})
          </summary>
          <ul className="mt-2 grid gap-x-4 gap-y-1.5 sm:grid-cols-2">
            {server.capabilities.map((capability) => (
              <li key={capability.capability} className="flex items-start gap-2 text-sm">
                {capability.available ? (
                  <Check className="mt-0.5 size-4 shrink-0 text-emerald-500" aria-label="Available" />
                ) : (
                  <Minus className="mt-0.5 size-4 shrink-0 text-slate-400" aria-label="Unavailable" />
                )}
                <span className={capability.available ? "" : "text-slate-500"}>
                  {capabilityLabel[capability.capability] ?? capability.capability}
                  {!capability.available && capability.requirement && (
                    <span
                      className={`ml-2 rounded-full px-2 py-0.5 text-xs font-medium ${
                        capability.requirement === "plexPass"
                          ? "bg-amber-100 text-amber-900 dark:bg-amber-500/20 dark:text-amber-200"
                          : "bg-slate-100 text-slate-700 dark:bg-slate-800 dark:text-slate-300"
                      }`}
                    >
                      {requirementLabel[capability.requirement]}
                    </span>
                  )}
                </span>
              </li>
            ))}
          </ul>
        </details>
      )}

      {(canManage || canSee) && <ServerManage server={server} />}

      {server.probes.length > 0 && (
        <details className="mt-4 text-sm">
          <summary className="cursor-pointer select-none py-1 font-medium text-slate-600 dark:text-slate-400">Connections tried ({server.probes.length})</summary>
          <ul className="mt-2 space-y-1.5">
            {server.probes.map((probe) => (
              <li key={probe.connection.url} className="flex flex-wrap items-baseline gap-x-2 break-all">
                <span className="font-medium">
                  {probe.connection.manual ? "Your address" : scopeLabel[probe.connection.scope]}
                </span>
                <code className="text-xs text-slate-600 dark:text-slate-400">{probe.connection.url}</code>
                <span className={probe.latencyMilliseconds !== undefined ? "text-emerald-600 dark:text-emerald-400" : "text-rose-600 dark:text-rose-400"}>
                  {probe.latencyMilliseconds !== undefined ? `${probe.latencyMilliseconds} ms` : probe.failure ?? "Failed"}
                </span>
              </li>
            ))}
          </ul>
        </details>
      )}

      {editingAddress && <PlexAddressForm server={server} onDone={() => setEditingAddress(false)} />}
      {renaming && <RenameForm server={server} onDone={() => setRenaming(false)} />}
      {live.data && (server.health === "online" || server.health === "degraded") && (
        <p className={`mt-3 text-sm ${live.data.refused ? "text-amber-800 dark:text-amber-200" : "text-slate-600 dark:text-slate-400"}`}>
          {live.data.live
            ? "Live connection open: the server tells Stark about stream changes as they happen."
            : live.data.refused
              ? server.kind === "silo"
                ? "Silo refused Stark's live connection, so Stark checks for changes by polling. Add a live events key to fix this."
                : "Plex refused Stark's live connection, so Stark checks for changes by polling."
              : "Live connection not open yet. Stark checks for changes by polling meanwhile."}
        </p>
      )}
      {settingKey && <SiloEventsKeyForm server={server} keySet={live.data?.eventsKeySet ?? false} onDone={() => setSettingKey(false)} />}

      <ErrorText error={refresh.error ?? remove.error} />

      <div className="mt-4 flex flex-wrap gap-2">
        {admin && server.kind === "plex" && !editingAddress && (
          <Button variant="secondary" onClick={() => setEditingAddress(true)}>
            <MapPin className="size-4" aria-hidden="true" /> Set address
          </Button>
        )}
        {admin && server.kind === "silo" && !settingKey && (
          <Button variant="secondary" onClick={() => setSettingKey(true)}>
            <KeyRound className="size-4" aria-hidden="true" /> {live.data?.eventsKeySet ? "Change live events key" : "Add live events key"}
          </Button>
        )}
        {admin && !renaming && (
          <Button variant="secondary" onClick={() => setRenaming(true)}>
            <Pencil className="size-4" aria-hidden="true" /> Rename
          </Button>
        )}
        <Button variant="secondary" onClick={() => refresh.mutate()} disabled={refresh.isPending}>
          <RefreshCw className={`size-4 ${refresh.isPending ? "animate-spin" : ""}`} aria-hidden="true" /> Check now
        </Button>
        {admin && (
          <Button variant="danger" onClick={confirmRemove} disabled={remove.isPending}>
            <Trash2 className="size-4" aria-hidden="true" /> Remove
          </Button>
        )}
      </div>
      </>
      )}
    </Card>
  );
}

function bandwidth(kbps: number): string {
  if (kbps >= 1000) return `${(kbps / 1000).toFixed(1)} Mbps`;
  return `${kbps} kbps`;
}

/// Plex's background transcodes (Optimize, Downloads, Sync), read every 30 seconds while this
/// page is open. Silo has none.
function Conversions({ server }: { server: ServerStatus }) {
  const canSee = useCan("server_details");
  const canManage = useCan("server_management");
  const allowed = canSee || canManage;
  const query = useQuery({
    queryKey: ["conversions", server.id],
    queryFn: () => api.conversions(server.id),
    enabled: allowed && server.kind === "plex" && server.health !== "offline",
    refetchInterval: 30_000,
  });
  if (server.kind !== "plex") return <span className="text-xs text-slate-500" title="Silo has no background conversions"><Short full="Not available" short="N/A" /></span>;
  if (!query.data || query.data.problem) return <span title={query.data?.problem}>–</span>;
  return <span title={query.data.items.map((item) => (item.progress !== undefined ? `${Math.round(item.progress)}%` : "")).filter(Boolean).join(", ")}>{query.data.count}</span>;
}

/// What each server is doing now, from the Now Playing data Stark already has. Asks no server.
/// A column heading that shortens on phones so the overview fits without scrolling.
function Short({ full, short }: { full: string; short: string }) {
  return (
    <>
      <span className="hidden sm:inline">{full}</span>
      <abbr title={full} className="no-underline sm:hidden">{short}</abbr>
    </>
  );
}

function ServersOverview({ servers }: { servers: ServerStatus[] }) {
  const activity = useActivity();
  const byServer = new Map((activity.data?.servers ?? []).map((entry) => [entry.serverID, entry]));
  return (
    <Card className="mb-4">
      <h2 className="mb-3 text-xs font-semibold uppercase tracking-wide text-slate-500">Overview</h2>
      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr className="text-left text-xs text-slate-500">
              <th scope="col" className="pb-2 pr-3 font-medium">Server</th>
              <th scope="col" className="pb-2 pr-3 text-right font-medium">Streams</th>
              <th scope="col" className="pb-2 pr-3 text-right font-medium"><Short full="Transcodes" short="Transc." /></th>
              <th scope="col" className="pb-2 pr-3 text-right font-medium"><Short full="Conversions" short="Conv." /></th>
              <th scope="col" className="pb-2 text-right font-medium">Bandwidth</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100 dark:divide-slate-800">
            {servers.map((server) => {
              const sessions = byServer.get(server.id)?.sessions ?? [];
              const transcodes = sessions.filter((session) => session.decision === "transcode").length;
              const kbps = sessions.reduce((total, session) => total + (session.bitrateKbps ?? 0), 0);
              const known = byServer.has(server.id) && !byServer.get(server.id)?.problem;
              return (
                <tr key={server.id}>
                  <th scope="row" className="py-2 pr-3 text-left font-medium">
                    <span className="flex min-w-0 items-center gap-2">
                      <KindMark kind={server.kind} />
                      <span className="truncate">{server.name}</span>
                    </span>
                  </th>
                  <td className="py-2 pr-3 text-right tabular-nums">{known ? sessions.length : "–"}</td>
                  <td className="py-2 pr-3 text-right tabular-nums">{known ? transcodes : "–"}</td>
                  <td className="py-2 pr-3 text-right tabular-nums"><Conversions server={server} /></td>
                  <td className="py-2 text-right tabular-nums">{known ? bandwidth(kbps) : "–"}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </Card>
  );
}

export function ServersPage() {
  const servers = useServers();
  const admin = useCan("admin");
  const list = servers.data?.servers ?? [];

  return (
    <div className="mx-auto max-w-5xl">
      <PageTitle action={admin && list.length > 0 ? <AddButtons /> : undefined}>Servers</PageTitle>
      <ErrorText error={servers.error} />
      {servers.isPending && <p className="text-sm text-slate-500">Loading servers…</p>}
      {servers.isSuccess && list.length === 0 && (
        <Card>
          <h2 className="text-base font-semibold">Connect your first server</h2>
          <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
            Stark watches Plex and Silo servers. For Plex, sign in with your Plex account; Stark then connects to your server directly on your network
            and only uses Plex's relay as a last resort. For Silo, you'll need an admin API key so Stark can read logs and CPU statistics.
          </p>
          {admin && (
            <div className="mt-4">
              <AddButtons />
            </div>
          )}
        </Card>
      )}
      {list.length > 0 && <ServersOverview servers={list} />}
      <div className="grid items-start gap-4 xl:grid-cols-2">
        {list.map((server) => (
          <div key={server.id} id={`server-${server.id}`} className="scroll-mt-24">
            <ServerCard server={server} />
          </div>
        ))}
      </div>
    </div>
  );
}
