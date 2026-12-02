import { useEffect, useRef, useState, type FormEvent } from "react";
import { Navigate, useLocation, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, type Me, type ProfileChoice, type ProviderLoginResult } from "../lib/api";
import { ShieldCheck } from "lucide-react";
import { KindMark } from "../components/ServerBits";
import { PersonAvatar } from "../components/PersonAvatar";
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
  const [anotherWay, setAnotherWay] = useState(false);

  const finish = (result: Me) => {
    queryClient.clear();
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

  if (me.data?.pickProfile && !anotherWay) {
    return (
      <AuthShell title="Who's using Stark?">
        <ProfilePicker onSignedIn={finish} />
        <button type="button" onClick={() => setAnotherWay(true)} className="mt-5 block min-h-11 w-full text-center text-sm font-medium text-sky-600 dark:text-sky-400">
          Sign in another way
        </button>
        {status.data && <p className="mt-4 text-center text-xs text-slate-500">Stark {status.data.version}</p>}
      </AuthShell>
    );
  }

  return (
    <AuthShell title="Sign in to Stark">
      <p className="mb-4 text-sm text-slate-600 dark:text-slate-400">The owner signs in with a username and password. Everyone else signs in with Plex or Silo below.</p>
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

/// Picks whose Stark this is on a local device. Admins, and anyone who set a PIN, enter it.
function ProfilePicker({ onSignedIn }: { onSignedIn: (result: Me) => void }) {
  const profiles = useQuery({ queryKey: ["profiles"], queryFn: api.profiles });
  const [chosen, setChosen] = useState<ProfileChoice | null>(null);
  const [pin, setPin] = useState("");
  const pick = useMutation({
    mutationFn: (choice: { profile: ProfileChoice; pin?: string }) => api.pickProfile(choice.profile.personId, choice.pin),
    onSuccess: onSignedIn,
    onError: () => setPin(""),
  });

  function choose(profile: ProfileChoice) {
    pick.reset();
    setPin("");
    if (profile.needsPin) setChosen(profile);
    else pick.mutate({ profile });
  }

  if (chosen) {
    return (
      <form
        className="space-y-4"
        onSubmit={(event) => {
          event.preventDefault();
          pick.mutate({ profile: chosen, pin });
        }}
      >
        <p className="text-sm">
          Enter the PIN for <span className="font-semibold">{chosen.name}</span>.
        </p>
        <Field
          label="PIN" type="password" inputMode="numeric" pattern="[0-9]*" autoComplete="off" maxLength={8}
          value={pin} onChange={(event) => setPin(event.target.value.replace(/\D/g, ""))} autoFocus required
        />
        <ErrorText error={pick.error} />
        <div className="flex gap-2">
          <Button type="button" variant="secondary" onClick={() => setChosen(null)} className="flex-1">Back</Button>
          <Button type="submit" disabled={pick.isPending || pin.length < 4} className="flex-1">{pick.isPending ? "Checking…" : "Continue"}</Button>
        </div>
      </form>
    );
  }

  return (
    <div className="space-y-3">
      <p className="text-sm text-slate-600 dark:text-slate-400">This device is on your home network, so pick your profile. Admin profiles ask for their PIN.</p>
      <ErrorText error={profiles.error ?? pick.error} />
      <ul className="grid grid-cols-2 gap-3 sm:grid-cols-3">
        {(profiles.data?.profiles ?? []).map((profile) => (
          <li key={profile.personId ?? "owner"}>
            <button
              type="button"
              onClick={() => choose(profile)}
              disabled={pick.isPending}
              className="flex min-h-24 w-full flex-col items-center justify-center gap-2 rounded-xl border border-slate-200 bg-white p-3 text-sm font-medium hover:border-sky-500 dark:border-slate-700 dark:bg-slate-900 dark:hover:border-sky-400"
            >
              <span className="relative">
              <PersonAvatar
                personId={profile.avatarPersonId ?? undefined}
                src={profile.avatarPersonId != null ? `/api/auth/profiles/${profile.avatarPersonId}/avatar` : undefined}
                hasAvatar={profile.hasAvatar}
                name={profile.name}
                size="size-12"
                text="text-lg"
              />
              {profile.admin && (
                <span
                  title="Admin"
                  className="absolute -bottom-1 -right-1 flex size-5 items-center justify-center rounded-full bg-sky-600 text-white ring-2 ring-white dark:bg-sky-500 dark:text-slate-950 dark:ring-slate-900"
                >
                  <ShieldCheck className="size-3" aria-hidden="true" />
                </span>
              )}
              </span>
              <span className="max-w-full truncate">
                {profile.name}
                {profile.admin && <span className="sr-only">, admin</span>}
              </span>
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}

/// Sign in with Plex or Silo: the owner's linked account, or anyone an admin allowed.
function ProviderSignIn({ onSignedIn }: { onSignedIn: (result: Me) => void }) {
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
              Approve Stark in the Plex tab that opened, with your own Plex account.{" "}
              <a href={waiting.authUrl} target="_blank" rel="noreferrer noopener" className="font-medium text-sky-600 underline dark:text-sky-400">Open Plex again</a>
            </p>
          ) : (
            <>
              <p>In Silo on {waiting.name}, approve this code with your own Silo account:</p>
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
