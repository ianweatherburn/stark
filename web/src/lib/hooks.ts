import { useEffect, useSyncExternalStore } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { api, type ServerActivity, type ServerStatus } from "./api";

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
export function useEvents(serverId?: string) {
  return useQuery({ queryKey: ["events", serverId ?? "all"], queryFn: () => api.events(serverId), refetchInterval: 60_000 });
}

// The server the person is looking at, remembered per browser. Storage can be unavailable in
// private windows, so every access is guarded.
const activeKey = "stark.activeServer";
const listeners = new Set<() => void>();

function readActive(): string | null {
  try {
    return localStorage.getItem(activeKey);
  } catch {
    return null;
  }
}

export function setActiveServer(id: string | null) {
  try {
    if (id) localStorage.setItem(activeKey, id);
    else localStorage.removeItem(activeKey);
  } catch {
    // Not persisted; still update listeners for this page.
  }
  listeners.forEach((listener) => listener());
}

export function useActiveServer(servers: ServerStatus[] | undefined): ServerStatus | undefined {
  const id = useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    readActive,
    () => null,
  );
  if (!servers || servers.length === 0) return undefined;
  return servers.find((server) => server.id === id) ?? servers[0];
}
