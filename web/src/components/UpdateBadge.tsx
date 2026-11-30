import { ArrowUpCircle, CheckCircle2 } from "lucide-react";
import type { ServerUpdate } from "../lib/api";

/// "Up to date" or "Update available", for a server Stark has checked.
export function UpdateBadge({ update }: { update?: ServerUpdate }) {
  if (!update || update.upToDate === undefined) return null;
  if (update.upToDate) {
    return (
      <span className="inline-flex items-center gap-1 rounded-full bg-emerald-100 px-2 py-0.5 text-xs font-medium text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200">
        <CheckCircle2 className="size-3.5" aria-hidden="true" /> Up to date
      </span>
    );
  }
  const detail = update.behindBy !== undefined
    ? `${update.behindBy} ${update.behindBy === 1 ? "commit" : "commits"} behind`
    : update.latest;
  return (
    <span className="inline-flex items-center gap-1 rounded-full bg-amber-100 px-2 py-0.5 text-xs font-medium text-amber-900 dark:bg-amber-500/15 dark:text-amber-200">
      <ArrowUpCircle className="size-3.5" aria-hidden="true" /> Update available{detail ? `: ${detail}` : ""}
    </span>
  );
}
