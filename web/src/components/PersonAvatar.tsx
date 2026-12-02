import { useState } from "react";
import { avatarUrl } from "../lib/api";

/// A person's picture from Plex or Silo, through Stark, falling back to their initial.
export function PersonAvatar({ personId, name, size = "size-10", text = "text-base", hasAvatar = true, src }: {
  personId?: number;
  /// Another address for the picture, such as the profile picker's.
  src?: string;
  name: string;
  size?: string;
  text?: string;
  /// False when Stark knows there is no picture, to skip asking.
  hasAvatar?: boolean;
}) {
  const [failed, setFailed] = useState(false);
  const initial = name.trim().charAt(0).toUpperCase() || "?";
  if (personId !== undefined && hasAvatar && !failed) {
    return (
      <img
        src={src ?? avatarUrl(personId)}
        alt=""
        loading="lazy"
        onError={() => setFailed(true)}
        className={`${size} shrink-0 rounded-full bg-slate-100 object-cover dark:bg-slate-800`}
      />
    );
  }
  return (
    <span className={`flex ${size} shrink-0 items-center justify-center rounded-full bg-slate-100 ${text} font-semibold text-slate-700 dark:bg-slate-800 dark:text-slate-200`} aria-hidden="true">
      {initial}
    </span>
  );
}
