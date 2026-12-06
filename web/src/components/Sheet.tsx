import { useEffect, useRef, type ReactNode } from "react";
import { ArrowLeft, X } from "lucide-react";

export const iconButton = "inline-flex size-11 shrink-0 items-center justify-center rounded-lg hover:bg-slate-100 dark:hover:bg-slate-800";

/// A panel over the page: a sheet from the bottom on phones, a dialog on wider screens. Escape
/// and the backdrop close it; `onBack` shows a Back button; `action` sits at the top right.
export function Sheet({
  title,
  onClose,
  onBack,
  action,
  children,
  footer,
  scrollKey,
}: {
  title: string;
  onClose: () => void;
  onBack?: () => void;
  action?: ReactNode;
  children: ReactNode;
  footer?: ReactNode;
  /// Scrolls back to the top when this changes, such as on a new view.
  scrollKey?: string | number;
}) {
  const closeRef = useRef<HTMLButtonElement>(null);
  const scrollRef = useRef<HTMLDivElement>(null);
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;
  useEffect(() => {
    closeRef.current?.focus();
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && onCloseRef.current();
    window.addEventListener("keydown", onKey);
    const unlock = lockPageScroll();
    return () => {
      window.removeEventListener("keydown", onKey);
      unlock();
    };
  }, []);
  useEffect(() => {
    scrollRef.current?.scrollTo({ top: 0 });
  }, [scrollKey]);
  return (
    <div className="fixed inset-0 z-30 flex items-end justify-center bg-slate-950/60 sm:items-center sm:p-6" onClick={onClose}>
      <div
        role="dialog"
        aria-modal="true"
        aria-label={title}
        onClick={(event) => event.stopPropagation()}
        className="flex max-h-[92dvh] w-full max-w-xl flex-col overflow-hidden rounded-t-2xl bg-white shadow-xl sm:rounded-2xl dark:bg-slate-900"
      >
        <div className="flex shrink-0 items-center gap-1 border-b border-slate-200 bg-white/95 px-2 py-1.5 backdrop-blur dark:border-slate-800 dark:bg-slate-900/95">
          {onBack ? (
            <button onClick={onBack} className={iconButton} aria-label="Back">
              <ArrowLeft className="size-5" aria-hidden="true" />
            </button>
          ) : (
            <span className="size-11 shrink-0" aria-hidden="true" />
          )}
          <h2 className="min-w-0 flex-1 truncate text-center text-base font-semibold">{title}</h2>
          {action}
          <button ref={closeRef} onClick={onClose} className={iconButton} aria-label="Close">
            <X className="size-5" aria-hidden="true" />
          </button>
        </div>
        <div ref={scrollRef} className="min-h-0 flex-1 overflow-y-auto">
          {children}
        </div>
        {footer && (
          <div className="shrink-0 border-t border-slate-200 px-4 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 dark:border-slate-800">{footer}</div>
        )}
        {!footer && <div className="shrink-0 pb-[env(safe-area-inset-bottom)]" />}
      </div>
    </div>
  );
}

/// A small menu under a top-right icon button, for filters.
export function MenuButton({ label, icon, badge, bare, width = "w-64", children }: {
  label: string;
  icon: ReactNode;
  badge?: boolean;
  /// The open menu's width and position classes.
  width?: string;
  /// No border, for a "…" menu on a card.
  bare?: boolean;
  children: (close: () => void) => ReactNode;
}) {
  const ref = useRef<HTMLDetailsElement>(null);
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
  const close = () => {
    if (ref.current) ref.current.open = false;
  };
  return (
    <details ref={ref} className={width.includes("fixed") ? "sm:relative" : "relative"}>
      <summary
        aria-label={label}
        title={label}
        className={`${iconButton} relative cursor-pointer list-none ${bare ? "text-slate-500" : "border border-slate-300 dark:border-slate-700"} [&::-webkit-details-marker]:hidden`}
      >
        {icon}
        {badge && <span className="absolute right-1.5 top-1.5 size-2 rounded-full bg-sky-600 dark:bg-sky-400" aria-hidden="true" />}
      </summary>
      <div className={`absolute right-0 z-20 mt-2 ${width} max-w-[calc(100vw-2rem)] rounded-xl border border-slate-200 bg-white p-2 shadow-lg dark:border-slate-700 dark:bg-slate-900`}>
        {children(close)}
      </div>
    </details>
  );
}

/// One action in a MenuButton list.
export function MenuAction({ icon, onSelect, disabled, danger, hint, children }: {
  icon: ReactNode;
  onSelect: () => void;
  disabled?: boolean;
  danger?: boolean;
  /// Why the action is unavailable, or a short note.
  hint?: string;
  children: ReactNode;
}) {
  return (
    <button
      role="menuitem"
      onClick={onSelect}
      disabled={disabled}
      title={hint}
      className={`flex min-h-11 w-full items-center gap-3 rounded-lg px-3 text-left text-sm disabled:opacity-40 ${
        danger ? "text-rose-700 hover:bg-rose-50 dark:text-rose-300 dark:hover:bg-rose-500/10" : "hover:bg-slate-50 dark:hover:bg-slate-800"
      }`}
    >
      <span className="shrink-0 [&>svg]:size-4" aria-hidden="true">{icon}</span>
      <span className="min-w-0 flex-1">
        {children}
        {hint && disabled && <span className="block text-xs text-slate-500">{hint}</span>}
      </span>
    </button>
  );
}

/// One choice in a MenuButton list.
export function MenuChoice({ selected, onSelect, children }: { selected: boolean; onSelect: () => void; children: ReactNode }) {
  return (
    <button
      role="menuitemradio"
      aria-checked={selected}
      onClick={onSelect}
      className={`flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm ${
        selected ? "bg-sky-50 font-semibold text-sky-800 dark:bg-sky-500/15 dark:text-sky-200" : "hover:bg-slate-50 dark:hover:bg-slate-800"
      }`}
    >
      <span className={`size-2 shrink-0 rounded-full ${selected ? "bg-sky-600 dark:bg-sky-400" : "bg-transparent"}`} aria-hidden="true" />
      {children}
    </button>
  );
}

export function MenuHeading({ children }: { children: ReactNode }) {
  return <p className="px-3 pb-1 pt-2 text-xs font-semibold uppercase tracking-wide text-slate-500">{children}</p>;
}

/// Stops the page behind a sheet from scrolling: the document on larger screens, and <main> in the
/// phone layout, where it is the scroller. Returns the undo.
export function lockPageScroll(): () => void {
  const scroller = document.getElementById("stark-scroll");
  const main = scroller && getComputedStyle(scroller).overflowY === "auto" ? scroller : null;
  const body = document.body.style.overflow;
  const page = main?.style.overflow ?? "";
  document.body.style.overflow = "hidden";
  if (main) main.style.overflow = "hidden";
  return () => {
    document.body.style.overflow = body;
    if (main) main.style.overflow = page;
  };
}
