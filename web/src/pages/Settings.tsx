import { useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Button, ErrorText, Field, PageTitle, Toggle } from "../components/Form";
import { Section } from "../components/Section";
import { useServers } from "../lib/hooks";
import { streamDetailsKey, useFlag } from "../lib/preferences";
import { ThemePicker } from "../components/ThemePicker";

export function SettingsPage() {
  const me = useQuery({ queryKey: ["me"], queryFn: api.me });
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
  const serverCount = servers.data?.servers.length ?? 0;

  return (
    <div className="mx-auto max-w-2xl space-y-3">
      <PageTitle>Settings</PageTitle>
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
      </Section>
      <Section id="notifications" title="Notifications" summary="Alerts, Apprise and the Plex webhook">
        <p className="text-sm text-slate-600 dark:text-slate-400">Choose which alerts go to Apprise and to Events under Logs, and set up the Plex webhook.</p>
        <Link to="/alerts" className="inline-flex min-h-11 items-center rounded-lg border border-slate-300 px-4 text-sm font-semibold hover:bg-slate-50 dark:border-slate-700 dark:hover:bg-slate-800">
          Alerts settings
        </Link>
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
      <Section id="account" title="Account" summary={me.data?.localNetwork ? "Local network, no sign-in" : `Signed in as ${me.data?.username ?? "…"}`}>
        {me.data?.localNetwork ? (
          <p className="text-sm text-slate-600 dark:text-slate-400">
            This device is on your local network, so it uses Stark as <strong>{me.data.username ?? "the owner"}</strong> without
            signing in. Devices elsewhere still sign in. Change the networks with <code>STARK_LOCAL_NETWORKS</code>.
          </p>
        ) : (
          <div>
            <p className="text-sm text-slate-600 dark:text-slate-400">
              Signed in as <strong>{me.data?.username ?? "…"}</strong> (owner).
            </p>
            <Button variant="secondary" onClick={signOut} className="mt-3">
              Sign out
            </Button>
          </div>
        )}
        <form onSubmit={submit} className="space-y-4">
          <h3 className="text-sm font-semibold">Change password</h3>
          <Field label="Current password" type="password" value={current} onChange={(event) => setCurrent(event.target.value)} autoComplete="current-password" required />
          <Field label="New password" type="password" value={next} onChange={(event) => setNext(event.target.value)} autoComplete="new-password" minLength={12} required hint="At least 12 characters." />
          <Field label="Confirm new password" type="password" value={confirm} onChange={(event) => setConfirm(event.target.value)} autoComplete="new-password" required />
          <ErrorText error={localError ?? change.error} />
          {done && <p className="text-sm text-emerald-700 dark:text-emerald-300">Password changed. Other signed-in browsers were signed out.</p>}
          <Button type="submit" disabled={change.isPending}>
            {change.isPending ? "Saving…" : "Change password"}
          </Button>
        </form>
      </Section>
    </div>
  );
}
