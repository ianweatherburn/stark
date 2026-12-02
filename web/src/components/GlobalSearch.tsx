import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useQuery } from "@tanstack/react-query";
import { Crosshair, Search, X } from "lucide-react";
import { api, type CastMember, type SearchHit, type ServerStatus } from "../lib/api";
import { useCan, useServers } from "../lib/hooks";
import { ErrorText } from "./Form";
import { KindMark } from "./ServerBits";
import { MediaDetailsView, PersonView, PosterImage } from "./MediaPanels";
import { FixMatchSheet } from "./FixMatchSheet";
import { Sheet, iconButton } from "./Sheet";

// Search every server and library from the title bar. It asks the servers only after a pause in
// typing, once per search, and results open Media details.

const kindLabel: Record<SearchHit["kind"], string> = { movie: "Movie", show: "Show", episode: "Episode" };

export function SearchButton() {
  const [open, setOpen] = useState(false);
  useEffect(() => {
    // "/" or Ctrl/Cmd+K opens search, as in most web apps, unless typing in a field already.
    const onKey = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      const typing = target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.isContentEditable);
      if ((event.key === "k" && (event.metaKey || event.ctrlKey)) || (event.key === "/" && !typing)) {
        event.preventDefault();
        setOpen(true);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);
  return (
    <>
      <button
        onClick={() => setOpen(true)}
        title="Search all servers"
        aria-label="Search all servers"
        className="inline-flex size-11 shrink-0 items-center justify-center rounded-lg text-slate-600 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800"
      >
        <Search className="size-5" aria-hidden="true" />
      </button>
      {/* The header's backdrop blur would hold a fixed panel inside it, so the sheet goes to <body>. */}
      {open && createPortal(<SearchSheet onClose={() => setOpen(false)} />, document.body)}
    </>
  );
}

type View =
  | { kind: "results" }
  | { kind: "item"; serverId: string; itemId: string; hit?: SearchHit }
  | { kind: "person"; serverId: string; member: CastMember; from: View }
  | { kind: "match"; serverId: string; itemId: string; title: string; from: View };

function useDebounced<T>(value: T, delay: number): T {
  const [debounced, setDebounced] = useState(value);
  useEffect(() => {
    const timer = setTimeout(() => setDebounced(value), delay);
    return () => clearTimeout(timer);
  }, [value, delay]);
  return debounced;
}

function SearchSheet({ onClose }: { onClose: () => void }) {
  const [text, setText] = useState("");
  const [view, setView] = useState<View>({ kind: "results" });
  const metadata = useCan("metadata");
  const servers = useServers().data?.servers ?? [];
  const byID = new Map(servers.map((server) => [server.id, server]));
  const query = useDebounced(text.trim(), 450);
  const results = useQuery({
    queryKey: ["search", query],
    queryFn: ({ signal }) => api.search(query, signal),
    enabled: query.length >= 2,
    staleTime: 2 * 60_000,
    retry: false,
  });
  const inputRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (view.kind === "results") inputRef.current?.focus();
  }, [view.kind]);

  if (view.kind === "match") {
    return <FixMatchSheet serverId={view.serverId} itemId={view.itemId} title={view.title} kind={byID.get(view.serverId)?.kind} onClose={() => setView(view.from)} />;
  }

  if (view.kind === "item" || view.kind === "person") {
    const server = byID.get(view.serverId);
    const hit = view.kind === "item" ? view.hit : undefined;
    const canMatch = metadata && view.kind === "item" && server?.health !== "offline" && (server?.kind === "plex" || server?.kind === "silo");
    return (
      <Sheet
        title={view.kind === "item" ? "Media details" : view.member.name}
        onClose={onClose}
        onBack={() => setView(view.kind === "person" ? view.from : { kind: "results" })}
        scrollKey={view.kind === "item" ? view.itemId : view.member.id}
        action={
          canMatch && view.kind === "item" ? (
            <button
              className={iconButton}
              title="Fix match"
              aria-label="Fix match"
              onClick={() => setView({ kind: "match", serverId: view.serverId, itemId: view.itemId, title: hit?.kind === "episode" ? hit.subtitle?.split(" · ")[0] ?? hit.title : hit?.title ?? "", from: view })}
            >
              <Crosshair className="size-5" aria-hidden="true" />
            </button>
          ) : undefined
        }
      >
        {view.kind === "item" ? (
          <MediaDetailsView serverId={view.serverId} itemId={view.itemId} onPerson={(member) => setView({ kind: "person", serverId: view.serverId, member, from: view })} />
        ) : (
          <PersonView serverId={view.serverId} member={view.member} onItem={(itemId) => setView({ kind: "item", serverId: view.serverId, itemId })} />
        )}
      </Sheet>
    );
  }

  const groups = (results.data?.servers ?? []).filter((group) => group.hits.length > 0 || group.problem);
  const total = groups.reduce((sum, group) => sum + group.hits.length, 0);
  const waiting = query.length >= 2 && (results.isFetching || text.trim() !== query);

  return (
    <Sheet title="Search" onClose={onClose}>
      <div className="sticky top-0 z-10 border-b border-slate-200 bg-white p-3 dark:border-slate-800 dark:bg-slate-900">
        <div className="relative">
          <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden="true" />
          <input
            ref={inputRef}
            type="text"
            inputMode="search"
            role="searchbox"
            value={text}
            onChange={(event) => setText(event.target.value)}
            placeholder="Movies, shows and episodes on every server"
            aria-label="Search all servers"
            autoCapitalize="none"
            autoCorrect="off"
            enterKeyHint="search"
            maxLength={100}
            className="block min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 pr-10 text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950"
          />
          {text && (
            <button onClick={() => setText("")} className="absolute right-1 top-1/2 inline-flex size-9 -translate-y-1/2 items-center justify-center rounded-md text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800" aria-label="Clear search">
              <X className="size-4" aria-hidden="true" />
            </button>
          )}
        </div>
      </div>
      <div className="space-y-5 p-3" aria-live="polite">
        {query.length < 2 && <p className="px-1 text-sm text-slate-500">Type at least 2 characters. Every Plex and Silo server is searched, across all its libraries.</p>}
        {waiting && <p className="px-1 text-sm text-slate-500">Searching…</p>}
        <ErrorText error={results.error} />
        {!waiting && results.data && total === 0 && groups.every((group) => !group.problem) && (
          <p className="px-1 text-sm text-slate-500">Nothing found for “{results.data.query}”.</p>
        )}
        {!waiting && groups.map((group) => (
          <ServerResults key={group.serverID} server={byID.get(group.serverID)} hits={group.hits} problem={group.problem}
            onOpen={(hit) => setView({ kind: "item", serverId: group.serverID, itemId: hit.id, hit })} />
        ))}
      </div>
    </Sheet>
  );
}

function ServerResults({ server, hits, problem, onOpen }: { server?: ServerStatus; hits: SearchHit[]; problem?: string; onOpen: (hit: SearchHit) => void }) {
  return (
    <section>
      <h3 className="mb-1 flex items-center gap-2 px-1 text-sm font-semibold">
        {server && <KindMark kind={server.kind} className="size-5" />}
        {server?.name ?? "Server"}
        <span className="font-normal text-slate-500">{hits.length > 0 ? hits.length : ""}</span>
      </h3>
      {problem && <p className="px-1 text-sm text-amber-700 dark:text-amber-300">{problem}</p>}
      <ul className="divide-y divide-slate-100 dark:divide-slate-800">
        {hits.map((hit) => (
          <li key={hit.id}>
            <button onClick={() => onOpen(hit)} className="flex w-full items-center gap-3 rounded-lg px-1 py-2 text-left hover:bg-slate-50 dark:hover:bg-slate-800/60">
              <PosterImage src={hit.posterPath} type={hit.kind} className="h-15 w-10" />
              <span className="min-w-0 flex-1">
                <span className="block truncate font-medium">{hit.title}</span>
                <span className="block truncate text-xs text-slate-500">
                  {[kindLabel[hit.kind], hit.subtitle, hit.year, hit.library].filter(Boolean).join(" · ")}
                </span>
              </span>
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}
