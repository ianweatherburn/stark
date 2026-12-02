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
/// Whether Now Playing ends with "You might like to try…" (recently added shows and movies).
export const suggestionsKey = "stark.nowPlaying.suggestions";
/// Whether that section is open; its separator line closes and opens it.
export const suggestionsOpenKey = "stark.nowPlaying.suggestionsOpen";
