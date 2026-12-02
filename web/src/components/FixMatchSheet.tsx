import { useState, type FormEvent } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, ImageOff, Search } from "lucide-react";
import { api, type MatchChoice } from "../lib/api";
import { Button, ErrorText, Field } from "./Form";
import { Sheet } from "./Sheet";

// Fix match: the titles the server's agents find for a movie or show, and a search to look for
// another. An episode is matched through its show. Nothing changes until a result is confirmed.

export function FixMatchSheet({ serverId, itemId, title, kind, onClose }: {
  serverId: string;
  itemId: string;
  /// The title as Stark shows it, for the sheet's heading.
  title: string;
  kind?: "plex" | "silo" | "jellyfin";
  onClose: () => void;
}) {
  const queryClient = useQueryClient();
  const [search, setSearch] = useState<{ title?: string; year?: number }>({});
  const [titleField, setTitleField] = useState<string | null>(null);
  const [yearField, setYearField] = useState<string | null>(null);
  const [picked, setPicked] = useState<MatchChoice | null>(null);
  const [done, setDone] = useState<string | null>(null);

  const list = useQuery({
    queryKey: ["match", serverId, itemId, search.title ?? "", search.year ?? 0],
    queryFn: () => api.matches(serverId, itemId, search.title, search.year),
    staleTime: 5 * 60_000,
    retry: false,
  });
  const target = list.data?.itemID;
  const apply = useMutation({
    mutationFn: () => api.applyMatch(serverId, target!, picked!.id),
    onSuccess: (result) => {
      setPicked(null);
      setDone(result.message);
      queryClient.invalidateQueries({ queryKey: ["media", serverId] });
      queryClient.invalidateQueries({ queryKey: ["activity"] });
    },
  });

  const shownTitle = titleField ?? list.data?.title ?? "";
  const shownYear = yearField ?? (list.data?.year ? String(list.data.year) : "");

  const submit = (event: FormEvent) => {
    event.preventDefault();
    const year = Number.parseInt(shownYear, 10);
    setPicked(null);
    setDone(null);
    setSearch({ title: shownTitle.trim() || undefined, year: Number.isFinite(year) && year > 1800 ? year : undefined });
  };

  return (
    <Sheet
      title="Fix match"
      onClose={onClose}
      footer={
        picked && (
          <div className="flex gap-2">
            <Button variant="secondary" onClick={() => setPicked(null)} disabled={apply.isPending}>Cancel</Button>
            <Button onClick={() => apply.mutate()} disabled={apply.isPending || !target} className="flex-1">
              {apply.isPending ? "Matching…" : `Match to ${picked.title}${picked.year ? ` (${picked.year})` : ""}`}
            </Button>
          </div>
        )
      }
    >
      <div className="space-y-4 p-4">
        <div>
          <p className="font-semibold">{title}</p>
          <p className="text-xs text-slate-500">
            Choose the right title and {kind === "silo" ? "Silo" : kind === "plex" ? "Plex" : "the server"} downloads its metadata again. For an episode, this matches the whole show.
          </p>
        </div>
        <form onSubmit={submit} className="grid grid-cols-[1fr_6rem] items-end gap-2">
          <Field label="Title" value={shownTitle} onChange={(event) => setTitleField(event.target.value)} autoCapitalize="none" />
          <Field label="Year" value={shownYear} onChange={(event) => setYearField(event.target.value.replace(/\D/g, "").slice(0, 4))} inputMode="numeric" />
          <Button type="submit" variant="secondary" disabled={list.isFetching} className="col-span-2">
            <Search className="size-4" aria-hidden="true" /> {list.isFetching ? "Searching…" : "Search"}
          </Button>
        </form>

        {done && <p role="status" className="rounded-lg bg-emerald-50 px-3 py-2 text-sm text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200">{done}</p>}
        <ErrorText error={list.error ?? apply.error} />

        {list.isPending && <p className="text-sm text-slate-500">Asking the server's agents…</p>}
        {list.data && list.data.choices.length === 0 && <p className="text-sm text-slate-500">No matches. Try another title or leave the year empty.</p>}
        {list.data && list.data.choices.length > 0 && (
          <ul className="space-y-2" aria-label="Matches">
            {list.data.choices.map((choice) => (
              <MatchRow key={choice.id} choice={choice} picked={picked?.id === choice.id} onPick={() => { setDone(null); setPicked(picked?.id === choice.id ? null : choice); }} />
            ))}
          </ul>
        )}
      </div>
    </Sheet>
  );
}

function MatchRow({ choice, picked, onPick }: { choice: MatchChoice; picked: boolean; onPick: () => void }) {
  const [failed, setFailed] = useState(false);
  return (
    <li>
      <button
        type="button"
        onClick={onPick}
        aria-pressed={picked}
        className={`flex w-full gap-3 rounded-lg p-2 text-left ${
          picked ? "bg-sky-50 ring-2 ring-sky-500 dark:bg-sky-500/10" : "ring-1 ring-slate-200 hover:bg-slate-50 dark:ring-slate-700 dark:hover:bg-slate-800/60"
        }`}
      >
        <span className="aspect-[2/3] w-14 shrink-0 overflow-hidden rounded bg-slate-100 dark:bg-slate-800">
          {choice.previewURL && !failed ? (
            <img src={choice.previewURL} alt="" loading="lazy" onError={() => setFailed(true)} className="size-full object-cover" />
          ) : (
            <span className="flex size-full items-center justify-center text-slate-400"><ImageOff className="size-5" aria-hidden="true" /></span>
          )}
        </span>
        <span className="min-w-0 flex-1">
          <span className="flex items-start justify-between gap-2">
            <span className="font-medium">{choice.title}{choice.year ? ` (${choice.year})` : ""}</span>
            {picked && <Check className="size-4 shrink-0 text-sky-600 dark:text-sky-400" aria-hidden="true" />}
          </span>
          <span className="block text-xs text-slate-500">
            {[choice.source, choice.score !== undefined ? `${choice.score}% match` : undefined].filter(Boolean).join(" · ")}
          </span>
          {choice.summary && <span className="mt-1 line-clamp-2 block text-xs text-slate-600 dark:text-slate-400">{choice.summary}</span>}
        </span>
      </button>
    </li>
  );
}
