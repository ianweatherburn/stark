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

function forget(key: string) {
  try {
    localStorage.removeItem(key);
  } catch {
    // Nothing stored.
  }
  memory.delete(key);
  listeners.forEach((listener) => listener());
}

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

/// Several remembered on/off choices read together, for Expand all / Collapse all over a list of
/// folding sections. Each key keeps its own fallback.
export function useFlagGroup(entries: { key: string; fallback: boolean }[]): { anyOpen: boolean; setAll: (open: boolean) => void } {
  const raw = useSyncExternalStore(subscribe, () => entries.map(({ key }) => memory.get(key) ?? read(key) ?? "").join("|"));
  const values = raw.split("|");
  const anyOpen = entries.some(({ fallback }, index) => (values[index] === "1" ? true : values[index] === "0" ? false : fallback));
  return { anyOpen, setAll: (open: boolean) => entries.forEach(({ key }) => write(key, open ? "1" : "0")) };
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
/// Whether Now Playing ends with "Media" (rows of shows and movies). The key predates the name.
export const suggestionsKey = "stark.nowPlaying.suggestions";
/// Whether that section is open; its separator line closes and opens it.
export const suggestionsOpenKey = "stark.nowPlaying.suggestionsOpen";

/// Media rows on Now Playing: how many posters each row shows, and how each is sorted. Settings
/// sets the default sort; a sort picked on Now Playing is remembered until Settings changes it.
export const mediaCountKey = "stark.media.count";
export const mediaCounts = ["5", "10", "20", "30"] as const;
export type MediaKind = "show" | "movie";
export type MediaSortField = "lastEpisode" | "added" | "released" | "rating";
export type MediaSort = `${MediaSortField}:${"desc" | "asc"}`;
export const mediaSortFields: Record<MediaKind, readonly MediaSortField[]> = {
  show: ["lastEpisode", "added", "released", "rating"],
  movie: ["added", "released", "rating"],
};
export const mediaSortLabels: Record<MediaSortField, string> = {
  lastEpisode: "Last episode added",
  added: "Date added",
  released: "Release date",
  rating: "Rating",
};
export const mediaSortDefaults: Record<MediaKind, MediaSort> = { show: "lastEpisode:desc", movie: "added:desc" };
export const mediaSorts = (kind: MediaKind): MediaSort[] =>
  mediaSortFields[kind].flatMap((field) => [`${field}:desc` as MediaSort, `${field}:asc` as MediaSort]);
const mediaDefaultKey = (kind: MediaKind) => `stark.media.defaultSort.${kind}`;
const mediaSortKey = (kind: MediaKind) => `stark.media.sort.${kind}`;

/// The default sort for a Media row, as Settings sets it. Changing it also resets the row.
export function useMediaDefaultSort(kind: MediaKind): [MediaSort, (value: MediaSort) => void] {
  const [value, setValue] = useChoice(mediaDefaultKey(kind), mediaSorts(kind), mediaSortDefaults[kind]);
  return [value, (next: MediaSort) => { setValue(next); forget(mediaSortKey(kind)); }];
}

/// A Media row's sort: the last one picked on Now Playing, else the default from Settings.
export function useMediaSort(kind: MediaKind): [MediaSort, (value: MediaSort) => void] {
  const [fallback] = useMediaDefaultSort(kind);
  return useChoice(mediaSortKey(kind), mediaSorts(kind), fallback);
}

/// Insights > Library > a library's titles: the sort, remembered per kind of library.
export type LibrarySortField = "title" | MediaSortField;
export type LibrarySort = `${LibrarySortField}:${"desc" | "asc"}`;
export const librarySortLabels: Record<LibrarySortField, string> = { title: "Title", ...mediaSortLabels };
export const librarySortFields = (kind: string): LibrarySortField[] =>
  kind === "show" ? ["title", "lastEpisode", "added", "released", "rating"] : ["title", "added", "released", "rating"];
export const librarySorts = (kind: string): LibrarySort[] =>
  librarySortFields(kind).flatMap((field) => [`${field}:asc` as LibrarySort, `${field}:desc` as LibrarySort]);
export const librarySortKey = (kind: string) => `stark.library.sort.${kind}`;

/// Insights > Stats > Ratings: the title list's sort, remembered separately for all ratings and
/// for one star rating picked.
export const ratedSortKey = (picked: boolean) => `stark.ratings.sort.${picked ? "picked" : "all"}`;

/// Whether the desktop sidebar shows icons only.
export const sidebarCollapsedKey = "stark.sidebar.collapsed";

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
