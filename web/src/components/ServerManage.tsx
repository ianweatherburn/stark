import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Activity, Hammer, ListChecks, LogOut, Play, RotateCcw, Smartphone, Square, X } from "lucide-react";
import { api, type BackgroundActivity, type ServerDevice, type ServerStatus, type ServerTask } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { useCan } from "../lib/hooks";

// Server management on the Servers page: what the server is doing now, its scheduled tasks and
// maintenance, and the devices that use it. Each tab reads the server only while it is open.

type Tab = "activity" | "tasks" | "devices";

function ago(ms: number): string {
  const minutes = Math.max(0, Math.round((Date.now() - ms) / 60_000));
  if (minutes < 1) return "just now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} ${hours === 1 ? "hour" : "hours"} ago`;
  const days = Math.floor(hours / 24);
  if (days < 60) return `${days} ${days === 1 ? "day" : "days"} ago`;
  return new Date(ms).toLocaleDateString([], { day: "numeric", month: "short", year: "numeric" });
}

function when(ms: number): string {
  const date = new Date(ms);
  const sameDay = date.toDateString() === new Date().toDateString();
  return sameDay
    ? date.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })
    : date.toLocaleString([], { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
}

function seconds(value: number): string {
  if (value < 60) return `${Math.max(1, Math.round(value))} s`;
  if (value < 3600) return `${Math.round(value / 60)} min`;
  return `${Math.floor(value / 3600)} h ${Math.round((value % 3600) / 60)} min`;
}

function ProgressBar({ value }: { value?: number }) {
  return (
    <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={value}>
      {value !== undefined ? (
        <div className="h-full rounded-full bg-sky-500 transition-[width] duration-500" style={{ width: `${Math.max(2, Math.min(100, value))}%` }} />
      ) : (
        <div className="h-full w-1/3 animate-pulse rounded-full bg-sky-500/70" />
      )}
    </div>
  );
}

function Notice({ children, tone = "info" }: { children: React.ReactNode; tone?: "info" | "success" | "warning" }) {
  const styles = {
    info: "bg-slate-50 text-slate-700 dark:bg-slate-800/60 dark:text-slate-300",
    success: "bg-emerald-50 text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200",
    warning: "bg-amber-50 text-amber-900 dark:bg-amber-500/10 dark:text-amber-200",
  };
  return <p className={`rounded-lg px-3 py-2 text-sm ${styles[tone]}`}>{children}</p>;
}

function ActivityRow({ server, activity }: { server: ServerStatus; activity: BackgroundActivity }) {
  const queryClient = useQueryClient();
  const cancel = useMutation({
    mutationFn: () => api.cancelActivity(server.id, activity.id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ["server-activity", server.id] }),
  });
  // Seeing is Server details; stopping, running and signing out are Server management.
  const canAct = useCan("server_management");
  return (
    <li className="py-3">
      <div className="flex items-start gap-3">
        <div className="min-w-0 flex-1">
          <p className="text-sm font-medium">{activity.title}</p>
          {activity.subtitle && <p className="truncate text-xs text-slate-500 dark:text-slate-400">{activity.subtitle}</p>}
        </div>
        <span className="shrink-0 text-xs tabular-nums text-slate-500">
          {activity.progress !== undefined ? `${Math.round(activity.progress)}%` : ""}
          {activity.startedAt ? `${activity.progress !== undefined ? " · " : ""}${seconds((Date.now() - activity.startedAt) / 1000)}` : ""}
        </span>
        {activity.cancellable && canAct && (
          <button
            className="-my-2 inline-flex size-9 shrink-0 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-rose-600 dark:hover:bg-slate-800 dark:hover:text-rose-300"
            aria-label={`Stop ${activity.title}`}
            title="Stop"
            disabled={cancel.isPending}
            onClick={() => window.confirm(`Stop "${activity.title}" on ${server.name}?`) && cancel.mutate()}
          >
            <X className="size-4" aria-hidden="true" />
          </button>
        )}
      </div>
      <ProgressBar value={activity.progress} />
      <ErrorText error={cancel.error} />
    </li>
  );
}

function ActivityPanel({ server }: { server: ServerStatus }) {
  const query = useQuery({
    queryKey: ["server-activity", server.id],
    queryFn: () => api.serverActivity(server.id),
    refetchInterval: (q) => (q.state.data?.refreshSeconds ?? 5) * 1000,
    refetchIntervalInBackground: false,
  });
  const data = query.data;
  return (
    <div>
      <ErrorText error={query.error} />
      {data?.problem && <Notice tone="warning">{data.problem}</Notice>}
      {data && data.activities.length === 0 && !data.problem && (
        <p className="py-3 text-sm text-slate-500 dark:text-slate-400">Nothing running in the background right now.</p>
      )}
      {data && data.activities.length > 0 && (
        <ul className="divide-y divide-slate-100 dark:divide-slate-800">
          {data.activities.map((activity) => (
            <ActivityRow key={activity.id} server={server} activity={activity} />
          ))}
        </ul>
      )}
      {query.isPending && <p className="py-3 text-sm text-slate-500">Loading…</p>}
      <p className="mt-2 text-xs text-slate-500 dark:text-slate-400">
        {data?.live
          ? "Plex reports changes the moment they happen, on the live connection Stark already has open."
          : server.kind === "silo"
            ? "Stark reads Silo's task list every 5 seconds while this tab is open."
            : ""}
      </p>
    </div>
  );
}

function resultBadge(task: ServerTask) {
  if (!task.lastResult) return null;
  const styles: Record<string, string> = {
    completed: "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200",
    failed: "bg-rose-100 text-rose-900 dark:bg-rose-500/15 dark:text-rose-200",
    cancelled: "bg-slate-200 text-slate-800 dark:bg-slate-800 dark:text-slate-300",
  };
  const words: Record<string, string> = { completed: "Completed", failed: "Failed", cancelled: "Cancelled" };
  return (
    <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${styles[task.lastResult] ?? styles.cancelled}`}>{words[task.lastResult] ?? task.lastResult}</span>
  );
}

function TaskRow({ server, task, onMessage }: { server: ServerStatus; task: ServerTask; onMessage: (text: string) => void }) {
  const canAct = useCan("server_management");
  const queryClient = useQueryClient();
  const run = useMutation({
    mutationFn: (stop: boolean) => api.runTask(server.id, task.id, stop),
    onSuccess: async (result) => {
      onMessage(result.message);
      await queryClient.invalidateQueries({ queryKey: ["server-tasks", server.id] });
      await queryClient.invalidateQueries({ queryKey: ["server-activity", server.id] });
    },
  });
  return (
    <li className="py-3">
      <div className="flex items-start gap-3">
        <div className="min-w-0 flex-1">
          <p className="flex flex-wrap items-center gap-2 text-sm font-medium">
            {task.name}
            {task.running && <span className="rounded-full bg-sky-100 px-2 py-0.5 text-xs font-medium text-sky-900 dark:bg-sky-500/20 dark:text-sky-200">Running</span>}
            {task.enabled === false && <span className="rounded-full bg-slate-200 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300">Off in Plex</span>}
            {!task.running && resultBadge(task)}
          </p>
          {task.description && <p className="mt-0.5 text-xs text-slate-600 dark:text-slate-400">{task.description}</p>}
          <p className="mt-1 text-xs text-slate-500">
            {[
              task.schedule,
              task.lastRunAt ? `Last ran ${ago(task.lastRunAt)}${task.lastDurationSeconds ? ` (${seconds(task.lastDurationSeconds)})` : ""}` : undefined,
              task.nextRunAt ? `Next ${when(task.nextRunAt)}` : undefined,
            ]
              .filter(Boolean)
              .join(" · ")}
          </p>
          {task.lastResult === "failed" && task.lastError && <p className="mt-1 text-xs text-rose-700 dark:text-rose-300">{task.lastError}</p>}
        </div>
        <div className="flex shrink-0 gap-1">
          {canAct && task.canRun && !task.running && (
            <Button
              variant="secondary"
              className="min-h-9 px-3"
              disabled={run.isPending}
              onClick={() => window.confirm(`Run "${task.name}" on ${server.name} now?`) && run.mutate(false)}
            >
              <Play className="size-4" aria-hidden="true" /> Run
            </Button>
          )}
          {canAct && task.running && task.canCancel && (
            <Button variant="secondary" className="min-h-9 px-3" disabled={run.isPending} onClick={() => run.mutate(true)}>
              <Square className="size-4" aria-hidden="true" /> Stop
            </Button>
          )}
        </div>
      </div>
      {task.running && <ProgressBar value={task.progress} />}
      <ErrorText error={run.error} />
    </li>
  );
}

const maintenanceInfo: Record<string, { label: string; confirm: string; help: string }> = {
  cleanBundles: {
    label: "Clean bundles",
    confirm: "Delete old bundles (artwork and metadata for items no longer in your libraries)?",
    help: "Deletes artwork and metadata Plex keeps for items that are gone.",
  },
  optimizeDatabase: {
    label: "Optimise database",
    confirm: "Optimise the Plex database now? Plex may answer slowly until it finishes.",
    help: "Compacts and re-indexes Plex's database. Plex may be slow while it runs.",
  },
  restart: {
    label: "Restart Silo",
    confirm: "Restart Silo now? Anyone watching sees a notice, then playback stops until Silo is back.",
    help: "Anyone watching is told first. Silo is usually back within a minute.",
  },
};

function TasksPanel({ server }: { server: ServerStatus }) {
  const canAct = useCan("server_management");
  const queryClient = useQueryClient();
  const [message, setMessage] = useState<string>();
  const query = useQuery({
    queryKey: ["server-tasks", server.id],
    queryFn: () => api.serverTasks(server.id),
    refetchInterval: 30_000,
    refetchIntervalInBackground: false,
  });
  const maintenance = useMutation({
    mutationFn: (action: string) => api.serverMaintenance(server.id, action),
    onSuccess: async (result) => {
      setMessage(result.message);
      await queryClient.invalidateQueries({ queryKey: ["server-activity", server.id] });
    },
  });
  const tasks = query.data?.tasks ?? [];
  return (
    <div>
      <ErrorText error={query.error ?? maintenance.error} />
      {message && <Notice tone="success">{message}</Notice>}
      {canAct && query.data && query.data.actions.length > 0 && (
        <div className="mt-2">
          <h4 className="mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500">Maintenance</h4>
          <div className="flex flex-wrap gap-2">
            {query.data.actions.map((action) => {
              const info = maintenanceInfo[action] ?? { label: action, confirm: `Run ${action}?`, help: "" };
              const Icon = action === "restart" ? RotateCcw : Hammer;
              return (
                <Button
                  key={action}
                  variant={action === "restart" ? "danger" : "secondary"}
                  title={info.help}
                  disabled={maintenance.isPending}
                  onClick={() => window.confirm(`${info.confirm}\n\n${server.name}`) && maintenance.mutate(action)}
                >
                  <Icon className="size-4" aria-hidden="true" /> {info.label}
                </Button>
              );
            })}
          </div>
        </div>
      )}
      <h4 className="mb-1 mt-4 text-xs font-semibold uppercase tracking-wide text-slate-500">Scheduled tasks</h4>
      {query.isPending && <p className="py-3 text-sm text-slate-500">Loading…</p>}
      {query.data && tasks.length === 0 && <p className="py-3 text-sm text-slate-500">{server.name} reports no tasks.</p>}
      <ul className="divide-y divide-slate-100 dark:divide-slate-800">
        {tasks.map((task) => (
          <TaskRow key={task.id} server={server} task={task} onMessage={setMessage} />
        ))}
      </ul>
      {query.data?.note && <p className="mt-2 text-xs text-slate-500 dark:text-slate-400">{query.data.note}</p>}
    </div>
  );
}

function DeviceRow({ server, device, onMessage }: { server: ServerStatus; device: ServerDevice; onMessage: (text: string) => void }) {
  const canAct = useCan("server_management");
  const queryClient = useQueryClient();
  const remove = useMutation({
    mutationFn: () => api.removeDevice(server.id, device.id, server.kind === "silo" ? device.userID : undefined),
    onSuccess: async (result) => {
      onMessage(result.message);
      await queryClient.invalidateQueries({ queryKey: ["server-devices", server.id] });
    },
  });
  const who = device.user && server.kind === "silo" ? `${device.user}'s ` : "";
  return (
    <li className="flex items-start gap-3 py-2.5">
      <Smartphone className="mt-0.5 size-4 shrink-0 text-slate-400" aria-hidden="true" />
      <div className="min-w-0 flex-1">
        <p className="flex flex-wrap items-center gap-2 text-sm font-medium">
          <span className="truncate">{device.name}</span>
          {device.current && <span className="rounded-full bg-sky-100 px-2 py-0.5 text-xs font-medium text-sky-900 dark:bg-sky-500/20 dark:text-sky-200">Stark</span>}
        </p>
        <p className="text-xs text-slate-500 dark:text-slate-400">
          {[device.user, device.product, device.platform, device.version ? `v${device.version}` : undefined, device.address].filter(Boolean).join(" · ")}
        </p>
        {device.lastSeenAt && <p className="text-xs text-slate-500">Last seen {ago(device.lastSeenAt)}</p>}
        <ErrorText error={remove.error} />
      </div>
      {device.removable && canAct && (
        <Button
          variant="danger"
          className="min-h-9 shrink-0 px-3"
          disabled={remove.isPending}
          onClick={() =>
            window.confirm(
              server.kind === "plex"
                ? `Sign ${device.name} out of your Plex account? It has to sign in again to use Plex.`
                : `Sign ${who}${device.name} out of ${server.name}? They can sign in again unless you also remove their access in Manage users.`,
            ) && remove.mutate()
          }
        >
          <LogOut className="size-4" aria-hidden="true" /> Remove
        </Button>
      )}
    </li>
  );
}

function DevicesPanel({ server }: { server: ServerStatus }) {
  const [message, setMessage] = useState<string>();
  const [filter, setFilter] = useState("");
  const query = useQuery({ queryKey: ["server-devices", server.id], queryFn: () => api.serverDevices(server.id) });
  const needle = filter.trim().toLowerCase();
  const matches = (device: ServerDevice) =>
    !needle || [device.name, device.user, device.product, device.platform, device.address].some((value) => value?.toLowerCase().includes(needle));
  return (
    <div>
      <ErrorText error={query.error} />
      {message && <Notice tone="success">{message}</Notice>}
      {query.isPending && <p className="py-3 text-sm text-slate-500">Loading…</p>}
      {query.data && (
        <input
          type="search"
          value={filter}
          onChange={(event) => setFilter(event.target.value)}
          placeholder="Search devices or people"
          aria-label="Search devices"
          className="mt-2 min-h-11 w-full rounded-lg border border-slate-300 bg-white px-3 text-sm dark:border-slate-700 dark:bg-slate-950"
        />
      )}
      {query.data?.groups.map((group) => {
        const devices = group.devices.filter(matches);
        return (
          <details key={group.id} open className="mt-3">
            <summary className="cursor-pointer select-none py-1 text-xs font-semibold uppercase tracking-wide text-slate-500">
              {group.title} ({group.devices.length})
            </summary>
            {group.help && <p className="mb-1 text-xs text-slate-500 dark:text-slate-400">{group.help}</p>}
            {group.problem && <Notice tone="warning">{group.problem}</Notice>}
            {!group.problem && devices.length === 0 && <p className="py-2 text-sm text-slate-500">{needle ? "No matches." : "None yet."}</p>}
            <ul className="divide-y divide-slate-100 dark:divide-slate-800">
              {devices.map((device) => (
                <DeviceRow key={`${group.id}-${device.userID ?? ""}-${device.id}`} server={server} device={device} onMessage={setMessage} />
              ))}
            </ul>
          </details>
        );
      })}
    </div>
  );
}

/// Activity, Tasks and Devices for one server, as tabs inside its card.
export function ServerManage({ server }: { server: ServerStatus }) {
  const [tab, setTab] = useState<Tab | null>("activity");
  if (server.kind !== "plex" && server.kind !== "silo") return null;
  if (server.health === "offline" || server.health === "unauthorized" || server.health === "unknown") return null;
  const tabs: { id: Tab; label: string; icon: typeof Activity }[] = [
    { id: "activity", label: "Activity", icon: Activity },
    { id: "tasks", label: "Tasks", icon: ListChecks },
    { id: "devices", label: "Devices", icon: Smartphone },
  ];
  return (
    <div className="mt-4 border-t border-slate-200 pt-3 dark:border-slate-800">
      <div role="tablist" aria-label={`Manage ${server.name}`} className="grid grid-cols-3 gap-1 rounded-lg bg-slate-100 p-1 dark:bg-slate-800/70">
        {tabs.map(({ id, label, icon: Icon }) => (
          <button
            key={id}
            role="tab"
            aria-selected={tab === id}
            onClick={() => setTab(tab === id ? null : id)}
            className={`inline-flex min-h-10 items-center justify-center gap-1.5 rounded-md text-sm font-medium ${
              tab === id
                ? "bg-white text-slate-900 shadow-sm dark:bg-slate-950 dark:text-slate-100"
                : "text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-100"
            }`}
          >
            <Icon className="size-4" aria-hidden="true" /> {label}
          </button>
        ))}
      </div>
      <div role="tabpanel" className="mt-2">
        {tab === "activity" && <ActivityPanel server={server} />}
        {tab === "tasks" && <TasksPanel server={server} />}
        {tab === "devices" && <DevicesPanel server={server} />}
      </div>
    </div>
  );
}
