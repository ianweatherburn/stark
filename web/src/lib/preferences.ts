import { useSyncExternalStore } from "react";

// Display preferences remembered per browser, like the theme. Storage can be unavailable in
// private windows, so every access is guarded and the defaults always work.

const listeners = new Set<() => void>();

function read(key: string): string | null {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function write(key: string, value: string) {
  try {
    localStorage.setItem(key, value);
  } catch {
    // Not remembered, but this page still uses the value until it reloads.
  }
  memory.set(key, value);
  listeners.forEach((listener) => listener());
}

const memory = new Map<string, string>();

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/// A remembered on/off choice.
export function useFlag(key: string, fallback: boolean): [boolean, (value: boolean) => void] {
  const raw = useSyncExternalStore(subscribe, () => memory.get(key) ?? read(key));
  const value = raw === "1" ? true : raw === "0" ? false : fallback;
  return [value, (next: boolean) => write(key, next ? "1" : "0")];
}

/// A remembered choice from a fixed list of values.
export function useChoice<T extends string>(key: string, values: readonly T[], fallback: T): [T, (value: T) => void] {
  const raw = useSyncExternalStore(subscribe, () => memory.get(key) ?? read(key));
  const value = values.includes(raw as T) ? (raw as T) : fallback;
  return [value, (next: T) => write(key, next)];
}

/// Whether Now Playing cards start with Video, Audio, Container, Stream and Address showing.
export const streamDetailsKey = "stark.nowPlaying.details";
/// Whether Logs hides the API requests Silo logs, which include Stark's own reads.
export const hideRequestsKey = "stark.logs.hideRequests";
/// Whether Now Playing ends with "Just added" (recently added shows and movies).
export const suggestionsKey = "stark.nowPlaying.suggestions";
/// Whether that section is open; its separator line closes and opens it.
export const suggestionsOpenKey = "stark.nowPlaying.suggestionsOpen";

/// How many past searches the search field remembers ("0" turns history off).
export const searchHistoryLimitKey = "stark.search.historyLimit";
export const searchHistoryLimits = ["0", "5", "10", "20", "50"] as const;
const searchHistoryKey = (owner: string) => `stark.search.history.${owner}`;

function parseHistory(raw: string | null | undefined): string[] {
  try {
    const list = JSON.parse(raw ?? "[]");
    return Array.isArray(list) ? list.filter((entry): entry is string => typeof entry === "string") : [];
  } catch {
    return [];
  }
}

/// Past searches, newest first, for this browser and Stark user (`owner`), so people sharing a
/// device with profile switching each have their own. Kept up to the limit set in Settings.
export function useSearchHistory(owner: string): { history: string[]; add: (query: string) => void; clear: () => void } {
  const [limitText] = useChoice(searchHistoryLimitKey, searchHistoryLimits, "10");
  const limit = Number(limitText);
  const key = searchHistoryKey(owner);
  const raw = useSyncExternalStore(subscribe, () => memory.get(key) ?? read(key));
  const history = limit > 0 ? parseHistory(raw).slice(0, limit) : [];
  return {
    history,
    add: (query: string) => {
      const text = query.trim();
      if (limit === 0 || text.length < 2) return;
      const rest = parseHistory(memory.get(key) ?? read(key)).filter((entry) => entry.toLowerCase() !== text.toLowerCase());
      write(key, JSON.stringify([text, ...rest].slice(0, limit)));
    },
    clear: () => write(key, "[]"),
  };
}

/// Forgets every user's past searches in this browser.
export function clearAllSearchHistory() {
  try {
    for (let index = localStorage.length - 1; index >= 0; index--) {
      const key = localStorage.key(index);
      if (key?.startsWith("stark.search.history.")) write(key, "[]");
    }
  } catch {
    // Nothing stored.
  }
  for (const key of memory.keys()) if (key.startsWith("stark.search.history.")) write(key, "[]");
}
