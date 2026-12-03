import { useSyncExternalStore } from "react";
const key = "stark.theme";
const listeners = new Set();
const media = window.matchMedia("(prefers-color-scheme: dark)");
let current = read();
function read() {
    try {
        const value = localStorage.getItem(key);
        return value === "light" || value === "dark" ? value : "auto";
    }
    catch {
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
        if (current === "auto")
            apply();
        listeners.forEach((listener) => listener());
    });
}
export function setTheme(choice) {
    current = choice;
    try {
        if (choice === "auto")
            localStorage.removeItem(key);
        else
            localStorage.setItem(key, choice);
    }
    catch {
        // Not remembered; still applies to this page.
    }
    apply();
    listeners.forEach((listener) => listener());
}
const subscribe = (listener) => {
    listeners.add(listener);
    return () => listeners.delete(listener);
};
/// The saved choice, and whether the page is dark right now.
export function useTheme() {
    const choice = useSyncExternalStore(subscribe, () => current, () => "auto");
    const dark = useSyncExternalStore(subscribe, () => current === "dark" || (current === "auto" && media.matches), () => false);
    return { choice, dark };
}
