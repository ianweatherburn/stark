import { useId, type ReactNode } from "react";
import { ChevronDown, ChevronsDownUp, ChevronsUpDown } from "lucide-react";
import { useFlag } from "../lib/preferences";

/// A settings group that opens and closes, remembered per browser.
export function Section({ id, title, summary, defaultOpen = false, children }: { id: string; title: string; summary?: string; defaultOpen?: boolean; children: ReactNode }) {
  const [open, setOpen] = useFlag(`stark.settings.${id}`, defaultOpen);
  const panel = useId();
  return (
    <section className="rounded-xl border border-slate-200 bg-white shadow-sm dark:border-slate-800 dark:bg-slate-900">
      <h2>
        <button
          onClick={() => setOpen(!open)}
          aria-expanded={open}
          aria-controls={panel}
          className="flex min-h-14 w-full items-center gap-3 rounded-xl px-4 py-3 text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500"
        >
          <span className="min-w-0 flex-1">
            <span className="block text-base font-semibold">{title}</span>
            {summary && <span className="block truncate text-sm font-normal text-slate-500">{summary}</span>}
          </span>
          <ChevronDown className={`size-5 shrink-0 text-slate-500 transition-transform ${open ? "rotate-180" : ""}`} aria-hidden="true" />
        </button>
      </h2>
      <div id={panel} hidden={!open} className="space-y-4 border-t border-slate-200 px-4 py-4 dark:border-slate-800">
        {open && children}
      </div>
    </section>
  );
}

/// Expand all / Collapse all for a page's folding sections: the same round button as Insights.
export function FoldAllButton({ anyOpen, onToggle, what = "sections", small = false }: { anyOpen: boolean; onToggle: (open: boolean) => void; what?: string; small?: boolean }) {
  const Icon = anyOpen ? ChevronsDownUp : ChevronsUpDown;
  return (
    <button
      type="button"
      onClick={() => onToggle(!anyOpen)}
      aria-label={anyOpen ? `Collapse all ${what}` : `Expand all ${what}`}
      title={anyOpen ? "Collapse all" : "Expand all"}
      className={`inline-flex ${small ? "size-9" : "size-10"} shrink-0 items-center justify-center rounded-full border border-slate-300 text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-300 dark:hover:bg-slate-800`}
    >
      <Icon className={small ? "size-4" : "size-5"} aria-hidden="true" />
    </button>
  );
}
