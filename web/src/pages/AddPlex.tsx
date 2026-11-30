import { KindMark } from "../components/ServerBits";
import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, ExternalLink } from "lucide-react";
import { api, ApiError } from "../lib/api";
import { setActiveServer } from "../lib/hooks";
import { scopeLabel } from "../lib/labels";
import { Button, Card, ErrorText, Field, PageTitle } from "../components/Form";

type Method = "redirect" | "link" | "password";

const methods: { id: Method; label: string; help: string }[] = [
  { id: "redirect", label: "Sign in with Plex", help: "Opens Plex's own sign-in page in a new tab. Best on this device." },
  { id: "link", label: "Link code", help: "Shows a 4-character code to enter at plex.tv/link on any device already signed in to Plex." },
  { id: "password", label: "Plex password", help: "Type your Plex account details here. Stark passes them to plex.tv once and never stores them." },
];

/// Polls a Plex PIN until it is approved or expires, then hands back the sign-in id.
function usePinPolling(pinId: number | null, onApproved: (signInId: string) => void) {
  const [expired, setExpired] = useState(false);
  const approved = useRef(onApproved);
  approved.current = onApproved;

  const status = useQuery({
    queryKey: ["plexPin", pinId],
    queryFn: () => api.plexPinStatus(pinId!),
    enabled: pinId !== null && !expired,
    refetchInterval: 2000,
    refetchIntervalInBackground: true,
    gcTime: 0,
  });

  useEffect(() => {
    if (status.data?.status === "approved" && status.data.signInId) approved.current(status.data.signInId);
    if (status.data?.status === "expired") setExpired(true);
  }, [status.data]);

  useEffect(() => setExpired(false), [pinId]);
  return { expired, error: status.error };
}

function PinSignIn({ mode, onSignedIn }: { mode: "redirect" | "link"; onSignedIn: (signInId: string) => void }) {
  const [pin, setPin] = useState<{ pinId: number; code: string; authUrl?: string } | null>(null);
  const [error, setError] = useState<unknown>(null);
  const polling = usePinPolling(pin?.pinId ?? null, onSignedIn);

  async function start() {
    setError(null);
    // Open the tab synchronously inside the click so browsers don't block it as a pop-up.
    const tab = mode === "redirect" ? window.open("about:blank", "_blank") : null;
    try {
      const created = await api.startPlexPin(mode);
      setPin(created);
      if (tab && created.authUrl) tab.location.href = created.authUrl;
    } catch (failure) {
      tab?.close();
      setError(failure);
    }
  }

  if (!pin || polling.expired) {
    return (
      <div className="space-y-3">
        {polling.expired && <p className="text-sm text-amber-700 dark:text-amber-300">That code expired. Start again.</p>}
        <ErrorText error={error} />
        <Button onClick={start}>{mode === "redirect" ? "Open Plex sign-in" : "Get a link code"}</Button>
      </div>
    );
  }

  return (
    <div className="space-y-3">
      {mode === "link" ? (
        <>
          <p className="text-sm">
            On a device signed in to Plex, go to{" "}
            <a href="https://plex.tv/link" target="_blank" rel="noreferrer" className="font-medium text-sky-600 underline dark:text-sky-400">
              plex.tv/link
            </a>{" "}
            and enter:
          </p>
          <p className="font-mono text-4xl font-bold tracking-[0.3em]" aria-live="polite">
            {pin.code}
          </p>
        </>
      ) : (
        <p className="text-sm">
          Approve Stark in the Plex tab, then come back here.{" "}
          {pin.authUrl && (
            <a href={pin.authUrl} target="_blank" rel="noreferrer" className="inline-flex items-center gap-1 font-medium text-sky-600 underline dark:text-sky-400">
              Reopen it <ExternalLink className="size-3.5" aria-hidden="true" />
            </a>
          )}
        </p>
      )}
      <p className="text-sm text-slate-500" aria-live="polite">
        Waiting for Plex to confirm…
      </p>
      <ErrorText error={polling.error} />
    </div>
  );
}

function PasswordSignIn({ onSignedIn }: { onSignedIn: (signInId: string) => void }) {
  const [login, setLogin] = useState("");
  const [password, setPassword] = useState("");
  const [code, setCode] = useState("");
  const signIn = useMutation({
    mutationFn: () => api.plexPasswordSignIn(login.trim(), password, code.trim() || undefined),
    onSuccess: (result) => onSignedIn(result.signInId),
  });

  function submit(event: FormEvent) {
    event.preventDefault();
    signIn.mutate();
  }

  return (
    <form onSubmit={submit} className="space-y-4">
      <Field label="Plex email or username" value={login} onChange={(event) => setLogin(event.target.value)} autoComplete="username" autoCapitalize="none" required />
      <Field label="Plex password" type="password" value={password} onChange={(event) => setPassword(event.target.value)} autoComplete="current-password" required />
      <Field
        label="Two-factor code (if you use one)"
        value={code}
        onChange={(event) => setCode(event.target.value)}
        inputMode="numeric"
        autoComplete="one-time-code"
        pattern="[0-9]{6}"
        maxLength={6}
      />
      <ErrorText error={signIn.error} />
      <Button type="submit" disabled={signIn.isPending}>
        {signIn.isPending ? "Signing in…" : "Sign in to Plex"}
      </Button>
    </form>
  );
}

function ChooseServer({ signInId, onRestart }: { signInId: string; onRestart: () => void }) {
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const choices = useQuery({ queryKey: ["plexServers", signInId], queryFn: () => api.plexServers(signInId), gcTime: 0 });
  const [address, setAddress] = useState("");
  const [friendlyName, setFriendlyName] = useState("");
  const add = useMutation({
    mutationFn: (clientIdentifier: string) =>
      api.addPlexServer(signInId, clientIdentifier, address.trim() || undefined, friendlyName.trim() || undefined),
    onSuccess: async (result) => {
      setActiveServer(result.server.id);
      await queryClient.invalidateQueries({ queryKey: ["servers"] });
      navigate("/servers");
    },
  });

  if (choices.isPending) return <p className="text-sm text-slate-500">Finding servers on your Plex account…</p>;
  if (choices.isError) {
    const expired = choices.error instanceof ApiError && choices.error.status === 410;
    return (
      <div className="space-y-3">
        <ErrorText error={choices.error} />
        {expired && <Button onClick={onRestart}>Sign in again</Button>}
      </div>
    );
  }

  const { account, servers } = choices.data;
  return (
    <div className="space-y-4">
      <p className="text-sm">
        Signed in as <strong>{account.name}</strong>.
      </p>
      {!account.hasPlexPass && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200">
          This account doesn't have Plex Pass. Stark can still show what's playing, history and logs, but stopping streams, messaging viewers, and
          CPU and bandwidth statistics need Plex Pass. Stark marks each one on the server card.
        </p>
      )}
      {servers.length === 0 && <p className="text-sm text-slate-600 dark:text-slate-400">No Plex servers were found on this account.</p>}
      {servers.length > 0 && (
        <Field
          label="Server address on your network (optional)"
          value={address}
          onChange={(event) => setAddress(event.target.value)}
          placeholder="192.168.1.50:32400"
          autoCapitalize="none"
          spellCheck={false}
          inputMode="url"
          hint="Fill this in if Stark would otherwise end up on Plex's relay, which is common when Plex runs in Docker. Enter the IP address or host name Stark can reach Plex at, and the port (32400 by default). Stark checks it before adding the server."
        />
      )}
      {servers.length > 0 && (
        <Field
          label="Friendly name (optional)"
          value={friendlyName}
          onChange={(event) => setFriendlyName(event.target.value)}
          maxLength={60}
          hint="Shown everywhere in Stark instead of the server's own name. Leave it empty to use the name Plex reports. You can change it later with Rename."
        />
      )}
      <ul className="space-y-3">
        {servers.map((server) => {
          const disabled = !server.owned || server.alreadyAdded || add.isPending;
          const reason = server.alreadyAdded
            ? "Already added."
            : !server.owned
              ? "Shared with you. Stark needs a server you own, because monitoring needs the server owner's access."
              : null;
          return (
            <li key={server.clientIdentifier} className="rounded-lg border border-slate-200 p-3 dark:border-slate-800">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="min-w-0">
                  <p className="font-semibold">{server.name}</p>
                  <p className="text-xs text-slate-500">
                    {server.version ? `Plex ${server.version} · ` : ""}
                    {server.connections.map((connection) => scopeLabel[connection.scope]).filter((value, index, all) => all.indexOf(value) === index).join(", ") ||
                      "No addresses published"}
                  </p>
                  {reason && <p className="mt-1 text-xs text-slate-500">{reason}</p>}
                </div>
                <Button onClick={() => add.mutate(server.clientIdentifier)} disabled={disabled}>
                  {add.isPending && add.variables === server.clientIdentifier ? "Connecting…" : "Add"}
                </Button>
              </div>
            </li>
          );
        })}
      </ul>
      <ErrorText error={add.error} />
      <p className="text-xs text-slate-500">
        Stark tries the address you entered first, then your server's local and remote addresses, and uses Plex's relay only if nothing else
        answers. Its card shows which one it picked, and you can change the address there later.
      </p>
    </div>
  );
}

export function AddPlexPage() {
  const [method, setMethod] = useState<Method>("redirect");
  const [signInId, setSignInId] = useState<string | null>(null);

  return (
    <div className="mx-auto max-w-2xl">
      <Link to="/servers" className="mb-3 inline-flex min-h-11 items-center gap-1 text-sm text-slate-600 dark:text-slate-400">
        <ArrowLeft className="size-4" aria-hidden="true" /> Servers
      </Link>
      <PageTitle><span className="inline-flex items-center gap-3"><KindMark kind="plex" className="size-8" /> Add a Plex server</span></PageTitle>
      <Card>
        {signInId ? (
          <ChooseServer signInId={signInId} onRestart={() => setSignInId(null)} />
        ) : (
          <div className="space-y-5">
            <p className="text-sm text-slate-600 dark:text-slate-400">
              Plex servers don't have their own passwords; every sign-in goes through your plex.tv account. Any method works: after you sign
              in, you pick your server and can enter its address on your network (for example 192.168.1.50:32400). Choose how to sign in:
            </p>
            <div role="tablist" className="grid gap-2 sm:grid-cols-3">
              {methods.map((item) => (
                <button
                  key={item.id}
                  role="tab"
                  aria-selected={method === item.id}
                  onClick={() => setMethod(item.id)}
                  className={`min-h-11 rounded-lg border px-3 py-2 text-sm font-medium ${
                    method === item.id
                      ? "border-amber-400 bg-amber-50 text-slate-950 dark:bg-amber-400/10 dark:text-amber-100"
                      : "border-slate-200 text-slate-600 dark:border-slate-800 dark:text-slate-400"
                  }`}
                >
                  {item.label}
                </button>
              ))}
            </div>
            <p className="text-sm text-slate-600 dark:text-slate-400">{methods.find((item) => item.id === method)?.help}</p>
            {method === "password" ? (
              <PasswordSignIn onSignedIn={setSignInId} />
            ) : (
              <PinSignIn key={method} mode={method} onSignedIn={setSignInId} />
            )}
          </div>
        )}
      </Card>
    </div>
  );
}
