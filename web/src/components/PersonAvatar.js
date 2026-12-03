import { jsx as _jsx } from "react/jsx-runtime";
import { useState } from "react";
import { avatarUrl } from "../lib/api";
/// A person's picture from Plex or Silo, through Stark, falling back to their initial.
export function PersonAvatar({ personId, name, size = "size-10", text = "text-base", hasAvatar = true, src }) {
    const [failed, setFailed] = useState(false);
    const initial = name.trim().charAt(0).toUpperCase() || "?";
    if (personId !== undefined && hasAvatar && !failed) {
        return (_jsx("img", { src: src ?? avatarUrl(personId), alt: "", loading: "lazy", onError: () => setFailed(true), className: `${size} shrink-0 rounded-full bg-slate-100 object-cover dark:bg-slate-800` }));
    }
    return (_jsx("span", { className: `flex ${size} shrink-0 items-center justify-center rounded-full bg-slate-100 ${text} font-semibold text-slate-700 dark:bg-slate-800 dark:text-slate-200`, "aria-hidden": "true", children: initial }));
}
