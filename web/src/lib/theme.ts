import { useSyncExternalStore } from "react";

// Light, dark, or follow the device ("auto"). Remembered per browser; storage can be unavailable
// in private windows, so every access is guarded. public/theme-init.js applies the same rule
// before the app loads.

export type ThemeChoice = "auto" | "light" | "dark";

const key = "stark.theme";
const listeners = new Set<() => void>();
const media = window.matchMedia("(prefers-color-scheme: dark)");
let current: ThemeChoice = read();

function read(): ThemeChoice {
  try {
    const value = localStorage.getItem(key);
    return value === "light" || value === "dark" ? value : "auto";
  } catch {
    return "auto";
  }
}

function apply() {
  const dark = current === "dark" || (current === "auto" && media.matches);
  const root = document.documentElement;
  root.classList.toggle("dark", dark);
  root.style.colorScheme = dark ? "dark" : "light";
}

export function startTheme() {
  apply();
  media.addEventListener("change", () => {
    if (current === "auto") apply();
    listeners.forEach((listener) => listener());
  });
}

export function setTheme(choice: ThemeChoice) {
  current = choice;
  try {
    if (choice === "auto") localStorage.removeItem(key);
    else localStorage.setItem(key, choice);
  } catch {
    // Not remembered; still applies to this page.
  }
  apply();
  listeners.forEach((listener) => listener());
}

const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => listeners.delete(listener);
};

/// The saved choice, and whether the page is dark right now.
export function useTheme(): { choice: ThemeChoice; dark: boolean } {
  const choice = useSyncExternalStore(subscribe, () => current, () => "auto" as ThemeChoice);
  const dark = useSyncExternalStore(subscribe, () => current === "dark" || (current === "auto" && media.matches), () => false);
  return { choice, dark };
}
