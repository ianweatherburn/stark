import { AlertTriangle, CheckCircle2, CircleDashed, Lock, WifiOff } from "lucide-react";
import type { ServerHealth, ServerKind, ServerStatus } from "../lib/api";
import { healthLabel, kindLabel, scopeHelp, scopeLabel } from "../lib/labels";

export function KindMark({ kind, className = "" }: { kind: ServerKind; className?: string }) {
  const styles: Record<ServerKind, string> = {
    plex: "bg-amber-400 text-slate-950",
    silo: "bg-sky-400 text-slate-950",
    jellyfin: "bg-violet-400 text-slate-950",
  };
  return (
    <span className={`inline-flex size-7 shrink-0 items-center justify-center rounded-lg text-xs font-bold ${styles[kind]} ${className}`} aria-hidden="true">
      {kindLabel[kind].slice(0, 1)}
    </span>
  );
}

export function HealthIcon({ health, className = "size-4" }: { health: ServerHealth; className?: string }) {
  switch (health) {
    case "online":
      return <CheckCircle2 className={`${className} text-emerald-500`} aria-label={healthLabel[health]} />;
    case "degraded":
      return <AlertTriangle className={`${className} text-amber-500`} aria-label={healthLabel[health]} />;
    case "offline":
      return <WifiOff className={`${className} text-rose-500`} aria-label={healthLabel[health]} />;
    case "unauthorized":
      return <Lock className={`${className} text-rose-500`} aria-label={healthLabel[health]} />;
    default:
      return <CircleDashed className={`${className} text-slate-400`} aria-label={healthLabel[health]} />;
  }
}

/// "Local · 4 ms": how Stark reaches the server. Relay is highlighted as a warning.
export function ConnectionBadge({ server }: { server: ServerStatus }) {
  const connection = server.activeConnection;
  if (!connection) {
    return (
      <span className="rounded-full bg-slate-200 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300">
        Not connected
      </span>
    );
  }
  const relay = connection.scope === "relay";
  return (
    <span
      title={scopeHelp[connection.scope]}
      className={`rounded-full px-2 py-0.5 text-xs font-medium ${
        relay
          ? "bg-amber-100 text-amber-900 dark:bg-amber-500/20 dark:text-amber-200"
          : "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200"
      }`}
    >
      {scopeLabel[connection.scope]}
      {server.latencyMilliseconds !== undefined ? ` · ${server.latencyMilliseconds} ms` : ""}
    </span>
  );
}
