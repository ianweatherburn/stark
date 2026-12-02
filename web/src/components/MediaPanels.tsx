import { useState, type ReactNode } from "react";
import { useMutation, useQuery } from "@tanstack/react-query";
import { Film, Music, Tv, User } from "lucide-react";
import { api, type CastMember, type MediaDetails } from "../lib/api";
import { Button, ErrorText } from "./Form";
import { ExternalLinks } from "./ExternalLinks";
import { EpisodeRatings, TitleRating, canRate } from "./StarRating";
import { useServers } from "../lib/hooks";

/// A label and value, label right-aligned.
export function DetailRow({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="grid grid-cols-[6.5rem_1fr] gap-x-3 py-0.5 sm:grid-cols-[8rem_1fr]">
      <dt className="text-right text-xs font-medium uppercase leading-6 tracking-wide text-slate-500">{label}</dt>
      <dd className="min-w-0 break-words leading-6">{children}</dd>
    </div>
  );
}

/// A group of rows, set apart by space instead of lines.
export function DetailGroup({ children }: { children: ReactNode }) {
  return <div className="py-1.5">{children}</div>;
}

function Placeholder({ type, className }: { type?: string; className: string }) {
  const Icon = type === "episode" || type === "show" || type === "series" ? Tv : type === "track" || type === "album" ? Music : Film;
  return (
    <div className={`${className} flex shrink-0 items-center justify-center rounded-lg bg-slate-100 dark:bg-slate-800`}>
      <Icon className="size-8 text-slate-400" aria-hidden="true" />
    </div>
  );
}

export function PosterImage({ src, type, className = "w-24 h-36" }: { src?: string; type?: string; className?: string }) {
  const [failed, setFailed] = useState(false);
  if (!src || failed) return <Placeholder type={type} className={className} />;
  return <img src={src} alt="" loading="lazy" onError={() => setFailed(true)} className={`${className} shrink-0 rounded-lg bg-slate-100 object-cover dark:bg-slate-800`} />;
}

function Photo({ src, className }: { src?: string; className: string }) {
  const [failed, setFailed] = useState(false);
  if (!src || failed) {
    return (
      <div className={`${className} flex items-center justify-center bg-slate-100 dark:bg-slate-800`}>
        <User className="size-8 text-slate-400" aria-hidden="true" />
      </div>
    );
  }
  return <img src={src} alt="" loading="lazy" onError={() => setFailed(true)} className={`${className} bg-slate-100 object-cover dark:bg-slate-800`} />;
}

/// Cast photos in a row that scrolls sideways. Tapping one opens that person's titles.
export function CastRow({ cast, onOpen }: { cast: CastMember[]; onOpen: (member: CastMember) => void }) {
  if (cast.length === 0) return null;
  return (
    <section className="pb-4">
      <h3 className="px-4 pb-2 text-xs font-medium uppercase tracking-wide text-slate-500">Cast</h3>
      <ul className="flex snap-x gap-3 overflow-x-auto px-4 pb-2 [scrollbar-width:thin]">
        {cast.map((member) => (
          <li key={member.id} className="w-24 shrink-0 snap-start">
            <button
              onClick={() => onOpen(member)}
              className="w-full rounded-lg text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500"
              aria-label={`${member.name}${member.character ? ` as ${member.character}` : ""}: show titles`}
            >
              <Photo src={member.photoPath} className="h-32 w-24 rounded-lg" />
              <p className="mt-1 line-clamp-2 text-xs font-medium leading-4">{member.name}</p>
              {member.character && <p className="line-clamp-2 text-xs leading-4 text-slate-500">{member.character}</p>}
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}

function formatDuration(seconds?: number): string | undefined {
  if (!seconds) return undefined;
  const minutes = Math.round(seconds / 60);
  return minutes >= 60 ? `${Math.floor(minutes / 60)} h ${minutes % 60} min` : `${minutes} min`;
}

function formatSize(bytes?: number): string | undefined {
  if (!bytes) return undefined;
  const units = ["B", "KB", "MB", "GB", "TB"];
  let value = bytes;
  let unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit += 1;
  }
  return `${value.toFixed(value >= 100 || unit === 0 ? 0 : 1)} ${units[unit]}`;
}

function formatDate(value?: string): string | undefined {
  if (!value) return undefined;
  const date = new Date(value.length === 10 ? `${value}T12:00:00` : value);
  return Number.isNaN(date.getTime()) ? value : date.toLocaleDateString([], { year: "numeric", month: "short", day: "numeric" });
}

function Lines({ lines }: { lines: string[] }) {
  return (
    <>
      {lines.map((line, index) => (
        <span key={index} className="block">
          {line}
        </span>
      ))}
    </>
  );
}

export function useMediaDetails(serverId: string, itemId?: string) {
  return useQuery({
    queryKey: ["media", serverId, itemId],
    queryFn: () => api.mediaDetails(serverId, itemId!).then((result) => result.details),
    enabled: !!itemId,
    staleTime: 5 * 60_000,
    retry: false,
  });
}

/// What the server knows about a title: summary, file, streams and people.
export function MediaDetailsView({ serverId, itemId, onPerson }: { serverId: string; itemId: string; onPerson: (member: CastMember) => void }) {
  const query = useMediaDetails(serverId, itemId);
  const kind = useServers().data?.servers.find((server) => server.id === serverId)?.kind;
  if (query.isPending) return <p className="p-4 text-sm text-slate-500">Loading details…</p>;
  if (query.isError) return <div className="p-4"><ErrorText error={query.error} /></div>;
  const details: MediaDetails = query.data;
  const multipleFiles = details.files.length > 1;
  return (
    <>
      <div className="flex items-end gap-4 p-4">
        <PosterImage src={details.posterPath} type={details.mediaType} />
        <div className="min-w-0">
          <p className="text-lg font-semibold">{details.title}</p>
          {details.subtitle && <p className="text-sm text-slate-600 dark:text-slate-400">{details.subtitle}</p>}
          {!details.subtitle && details.year && <p className="text-sm text-slate-600 dark:text-slate-400">{details.year}</p>}
          <div className="mt-1">
            {details.parents?.length ? (
              <EpisodeRatings serverId={serverId} serverKind={kind} itemId={itemId} initial={details.userRating ?? null} parents={details.parents} />
            ) : canRate(kind, details.mediaType) ? (
              <TitleRating serverId={serverId} itemId={itemId} initial={details.userRating ?? null} />
            ) : null}
          </div>
          {details.contentRating && (
            <span className="mt-1 inline-block rounded border border-slate-300 px-1.5 text-xs text-slate-600 dark:border-slate-700 dark:text-slate-400">
              {details.contentRating}
            </span>
          )}
        </div>
      </div>
      <ExternalLinks details={details} kind={kind} />
      {(details.summary || details.tagline) && (
        <div className="px-4 pb-2">
          <h3 className="text-xs font-medium uppercase tracking-wide text-slate-500">Summary</h3>
          {details.tagline && <p className="mt-1 text-sm italic text-slate-600 dark:text-slate-400">{details.tagline}</p>}
          {details.summary && <p className="mt-1 text-sm leading-6">{details.summary}</p>}
        </div>
      )}
      <dl className="px-4 pb-2 text-sm">
        {details.files.map((file, index) => (
          <DetailGroup key={index}>
            {multipleFiles && <DetailRow label="Version">{index + 1} of {details.files.length}</DetailRow>}
            {file.name && <DetailRow label="File">{file.name}</DetailRow>}
            {file.folder && <DetailRow label="File path">{file.folder}</DetailRow>}
            {file.sizeBytes ? <DetailRow label="File size">{formatSize(file.sizeBytes)}</DetailRow> : null}
            {file.container && <DetailRow label="Container">{file.container}</DetailRow>}
            {file.bitrateKbps ? <DetailRow label="Bitrate">{file.bitrateKbps.toLocaleString()} kbps</DetailRow> : null}
            {file.resolution && <DetailRow label="Resolution">{file.resolution}</DetailRow>}
            {file.video && <DetailRow label="Video">{file.video}</DetailRow>}
            {file.audio.length > 0 && <DetailRow label="Audio"><Lines lines={file.audio} /></DetailRow>}
            {file.subtitles.length > 0 && <DetailRow label="Subtitles"><Lines lines={file.subtitles} /></DetailRow>}
          </DetailGroup>
        ))}
        <DetailGroup>
          {details.durationSeconds ? <DetailRow label="Duration">{formatDuration(details.durationSeconds)}</DetailRow> : null}
          {details.released && <DetailRow label="Released">{formatDate(details.released)}</DetailRow>}
          {details.added && <DetailRow label="Added">{formatDate(details.added)}</DetailRow>}
          {details.genres.length > 0 && <DetailRow label="Genres">{details.genres.join(", ")}</DetailRow>}
          {details.studios.length > 0 && <DetailRow label="Studio">{details.studios.join(", ")}</DetailRow>}
          {details.cast.length > 0 && <DetailRow label="Actors">{details.cast.slice(0, 5).map((member) => member.name).join(", ")}</DetailRow>}
          {details.directors.length > 0 && <DetailRow label="Director">{details.directors.join(", ")}</DetailRow>}
          {details.writers.length > 0 && <DetailRow label="Writer">{details.writers.join(", ")}</DetailRow>}
        </DetailGroup>
      </dl>
      <CastRow cast={details.cast} onOpen={onPerson} />
    </>
  );
}

/// Everything on the server a person appears in. Tapping a title opens its Media Details.
export function PersonView({ serverId, member, onItem }: { serverId: string; member: CastMember; onItem: (itemId: string) => void }) {
  const query = useQuery({
    queryKey: ["person", serverId, member.id],
    queryFn: () => api.person(serverId, member.id, member.name, member.photoPath).then((result) => result.person),
    staleTime: 5 * 60_000,
    retry: false,
  });
  return (
    <>
      <div className="flex items-end gap-4 p-4">
        <Photo src={member.photoPath ?? query.data?.photoPath} className="h-36 w-24 shrink-0 rounded-lg" />
        <div className="min-w-0">
          <p className="text-lg font-semibold">{member.name}</p>
          {member.character && <p className="text-sm text-slate-600 dark:text-slate-400">as {member.character}</p>}
          {query.data && (
            <p className="text-sm text-slate-500">
              {query.data.items.length === 1 ? "1 title" : `${query.data.items.length} titles`} on this server
            </p>
          )}
        </div>
      </div>
      {query.isPending && <p className="px-4 pb-4 text-sm text-slate-500">Finding titles…</p>}
      {query.isError && <div className="px-4 pb-4"><ErrorText error={query.error} /></div>}
      {query.data && (
        <ul className="grid grid-cols-3 gap-3 px-4 pb-4 sm:grid-cols-4">
          {query.data.items.map((item) => (
            <li key={item.id}>
              <button onClick={() => onItem(item.id)} className="w-full rounded-lg text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-sky-500">
                <PosterImage src={item.posterPath} type={item.mediaType} className="aspect-[2/3] w-full" />
                <p className="mt-1 line-clamp-2 text-xs font-medium leading-4">{item.title}</p>
                <p className="text-xs leading-4 text-slate-500">{item.subtitle ?? item.year ?? ""}</p>
              </button>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

/// Asks before stopping a stream, with a message the player shows.
export function StopPanel({ serverId, sessionId, title, user, needsPlexPass, onDone, onCancel }: {
  serverId: string;
  sessionId: string;
  title: string;
  user: string;
  needsPlexPass: boolean;
  onDone: () => void;
  onCancel: () => void;
}) {
  const [reason, setReason] = useState("The server owner stopped this stream.");
  const stop = useMutation({ mutationFn: () => api.stopSession(serverId, sessionId, reason.trim()), onSuccess: onDone });
  return (
    <div className="m-4 rounded-xl border border-rose-300 bg-rose-50 p-4 dark:border-rose-500/40 dark:bg-rose-500/10">
      <p className="text-sm font-semibold">Stop {user}'s stream of {title}?</p>
      <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">The player closes the video and shows this message.</p>
      {needsPlexPass && <p className="mt-1 text-sm text-amber-800 dark:text-amber-200">Plex only allows this with Plex Pass, so it may be refused.</p>}
      <label className="mt-3 block text-sm font-medium" htmlFor="stop-reason">Message</label>
      <textarea
        id="stop-reason"
        value={reason}
        maxLength={500}
        rows={2}
        onChange={(event) => setReason(event.target.value)}
        className="mt-1 w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm dark:border-slate-700 dark:bg-slate-900"
      />
      <div className="mt-3 space-y-3">
        <ErrorText error={stop.error} />
        <div className="flex flex-wrap gap-2">
          <Button variant="danger" onClick={() => stop.mutate()} disabled={stop.isPending}>
            {stop.isPending ? "Stopping…" : "Stop stream"}
          </Button>
          <Button variant="secondary" onClick={onCancel} disabled={stop.isPending}>Cancel</Button>
        </div>
      </div>
    </div>
  );
}
