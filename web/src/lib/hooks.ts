import { useEffect, useSyncExternalStore } from "react";
import { useInfiniteQuery, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, type Permission, type ServerActivity, type ServerStatus, type StatsPeriod } from "./api";

/// All configured servers, kept live by the server's event stream.
export function useServers() {
  return useQuery({ queryKey: ["servers"], queryFn: api.servers, refetchInterval: 60_000 });
}

/// Keeps server status, Now Playing and Events live through one event stream per browser tab.
/// The stream is open only while the tab is visible: Stark checks the media servers often only
/// while someone is looking (or a stream alert is on), so a hidden tab shouldn't keep it busy.
export function useLiveUpdates() {
  const queryClient = useQueryClient();
  useEffect(() => {
    let source: EventSource | undefined;
    const open = () => {
      if (source) return;
      source = new EventSource("/api/events");
      source.addEventListener("servers", (event) => {
        try {
          queryClient.setQueryData(["servers"], JSON.parse((event as MessageEvent).data) as { servers: ServerStatus[] });
        } catch {
          // Ignore a malformed event; the next one or the periodic refetch corrects it.
        }
      });
      source.addEventListener("activity", (event) => {
        try {
          queryClient.setQueryData(["activity"], JSON.parse((event as MessageEvent).data) as { servers: ServerActivity[] });
        } catch {
          // As above.
        }
      });
      source.addEventListener("alerts", () => {
        // The stream carries every server's events; each Events view reads its own filter again.
        void queryClient.invalidateQueries({ queryKey: ["events"] });
      });
    };
    const close = () => {
      source?.close();
      source = undefined;
    };
    const onVisibility = () => {
      if (document.visibilityState === "visible") {
        open();
        // Catch up on anything that changed while hidden.
        void queryClient.invalidateQueries({ queryKey: ["activity"] });
        void queryClient.invalidateQueries({ queryKey: ["servers"] });
      } else {
        close();
      }
    };
    if (document.visibilityState === "visible") open();
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      document.removeEventListener("visibilitychange", onVisibility);
      close();
    };
  }, [queryClient]);
}

/// Now Playing for every server. Live through the event stream that `useServers` opens.
export function useActivity() {
  return useQuery({ queryKey: ["activity"], queryFn: api.activity, refetchInterval: 30_000 });
}

/// Recent alerts on the Events page. Live through the same event stream.
/// Events a page at a time, newest first; the first page refreshes every minute.
export function useEvents(serverId?: string, period: StatsPeriod = "all") {
  return useInfiniteQuery({
    queryKey: ["events", serverId ?? "all", period],
    queryFn: ({ pageParam }) => api.events(serverId, period, pageParam),
    initialPageParam: undefined as number | undefined,
    getNextPageParam: (last) => last.next,
    refetchInterval: 60_000,
  });
}

// Which server the pages show, remembered per browser and shared by every page. Storage can be
// unavailable in private windows, so every access is guarded.
//
// Two values are kept: the choice ("all" or a server id), which pages that can combine servers
// use, and the last single server chosen, which pages that show one server at a time use when
// the choice is "all". Picking a server sets both; picking All servers sets only the choice.
const activeKey = "stark.activeServer";
const choiceKey = "stark.serverChoice";
const listeners = new Set<() => void>();

const memory = new Map<string, string | null>();

function readKey(key: string): string | null {
  if (memory.has(key)) return memory.get(key) ?? null;
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function readActive(): string | null {
  return readKey(activeKey);
}

function readChoice(): string | null {
  return readKey(choiceKey);
}

function writeKey(key: string, value: string | null) {
  memory.set(key, value);
  try {
    if (value) localStorage.setItem(key, value);
    else localStorage.removeItem(key);
  } catch {
    // Not persisted; this page still uses the value until it reloads.
  }
}

/// Shows one server on every page.
export function setActiveServer(id: string | null) {
  writeKey(activeKey, id);
  writeKey(choiceKey, id);
  listeners.forEach((listener) => listener());
}

/// "all" or a server id, from the Server control on any page.
export function setServerChoice(value: string) {
  if (value === "all") writeKey(choiceKey, "all");
  else {
    writeKey(activeKey, value);
    writeKey(choiceKey, value);
  }
  listeners.forEach((listener) => listener());
}

function subscribeChoice(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/// The shared choice for pages that can show every server: "all" or a server that exists.
export function useServerChoice(servers: ServerStatus[] | undefined): "all" | string {
  const choice = useSyncExternalStore(subscribeChoice, readChoice, () => null);
  if (!servers || servers.length < 2) return servers?.[0]?.id ?? "all";
  if (choice && choice !== "all" && servers.some((server) => server.id === choice)) return choice;
  return "all";
}

/// The one server shown on pages that show one at a time: the last single server chosen.
export function useActiveServer(servers: ServerStatus[] | undefined): ServerStatus | undefined {
  const id = useSyncExternalStore(subscribeChoice, readActive, () => null);
  if (!servers || servers.length === 0) return undefined;
  return servers.find((server) => server.id === id) ?? servers[0];
}

/// Whoever is using Stark. Admins can use everything; everyone else only what an admin opened.
export function useMe() {
  return useQuery({ queryKey: ["me"], queryFn: api.me, staleTime: 60_000 });
}

/// True when the signed-in user may use an admin-only function. While loading, false, so
/// controls never flash for someone who can't use them.
export function useCan(permission?: Permission | "admin"): boolean {
  const me = useMe().data;
  if (!me?.signedIn) return false;
  if (me.admin) return true;
  if (!permission || permission === "admin") return false;
  return me.can?.includes(permission) ?? false;
}
