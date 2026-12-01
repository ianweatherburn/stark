import { useEffect, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, BookUser, ChevronRight, Copy, KeyRound, Mail, Plus, Share2, Ticket, UserPlus } from "lucide-react";
import {
  api,
  type InviteRequest,
  type ManagedLibrary,
  type ManagedUserDetail,
  type ManagedUserSummary,
  type ManageServer,
  type PlexContentFilter,
  type PlexRestrictions,
  type ServerStatus,
  type SiloRestrictions,
} from "../lib/api";
import { setActiveServer, useActiveServer, useServers } from "../lib/hooks";
import { Button, Card, ErrorText, Field, PageTitle, Toggle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { Sheet, iconButton } from "../components/Sheet";
import { Segmented } from "./WatchStats";

// Manage Users: who each server is shared with, their libraries and restrictions, and invitations.
// Reads Plex (through plex.tv) or Silo only while this page is open.

export function ManageUsersPage() {
  const servers = useServers();
  const list = (servers.data?.servers ?? []).filter((s) => s.kind === "plex" || s.kind === "silo");
  const active = useActiveServer(list);
  const [editing, setEditing] = useState<ManagedUserSummary | null>(null);
  const [inviting, setInviting] = useState(false);
  const query = useQuery({ queryKey: ["manage", active?.id], queryFn: () => api.manage(active!.id), enabled: Boolean(active), staleTime: 30_000 });

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <Link to="/users" className={`${iconButton} -ml-2`} aria-label="Back to Users">
          <ArrowLeft className="size-5" aria-hidden="true" />
        </Link>
        <div className="min-w-0 flex-1">
          <PageTitle
            action={
              active && query.data ? (
                <button onClick={() => setInviting(true)} className={`${iconButton} border border-slate-300 dark:border-slate-700`} aria-label="Invite friend" title="Invite friend">
                  <Plus className="size-5" aria-hidden="true" />
                </button>
              ) : undefined
            }
          >
            Manage users
          </PageTitle>
        </div>
      </div>
      {list.length > 1 && active && (
        <div className="-mt-3 overflow-x-auto">
          <Segmented label="Server" value={active.id} onChange={(id) => setActiveServer(id)} options={list.map((s) => ({ value: s.id, label: s.name }))} />
        </div>
      )}
      {servers.isSuccess && list.length === 0 && (
        <Card><p className="text-sm">Add a Plex or Silo server first. <Link to="/servers" className="font-medium text-sky-600 dark:text-sky-400">Servers</Link></p></Card>
      )}
      {active && (
        <p className="flex items-center gap-1.5 text-sm text-slate-600 dark:text-slate-400">
          <KindMark kind={active.kind} className="size-5!" />
          {active.kind === "plex"
            ? `Friends ${active.name} is shared with. Changes go to plex.tv with your Plex account.`
            : `Accounts on ${active.name}. Changes go to Silo with Stark's admin key.`}
        </p>
      )}
      <ErrorText error={query.error} />
      {query.isPending && active && <p className="text-sm text-slate-500">Loading users…</p>}
      {query.data && active && (
        <>
          {query.data.invites.length > 0 && <Invites server={active} data={query.data} />}
          <section aria-label="Users" className="space-y-2">
            <h2 className="text-sm font-semibold text-slate-600 dark:text-slate-400">{active.kind === "plex" ? "Friends" : "Accounts"} ({query.data.users.length})</h2>
            {query.data.users.length === 0 ? (
              <Card><p className="text-sm text-slate-500">{active.kind === "plex" ? `${active.name} isn't shared with anyone yet. Use + to invite a friend.` : "No accounts yet."}</p></Card>
            ) : (
              <ul className="divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
                {query.data.users.map((user) => (
                  <li key={user.id}>
                    <button
                      onClick={() => setEditing(user)}
                      disabled={user.owner}
                      className="flex w-full items-center gap-3 px-3 py-2.5 text-left hover:bg-slate-50 disabled:cursor-default disabled:hover:bg-transparent dark:hover:bg-slate-800/60"
                    >
                      <Avatar name={user.name} thumb={user.thumb} />
                      <span className="min-w-0 flex-1 text-sm">
                        <span className="block truncate font-semibold">
                          {user.alias ?? user.name}
                          {user.alias && <span className="ml-2 text-xs font-normal text-slate-500">{user.name}</span>}
                        </span>
                        <span className="block truncate text-xs text-slate-500">{summaryLine(user, query.data!)}</span>
                      </span>
                      <StatusBadge user={user} />
                      {!user.owner && <ChevronRight className="size-4 shrink-0 text-slate-400" aria-hidden="true" />}
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </section>
        </>
      )}
      {editing && active && query.data && <EditUser server={active} data={query.data} user={editing} onClose={() => setEditing(null)} />}
      {inviting && active && query.data && <InviteSheet server={active} data={query.data} onClose={() => setInviting(false)} />}
    </div>
  );
}

function summaryLine(user: ManagedUserSummary, data: ManageServer) {
  return [
    user.detail,
    user.libraryCount === undefined ? "All libraries" : `${user.libraryCount} of ${data.libraries.length} libraries`,
    user.restricted ? "Restricted" : undefined,
    user.home ? "Plex Home" : undefined,
    user.admin && !user.owner ? "Admin" : undefined,
  ]
    .filter(Boolean)
    .join(" · ");
}

function Avatar({ name, thumb }: { name: string; thumb?: string }) {
  const [failed, setFailed] = useState(false);
  // plex.tv avatars are public images on plex.tv; anything else shows initials.
  const safe = thumb && /^https:\/\/plex\.tv\//.test(thumb) && !failed;
  return safe ? (
    <img src={thumb} alt="" referrerPolicy="no-referrer" onError={() => setFailed(true)} className="size-10 shrink-0 rounded-full bg-slate-100 object-cover dark:bg-slate-800" />
  ) : (
    <span className="flex size-10 shrink-0 items-center justify-center rounded-full bg-slate-100 text-base font-semibold text-slate-700 dark:bg-slate-800 dark:text-slate-200" aria-hidden="true">
      {name.trim().charAt(0).toUpperCase() || "?"}
    </span>
  );
}

function StatusBadge({ user }: { user: ManagedUserSummary }) {
  const [label, tone] = user.owner
    ? ["Owner", "bg-sky-100 text-sky-800 dark:bg-sky-500/15 dark:text-sky-200"]
    : user.status === "pending"
      ? ["Invited", "bg-amber-100 text-amber-900 dark:bg-amber-500/15 dark:text-amber-200"]
      : user.status === "disabled"
        ? ["Disabled", "bg-slate-200 text-slate-700 dark:bg-slate-700 dark:text-slate-200"]
        : [null, ""];
  return label ? <span className={`shrink-0 rounded-full px-2 py-0.5 text-[11px] font-medium ${tone}`}>{label}</span> : null;
}

// MARK: Pending invitations

function Invites({ server, data }: { server: ServerStatus; data: ManageServer }) {
  const queryClient = useQueryClient();
  const [confirm, setConfirm] = useState<string | null>(null);
  const cancel = useMutation({
    mutationFn: (id: string) => api.cancelInvite(server.id, id),
    onSuccess: () => {
      setConfirm(null);
      queryClient.invalidateQueries({ queryKey: ["manage", server.id] });
    },
  });
  return (
    <section aria-label="Pending invitations" className="space-y-2">
      <h2 className="text-sm font-semibold text-slate-600 dark:text-slate-400">{server.kind === "plex" ? "Pending invitations" : "Open invite codes"} ({data.invites.length})</h2>
      <ErrorText error={cancel.error} />
      <ul className="divide-y divide-slate-100 overflow-hidden rounded-xl border border-slate-200 bg-white dark:divide-slate-800 dark:border-slate-800 dark:bg-slate-900">
        {data.invites.map((invite) => (
          <li key={invite.id} className="flex flex-wrap items-center gap-3 px-3 py-2.5">
            <span className="flex size-10 shrink-0 items-center justify-center rounded-full bg-amber-50 text-amber-700 dark:bg-amber-500/15 dark:text-amber-200" aria-hidden="true">
              {invite.code ? <Ticket className="size-5" /> : <Mail className="size-5" />}
            </span>
            <span className="min-w-0 flex-1 text-sm">
              <span className="block truncate font-semibold">{invite.code ? <code className="font-mono">{invite.code}</code> : invite.name}</span>
              <span className="block truncate text-xs text-slate-500">
                {[
                  invite.code ? invite.name : invite.detail,
                  invite.maxUses !== undefined ? `Used ${invite.uses ?? 0} of ${invite.maxUses === 0 ? "unlimited" : invite.maxUses}` : undefined,
                  invite.createdAt ? `Sent ${new Date(invite.createdAt).toLocaleDateString([], { day: "numeric", month: "short" })}` : undefined,
                ]
                  .filter(Boolean)
                  .join(" · ")}
              </span>
            </span>
            {confirm === invite.id ? (
              <span className="flex gap-2">
                <Button variant="secondary" onClick={() => setConfirm(null)}>Keep</Button>
                <Button variant="danger" onClick={() => cancel.mutate(invite.id)} disabled={cancel.isPending}>
                  {cancel.isPending ? "Cancelling…" : server.kind === "plex" ? "Cancel invitation" : "Delete code"}
                </Button>
              </span>
            ) : (
              <Button variant="secondary" onClick={() => setConfirm(invite.id)}>Cancel</Button>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}

// MARK: Editing a user

function LibraryPicker({ libraries, all, selected, onAll, onSelected }: {
  libraries: ManagedLibrary[];
  all: boolean;
  selected: Set<string>;
  onAll: (value: boolean) => void;
  onSelected: (value: Set<string>) => void;
}) {
  return (
    <fieldset className="space-y-1">
      <legend className="mb-1 text-sm font-semibold">Libraries</legend>
      <Toggle label="All libraries, including ones added later" checked={all} onChange={onAll} />
      {!all && (
        <ul className="divide-y divide-slate-100 rounded-lg border border-slate-200 dark:divide-slate-800 dark:border-slate-800">
          {libraries.map((library) => (
            <li key={library.id}>
              <label className="flex min-h-11 cursor-pointer items-center gap-3 px-3 text-sm">
                <input
                  type="checkbox"
                  className="size-4 rounded border-slate-300 text-sky-600 dark:border-slate-600 dark:bg-slate-900"
                  checked={selected.has(library.id)}
                  onChange={(event) => {
                    const next = new Set(selected);
                    if (event.target.checked) next.add(library.id);
                    else next.delete(library.id);
                    onSelected(next);
                  }}
                />
                <span className="min-w-0 flex-1 truncate">{library.name}</span>
                {library.type && <span className="text-xs text-slate-500">{libraryType(library.type)}</span>}
              </label>
            </li>
          ))}
        </ul>
      )}
    </fieldset>
  );
}

function libraryType(type: string) {
  return ({ movie: "Movies", movies: "Movies", show: "TV", series: "TV", artist: "Music", music: "Music", photo: "Photos", mixed: "Mixed" } as Record<string, string>)[type] ?? type;
}

function EditUser({ server, data, user, onClose }: { server: ServerStatus; data: ManageServer; user: ManagedUserSummary; onClose: () => void }) {
  const queryClient = useQueryClient();
  const detail = useQuery({ queryKey: ["manage", server.id, "user", user.id], queryFn: () => api.managedUser(server.id, user.id), staleTime: 0 });
  const [all, setAll] = useState(true);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [plex, setPlex] = useState<PlexRestrictions | undefined>();
  const [silo, setSilo] = useState<SiloRestrictions | undefined>();
  const [confirmRemove, setConfirmRemove] = useState(false);
  useEffect(() => {
    if (!detail.data) return;
    setAll(detail.data.libraryIDs === undefined);
    setSelected(new Set(detail.data.libraryIDs ?? []));
    setPlex(detail.data.plex);
    setSilo(detail.data.silo);
  }, [detail.data]);
  const done = () => {
    queryClient.invalidateQueries({ queryKey: ["manage", server.id] });
    onClose();
  };
  const save = useMutation({
    mutationFn: () => api.saveManagedUser(server.id, user.id, { allLibraries: all, libraryIDs: all ? undefined : [...selected], plex, silo }),
    onSuccess: done,
  });
  const remove = useMutation({ mutationFn: () => api.removeManagedUser(server.id, user.id), onSuccess: done });
  const busy = save.isPending || remove.isPending;

  return (
    <Sheet
      title={user.name}
      onClose={onClose}
      footer={
        detail.data && (
          <div className="flex justify-end gap-2">
            <Button variant="secondary" onClick={onClose} disabled={busy}>Cancel</Button>
            <Button onClick={() => save.mutate()} disabled={busy || (!all && selected.size === 0)}>{save.isPending ? "Saving…" : "Save"}</Button>
          </div>
        )
      }
    >
      <div className="space-y-5 p-4">
        <div className="flex items-center gap-3">
          <Avatar name={user.name} thumb={user.thumb} />
          <div className="min-w-0 text-sm">
            <p className="truncate font-semibold">{user.alias ?? user.name}</p>
            {(user.alias || user.detail) && <p className="truncate text-slate-500">{[user.alias ? user.name : undefined, user.detail].filter(Boolean).join(" · ")}</p>}
          </div>
          <StatusBadge user={user} />
        </div>
        <ErrorText error={detail.error ?? save.error ?? remove.error} />
        {detail.isPending && <p className="text-sm text-slate-500">Loading…</p>}
        {detail.data && (
          <>
            <LibraryPicker libraries={data.libraries} all={all} selected={selected} onAll={setAll} onSelected={setSelected} />
            {!all && selected.size === 0 && <p className="text-xs text-rose-700 dark:text-rose-300">Choose at least one library, or remove access below.</p>}
            {plex && <PlexRestrictionsForm value={plex} onChange={setPlex} serverName={server.name} />}
            {silo && <SiloRestrictionsForm value={silo} onChange={setSilo} detail={detail.data} />}
            <section className="space-y-2 rounded-xl border border-rose-200 p-3 dark:border-rose-500/30">
              <h3 className="text-sm font-semibold">{server.kind === "plex" ? `Remove from ${server.name}` : "Delete account"}</h3>
              <p className="text-xs text-slate-600 dark:text-slate-400">
                {server.kind === "plex"
                  ? `Stops sharing ${server.name} with ${user.name}. Their Plex account, your friendship and any other servers you share with them stay.`
                  : `Deletes ${user.name}'s Silo account and its profiles. Silo can't undo this. To pause access instead, turn off "Account enabled" above.`}
              </p>
              {confirmRemove ? (
                <div className="flex flex-wrap gap-2">
                  <Button variant="secondary" onClick={() => setConfirmRemove(false)} disabled={busy}>Keep {user.name}</Button>
                  <Button variant="danger" onClick={() => remove.mutate()} disabled={busy}>
                    {remove.isPending ? "Removing…" : server.kind === "plex" ? "Yes, stop sharing" : "Yes, delete the account"}
                  </Button>
                </div>
              ) : (
                <Button variant="danger" onClick={() => setConfirmRemove(true)} disabled={busy}>{server.kind === "plex" ? "Remove access" : "Delete account"}</Button>
              )}
            </section>
          </>
        )}
      </div>
    </Sheet>
  );
}

function ListInput({ label, hint, values, onChange }: { label: string; hint?: string; values: string[]; onChange: (values: string[]) => void }) {
  const [text, setText] = useState(values.join(", "));
  useEffect(() => setText(values.join(", ")), [values.join("\u0000")]);
  return (
    <Field
      label={label}
      hint={hint}
      value={text}
      onChange={(event) => setText(event.target.value)}
      onBlur={() => onChange(text.split(",").map((v) => v.trim()).filter(Boolean))}
      placeholder="None"
      autoCapitalize="off"
      autoCorrect="off"
    />
  );
}

function FilterFields({ title, value, onChange }: { title: string; value: PlexContentFilter; onChange: (value: PlexContentFilter) => void }) {
  return (
    <fieldset className="space-y-3 rounded-lg border border-slate-200 p-3 dark:border-slate-800">
      <legend className="px-1 text-sm font-semibold">{title}</legend>
      <ListInput label="Only these ratings" hint="Content ratings, separated by commas, such as G, PG, PG-13. Empty allows every rating." values={value.ratings} onChange={(ratings) => onChange({ ...value, ratings })} />
      <ListInput label="Only titles with these labels" values={value.labels} onChange={(labels) => onChange({ ...value, labels })} />
      <ListInput label="Hide titles with these labels" values={value.excludedLabels} onChange={(excludedLabels) => onChange({ ...value, excludedLabels })} />
      {value.other.length > 0 && <p className="text-xs text-slate-500">Plex also has other limits set ({value.other.join(", ")}). Stark keeps them.</p>}
    </fieldset>
  );
}

function PlexRestrictionsForm({ value, onChange, serverName }: { value: PlexRestrictions; onChange: (value: PlexRestrictions) => void; serverName: string }) {
  return (
    <section className="space-y-3">
      <h3 className="text-sm font-semibold">Restrictions</h3>
      <p className="text-xs text-slate-500">Plex applies these to every server you share with this friend, not only {serverName}.</p>
      <div className="flex flex-col">
        <Toggle label="Allow downloads" checked={value.allowDownloads} onChange={(allowDownloads) => onChange({ ...value, allowDownloads })} />
        <Toggle label="Allow Live TV and DVR" checked={value.allowLiveTV} onChange={(allowLiveTV) => onChange({ ...value, allowLiveTV })} />
        <Toggle label="Allow camera upload" checked={value.allowCameraUpload} onChange={(allowCameraUpload) => onChange({ ...value, allowCameraUpload })} />
      </div>
      <FilterFields title="Movies" value={value.movies} onChange={(movies) => onChange({ ...value, movies })} />
      <FilterFields title="TV" value={value.television} onChange={(television) => onChange({ ...value, television })} />
    </section>
  );
}

function TriState({ label, value, fallback, onChange }: { label: string; value?: boolean; fallback?: boolean; onChange: (value?: boolean) => void }) {
  const current = value === undefined ? "default" : value ? "yes" : "no";
  return (
    <label className="flex min-h-11 items-center justify-between gap-3 text-sm">
      <span>{label}</span>
      <select
        value={current}
        onChange={(event) => onChange(event.target.value === "default" ? undefined : event.target.value === "yes")}
        className="min-h-11 rounded-lg border border-slate-300 bg-white px-2 text-sm dark:border-slate-700 dark:bg-slate-950"
      >
        <option value="default">Server default{fallback === undefined ? "" : fallback ? " (allowed)" : " (not allowed)"}</option>
        <option value="yes">Allowed</option>
        <option value="no">Not allowed</option>
      </select>
    </label>
  );
}

function NumberChoice({ label, value, fallback, options, unit, onChange }: {
  label: string;
  value?: number;
  fallback?: number;
  options: number[];
  unit?: (n: number) => string;
  onChange: (value?: number) => void;
}) {
  const show = unit ?? String;
  const all = value !== undefined && !options.includes(value) ? [...options, value].sort((a, b) => a - b) : options;
  return (
    <label className="flex min-h-11 items-center justify-between gap-3 text-sm">
      <span>{label}</span>
      <select
        value={value === undefined ? "" : String(value)}
        onChange={(event) => onChange(event.target.value === "" ? undefined : Number(event.target.value))}
        className="min-h-11 rounded-lg border border-slate-300 bg-white px-2 text-sm dark:border-slate-700 dark:bg-slate-950"
      >
        <option value="">Server default{fallback ? ` (${show(fallback)})` : ""}</option>
        {all.map((n) => <option key={n} value={n}>{show(n)}</option>)}
      </select>
    </label>
  );
}

function SiloRestrictionsForm({ value, onChange, detail }: { value: SiloRestrictions; onChange: (value: SiloRestrictions) => void; detail: ManagedUserDetail }) {
  const defaults = value.defaults;
  return (
    <section className="space-y-2">
      <h3 className="text-sm font-semibold">Restrictions</h3>
      <Toggle label="Account enabled" checked={value.enabled} onChange={(enabled) => onChange({ ...value, enabled })} />
      <TriState label="Downloads" value={value.downloadAllowed} fallback={defaults?.downloadAllowed} onChange={(downloadAllowed) => onChange({ ...value, downloadAllowed })} />
      <TriState label="Transcoding" value={value.transcodeAllowed} fallback={defaults?.transcodeAllowed} onChange={(transcodeAllowed) => onChange({ ...value, transcodeAllowed })} />
      <NumberChoice label="Streams at once" value={value.maxStreams} fallback={defaults?.maxStreams} options={[1, 2, 3, 4, 5, 6, 8, 10]} onChange={(maxStreams) => onChange({ ...value, maxStreams })} />
      <NumberChoice label="Transcodes at once" value={value.maxTranscodes} fallback={defaults?.maxTranscodes} options={[0, 1, 2, 3, 4, 5]} onChange={(maxTranscodes) => onChange({ ...value, maxTranscodes })} />
      <label className="flex min-h-11 items-center justify-between gap-3 text-sm">
        <span>Highest quality</span>
        <select
          value={value.maxQuality ?? ""}
          onChange={(event) => onChange({ ...value, maxQuality: event.target.value || undefined })}
          className="min-h-11 rounded-lg border border-slate-300 bg-white px-2 text-sm dark:border-slate-700 dark:bg-slate-950"
        >
          <option value="">Server default{defaults?.maxQuality ? ` (${defaults.maxQuality})` : " (no limit)"}</option>
          <option value="1080p">1080p</option>
          <option value="2160p">4K (2160p)</option>
        </select>
      </label>
      <NumberChoice
        label="Remote bitrate limit"
        value={value.maxRemoteBitrateKbps}
        fallback={defaults?.maxRemoteBitrateKbps}
        options={[2000, 4000, 8000, 12000, 20000, 40000]}
        unit={(n) => `${n >= 1000 ? `${n / 1000} Mbps` : `${n} kbps`}`}
        onChange={(maxRemoteBitrateKbps) => onChange({ ...value, maxRemoteBitrateKbps })}
      />
      {value.profiles.length > 0 && (
        <fieldset className="space-y-1 rounded-lg border border-slate-200 p-3 dark:border-slate-800">
          <legend className="px-1 text-sm font-semibold">Age rating per profile</legend>
          {value.profiles.map((profile, index) => (
            <NumberChoice
              key={profile.id}
              label={`${profile.name}${profile.primary ? " (main)" : ""}`}
              value={profile.maxAge}
              options={[7, 10, 12, 13, 15, 16, 18]}
              unit={(n) => `Up to age ${n}`}
              onChange={(maxAge) => onChange({ ...value, profiles: value.profiles.map((p, i) => (i === index ? { ...p, maxAge } : p)) })}
            />
          ))}
          <p className="text-xs text-slate-500">Server default here means no age limit.</p>
        </fieldset>
      )}
      {detail.user.admin && <p className="text-xs text-amber-800 dark:text-amber-200">This is an admin account. Silo may refuse some changes unless you're the server owner.</p>}
    </section>
  );
}

// MARK: Inviting

type InviteMode = "choose" | "manual" | "code" | "account";

/// The Contact Picker API: Chrome on Android. Not in desktop browsers, and off by default in Safari.
function contactPicker(): { select: (props: string[], options: { multiple: boolean }) => Promise<{ name?: string[]; email?: string[] }[]> } | undefined {
  const contacts = (navigator as Navigator & { contacts?: { select: (props: string[], options: { multiple: boolean }) => Promise<{ name?: string[]; email?: string[] }[]> } }).contacts;
  return contacts && "ContactsManager" in window ? contacts : undefined;
}

function InviteSheet({ server, data, onClose }: { server: ServerStatus; data: ManageServer; onClose: () => void }) {
  const queryClient = useQueryClient();
  const [mode, setMode] = useState<InviteMode>("choose");
  const [user, setUser] = useState("");
  const [all, setAll] = useState(true);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [downloads, setDownloads] = useState(false);
  const [label, setLabel] = useState("");
  const [uses, setUses] = useState("1");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [email, setEmail] = useState("");
  const [result, setResult] = useState<{ message: string; code?: string; signupURL?: string; shareText?: string } | null>(null);
  const [pickError, setPickError] = useState<string | null>(null);
  const picker = contactPicker();

  const send = useMutation({
    mutationFn: (body: InviteRequest) => api.invite(server.id, body),
    onSuccess: (response, body) => {
      queryClient.invalidateQueries({ queryKey: ["manage", server.id] });
      const shareText =
        body.kind === "plex"
          ? `I've shared my Plex server ${server.name} with you. Look for the invitation email from Plex, or open app.plex.tv and accept it there.`
          : body.kind === "code" && response.code
            ? `Join my Silo server ${server.name}: open ${response.signupURL ?? "Silo"}, choose Sign up, and use invite code ${response.code}`
            : undefined;
      setResult({ ...response, shareText });
    },
  });

  async function pickContact() {
    setPickError(null);
    try {
      const [contact] = await picker!.select(["name", "email"], { multiple: false });
      const address = contact?.email?.[0];
      if (address) {
        setUser(address);
        setMode("manual");
      } else if (contact) {
        setPickError("That contact has no email address. Enter it by hand instead.");
      }
    } catch {
      setPickError("The contact list isn't available here. Enter the address by hand instead.");
    }
  }

  const libraries = { allLibraries: all, libraryIDs: all ? undefined : [...selected] };
  const librariesValid = all || selected.size > 0;
  const back = mode !== "choose" && !result ? () => { setMode("choose"); send.reset(); } : undefined;
  const title = result ? "Invitation" : server.kind === "plex" ? "Invite friend" : mode === "account" ? "Create account" : mode === "code" ? "Invite code" : "Invite someone";

  let footer: ReactNode = null;
  if (result) {
    footer = <div className="flex justify-end"><Button onClick={onClose}>Done</Button></div>;
  } else if (mode === "manual") {
    footer = (
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onClose}>Cancel invitation</Button>
        <Button onClick={() => send.mutate({ kind: "plex", user: user.trim(), allowDownloads: downloads, ...libraries })} disabled={send.isPending || user.trim().length < 2 || !librariesValid}>
          {send.isPending ? "Sending…" : "Send invitation"}
        </Button>
      </div>
    );
  } else if (mode === "code") {
    footer = (
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onClose}>Cancel</Button>
        <Button onClick={() => send.mutate({ kind: "code", label: label.trim(), maxUses: Math.max(1, Math.min(100, Number(uses) || 1)) })} disabled={send.isPending}>
          {send.isPending ? "Creating…" : "Create code"}
        </Button>
      </div>
    );
  } else if (mode === "account") {
    footer = (
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onClose}>Cancel</Button>
        <Button
          onClick={() => send.mutate({ kind: "account", username: username.trim(), password, email: email.trim() || undefined, ...libraries })}
          disabled={send.isPending || username.trim().length < 2 || password.length < 8 || !librariesValid}
        >
          {send.isPending ? "Creating…" : "Create account"}
        </Button>
      </div>
    );
  }

  return (
    <Sheet title={title} onClose={onClose} onBack={back} footer={footer} scrollKey={mode + (result ? "done" : "")}>
      <div className="space-y-4 p-4">
        <ErrorText error={send.error} />
        {result ? (
          <InviteResult result={result} />
        ) : mode === "choose" ? (
          <div className="space-y-2">
            {server.kind === "plex" ? (
              <>
                <Choice icon={<BookUser className="size-5" />} title="Select contact" detail={picker ? "Choose someone from this device's contacts." : "Not available in this browser. It works in Chrome on Android."} disabled={!picker} onClick={pickContact} />
                <Choice icon={<Mail className="size-5" />} title="Enter manually" detail="Type their Plex username or email address." onClick={() => setMode("manual")} />
                {pickError && <p className="text-sm text-rose-700 dark:text-rose-300">{pickError}</p>}
              </>
            ) : (
              <>
                <Choice
                  icon={<Ticket className="size-5" />}
                  title="Share an invite code"
                  detail={data.signupEnabled === false ? "Sign-up with invite codes is off on this Silo. Turn it on in Silo's settings first." : "They sign up on Silo with the code and choose their own password."}
                  disabled={data.signupEnabled === false}
                  onClick={() => setMode("code")}
                />
                <Choice icon={<UserPlus className="size-5" />} title="Create the account" detail="You choose a username and temporary password. Silo asks them to change it." onClick={() => setMode("account")} />
              </>
            )}
          </div>
        ) : mode === "manual" ? (
          <>
            <Field label="Plex username or email" value={user} onChange={(event) => setUser(event.target.value)} autoCapitalize="off" autoCorrect="off" inputMode="email" autoFocus />
            <LibraryPicker libraries={data.libraries} all={all} selected={selected} onAll={setAll} onSelected={setSelected} />
            <Toggle label="Allow downloads" checked={downloads} onChange={setDownloads} />
            <p className="text-xs text-slate-500">Plex emails the invitation. Set other restrictions after they accept.</p>
          </>
        ) : mode === "code" ? (
          <>
            <Field label="Who it's for (optional)" value={label} onChange={(event) => setLabel(event.target.value)} placeholder="Invited from Stark" />
            <Field label="How many people can use it" type="number" min={1} max={100} value={uses} onChange={(event) => setUses(event.target.value)} />
            <p className="text-xs text-slate-500">New Silo accounts get the server's default libraries and limits. Change them here once they've signed up.</p>
          </>
        ) : (
          <>
            <Field label="Username" value={username} onChange={(event) => setUsername(event.target.value)} autoCapitalize="off" autoCorrect="off" autoComplete="off" autoFocus />
            <div className="flex items-end gap-2">
              <div className="min-w-0 flex-1">
                <Field label="Temporary password" value={password} onChange={(event) => setPassword(event.target.value)} autoComplete="new-password" hint="At least 8 characters." />
              </div>
              <Button variant="secondary" className="mb-5" onClick={() => setPassword(randomPassword())} aria-label="Make a password"><KeyRound className="size-4" aria-hidden="true" /></Button>
            </div>
            <Field label="Email (optional)" type="email" value={email} onChange={(event) => setEmail(event.target.value)} autoCapitalize="off" />
            <LibraryPicker libraries={data.libraries} all={all} selected={selected} onAll={setAll} onSelected={setSelected} />
          </>
        )}
      </div>
    </Sheet>
  );
}

function randomPassword() {
  const alphabet = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789";
  const bytes = crypto.getRandomValues(new Uint8Array(14));
  return [...bytes].map((b) => alphabet[b % alphabet.length]).join("");
}

function Choice({ icon, title, detail, disabled, onClick }: { icon: ReactNode; title: string; detail: string; disabled?: boolean; onClick: () => void }) {
  return (
    <button
      onClick={onClick}
      disabled={disabled}
      className="flex w-full items-center gap-3 rounded-xl border border-slate-200 px-3 py-3 text-left hover:border-sky-300 disabled:cursor-not-allowed disabled:opacity-60 disabled:hover:border-slate-200 dark:border-slate-800 dark:hover:border-sky-500/50"
    >
      <span className="flex size-10 shrink-0 items-center justify-center rounded-full bg-sky-50 text-sky-700 dark:bg-sky-500/15 dark:text-sky-200" aria-hidden="true">{icon}</span>
      <span className="min-w-0 flex-1 text-sm">
        <span className="block font-semibold">{title}</span>
        <span className="block text-xs text-slate-500">{detail}</span>
      </span>
      <ChevronRight className="size-4 shrink-0 text-slate-400" aria-hidden="true" />
    </button>
  );
}

function InviteResult({ result }: { result: { message: string; code?: string; shareText?: string } }) {
  const [copied, setCopied] = useState(false);
  const canShare = typeof navigator.share === "function";
  return (
    <div className="space-y-4">
      <p className="text-sm">{result.message}</p>
      {result.code && (
        <p className="rounded-xl bg-slate-100 px-4 py-3 text-center font-mono text-2xl font-semibold tracking-wider dark:bg-slate-800">{result.code}</p>
      )}
      {result.shareText && (
        <div className="flex flex-wrap gap-2">
          {canShare && (
            <Button onClick={() => navigator.share({ text: result.shareText }).catch(() => undefined)}>
              <Share2 className="size-4" aria-hidden="true" /> Share
            </Button>
          )}
          <Button
            variant="secondary"
            onClick={() => navigator.clipboard?.writeText(result.shareText!).then(() => setCopied(true), () => undefined)}
          >
            <Copy className="size-4" aria-hidden="true" /> {copied ? "Copied" : "Copy message"}
          </Button>
        </div>
      )}
    </div>
  );
}
