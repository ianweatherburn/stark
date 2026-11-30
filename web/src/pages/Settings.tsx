import { useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Button, Card, ErrorText, Field, PageTitle } from "../components/Form";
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

  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <PageTitle>Settings</PageTitle>
      <Card>
        <h2 className="text-base font-semibold">Account</h2>
        {me.data?.localNetwork ? (
          <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
            This device is on your local network, so it uses Stark as <strong>{me.data.username ?? "the owner"}</strong> without
            signing in. Devices elsewhere still sign in. Change the networks with <code>STARK_LOCAL_NETWORKS</code>.
          </p>
        ) : (
          <>
            <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
              Signed in as <strong>{me.data?.username ?? "…"}</strong> (owner).
            </p>
            <Button variant="secondary" onClick={signOut} className="mt-3">
              Sign out
            </Button>
          </>
        )}
        {me.data?.address ? (
          <p className="mt-3 text-xs text-slate-500 dark:text-slate-400">
            Stark sees this device as <code>{me.data.address}</code>.
          </p>
        ) : null}
      </Card>
      <Card>
        <h2 className="text-base font-semibold">Alerts and notifications</h2>
        <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">Choose which alerts go to Apprise and the Events page, and set up the Plex webhook.</p>
        <Link to="/alerts" className="mt-3 inline-flex min-h-11 items-center rounded-lg border border-slate-300 px-4 text-sm font-semibold hover:bg-slate-50 dark:border-slate-700 dark:hover:bg-slate-800">
          Alerts settings
        </Link>
      </Card>
      <Card>
        <h2 className="text-base font-semibold">Appearance</h2>
        <p className="mt-1 mb-3 text-sm text-slate-600 dark:text-slate-400">Auto follows your device's light or dark setting. Saved for this browser.</p>
        <ThemePicker />
      </Card>
      <Card>
        <h2 className="mb-3 text-base font-semibold">Change password</h2>
        <form onSubmit={submit} className="space-y-4">
          <Field label="Current password" type="password" value={current} onChange={(event) => setCurrent(event.target.value)} autoComplete="current-password" required />
          <Field label="New password" type="password" value={next} onChange={(event) => setNext(event.target.value)} autoComplete="new-password" minLength={12} required hint="At least 12 characters." />
          <Field label="Confirm new password" type="password" value={confirm} onChange={(event) => setConfirm(event.target.value)} autoComplete="new-password" required />
          <ErrorText error={localError ?? change.error} />
          {done && <p className="text-sm text-emerald-700 dark:text-emerald-300">Password changed. Other signed-in browsers were signed out.</p>}
          <Button type="submit" disabled={change.isPending}>
            {change.isPending ? "Saving…" : "Change password"}
          </Button>
        </form>
      </Card>
      <Card className="lg:hidden">
        <h2 className="text-base font-semibold">Stark</h2>
        <div className="mt-2 flex flex-wrap gap-4 text-sm font-medium">
          <Link to="/about" className="inline-flex min-h-11 items-center text-sky-600 dark:text-sky-400">About</Link>
          <Link to="/changelog" className="inline-flex min-h-11 items-center text-sky-600 dark:text-sky-400">Changelog</Link>
        </div>
      </Card>
    </div>
  );
}
