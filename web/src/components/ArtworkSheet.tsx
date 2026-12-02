import { useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, ImageOff, Upload } from "lucide-react";
import { api, type ArtworkChoice, type ArtworkKind } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { Sheet } from "./Sheet";
import { Segmented } from "../pages/WatchStats";

// Edit artwork: the posters and backgrounds the server offers for a title, and an upload. Nothing
// changes until a choice is confirmed with the button at the bottom.

const maxBytes = 10 * 1024 * 1024;

function readBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => {
      const result = String(reader.result ?? "");
      resolve(result.slice(result.indexOf(",") + 1));
    };
    reader.onerror = () => reject(reader.error ?? new Error("Couldn't read the file."));
    reader.readAsDataURL(file);
  });
}

export function ArtworkSheet({ serverId, itemId, title, showTitle, episode, onClose }: {
  serverId: string;
  itemId: string;
  title: string;
  /// The show's name, for an episode.
  showTitle?: string;
  episode: boolean;
  onClose: () => void;
}) {
  const [kind, setKind] = useState<ArtworkKind>("poster");
  const [forShow, setForShow] = useState(episode);
  const [picked, setPicked] = useState<string | null>(null);
  const [upload, setUpload] = useState<{ file: File; url: string } | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const fileRef = useRef<HTMLInputElement>(null);
  const queryClient = useQueryClient();

  const list = useQuery({
    queryKey: ["artwork", serverId, itemId, kind, forShow],
    queryFn: () => api.artwork(serverId, itemId, kind, forShow),
    staleTime: 60_000,
  });
  const target = list.data?.itemID;

  const reset = () => {
    setPicked(null);
    if (upload) URL.revokeObjectURL(upload.url);
    setUpload(null);
  };
  const finished = (message: string) => {
    reset();
    setDone(message);
    queryClient.invalidateQueries({ queryKey: ["artwork", serverId] });
    queryClient.invalidateQueries({ queryKey: ["activity"] });
  };

  const apply = useMutation({
    mutationFn: () => api.useArtwork(serverId, target!, kind, picked!),
    onSuccess: (result) => finished(result.message),
  });
  const send = useMutation({
    mutationFn: async () => api.uploadArtwork(serverId, target!, kind, await readBase64(upload!.file)),
    onSuccess: (result) => finished(result.message),
  });
  const [fileProblem, setFileProblem] = useState<string | null>(null);

  const choose = (file: File | undefined) => {
    setFileProblem(null);
    if (!file) return;
    if (!["image/jpeg", "image/png", "image/webp"].includes(file.type)) return setFileProblem("Use a JPEG, PNG or WebP image.");
    if (file.size > maxBytes) return setFileProblem("Images can be at most 10 MB.");
    reset();
    setDone(null);
    setUpload({ file, url: URL.createObjectURL(file) });
  };

  const word = kind === "poster" ? "poster" : "background";
  const aspect = kind === "poster" ? "aspect-[2/3]" : "aspect-video";
  const busy = apply.isPending || send.isPending;

  return (
    <Sheet
      title="Edit artwork"
      onClose={onClose}
      footer={
        (picked || upload) && (
          <div className="flex gap-2">
            <Button variant="secondary" onClick={reset} disabled={busy}>Cancel</Button>
            <Button onClick={() => (upload ? send.mutate() : apply.mutate())} disabled={busy || !target} className="flex-1">
              {busy ? "Saving…" : upload ? `Upload and use this ${word}` : `Use this ${word}`}
            </Button>
          </div>
        )
      }
    >
      <div className="space-y-4 p-4">
        <div>
          <p className="font-semibold">{forShow && showTitle ? showTitle : title}</p>
          {forShow && showTitle && <p className="text-xs text-slate-500">The show's artwork, used for every episode</p>}
        </div>
        <div className="flex flex-wrap gap-2">
          <Segmented
            value={kind}
            options={[{ value: "poster", label: "Poster" }, { value: "backdrop", label: "Background" }]}
            onChange={(value) => { setKind(value); reset(); setDone(null); }}
            label="Artwork"
          />
          {episode && (
            <Segmented
              value={forShow ? "show" : "episode"}
              options={[{ value: "show", label: "Show" }, { value: "episode", label: "Episode" }]}
              onChange={(value) => { setForShow(value === "show"); reset(); setDone(null); }}
              label="Artwork for"
            />
          )}
        </div>

        {done && <p role="status" className="rounded-lg bg-emerald-50 px-3 py-2 text-sm text-emerald-900 dark:bg-emerald-500/10 dark:text-emerald-200">{done}</p>}
        <ErrorText error={list.error ?? apply.error ?? send.error} />
        {fileProblem && <p className="text-sm text-rose-700 dark:text-rose-300">{fileProblem}</p>}

        <div>
          <input
            ref={fileRef}
            type="file"
            accept="image/jpeg,image/png,image/webp"
            className="sr-only"
            onChange={(event) => { choose(event.target.files?.[0]); event.target.value = ""; }}
            aria-label={`Upload a ${word}`}
          />
          <Button variant="secondary" onClick={() => fileRef.current?.click()} disabled={busy || !target}>
            <Upload className="size-4" aria-hidden="true" /> Upload a {word}
          </Button>
          <p className="mt-1 text-xs text-slate-500">JPEG, PNG or WebP, up to 10 MB.</p>
        </div>

        {upload && (
          <div className={`w-40 overflow-hidden rounded-lg ring-2 ring-sky-500 ${aspect}`}>
            <img src={upload.url} alt={`New ${word}`} className="size-full object-cover" />
          </div>
        )}

        {list.isPending && <p className="text-sm text-slate-500">Asking the server for {word}s…</p>}
        {list.data && list.data.choices.length === 0 && <p className="text-sm text-slate-500">The server offers no other {word}s for this title.</p>}
        {list.data && list.data.choices.length > 0 && (
          <ul className={`grid gap-3 ${kind === "poster" ? "grid-cols-3 sm:grid-cols-4" : "grid-cols-2 sm:grid-cols-3"}`} aria-label={`${word}s`}>
            {list.data.choices.map((choice) => (
              <ChoiceTile
                key={choice.id}
                choice={choice}
                aspect={aspect}
                picked={picked === choice.id}
                onPick={() => { if (upload) URL.revokeObjectURL(upload.url); setUpload(null); setDone(null); setPicked(choice.selected ? null : choice.id); }}
              />
            ))}
          </ul>
        )}
      </div>
    </Sheet>
  );
}

function ChoiceTile({ choice, aspect, picked, onPick }: { choice: ArtworkChoice; aspect: string; picked: boolean; onPick: () => void }) {
  const [failed, setFailed] = useState(false);
  const source = choice.provider?.split(".").pop()?.replace(/^agents$/, "") || undefined;
  return (
    <li>
      <button
        type="button"
        onClick={onPick}
        aria-pressed={picked || choice.selected}
        className={`relative block w-full overflow-hidden rounded-lg bg-slate-100 dark:bg-slate-800 ${aspect} ${
          picked ? "ring-2 ring-sky-500" : choice.selected ? "ring-2 ring-emerald-500" : "ring-1 ring-slate-200 dark:ring-slate-700"
        }`}
        aria-label={choice.selected ? "In use" : "Choose this one"}
      >
        {choice.previewURL && !failed ? (
          <img src={choice.previewURL} alt="" loading="lazy" onError={() => setFailed(true)} className="size-full object-cover" />
        ) : (
          <span className="flex size-full items-center justify-center text-slate-400"><ImageOff className="size-6" aria-hidden="true" /></span>
        )}
        {choice.selected && (
          <span className="absolute left-1 top-1 inline-flex items-center gap-1 rounded-full bg-emerald-600 px-1.5 py-0.5 text-[10px] font-semibold text-white">
            <Check className="size-3" aria-hidden="true" /> In use
          </span>
        )}
      </button>
      {(source || (choice.width && choice.height)) && (
        <p className="mt-1 truncate text-[11px] text-slate-500">{[source, choice.width && choice.height ? `${choice.width}×${choice.height}` : undefined].filter(Boolean).join(" · ")}</p>
      )}
    </li>
  );
}
