import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useQuery } from "@tanstack/react-query";
import { Clock, Crosshair, Search, X } from "lucide-react";
import { api, type CastMember, type SearchHit, type ServerStatus } from "../lib/api";
import { useCan, useServers } from "../lib/hooks";
import { useSearchHistory } from "../lib/preferences";
import { ErrorText } from "./Form";
import { KindMark } from "./ServerBits";
import { MediaDetailsView, PersonView, PosterImage } from "./MediaPanels";
import { FixMatchSheet } from "./FixMatchSheet";
import { Sheet, iconButton } from "./Sheet";

// Search every server and library from the title bar. It asks the servers only after a pause in
// typing, once per search, and results open Media details.

const kindLabel: Record<SearchHit["kind"], string> = { movie: "Movie", show: "Show", episode: "Episode" };

/// "/" or Ctrl/Cmd+K opens search, as in most web apps, unless typing in a field already.
export function useSearchShortcut(onOpen: () => void) {
  const ref = useRef(onOpen);
  ref.current = onOpen;
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      const typing = target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.isContentEditable);
      if ((event.key === "k" && (event.metaKey || event.ctrlKey)) || (event.key === "/" && !typing)) {
        event.preventDefault();
        ref.current();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);
}

export function SearchButton({ onOpen }: { onOpen: () => void }) {
  return (
    <button
      onClick={onOpen}
      title="Search all servers"
      aria-label="Search all servers"
      className="inline-flex size-11 shrink-0 items-center justify-center rounded-lg text-slate-600 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800"
    >
      <Search className="size-5" aria-hidden="true" />
    </button>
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

/// The search field, in the title bar in place of the page's icons, with results in a panel
/// under the title bar. A result opens Media details as a sheet; Back returns to the results.
export function SearchField({ onClose }: { onClose: () => void }) {
  const [text, setText] = useState("");
  const [view, setView] = useState<View>({ kind: "results" });
  const [showHistory, setShowHistory] = useState(false);
  const me = useQuery({ queryKey: ["me"], queryFn: api.me, staleTime: 60_000 });
  const { history, add: remember, clear: clearHistory } = useSearchHistory(String(me.data?.personId ?? me.data?.username ?? "owner"));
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
  const fieldRef = useRef<HTMLDivElement>(null);
  const panelRef = useRef<HTMLDivElement>(null);
  const place = usePanelPlace(fieldRef);
  useEffect(() => {
    if (view.kind === "results") inputRef.current?.focus();
  }, [view.kind]);
  // Escape or a tap outside the field and its results ends the search. Sheets handle their own.
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;
  useEffect(() => {
    if (view.kind !== "results") return;
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && onCloseRef.current();
    const onDown = (event: PointerEvent) => {
      const target = event.target as Node;
      if (!fieldRef.current?.contains(target) && !panelRef.current?.contains(target)) onCloseRef.current();
    };
    window.addEventListener("keydown", onKey);
    document.addEventListener("pointerdown", onDown);
    return () => {
      window.removeEventListener("keydown", onKey);
      document.removeEventListener("pointerdown", onDown);
    };
  }, [view.kind]);

  const groups = (results.data?.servers ?? []).filter((group) => group.hits.length > 0 || group.problem);
  const total = groups.reduce((sum, group) => sum + group.hits.length, 0);
  const waiting = query.length >= 2 && (results.isFetching || text.trim() !== query);

  let overlay: React.ReactNode = null;
  if (view.kind === "match") {
    overlay = <FixMatchSheet serverId={view.serverId} itemId={view.itemId} title={view.title} kind={byID.get(view.serverId)?.kind} onClose={() => setView(view.from)} />;
  } else if (view.kind === "item" || view.kind === "person") {
    const server = byID.get(view.serverId);
    const hit = view.kind === "item" ? view.hit : undefined;
    const canMatch = metadata && view.kind === "item" && server?.health !== "offline" && (server?.kind === "plex" || server?.kind === "silo");
    overlay = (
      <Sheet
        title={view.kind === "item" ? "Media details" : view.member.name}
        onClose={() => setView({ kind: "results" })}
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
  } else if (showHistory && history.length > 0 && place) {
    overlay = (
      <div
        ref={panelRef}
        style={place}
        className="fixed z-30 overflow-y-auto overscroll-contain border-slate-200 bg-white p-2 shadow-lg max-sm:border-t sm:rounded-xl sm:border dark:border-slate-700 dark:bg-slate-900"
      >
        <p className="px-2 pb-1 pt-1 text-xs font-semibold text-slate-500">Recent searches</p>
        <ul role="listbox" aria-label="Recent searches">
          {history.map((entry) => (
            <li key={entry}>
              <button
                role="option"
                aria-selected={false}
                onClick={() => {
                  setText(entry);
                  remember(entry);
                  setShowHistory(false);
                  inputRef.current?.focus();
                }}
                className="flex min-h-11 w-full items-center gap-3 rounded-lg px-2 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800"
              >
                <Clock className="size-4 shrink-0 text-slate-400" aria-hidden="true" />
                <span className="min-w-0 flex-1 truncate">{entry}</span>
              </button>
            </li>
          ))}
        </ul>
        <div className="mt-1 border-t border-slate-200 pt-1 dark:border-slate-700">
          <button
            onClick={() => {
              clearHistory();
              setShowHistory(false);
              inputRef.current?.focus();
            }}
            className="min-h-11 w-full rounded-lg px-2 text-left text-sm text-slate-600 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800"
          >
            Clear search history
          </button>
        </div>
      </div>
    );
  } else if (text.trim() && place) {
    overlay = (
      <div
        ref={panelRef}
        style={place}
        className="fixed z-30 overflow-y-auto overscroll-contain border-slate-200 bg-white shadow-lg max-sm:border-t sm:rounded-xl sm:border dark:border-slate-700 dark:bg-slate-900"
      >
        <div className="space-y-5 p-3" aria-live="polite">
          {query.length < 2 && <p className="px-1 text-sm text-slate-500">Type at least 2 characters. Every Plex and Silo server is searched, across all its libraries.</p>}
          {waiting && <p className="px-1 text-sm text-slate-500">Searching…</p>}
          <ErrorText error={results.error} />
          {!waiting && results.data && total === 0 && groups.every((group) => !group.problem) && (
            <p className="px-1 text-sm text-slate-500">Nothing found for “{results.data.query}”.</p>
          )}
          {!waiting && groups.map((group) => (
            <ServerResults key={group.serverID} server={byID.get(group.serverID)} hits={group.hits} problem={group.problem}
              onOpen={(hit) => {
                remember(text);
                setView({ kind: "item", serverId: group.serverID, itemId: hit.id, hit });
              }} />
          ))}
        </div>
      </div>
    );
  }

  return (
    <div ref={fieldRef} className="relative min-w-0 flex-1 sm:max-w-md">
      <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-slate-400" aria-hidden="true" />
      <input
        ref={inputRef}
        type="text"
        inputMode="search"
        role="searchbox"
        value={text}
        onChange={(event) => {
          setText(event.target.value);
          setShowHistory(false);
        }}
        onKeyDown={(event) => {
          if (event.key === "Enter") remember(text);
        }}
        placeholder="Search every server"
        aria-label="Search all servers"
        autoCapitalize="none"
        autoCorrect="off"
        enterKeyHint="search"
        maxLength={100}
        className={`block min-h-11 w-full rounded-lg border border-slate-300 bg-white pl-9 ${history.length > 0 ? "pr-20" : "pr-10"} text-base focus:border-sky-500 focus:outline-none focus:ring-2 focus:ring-sky-500/40 dark:border-slate-700 dark:bg-slate-950`}
      />
      {history.length > 0 && (
        <button
          onClick={() => setShowHistory(!showHistory)}
          aria-expanded={showHistory}
          className={`absolute right-10 top-1/2 inline-flex size-9 -translate-y-1/2 items-center justify-center rounded-md hover:bg-slate-100 dark:hover:bg-slate-800 ${
            showHistory ? "text-sky-600 dark:text-sky-400" : "text-slate-500"
          }`}
          aria-label="Recent searches"
          title="Recent searches"
        >
          <Clock className="size-4" aria-hidden="true" />
        </button>
      )}
      <button
        onClick={onClose}
        className="absolute right-1 top-1/2 inline-flex size-9 -translate-y-1/2 items-center justify-center rounded-md text-slate-500 hover:bg-slate-100 dark:hover:bg-slate-800"
        aria-label="Close search"
        title="Close search"
      >
        <X className="size-4" aria-hidden="true" />
      </button>
      {/* The header's backdrop blur would hold a fixed panel inside it, so overlays go to <body>. */}
      {overlay && createPortal(overlay, document.body)}
    </div>
  );
}

/// Where the results panel sits: under the title bar, full width to the bottom on a phone, and
/// under the field (at least 28rem wide) on larger screens.
function usePanelPlace(fieldRef: React.RefObject<HTMLDivElement | null>) {
  const [place, setPlace] = useState<React.CSSProperties>();
  useEffect(() => {
    const update = () => {
      const field = fieldRef.current;
      const header = field?.closest("header");
      if (!field || !header) return;
      const top = header.getBoundingClientRect().bottom;
      if (window.innerWidth < 640) {
        setPlace({ top, left: 0, right: 0, bottom: 0 });
      } else {
        const rect = field.getBoundingClientRect();
        const width = Math.min(Math.max(rect.width, 448), window.innerWidth - 32);
        const left = Math.min(rect.left, window.innerWidth - 16 - width);
        setPlace({ top: top + 8, left, width, maxHeight: `calc(100dvh - ${top + 24}px)` });
      }
    };
    update();
    window.addEventListener("resize", update);
    return () => window.removeEventListener("resize", update);
  }, [fieldRef]);
  return place;
}

/// A title kept in two libraries on one server (a 1080p and a 4K copy) is one result naming both
/// libraries; it opens the first copy the server listed.
export function groupCopies(hits: SearchHit[]): (SearchHit & { libraries: string[] })[] {
  const groups = new Map<string, SearchHit & { libraries: string[] }>();
  for (const hit of hits) {
    const key = [hit.kind, hit.title.toLowerCase(), hit.subtitle?.toLowerCase() ?? "", hit.year ?? ""].join("|");
    const found = groups.get(key);
    if (found) {
      if (hit.library && !found.libraries.includes(hit.library)) found.libraries.push(hit.library);
    } else {
      groups.set(key, { ...hit, libraries: hit.library ? [hit.library] : [] });
    }
  }
  return [...groups.values()];
}

function ServerResults({ server, hits: all, problem, onOpen }: { server?: ServerStatus; hits: SearchHit[]; problem?: string; onOpen: (hit: SearchHit) => void }) {
  const hits = groupCopies(all);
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
                  {[kindLabel[hit.kind], hit.subtitle, hit.year, hit.libraries.join(", ")].filter(Boolean).join(" · ")}
                </span>
              </span>
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}
