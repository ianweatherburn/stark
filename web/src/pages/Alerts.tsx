import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, Copy, KeyRound, Send } from "lucide-react";
import { api, type AlertSetting, type AlertSource } from "../lib/api";
import { Navigate } from "react-router";
import { Button, Card, ErrorText, Field, Toggle } from "../components/Form";
import { useFlag } from "../lib/preferences";

/// A card on its own page, or a plain group inside Settings > Notifications.
function Block({ bare, children }: { bare?: boolean; children: ReactNode }) {
  return bare ? <div className="border-t border-slate-200 pt-4 first:border-t-0 first:pt-0 dark:border-slate-800">{children}</div> : <Card>{children}</Card>;
}

const sourceInfo: Record<AlertSource, { title: string; help: string }> = {
  streams: { title: "Streams", help: "Plex and Silo. Stark sees these from Now Playing, so they need no Plex Pass." },
  health: { title: "Servers", help: "Plex and Silo. From Stark's own check of each server every minute." },
  resources: { title: "Server resources", help: "Plex (Plex Pass) and Silo. While one of these is on, Stark reads the server's CPU, memory and disks every 30 seconds on Silo and every minute on Plex, even with nobody looking." },
  plexWebhook: { title: "Plex webhooks", help: "Plex only. Needs Plex Pass and the webhook set up below." },
  maintenance: {
    title: "Scans and tasks",
    help: "Plex and Silo. Plex reports these on the live connection Stark already has open. For Silo, Stark reads its task list once a minute while one of these is on.",
  },
};

function AlertRow({ alert, appriseConfigured, onChange, saving }: {
  alert: AlertSetting;
  appriseConfigured: boolean;
  onChange: (route: { apprise: boolean; events: boolean }) => void;
  saving: boolean;
}) {
  return (
    <div className="flex flex-col gap-1 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-4">
      <div className="min-w-0">
        <p className="font-medium">{alert.label}</p>
        <p className="text-sm text-slate-600 dark:text-slate-400">{alert.help}</p>
      </div>
      <div className="flex shrink-0 gap-4">
        <Toggle
          label="Apprise"
          checked={alert.apprise}
          disabled={saving || (!appriseConfigured && !alert.apprise)}
          onChange={(apprise) => onChange({ apprise, events: alert.events })}
        />
        <Toggle label="Events" checked={alert.events} disabled={saving} onChange={(events) => onChange({ apprise: alert.apprise, events })} />
      </div>
    </div>
  );
}

function AlertChoices({ bare }: { bare?: boolean }) {
  const queryClient = useQueryClient();
  const settings = useQuery({ queryKey: ["alertSettings"], queryFn: api.alertSettings });
  const update = useMutation({
    mutationFn: (changes: Record<string, { apprise: boolean; events: boolean }>) => api.updateAlerts(changes),
    onSuccess: (data) => queryClient.setQueryData(["alertSettings"], data),
  });
  const alerts = settings.data?.alerts ?? [];
  const appriseConfigured = settings.data?.appriseConfigured ?? false;

  function setAll(source: AlertSource, route: { apprise: boolean; events: boolean }) {
    update.mutate(Object.fromEntries(alerts.filter((alert) => alert.source === source).map((alert) => [alert.kind, route])));
  }

  return (
    <Block bare={bare}>
      <h2 className="text-base font-semibold">Alerts</h2>
      <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
        Every alert is off until you turn it on. Send it to Apprise, list it under Logs, Events, or both.
        {!appriseConfigured && " Apprise isn't set up, so only Events is available."}
      </p>
      <ErrorText error={settings.error ?? update.error} />
      {(["streams", "health", "resources", "maintenance", "plexWebhook"] as AlertSource[]).map((source) => {
        const group = alerts.filter((alert) => alert.source === source);
        if (group.length === 0) return null;
        return (
          <section key={source} className="mt-5">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <h3 className="text-sm font-semibold uppercase tracking-wide text-slate-500">{sourceInfo[source].title}</h3>
              <div className="flex gap-3 text-xs">
                <button className="min-h-8 font-medium text-sky-600 dark:text-sky-400" onClick={() => setAll(source, { apprise: appriseConfigured, events: true })}>
                  All on
                </button>
                <button className="min-h-8 font-medium text-sky-600 dark:text-sky-400" onClick={() => setAll(source, { apprise: false, events: false })}>
                  All off
                </button>
              </div>
            </div>
            <p className="text-xs text-slate-500">{sourceInfo[source].help}</p>
            <div className="divide-y divide-slate-200 dark:divide-slate-800">
              {group.map((alert) => (
                <AlertRow
                  key={alert.kind}
                  alert={alert}
                  appriseConfigured={appriseConfigured}
                  saving={update.isPending}
                  onChange={(route) => update.mutate({ [alert.kind]: route })}
                />
              ))}
            </div>
          </section>
        );
      })}
    </Block>
  );
}

function AppriseSettings({ bare }: { bare?: boolean }) {
  const queryClient = useQueryClient();
  const settings = useQuery({ queryKey: ["notificationSettings"], queryFn: api.notifications });
  const [key, setKey] = useState("");
  const [tag, setTag] = useState("");
  useEffect(() => {
    if (settings.data) {
      setKey(settings.data.appriseKey);
      setTag(settings.data.appriseTag ?? "");
    }
  }, [settings.data]);
  const save = useMutation({
    mutationFn: () => api.updateNotifications(key.trim(), tag.trim() || null),
    onSuccess: (data) => queryClient.setQueryData(["notificationSettings"], data),
  });
  const test = useMutation({ mutationFn: api.testNotification });

  function submit(event: FormEvent) {
    event.preventDefault();
    test.reset();
    save.mutate();
  }

  if (settings.data && !settings.data.appriseConfigured) {
    return (
      <Block bare={bare}>
        <h2 className="text-base font-semibold">Apprise</h2>
        <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
          Apprise is optional. To send alerts to your phone or chat apps, run the Apprise API container, set{" "}
          <code className="rounded bg-slate-100 px-1 dark:bg-slate-800">STARK_APPRISE_URL</code> (for example{" "}
          <code className="rounded bg-slate-100 px-1 dark:bg-slate-800">http://apprise:8000</code>) and restart Stark. The deployment
          guide explains each step.
        </p>
      </Block>
    );
  }

  return (
    <Block bare={bare}>
      <h2 className="text-base font-semibold">Apprise</h2>
      <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
        Stark sends alerts to <span className="font-mono">{settings.data?.appriseUrl ?? "…"}</span> using the notification services saved in
        Apprise under the key below.
      </p>
      <form onSubmit={submit} className="mt-4 space-y-4">
        <Field
          label="Apprise configuration key"
          value={key}
          onChange={(event) => setKey(event.target.value)}
          autoCapitalize="none"
          spellCheck={false}
          required
          hint={<>The key you saved your services under in Apprise, the last part of <span className="font-mono">/notify/&lt;key&gt;</span>. Apprise's own default is <span className="font-mono">apprise</span>.</>}
        />
        <Field
          label="Tag (optional)"
          value={tag}
          onChange={(event) => setTag(event.target.value)}
          autoCapitalize="none"
          spellCheck={false}
          hint="Only notify the services with this Apprise tag. Leave it empty to notify all of them."
        />
        <ErrorText error={save.error ?? test.error} />
        {test.data && (
          <p className={`text-sm ${test.data.sent ? "text-emerald-700 dark:text-emerald-300" : "text-amber-800 dark:text-amber-200"}`}>{test.data.message}</p>
        )}
        <div className="flex flex-wrap gap-2">
          <Button type="submit" disabled={save.isPending}>
            {save.isPending ? "Saving…" : save.isSuccess ? <><Check className="size-4" aria-hidden="true" /> Saved</> : "Save"}
          </Button>
          <Button type="button" variant="secondary" disabled={test.isPending} onClick={() => test.mutate()}>
            <Send className="size-4" aria-hidden="true" /> {test.isPending ? "Sending…" : "Send a test"}
          </Button>
        </div>
      </form>
    </Block>
  );
}

/// Copies text. `navigator.clipboard` needs HTTPS, so plain-HTTP LAN use falls back to the
/// selected text field.
async function copyText(text: string, input: HTMLInputElement | null): Promise<boolean> {
  try {
    if (window.isSecureContext && navigator.clipboard) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // Fall through to the older method.
  }
  if (!input) return false;
  input.focus();
  input.select();
  try {
    return document.execCommand("copy");
  } catch {
    return false;
  }
}

function PlexWebhookSetup({ bare }: { bare?: boolean }) {
  const queryClient = useQueryClient();
  const settings = useQuery({ queryKey: ["plexWebhook"], queryFn: api.plexWebhook, refetchInterval: 15_000 });
  const regenerate = useMutation({
    mutationFn: api.regeneratePlexWebhook,
    onSuccess: (data) => {
      queryClient.setQueryData(["plexWebhook"], data);
      setConfirming(false);
    },
  });
  const [copied, setCopied] = useState<boolean | null>(null);
  const [confirming, setConfirming] = useState(false);
  const inputRef = useRef<HTMLInputElement>(null);
  const urlId = useId();

  const origin = settings.data?.publicOrigin ?? window.location.origin;
  const url = settings.data ? `${origin}${settings.data.path}` : "";
  const host = window.location.hostname;
  const localOnly = !settings.data?.publicOrigin && (host === "localhost" || host === "127.0.0.1" || host === "::1");
  const servers = settings.data?.servers ?? [];

  return (
    <Block bare={bare}>
      <h2 className="text-base font-semibold">Plex webhook</h2>
      <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
        Plex webhooks are a Plex Pass feature. Plex sends them from your Plex server to this address, which contains a secret. Keep it private.
      </p>
      <label htmlFor={urlId} className="mt-4 mb-1 block text-sm font-medium">Webhook URL</label>
      <div className="flex gap-2">
        <input
          id={urlId}
          ref={inputRef}
          readOnly
          value={url}
          onFocus={(event) => event.target.select()}
          className="block min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-slate-50 px-3 font-mono text-sm dark:border-slate-700 dark:bg-slate-950"
        />
        <Button
          type="button"
          variant="secondary"
          disabled={!url}
          onClick={async () => setCopied(await copyText(url, inputRef.current))}
          aria-label="Copy webhook URL"
        >
          {copied ? <Check className="size-4" aria-hidden="true" /> : <Copy className="size-4" aria-hidden="true" />}
          <span className="hidden sm:inline">{copied ? "Copied" : "Copy"}</span>
        </Button>
      </div>
      {copied === false && <p className="mt-1 text-xs text-amber-800 dark:text-amber-200">Your browser blocked copying. The address is selected; copy it yourself.</p>}
      {localOnly && (
        <p className="mt-2 rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200">
          You opened Stark at {host}, which your Plex server can't reach. Open Stark at its network address (such as http://192.168.1.50:8080) and copy the URL from there.
        </p>
      )}
      <ol className="mt-4 list-decimal space-y-1 pl-5 text-sm text-slate-700 dark:text-slate-300">
        <li>Copy the URL above.</li>
        <li>In Plex Web, signed in as the server owner, open the user menu at the top right, choose Account, then Webhooks.</li>
        <li>Choose Add Webhook, paste the URL and choose Save Changes.</li>
        <li>Play something for a moment. The server below shows when Stark received its first webhook.</li>
      </ol>

      {servers.length > 0 && (
        <dl className="mt-4 divide-y divide-slate-200 text-sm dark:divide-slate-800">
          {servers.map((server) => (
            <div key={server.id} className="flex flex-wrap justify-between gap-2 py-2">
              <dt className="font-medium">{server.name}</dt>
              <dd className="text-right text-slate-600 dark:text-slate-400">
                {!server.hasPlexPass && <span className="mr-2 rounded-full bg-amber-100 px-2 py-0.5 text-xs font-medium text-amber-900 dark:bg-amber-500/20 dark:text-amber-200">Needs Plex Pass</span>}
                {server.lastReceivedAt
                  ? `Last webhook ${new Date(server.lastReceivedAt).toLocaleString([], { dateStyle: "medium", timeStyle: "short" })} (${server.lastEvent})`
                  : "No webhook received yet"}
              </dd>
            </div>
          ))}
        </dl>
      )}

      <div className="mt-4 border-t border-slate-200 pt-4 dark:border-slate-800">
        {confirming ? (
          <div className="space-y-2">
            <p className="text-sm">The current URL stops working at once. You'll need to paste the new one into Plex.</p>
            <div className="flex flex-wrap gap-2">
              <Button variant="danger" onClick={() => regenerate.mutate()} disabled={regenerate.isPending}>
                {regenerate.isPending ? "Changing…" : "Change the secret"}
              </Button>
              <Button variant="secondary" onClick={() => setConfirming(false)}>Cancel</Button>
            </div>
          </div>
        ) : (
          <Button variant="secondary" onClick={() => setConfirming(true)}>
            <KeyRound className="size-4" aria-hidden="true" /> New secret
          </Button>
        )}
        <ErrorText error={settings.error ?? regenerate.error} />
      </div>
    </Block>
  );
}

/// Settings > Notifications: alerts, Apprise and the Plex webhook in one place.
export function NotificationSettings() {
  return (
    <div className="space-y-4">
      <AlertChoices bare />
      <AppriseSettings bare />
      <PlexWebhookSetup bare />
    </div>
  );
}

/// The old Alerts page now lives in Settings > Notifications; old links open it there.
export function AlertsPage() {
  const [, setOpen] = useFlag("stark.settings.notifications", false);
  useEffect(() => setOpen(true), []); // eslint-disable-line react-hooks/exhaustive-deps
  return <Navigate to="/settings" replace />;
}
