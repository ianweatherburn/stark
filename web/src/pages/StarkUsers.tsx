import { useState, type FormEvent } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, type StarkUser } from "../lib/api";
import { useMe } from "../lib/hooks";
import { Button, ErrorText, Field, Toggle } from "../components/Form";
import { KindMark } from "../components/ServerBits";

/// Settings > Stark users (admins): who may sign in, who is an admin, and which admin-only
/// functions are open to everyone.
export function StarkUsersSettings() {
  const queryClient = useQueryClient();
  const me = useMe().data;
  const data = useQuery({ queryKey: ["starkUsers"], queryFn: api.starkUsers });
  const [filter, setFilter] = useState("");
  const [showAll, setShowAll] = useState(false);
  const access = useMutation({
    mutationFn: (change: { user: StarkUser; allowed: boolean; admin: boolean }) => api.setStarkUser(change.user.personID, change.allowed, change.admin),
    onSuccess: (result) => queryClient.setQueryData(["starkUsers"], result),
  });
  const permissions = useMutation({
    mutationFn: (change: Record<string, boolean>) => api.setPermissions(change),
    onSuccess: (result) => {
      queryClient.setQueryData(["starkUsers"], result);
      queryClient.invalidateQueries({ queryKey: ["me"] });
    },
  });

  const users = data.data?.users ?? [];
  const others = users.filter((user) => !user.isOwner);
  const text = filter.trim().toLowerCase();
  const shown = others.filter((user) => {
    if (text) return user.name.toLowerCase().includes(text) || user.accounts.some((account) => account.name?.toLowerCase().includes(text));
    return showAll || user.allowed;
  });
  const allowedCount = others.filter((user) => user.allowed).length;

  return (
    <div className="space-y-5">
      <div className="space-y-2">
        <h3 className="text-sm font-semibold">Who can use Stark</h3>
        <p className="text-sm text-slate-600 dark:text-slate-400">
          Everyone with an account on your servers is listed. Nobody else can sign in until you allow them. They sign in with their own Plex or Silo account, see only the
          servers their account reaches, and see only their own Now Playing, History, Users and Events. Ratings and the heart use their own account. Admins see and do
          everything, and can make others admins. On a device on your home network, people pick their profile instead of signing in; admins need their PIN there.
        </p>
        {data.data && !data.data.ownerHasPin && allowedCount > 0 && me?.owner && (
          <p className="text-sm text-amber-700 dark:text-amber-300">Set your PIN under Account below, so you can pick your own profile on home-network devices.</p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <input
            type="search"
            value={filter}
            onChange={(event) => setFilter(event.target.value)}
            placeholder="Find a person"
            aria-label="Find a person"
            className="min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base dark:border-slate-700 dark:bg-slate-950"
          />
          <Toggle label="Show everyone" checked={showAll} onChange={setShowAll} />
        </div>
        <ErrorText error={data.error ?? access.error} />
        {data.data && shown.length === 0 && (
          <p className="text-sm text-slate-500">{text ? "Nobody matches." : "Nobody else can use Stark yet. Turn on Show everyone to allow someone."}</p>
        )}
        <ul className="divide-y divide-slate-200 dark:divide-slate-800">
          {shown.map((user) => (
            <li key={user.personID} className="flex flex-col gap-1 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-4">
              <div className="min-w-0">
                <p className="font-medium">{user.name}</p>
                <p className="flex flex-wrap gap-x-3 gap-y-1 text-xs text-slate-500">
                  {user.accounts.map((account) => (
                    <span key={`${account.serverID}-${account.name}`} className="inline-flex items-center gap-1">
                      <KindMark kind={account.kind} className="size-3.5!" />
                      {account.name ?? "?"} on {account.serverName}
                    </span>
                  ))}
                </p>
              </div>
              <div className="flex shrink-0 gap-4">
                <Toggle
                  label="Allowed"
                  checked={user.allowed}
                  disabled={access.isPending || me?.personId === user.personID}
                  onChange={(allowed) => access.mutate({ user, allowed, admin: allowed && user.admin })}
                />
                <Toggle
                  label="Admin"
                  checked={user.admin}
                  disabled={access.isPending || !user.allowed || me?.personId === user.personID}
                  onChange={(admin) => access.mutate({ user, allowed: true, admin })}
                />
              </div>
            </li>
          ))}
        </ul>
      </div>

      <div className="space-y-2">
        <h3 className="text-sm font-semibold">Admin-only functions</h3>
        <p className="text-sm text-slate-600 dark:text-slate-400">
          Each of these is for admins only until you turn on Open to everyone. Everything people see stays limited to the servers their own account reaches. Stark's own
          settings (servers, alerts, Apprise, webhooks and Stark users) and Manage users stay admin-only.
        </p>
        <ErrorText error={permissions.error} />
        {[
          { see: true, title: "What people can see" },
          { see: false, title: "What people can do" },
        ].map((group) => (
        <div key={group.title}>
        <h4 className="mt-4 text-xs font-semibold uppercase tracking-wide text-slate-500">{group.title}</h4>
        <div className="divide-y divide-slate-200 dark:divide-slate-800">
          {(data.data?.permissions ?? []).filter((permission) => permission.see === group.see).map((permission) => (
            <div key={permission.id} className="flex flex-col gap-1 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-4">
              <div className="min-w-0">
                <p className="font-medium">{permission.label}</p>
                <p className="text-sm text-slate-600 dark:text-slate-400">{permission.help}</p>
              </div>
              <Toggle
                label="Open to everyone"
                checked={permission.everyone}
                disabled={permissions.isPending}
                onChange={(everyone) => permissions.mutate({ [permission.id]: everyone })}
              />
            </div>
          ))}
        </div>
        </div>
        ))}
      </div>
    </div>
  );
}

/// Your PIN for picking your profile on a home-network device. The owner confirms with the password.
export function PinForm() {
  const queryClient = useQueryClient();
  const me = useMe().data;
  const [pin, setPin] = useState("");
  const [password, setPassword] = useState("");
  const [saved, setSaved] = useState<string | null>(null);
  const save = useMutation({
    mutationFn: (value: string) => api.setPin(value, me?.owner ? password : undefined),
    onSuccess: (result, value) => {
      queryClient.setQueryData(["me"], result);
      setPin("");
      setPassword("");
      setSaved(value ? "PIN saved." : "PIN removed.");
    },
  });

  function submit(event: FormEvent) {
    event.preventDefault();
    setSaved(null);
    save.mutate(pin);
  }

  return (
    <form onSubmit={submit} className="space-y-3">
      <h3 className="text-sm font-semibold">Profile PIN</h3>
      <p className="text-sm text-slate-600 dark:text-slate-400">
        {me?.admin
          ? "On a device on your home network, people pick their profile instead of signing in. Admin profiles need this PIN."
          : "Optional. On a device on your home network, your profile asks for this PIN when someone picks it."}{" "}
        {me?.hasPin ? "You have a PIN." : "You have no PIN yet."}
      </p>
      <Field
        label={me?.hasPin ? "New PIN (4 to 8 digits)" : "PIN (4 to 8 digits)"} type="password" inputMode="numeric" pattern="[0-9]*" autoComplete="off" maxLength={8}
        value={pin} onChange={(event) => setPin(event.target.value.replace(/\D/g, ""))}
      />
      {me?.owner && (
        <Field label="Your password" type="password" value={password} onChange={(event) => setPassword(event.target.value)} autoComplete="current-password" required />
      )}
      <ErrorText error={save.error} />
      {saved && <p className="text-sm text-emerald-700 dark:text-emerald-300">{saved}</p>}
      <div className="flex flex-wrap gap-2">
        <Button type="submit" disabled={save.isPending || pin.length < 4}>{save.isPending ? "Saving…" : "Save PIN"}</Button>
        {me?.hasPin && (
          <Button type="button" variant="secondary" disabled={save.isPending || (me.owner && !password)} onClick={() => save.mutate("")}>
            Remove PIN
          </Button>
        )}
      </div>
    </form>
  );
}

/// A managed (Plex Home) user's own Plex profile, so ratings and the heart act as them. Shown only
/// while Stark has no Plex token for the signed-in person.
export function PlexProfileForm() {
  const queryClient = useQueryClient();
  const me = useMe().data;
  const [pin, setPin] = useState("");
  const connect = useMutation({
    mutationFn: () => api.connectPlexHome(pin || undefined),
    onSuccess: (result) => {
      queryClient.setQueryData(["me"], result);
      setPin("");
    },
  });
  if (!me?.plexPending) return null;

  function submit(event: FormEvent) {
    event.preventDefault();
    connect.mutate();
  }

  return (
    <form onSubmit={submit} className="space-y-3">
      <h3 className="text-sm font-semibold">Plex profile</h3>
      <p className="text-sm text-slate-600 dark:text-slate-400">
        Ratings and the heart use your own Plex account. If you're on the owner's Plex Home, connect your profile here, with its Plex PIN if it has one. Otherwise, sign out and
        sign in with Plex once.
      </p>
      <Field
        label="Plex PIN (if your profile has one)" type="password" inputMode="numeric" pattern="[0-9]*" autoComplete="off" maxLength={8}
        value={pin} onChange={(event) => setPin(event.target.value.replace(/\D/g, ""))}
      />
      <ErrorText error={connect.error} />
      <Button type="submit" disabled={connect.isPending}>{connect.isPending ? "Connecting…" : "Connect Plex profile"}</Button>
    </form>
  );
}
