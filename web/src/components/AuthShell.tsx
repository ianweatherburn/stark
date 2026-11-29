import type { ReactNode } from "react";
import { ThemeCycleButton } from "./ThemePicker";

/// Centered card used by setup and sign-in, before the main layout exists.
export function AuthShell({ title, subtitle, children }: { title: string; subtitle?: ReactNode; children: ReactNode }) {
  return (
    <div className="relative flex min-h-dvh items-center justify-center px-4 py-[max(2rem,env(safe-area-inset-top))]">
      <div className="absolute right-3 top-[max(0.75rem,env(safe-area-inset-top))]">
        <ThemeCycleButton />
      </div>
      <div className="w-full max-w-sm">
        <div className="mb-6 flex flex-col items-center gap-3 text-center">
          <img src="/icon.svg" alt="" className="size-12" />
          <h1 className="text-2xl font-semibold">{title}</h1>
          {subtitle && <p className="text-sm text-slate-600 dark:text-slate-400">{subtitle}</p>}
        </div>
        <div className="rounded-xl border border-slate-200 bg-white p-5 shadow-sm dark:border-slate-800 dark:bg-slate-900">{children}</div>
      </div>
    </div>
  );
}
