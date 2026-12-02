import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Star, StarHalf, X } from "lucide-react";
import { api, type RatingContext, type RatingParent } from "../lib/api";

/// "3.5 stars" from Stark's 1 to 10 scale.
export function starsLabel(rating: number): string {
  const stars = rating / 2;
  return `${stars} ${stars === 1 ? "star" : "stars"}`;
}

/// Five stars, each with a half: 1 to 10, like Plex and Silo.
export function Stars({ value, size = "size-4" }: { value?: number | null; size?: string }) {
  const rating = value ?? 0;
  return (
    <span className="inline-flex items-center" aria-hidden="true">
      {[1, 2, 3, 4, 5].map((star) => {
        const full = rating >= star * 2;
        const half = !full && rating === star * 2 - 1;
        return (
          <span key={star} className={`relative inline-block ${size}`}>
            <Star className={`absolute inset-0 ${size} text-slate-300 dark:text-slate-600`} strokeWidth={1.75} />
            {full && <Star className={`absolute inset-0 ${size} fill-amber-400 text-amber-500 dark:fill-amber-300 dark:text-amber-300`} strokeWidth={1.75} />}
            {half && <StarHalf className={`absolute inset-0 ${size} fill-amber-400 text-amber-500 dark:fill-amber-300 dark:text-amber-300`} strokeWidth={1.75} />}
          </span>
        );
      })}
    </span>
  );
}

/// Tap or click a star to rate: the left half of a star gives half a star. Arrow keys move by
/// half a star. Taps never reach the card behind the stars.
export function StarInput({ value, onChange, disabled, size = "size-6", label }: {
  value?: number | null;
  onChange: (rating: number | null) => void;
  disabled?: boolean;
  size?: string;
  label: string;
}) {
  const [hover, setHover] = useState<number | null>(null);
  const ref = useRef<HTMLDivElement>(null);
  const current = value ?? 0;

  function ratingAt(event: PointerEvent<HTMLDivElement>): number {
    const box = ref.current?.getBoundingClientRect();
    if (!box || box.width === 0) return current;
    const fraction = Math.min(0.9999, Math.max(0, (event.clientX - box.left) / box.width));
    return Math.max(1, Math.ceil(fraction * 10));
  }

  function onKey(event: KeyboardEvent<HTMLDivElement>) {
    let next: number | null = null;
    if (event.key === "ArrowRight" || event.key === "ArrowUp") next = Math.min(10, current + 1);
    else if (event.key === "ArrowLeft" || event.key === "ArrowDown") next = Math.max(1, current - 1);
    else if (event.key === "Home") next = 1;
    else if (event.key === "End") next = 10;
    else if (event.key === "Delete" || event.key === "Backspace") {
      event.preventDefault();
      event.stopPropagation();
      if (current) onChange(null);
      return;
    }
    if (next === null) return;
    event.preventDefault();
    event.stopPropagation();
    onChange(next);
  }

  return (
    <span className="inline-flex items-center gap-1" onClick={(event) => event.stopPropagation()}>
      <div
        ref={ref}
        role="slider"
        tabIndex={disabled ? -1 : 0}
        aria-label={label}
        aria-valuemin={0}
        aria-valuemax={10}
        aria-valuenow={current}
        aria-valuetext={current ? starsLabel(current) : "Not rated"}
        aria-disabled={disabled}
        onPointerMove={(event) => !disabled && event.pointerType === "mouse" && setHover(ratingAt(event))}
        onPointerLeave={() => setHover(null)}
        onClick={(event) => {
          event.stopPropagation();
          event.preventDefault();
          if (disabled) return;
          onChange(ratingAt(event as unknown as PointerEvent<HTMLDivElement>));
        }}
        onKeyDown={onKey}
        className={`-my-1 rounded-md py-1 outline-none focus-visible:ring-2 focus-visible:ring-sky-500 ${disabled ? "cursor-wait opacity-60" : "cursor-pointer"}`}
      >
        <Stars value={hover ?? current} size={size} />
      </div>
      {current > 0 && !disabled && (
        <button
          type="button"
          onClick={(event) => {
            event.stopPropagation();
            onChange(null);
          }}
          className="flex size-8 items-center justify-center rounded-md text-slate-400 hover:bg-slate-100 hover:text-slate-700 dark:hover:bg-slate-800 dark:hover:text-slate-200"
          aria-label="Clear rating"
          title="Clear rating"
        >
          <X className="size-3.5" aria-hidden="true" />
        </button>
      )}
    </span>
  );
}

/// Your rating of a title on a server: read from Stark (no server is asked) and set on the server.
export function TitleRating({ serverId, itemId, initial, size, compact, context, label = "Your rating" }: {
  serverId: string;
  itemId: string;
  /// The rating the server just reported, when known (Media details).
  initial?: number | null;
  size?: string;
  compact?: boolean;
  /// For a season or show: what Stark keeps with the rating.
  context?: RatingContext;
  label?: string;
}) {
  const queryClient = useQueryClient();
  const key = ["rating", serverId, itemId];
  // Read from Stark only, so it's cheap to ask again each time a title opens.
  const query = useQuery({
    queryKey: key,
    queryFn: () => api.rating(serverId, itemId),
    staleTime: 0,
    enabled: initial === undefined,
  });
  const save = useMutation({
    mutationFn: (rating: number | null) => api.setRating(serverId, itemId, rating, context),
    onMutate: (rating) => queryClient.setQueryData(key, { serverID: serverId, itemID: itemId, rating: rating ?? undefined }),
    onSuccess: (data) => {
      queryClient.setQueryData(key, data);
      queryClient.invalidateQueries({ queryKey: ["stats", "ratings"] });
    },
    onError: () => queryClient.invalidateQueries({ queryKey: key }),
  });
  // Each new report from the server (Media details) wins over what was remembered; a rating set
  // here afterwards wins until the server reports again.
  useEffect(() => {
    if (initial === undefined) return;
    queryClient.setQueryData(["rating", serverId, itemId], { serverID: serverId, itemID: itemId, rating: initial ?? undefined });
  }, [initial, queryClient, serverId, itemId]);
  const value = query.data !== undefined ? query.data.rating : initial;
  return (
    <span className="inline-flex flex-wrap items-center gap-x-2">
      <StarInput value={value} onChange={(rating) => save.mutate(rating)} disabled={save.isPending} size={size} label={label} />
      {!compact && (
        <span className="text-xs text-slate-500" aria-live="polite">
          {save.isError ? "Couldn't save the rating." : save.isPending ? "Saving…" : value ? starsLabel(value) : "Not rated"}
        </span>
      )}
    </span>
  );
}

/// An episode's own stars, then its season's and its show's, each on a labelled row.
export function EpisodeRatings({ serverId, itemId, initial, parents, size = "size-5" }: {
  serverId: string;
  itemId: string;
  initial?: number | null;
  parents: RatingParent[];
  size?: string;
}) {
  const rows: { key: string; label: string; aria: string; id: string; initial?: number | null; context?: RatingContext }[] = [
    { key: "episode", label: "Episode", aria: "Your rating of this episode", id: itemId, initial },
    ...parents.map((parent) => ({
      key: parent.kind,
      label: parent.kind === "season" ? (parent.season !== undefined ? `Season ${parent.season}` : parent.title) : "Show",
      aria: parent.kind === "season" ? `Your rating of ${parent.title}` : `Your rating of ${parent.title}`,
      id: parent.id,
      // The show's rating comes with Media details; a season's is Stark's copy.
      initial: parent.kind === "show" && initial !== undefined ? (parent.userRating ?? null) : undefined,
      context: { kind: parent.kind, title: parent.title, showTitle: parent.showTitle, season: parent.season },
    })),
  ];
  return (
    <div className="grid grid-cols-[auto_1fr] items-center gap-x-3 gap-y-1">
      {rows.map((row) => (
        <div key={row.key} className="contents">
          <span className="text-xs font-medium text-slate-500">{row.label}</span>
          <TitleRating serverId={serverId} itemId={row.id} initial={row.initial} size={size} compact context={row.context} label={row.aria} />
        </div>
      ))}
    </div>
  );
}
