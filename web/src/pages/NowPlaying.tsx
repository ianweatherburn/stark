import { useState } from "react";
import { Link } from "react-router";
import { Cpu, Film, Gauge, MonitorPlay, Music, Pause, Play, Tv, Wifi } from "lucide-react";
import type { NowPlayingSession, PlaybackDecision, ServerStatus, Track } from "../lib/api";
import { useActiveServer, useActivity, useServers } from "../lib/hooks";
import { Card, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";

function formatTime(seconds?: number): string {
  if (seconds === undefined || !Number.isFinite(seconds)) return "--:--";
  const total = Math.max(0, Math.floor(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const secs = total % 60;
  const pad = (value: number) => value.toString().padStart(2, "0");
  return hours > 0 ? `${hours}:${pad(minutes)}:${pad(secs)}` : `${minutes}:${pad(secs)}`;
}

function formatBitrate(kbps?: number): string | undefined {
  if (!kbps) return undefined;
  return kbps >= 1000 ? `${(kbps / 1000).toFixed(1)} Mbps` : `${kbps} kbps`;
}

const decisionStyle: Record<PlaybackDecision, { label: string; className: string }> = {
  directPlay: { label: "Direct Play", className: "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200" },
  directStream: { label: "Direct Stream", className: "bg-sky-100 text-sky-900 dark:bg-sky-500/15 dark:text-sky-200" },
  transcode: { label: "Transcode", className: "bg-amber-100 text-amber-900 dark:bg-amber-500/20 dark:text-amber-200" },
  unknown: { label: "Playing", className: "bg-slate-200 text-slate-700 dark:bg-slate-800 dark:text-slate-300" },
};

function MediaIcon({ type }: { type?: string }) {
  const className = "size-8 text-slate-400";
  if (type === "episode" || type === "show") return <Tv className={className} aria-hidden="true" />;
  if (type === "track" || type === "album") return <Music className={className} aria-hidden="true" />;
  return <Film className={className} aria-hidden="true" />;
}

function Poster({ session }: { session: NowPlayingSession }) {
  const [failed, setFailed] = useState(false);
  const square = session.mediaType === "track";
  const size = square ? "w-20 h-20 sm:w-24 sm:h-24" : "w-20 h-30 sm:w-24 sm:h-36";
  if (!session.posterPath || failed) {
    return (
      <div className={`${size} flex shrink-0 items-center justify-center rounded-lg bg-slate-100 dark:bg-slate-800`}>
        <MediaIcon type={session.mediaType} />
      </div>
    );
  }
  return (
    <img
      src={session.posterPath}
      alt=""
      loading="lazy"
      onError={() => setFailed(true)}
      className={`${size} shrink-0 rounded-lg bg-slate-100 object-cover dark:bg-slate-800`}
    />
  );
}

function TrackRow({ label, track }: { label: string; track?: Track }) {
  if (!track?.source) return null;
  return (
    <div className="flex gap-2">
      <dt className="w-16 shrink-0 text-slate-500">{label}</dt>
      <dd className="min-w-0">
        {track.source}
        {track.transcoding && track.output && (
          <span className="text-amber-700 dark:text-amber-300"> → {track.output}</span>
        )}
        {!track.transcoding && <span className="text-slate-500"> (direct)</span>}
      </dd>
    </div>
  );
}

function SessionCard({ session }: { session: NowPlayingSession }) {
  const progress = session.durationSeconds && session.positionSeconds !== undefined
    ? Math.min(100, Math.max(0, (session.positionSeconds / session.durationSeconds) * 100))
    : undefined;
  const remaining = session.durationSeconds !== undefined && session.positionSeconds !== undefined
    ? session.durationSeconds - session.positionSeconds
    : undefined;
  const endsAt = remaining !== undefined && session.state === "playing"
    ? new Date(Date.now() + remaining * 1000).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })
    : undefined;
  const decision = decisionStyle[session.decision];
  const location = session.player.local === true ? "On your network" : session.player.local === false ? "Remote" : undefined;

  return (
    <Card className="flex flex-col gap-3">
      <div className="flex gap-3">
        <Poster session={session} />
        <div className="min-w-0 flex-1">
          <div className="flex items-start justify-between gap-2">
            <div className="min-w-0">
              <p className="truncate text-base font-semibold" title={session.title}>{session.title}</p>
              {session.subtitle && <p className="truncate text-sm text-slate-600 dark:text-slate-400">{session.subtitle}</p>}
            </div>
            <span
              className={`inline-flex shrink-0 items-center gap-1 rounded-full px-2 py-0.5 text-xs font-medium ${
                session.state === "paused"
                  ? "bg-slate-200 text-slate-700 dark:bg-slate-800 dark:text-slate-300"
                  : "bg-emerald-100 text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200"
              }`}
            >
              {session.state === "paused" ? <Pause className="size-3" aria-hidden="true" /> : <Play className="size-3" aria-hidden="true" />}
              {session.state === "paused" ? "Paused" : session.state === "buffering" ? "Buffering" : "Playing"}
            </span>
          </div>
          <p className="mt-1 text-sm font-medium">{session.user}</p>
          <p className="flex items-start gap-1 text-sm text-slate-600 dark:text-slate-400">
            <MonitorPlay className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
            <span className="min-w-0">
              {[session.player.name, session.player.product !== session.player.name ? session.player.product : undefined, session.player.platform]
                .filter(Boolean)
                .join(" · ") || "Unknown player"}
            </span>
          </p>
          <div className="mt-2 flex flex-wrap gap-1.5">
            <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${decision.className}`}>{decision.label}</span>
            {session.hardwareTranscode && (
              <span className="inline-flex items-center gap-1 rounded-full bg-violet-100 px-2 py-0.5 text-xs font-medium text-violet-900 dark:bg-violet-500/15 dark:text-violet-200">
                <Cpu className="size-3" aria-hidden="true" /> Hardware
              </span>
            )}
            {location && (
              <span className="inline-flex items-center gap-1 rounded-full bg-slate-100 px-2 py-0.5 text-xs font-medium text-slate-700 dark:bg-slate-800 dark:text-slate-300">
                <Wifi className="size-3" aria-hidden="true" /> {location}
              </span>
            )}
          </div>
        </div>
      </div>

      <div>
        <div
          className="h-1.5 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800"
          role="progressbar"
          aria-valuemin={0}
          aria-valuemax={100}
          aria-valuenow={progress !== undefined ? Math.round(progress) : undefined}
          aria-label="Progress"
        >
          <div className="h-full rounded-full bg-sky-500" style={{ width: `${progress ?? 0}%` }} />
        </div>
        <div className="mt-1 flex justify-between text-xs text-slate-500">
          <span>{formatTime(session.positionSeconds)} / {formatTime(session.durationSeconds)}</span>
          <span>{endsAt ? `Ends ${endsAt}` : remaining !== undefined ? `${formatTime(remaining)} left` : ""}</span>
        </div>
      </div>

      <dl className="space-y-1 text-sm">
        <TrackRow label="Video" track={session.video} />
        <TrackRow label="Audio" track={session.audio} />
        <TrackRow label="Container" track={session.container} />
        {(session.bitrateKbps || session.transcodeSpeed) && (
          <div className="flex gap-2">
            <dt className="w-16 shrink-0 text-slate-500">Stream</dt>
            <dd className="flex flex-wrap items-center gap-x-2">
              {formatBitrate(session.bitrateKbps)}
              {session.transcodeSpeed !== undefined && (
                <span className="inline-flex items-center gap-1 text-slate-600 dark:text-slate-400">
                  <Gauge className="size-3.5" aria-hidden="true" /> {session.transcodeSpeed.toFixed(1)}× speed
                </span>
              )}
            </dd>
          </div>
        )}
        {session.player.address && (
          <div className="flex gap-2">
            <dt className="w-16 shrink-0 text-slate-500">Address</dt>
            <dd className="font-mono text-xs leading-5">{session.player.address}</dd>
          </div>
        )}
      </dl>
    </Card>
  );
}

function ServerSessions({ server, sessions, problem, showName }: { server: ServerStatus; sessions: NowPlayingSession[]; problem?: string; showName: boolean }) {
  const totalBitrate = sessions.reduce((sum, session) => sum + (session.bitrateKbps ?? 0), 0);
  const transcodes = sessions.filter((session) => session.decision === "transcode").length;
  return (
    <section className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        {showName && (
          <>
            <KindMark kind={server.kind} />
            <h2 className="text-base font-semibold">{server.name}</h2>
          </>
        )}
        <p className="text-sm text-slate-600 dark:text-slate-400">
          {sessions.length === 0
            ? "Nothing playing"
            : `${sessions.length} ${sessions.length === 1 ? "stream" : "streams"}`}
          {transcodes > 0 && ` · ${transcodes} transcoding`}
          {totalBitrate > 0 && ` · ${formatBitrate(totalBitrate)}`}
        </p>
      </div>
      {problem && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200">{problem}</p>
      )}
      {sessions.length > 0 && (
        <div className="grid gap-3 md:grid-cols-2 2xl:grid-cols-3">
          {sessions.map((session) => (
            <SessionCard key={session.id} session={session} />
          ))}
        </div>
      )}
    </section>
  );
}

export function NowPlayingPage() {
  const servers = useServers();
  const active = useActiveServer(servers.data?.servers);
  const activity = useActivity();
  const [showAll, setShowAll] = useState(false);
  const byServer = new Map((activity.data?.servers ?? []).map((entry) => [entry.serverID, entry]));
  const list = servers.data?.servers ?? [];

  if (servers.isSuccess && list.length === 0) {
    return (
      <div className="mx-auto max-w-2xl">
        <PageTitle>Now Playing</PageTitle>
        <Card>
          <p className="text-sm">No servers yet. <Link to="/servers" className="font-medium text-sky-600 dark:text-sky-400">Add a Plex or Silo server</Link> to see what's playing.</p>
        </Card>
      </div>
    );
  }

  const shown = showAll ? list : active ? [active] : [];
  const others = list.filter((server) => server.id !== active?.id);
  const otherStreams = others.reduce((sum, server) => sum + (byServer.get(server.id)?.sessions.length ?? 0), 0);

  return (
    <div className="space-y-6">
      <PageTitle
        action={
          list.length > 1 ? (
            <div className="inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700" role="group" aria-label="Servers shown">
              {[false, true].map((all) => (
                <button
                  key={String(all)}
                  onClick={() => setShowAll(all)}
                  aria-pressed={showAll === all}
                  className={`min-h-10 rounded-md px-3 font-medium ${
                    showAll === all ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"
                  }`}
                >
                  {all ? "All servers" : active?.name ?? "This server"}
                </button>
              ))}
            </div>
          ) : undefined
        }
      >
        Now Playing
      </PageTitle>
      {shown.map((server) => {
        const entry = byServer.get(server.id);
        return <ServerSessions key={server.id} server={server} sessions={entry?.sessions ?? []} problem={entry?.problem} showName={showAll} />;
      })}
      {!showAll && otherStreams > 0 && (
        <button onClick={() => setShowAll(true)} className="min-h-11 text-sm font-medium text-sky-600 dark:text-sky-400">
          {otherStreams} more {otherStreams === 1 ? "stream" : "streams"} on your other servers
        </button>
      )}
      <p className="text-xs text-slate-500">Updates every few seconds while something plays.</p>
    </div>
  );
}
