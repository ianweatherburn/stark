import { useEffect, useSyncExternalStore } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { api, type ServerStatus } from "./api";

/// All configured servers, kept live by the server's event stream.
export function useServers() {
  const queryClient = useQueryClient();
  const query = useQuery({ queryKey: ["servers"], queryFn: api.servers, refetchInterval: 60_000 });

  useEffect(() => {
    const source = new EventSource("/api/events");
    source.addEventListener("servers", (event) => {
      try {
        const data = JSON.parse((event as MessageEvent).data) as { servers: ServerStatus[] };
        queryClient.setQueryData(["servers"], data);
      } catch {
        // Ignore a malformed event; the next one or the periodic refetch corrects it.
      }
    });
    return () => source.close();
  }, [queryClient]);

  return query;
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
