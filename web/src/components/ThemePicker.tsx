import { Monitor, Moon, Sun } from "lucide-react";
import { setTheme, useTheme, type ThemeChoice } from "../lib/theme";

const options: { value: ThemeChoice; label: string; icon: typeof Sun }[] = [
  { value: "auto", label: "Auto", icon: Monitor },
  { value: "light", label: "Light", icon: Sun },
  { value: "dark", label: "Dark", icon: Moon },
];

/// Segmented Auto / Light / Dark control, used in Settings.
export function ThemePicker() {
  const { choice } = useTheme();
  return (
    <div role="radiogroup" aria-label="Appearance" className="inline-flex rounded-lg border border-slate-200 bg-slate-100 p-1 dark:border-slate-800 dark:bg-slate-950">
      {options.map(({ value, label, icon: Icon }) => (
        <button
          key={value}
          role="radio"
          aria-checked={choice === value}
          onClick={() => setTheme(value)}
          className={`inline-flex min-h-10 items-center gap-2 rounded-md px-3 text-sm font-medium ${
            choice === value
              ? "bg-white text-slate-950 shadow-sm dark:bg-slate-800 dark:text-white"
              : "text-slate-600 hover:text-slate-950 dark:text-slate-400 dark:hover:text-white"
          }`}
        >
          <Icon className="size-4" aria-hidden="true" />
          {label}
        </button>
      ))}
    </div>
  );
}

/// One-tap header button that cycles Auto → Light → Dark.
export function ThemeCycleButton() {
  const { choice } = useTheme();
  const index = options.findIndex((option) => option.value === choice);
  const next = options[(index + 1) % options.length];
  const Icon = options[index].icon;
  return (
    <button
      onClick={() => setTheme(next.value)}
      title={`Appearance: ${options[index].label}. Switch to ${next.label}.`}
      aria-label={`Appearance: ${options[index].label}. Switch to ${next.label}.`}
      className="inline-flex size-11 shrink-0 items-center justify-center rounded-lg text-slate-600 hover:bg-slate-100 dark:text-slate-400 dark:hover:bg-slate-800"
    >
      <Icon className="size-5" aria-hidden="true" />
    </button>
  );
}
