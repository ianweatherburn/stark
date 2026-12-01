import { useEffect, useRef } from "react";
import { Check, ChevronDown, Layers } from "lucide-react";
import type { ServerStatus } from "../lib/api";
import { kindLabel } from "../lib/labels";
import { setServerChoice, useActiveServer, useServerChoice, useServers } from "../lib/hooks";
import { HealthIcon, KindMark } from "./ServerBits";

// The Server control: the same control, in the same place, on every page that shows server data.
// Pages that can combine servers offer All servers; pages that show one server at a time don't,
// and show the last single server chosen. The choice is shared by every page.

/// The server a page shows, for pages that can combine servers: "all" or a server id.
export function useServerScope(): { value: "all" | string; servers: ServerStatus[] } {
  const servers = useServers().data?.servers ?? [];
  return { value: useServerChoice(servers), servers };
}

export function ServerPicker({ allowAll, servers: only }: {
  allowAll: boolean;
  /// Limits the list, such as to the servers a page supports.
  servers?: ServerStatus[];
}) {
  const all = useServers().data?.servers ?? [];
  const list = only ?? all;
  const choice = useServerChoice(list);
  const single = useActiveServer(list);
  const ref = useRef<HTMLDetailsElement>(null);
  useEffect(() => {
    const onDown = (event: MouseEvent) => {
      if (ref.current?.open && !ref.current.contains(event.target as Node)) ref.current.open = false;
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape" && ref.current) ref.current.open = false;
    };
    document.addEventListener("mousedown", onDown);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onDown);
      document.removeEventListener("keydown", onKey);
    };
  }, []);
  if (list.length < 2) return null;

  const current = allowAll && choice === "all" ? undefined : allowAll ? list.find((s) => s.id === choice) : single;
  const pick = (value: string) => {
    setServerChoice(value);
    if (ref.current) ref.current.open = false;
  };
  const label = current ? current.name : "All servers";

  return (
    <details ref={ref} className="relative">
      <summary
        aria-label={`Server: ${label}`}
        title={allowAll ? "Choose which server this page shows" : "This page shows one server at a time"}
        className="flex min-h-11 max-w-56 cursor-pointer list-none items-center gap-2 rounded-lg border border-slate-300 bg-white px-3 text-sm font-semibold hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:hover:bg-slate-800 [&::-webkit-details-marker]:hidden"
      >
        {current ? <KindMark kind={current.kind} className="size-5!" /> : <Layers className="size-4 shrink-0 text-slate-500" aria-hidden="true" />}
        <span className="truncate">{label}</span>
        <ChevronDown className="size-4 shrink-0 text-slate-500" aria-hidden="true" />
      </summary>
      <div role="menu" aria-label="Server" className="absolute right-0 z-20 mt-2 w-64 rounded-xl border border-slate-200 bg-white p-2 shadow-lg dark:border-slate-700 dark:bg-slate-900">
        <p className="px-3 pb-1 pt-2 text-xs font-semibold uppercase tracking-wide text-slate-500">Server</p>
        {allowAll && (
          <Choice selected={choice === "all"} onSelect={() => pick("all")}>
            <Layers className="size-5 shrink-0 text-slate-500" aria-hidden="true" /> All servers
          </Choice>
        )}
        {list.map((server) => (
          <Choice key={server.id} selected={current?.id === server.id} onSelect={() => pick(server.id)}>
            <KindMark kind={server.kind} className="size-5!" />
            <span className="min-w-0 flex-1 truncate">{server.name}</span>
            <span className="sr-only">({kindLabel[server.kind]})</span>
            <HealthIcon health={server.health} />
          </Choice>
        ))}
        {!allowAll && choice === "all" && (
          <p className="px-3 pb-1 pt-2 text-xs text-slate-500">This page shows one server at a time. Other pages still show all servers.</p>
        )}
      </div>
    </details>
  );
}

function Choice({ selected, onSelect, children }: { selected: boolean; onSelect: () => void; children: React.ReactNode }) {
  return (
    <button
      role="menuitemradio"
      aria-checked={selected}
      onClick={onSelect}
      className={`flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm ${
        selected ? "bg-sky-50 font-semibold text-sky-800 dark:bg-sky-500/15 dark:text-sky-200" : "hover:bg-slate-50 dark:hover:bg-slate-800"
      }`}
    >
      {children}
      <Check className={`ml-auto size-4 shrink-0 ${selected ? "" : "invisible"}`} aria-hidden="true" />
    </button>
  );
}
