import { useEffect, useRef, useState, type FormEvent } from "react";
import { Navigate, useLocation, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, type ProviderLoginResult } from "../lib/api";
import { KindMark } from "../components/ServerBits";
import { AuthShell } from "../components/AuthShell";
import { Button, ErrorText, Field } from "../components/Form";

export function LoginPage() {
  const status = useQuery({ queryKey: ["setupStatus"], queryFn: api.setupStatus });
  // Devices on a local network (STARK_LOCAL_NETWORKS) are already signed in, so skip this page.
  const me = useQuery({ queryKey: ["me"], queryFn: api.me, enabled: status.data?.needsSetup === false, staleTime: 0 });
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const location = useLocation();
  const from = (location.state as { from?: string } | null)?.from ?? "/";
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");

  const finish = (result: { signedIn: boolean; username?: string }) => {
    queryClient.setQueryData(["me"], result);
    navigate(from.startsWith("/") && !from.startsWith("//") ? from : "/", { replace: true });
  };
  const login = useMutation({
    mutationFn: () => api.login(username.trim(), password),
    onSuccess: finish,
  });

  if (status.data?.needsSetup) return <Navigate to="/setup" replace />;
  if (me.data?.signedIn) return <Navigate to={from.startsWith("/") && !from.startsWith("//") ? from : "/"} replace />;

  function submit(event: FormEvent) {
    event.preventDefault();
    login.mutate();
  }

  return (
    <AuthShell title="Sign in to Stark">
      <form onSubmit={submit} className="space-y-4">
        <Field label="Username" value={username} onChange={(event) => setUsername(event.target.value)} autoComplete="username" autoCapitalize="none" required />
        <Field label="Password" type="password" value={password} onChange={(event) => setPassword(event.target.value)} autoComplete="current-password" required />
        <ErrorText error={login.error} />
        <Button type="submit" disabled={login.isPending} className="w-full">
          {login.isPending ? "Signing in…" : "Sign in"}
        </Button>
      </form>
      {status.data?.needsSetup === false && <ProviderSignIn onSignedIn={finish} />}
      {status.data && <p className="mt-4 text-center text-xs text-slate-500">Stark {status.data.version}</p>}
    </AuthShell>
  );
}

type Waiting =
  | { kind: "plex"; id: string; authUrl: string }
  | { kind: "silo"; id: string; name: string; userCode: string; url: string; interval: number };

/// Sign in with the Plex account or Silo account already linked to Stark.
function ProviderSignIn({ onSignedIn }: { onSignedIn: (result: { signedIn: boolean; username?: string }) => void }) {
  const providers = useQuery({ queryKey: ["signInProviders"], queryFn: api.signInProviders, staleTime: 60_000 });
  const [waiting, setWaiting] = useState<Waiting | null>(null);
  const [error, setError] = useState<unknown>(null);
  const [starting, setStarting] = useState<string | null>(null);
  const done = useRef(onSignedIn);
  done.current = onSignedIn;

  // Ask Stark every couple of seconds whether the sign-in was approved, until it is or fails.
  useEffect(() => {
    if (!waiting) return;
    let stopped = false;
    let timer: number | undefined;
    const delay = waiting.kind === "plex" ? 2000 : Math.max(waiting.interval, 2) * 1000;
    const tick = async () => {
      try {
        const result: ProviderLoginResult = waiting.kind === "plex" ? await api.pollPlexLogin(waiting.id) : await api.pollSiloLogin(waiting.id);
        if (stopped) return;
        if ("signedIn" in result) {
          setWaiting(null);
          done.current(result);
          return;
        }
        timer = window.setTimeout(tick, delay);
      } catch (problem) {
        if (stopped) return;
        setWaiting(null);
        setError(problem);
      }
    };
    timer = window.setTimeout(tick, delay);
    return () => {
      stopped = true;
      window.clearTimeout(timer);
    };
  }, [waiting]);

  const plex = async () => {
    setError(null);
    // Open the tab now, while the click still counts, so the browser doesn't block it.
    const tab = window.open("about:blank", "_blank");
    setStarting("plex");
    try {
      const started = await api.startPlexLogin();
      if (tab) tab.location.href = started.authUrl;
      setWaiting({ kind: "plex", id: started.id, authUrl: started.authUrl });
    } catch (problem) {
      tab?.close();
      setError(problem);
    } finally {
      setStarting(null);
    }
  };

  const silo = async (server: { id: string; name: string }) => {
    setError(null);
    setStarting(server.id);
    try {
      const started = await api.startSiloLogin(server.id);
      setWaiting({
        kind: "silo", id: started.id, name: server.name, userCode: started.userCode,
        url: started.verificationUrlComplete ?? started.verificationUrl, interval: started.intervalSeconds,
      });
    } catch (problem) {
      setError(problem);
    } finally {
      setStarting(null);
    }
  };

  const cancel = () => {
    if (waiting?.kind === "silo") api.cancelSiloLogin(waiting.id).catch(() => undefined);
    setWaiting(null);
  };

  const list = providers.data;
  if (!list || (!list.plex && list.silo.length === 0)) return null;
  const code = waiting?.kind === "silo" ? waiting.userCode.replace(/\D/g, "").replace(/^(\d{4})(\d{4})$/, "$1 $2") : "";

  return (
    <div className="mt-5 space-y-3 border-t border-slate-200 pt-5 dark:border-slate-800">
      <p className="text-center text-xs font-medium uppercase tracking-wide text-slate-500">Or sign in with</p>
      {waiting ? (
        <div className="space-y-3 text-sm" role="status">
          {waiting.kind === "plex" ? (
            <p>
              Approve Stark in the Plex tab that opened. Use the Plex account you added your Plex server with.{" "}
              <a href={waiting.authUrl} target="_blank" rel="noreferrer noopener" className="font-medium text-sky-600 underline dark:text-sky-400">Open Plex again</a>
            </p>
          ) : (
            <>
              <p>In Silo on {waiting.name}, approve this code with the account that owns Stark's API key:</p>
              <p className="text-center font-mono text-2xl font-semibold tracking-widest">{code}</p>
              <a href={waiting.url} target="_blank" rel="noreferrer noopener" className="block text-center font-medium text-sky-600 underline dark:text-sky-400">Open Silo to approve</a>
            </>
          )}
          <p className="text-xs text-slate-500">Waiting for approval…</p>
          <Button variant="secondary" onClick={cancel} className="w-full">Cancel</Button>
        </div>
      ) : (
        <div className="flex flex-col gap-2">
          {list.plex && (
            <Button variant="secondary" onClick={plex} disabled={starting !== null} className="w-full">
              <KindMark kind="plex" className="size-5" /> {starting === "plex" ? "Opening Plex…" : "Sign in with Plex"}
            </Button>
          )}
          {list.silo.map((server) => (
            <Button key={server.id} variant="secondary" onClick={() => silo(server)} disabled={starting !== null} className="w-full">
              <KindMark kind="silo" className="size-5" /> {starting === server.id ? "Asking Silo…" : list.silo.length > 1 ? `Sign in with Silo (${server.name})` : "Sign in with Silo"}
            </Button>
          ))}
        </div>
      )}
      <ErrorText error={error} />
    </div>
  );
}
