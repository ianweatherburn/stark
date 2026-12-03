import { useEffect, useRef, type ReactNode } from "react";
import { Info } from "lucide-react";

/// A small ⓘ next to a heading that opens a short note in a popover. Tap or click to open; tap
/// outside or press Escape to close. Used for notes that would otherwise sit at the bottom of a page.
export function InfoTip({ label, children }: { label: string; children: ReactNode }) {
  const ref = useRef<HTMLDetailsElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  // Keep the panel on screen: shift it left when the ⓘ sits near the right edge (phones).
  const place = () => {
    const details = ref.current;
    const box = panel.current;
    if (!details?.open || !box) return;
    box.style.left = "0px";
    const start = details.getBoundingClientRect().left;
    const overflow = start + box.offsetWidth - (window.innerWidth - 16);
    if (overflow > 0) box.style.left = `${-Math.min(overflow, start - 16)}px`;
  };
  useEffect(() => {
    const onDown = (event: MouseEvent) => {
      if (ref.current?.open && !ref.current.contains(event.target as Node)) ref.current.open = false;
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape" && ref.current) ref.current.open = false;
    };
    document.addEventListener("mousedown", onDown);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onDown);
      document.removeEventListener("keydown", onKey);
    };
  }, []);
  return (
    <details ref={ref} className="relative inline-block" onToggle={place}>
      <summary
        aria-label={label}
        title={label}
        className="inline-flex size-8 cursor-pointer list-none items-center justify-center rounded-full text-slate-500 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800 dark:hover:text-slate-200 [&::-webkit-details-marker]:hidden"
      >
        <Info className="size-4" aria-hidden="true" />
      </summary>
      <div
        ref={panel}
        role="note"
        className="absolute left-0 z-20 mt-1 w-72 max-w-[calc(100vw-2rem)] space-y-2 rounded-xl border border-slate-200 bg-white p-3 text-sm text-slate-600 shadow-lg dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300"
      >
        {children}
      </div>
    </details>
  );
}
