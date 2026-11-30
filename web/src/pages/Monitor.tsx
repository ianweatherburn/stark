import { useEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { BarChart3, Gauge, ScrollText } from "lucide-react";
import { api, type DiskUsage, type ResourceSample, type ServerStatus } from "../lib/api";
import { useActiveServer, useServers } from "../lib/hooks";
import { kindLabel, requirementLabel } from "../lib/labels";
import { Card, ErrorText, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { TimeChart, UsageBar } from "../components/Charts";
import { WatchStatsView } from "./WatchStats";

const windows = [
  { minutes: 1, label: "1 min" },
  { minutes: 5, label: "5 min" },
  { minutes: 15, label: "15 min" },
  { minutes: 30, label: "30 min" },
];

const percent = (value: number) => `${Math.round(value)}%`;

function bits(value: number): string {
  if (value >= 1e9) return `${(value / 1e9).toFixed(1)} Gbps`;
  if (value >= 1e6) return `${(value / 1e6).toFixed(value >= 1e7 ? 0 : 1)} Mbps`;
  if (value >= 1e3) return `${Math.round(value / 1e3)} kbps`;
  return `${Math.round(value)} bps`;
}

function gigabytes(value: number): string {
  return value >= 1024 ? `${(value / 1024).toFixed(1)} TB` : `${Math.round(value)} GB`;
}

function diskLabel(disk: DiskUsage): string {
  if (disk.scratch) return "Transcode folder";
  if (disk.role.startsWith("library-")) return `Library disk ${disk.role.slice("library-".length)}`;
  return disk.role;
}

/// Readings for one server, kept while the page is open. Each request asks only for what's new.
function useResourceHistory(server: ServerStatus | undefined) {
  const [samples, setSamples] = useState<ResourceSample[]>([]);
  const cursor = useRef<number | undefined>(undefined);
  const serverId = server?.id;
  useEffect(() => {
    setSamples([]);
    cursor.current = undefined;
  }, [serverId]);
  const query = useQuery({
    queryKey: ["resources", serverId],
    enabled: !!serverId,
    queryFn: async () => {
      const report = await api.resources(serverId!, cursor.current);
      cursor.current = report.cursor;
      if (report.reset || report.samples.length) {
        setSamples((current) => {
          // Stark sends readings added or changed since the last cursor, which can be for moments
          // before the newest one; each replaces any reading the page has for the same moment.
          const byTime = new Map(report.reset ? [] : current.map((sample) => [sample.at, sample]));
          for (const sample of report.samples) byTime.set(sample.at, sample);
          const cutoff = Date.now() - 31 * 60 * 1000;
          return [...byTime.values()].filter((sample) => Date.parse(sample.at) >= cutoff).sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
        });
      }
      return report;
    },
    // Only while this page is open and the tab is visible: Stark reads the server only when asked.
    refetchInterval: (state) => (state.state.data?.refreshSeconds ?? 5) * 1000,
    refetchIntervalInBackground: false,
  });
  return { samples, report: query.data, error: query.error, loading: query.isPending };
}

function ServerMonitor({ server }: { server: ServerStatus }) {
  const [minutes, setMinutes] = useState(5);
  const [now, setNow] = useState(Date.now());
  const { samples, report, error, loading } = useResourceHistory(server);
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), 2000);
    return () => window.clearInterval(timer);
  }, []);

  const times = samples.map((sample) => Date.parse(sample.at));
  const range: [number, number] = [now - minutes * 60 * 1000, now];
  const gap = (report?.refreshSeconds ?? 6) * 3 * 1000;
  const name = server.kind === "plex" ? "Plex Media Server" : kindLabel[server.kind];
  const pick = (get: (sample: ResourceSample) => number | undefined) => samples.map(get);
  const has = (get: (sample: ResourceSample) => number | undefined) => samples.some((sample) => get(sample) !== undefined);
  const latest = samples[samples.length - 1];
  const gpuCount = Math.max(0, ...samples.map((sample) => sample.gpus?.length ?? 0));

  const charts = [];
  if (has((s) => s.cpuPercent) || has((s) => s.processCPUPercent)) {
    charts.push(
      <TimeChart
        key="cpu"
        title="CPU"
        times={times}
        window={range}
        max={100}
        gap={gap}
        format={percent}
        series={[
          { key: "host", label: "System", color: "var(--chart-cpu-system)", values: pick((s) => s.cpuPercent) },
          { key: "process", label: name, color: `var(--chart-cpu-${server.kind})`, values: pick((s) => s.processCPUPercent) },
        ]}
        note={latest?.load1 !== undefined && latest.cores ? `Load ${latest.load1.toFixed(2)} on ${latest.cores} cores.` : undefined}
      />,
    );
  }
  if (has((s) => s.memoryPercent) || has((s) => s.processMemoryPercent)) {
    charts.push(
      <TimeChart
        key="memory"
        title="RAM"
        times={times}
        window={range}
        max={100}
        gap={gap}
        format={percent}
        series={[
          { key: "host", label: "System", color: "var(--chart-ram-system)", values: pick((s) => s.memoryPercent) },
          { key: "process", label: name, color: `var(--chart-ram-${server.kind})`, values: pick((s) => s.processMemoryPercent) },
        ]}
        note={latest?.memoryUsedMB !== undefined && latest.memoryTotalMB
          ? `${(latest.memoryUsedMB / 1024).toFixed(1)} GB used of ${(latest.memoryTotalMB / 1024).toFixed(1)} GB.`
          : undefined}
      />,
    );
  }
  if (has((s) => s.lanOutBps) || has((s) => s.wanOutBps)) {
    charts.push(
      <TimeChart
        key="bandwidth"
        title="Bandwidth"
        times={times}
        window={range}
        gap={gap}
        format={bits}
        series={[
          { key: "lan", label: "LAN", color: "var(--chart-net-lan)", values: pick((s) => s.lanOutBps) },
          { key: "wan", label: "WAN", color: "var(--chart-net-wan)", values: pick((s) => s.wanOutBps) },
        ]}
        note="What Plex sent to players on your network (LAN) and outside it (WAN)."
      />,
    );
  }
  if (has((s) => s.networkInBps) || has((s) => s.networkOutBps)) {
    charts.push(
      <TimeChart
        key="network"
        title="Network"
        times={times}
        window={range}
        gap={gap}
        format={bits}
        series={[
          { key: "in", label: "In", color: "var(--chart-net-lan)", values: pick((s) => s.networkInBps) },
          { key: "out", label: "Out", color: "var(--chart-net-wan)", values: pick((s) => s.networkOutBps) },
        ]}
        note="Everything on Silo's network, not only streams."
      />,
    );
  }
  for (let index = 0; index < gpuCount; index++) {
    const gpu = latest?.gpus?.[index];
    const label = [gpu?.vendor?.toUpperCase(), gpu?.device].filter(Boolean).join(" ");
    charts.push(
      <TimeChart
        key={`gpu-${index}`}
        title={gpuCount > 1 ? `GPU ${index + 1}` : "GPU"}
        times={times}
        window={range}
        max={100}
        gap={gap}
        format={percent}
        series={[
          { key: "busy", label: "Busy", color: "var(--chart-gpu-busy)", values: pick((s) => s.gpus?.[index]?.busyPercent) },
          { key: "video", label: "Video engine", color: "var(--chart-gpu-video)", values: pick((s) => s.gpus?.[index]?.videoPercent) },
        ]}
        note={[
          label,
          gpu?.sessions !== undefined ? `${gpu.sessions} hardware ${gpu.sessions === 1 ? "stream" : "streams"}` : undefined,
          gpu?.memoryUsedMB !== undefined && gpu.memoryTotalMB ? `VRAM ${Math.round(gpu.memoryUsedMB)} of ${Math.round(gpu.memoryTotalMB)} MB` : undefined,
        ].filter(Boolean).join(" · ") || undefined}
      />,
    );
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <KindMark kind={server.kind} />
          <h2 className="text-base font-semibold">{server.name}</h2>
        </div>
        <div className="inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700" role="group" aria-label="Time shown">
          {windows.map((option) => (
            <button
              key={option.minutes}
              onClick={() => setMinutes(option.minutes)}
              aria-pressed={minutes === option.minutes}
              className={`min-h-10 rounded-md px-3 font-medium ${
                minutes === option.minutes ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"
              }`}
            >
              {option.label}
            </button>
          ))}
        </div>
      </div>
      <ErrorText error={error} />
      {report?.problem && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200">
          {report.requirement && <span className="font-semibold">{requirementLabel[report.requirement]}. </span>}
          {report.problem}
        </p>
      )}
      {loading && <p className="text-sm text-slate-500">Reading {server.name}…</p>}
      {charts.length > 0 && <div className="grid gap-4 xl:grid-cols-2">{charts.map((chart) => <Card key={chart.key}>{chart}</Card>)}</div>}
      {report?.disks && report.disks.length > 0 && (
        <Card>
          <h3 className="mb-3 text-sm font-semibold">Disk space</h3>
          <div className="space-y-3">
            {report.disks.map((disk) => (
              <UsageBar
                key={disk.role}
                label={diskLabel(disk)}
                detail={`${gigabytes(disk.totalGB - disk.usedGB)} free of ${gigabytes(disk.totalGB)}${disk.stale ? " (last reading)" : ""}`}
                percent={(disk.usedGB / disk.totalGB) * 100}
                warnAt={90}
              />
            ))}
          </div>
        </Card>
      )}
      {server.kind === "plex" && !report?.problem && (
        <p className="text-xs text-slate-500">Plex doesn't report GPU use or disk space through its API, so Stark can't chart them for Plex.</p>
      )}
      <p className="text-xs text-slate-500">
        Stark reads {server.name} only while this page is open, every {report?.refreshSeconds ?? 5} seconds, and keeps the last 30 minutes in memory.
      </p>
    </div>
  );
}

const tabs = [
  { id: "system", label: "System", icon: Gauge },
  { id: "stats", label: "Watch stats", icon: BarChart3 },
] as const;

/// System (the selected server's CPU, memory, network and disks) and watch statistics, one tab
/// each. Only the open tab asks for anything, so System reads the server only while it shows.
export function MonitorPage() {
  const servers = useServers();
  const active = useActiveServer(servers.data?.servers);
  const [params, setParams] = useSearchParams();
  const tab = params.get("tab") === "stats" ? "stats" : "system";
  return (
    <div className="space-y-4">
      <PageTitle
        action={
          active && tab === "system" && (
            <Link to="/logs?tab=server" className="inline-flex min-h-11 items-center gap-2 text-sm font-medium text-sky-600 dark:text-sky-400">
              <ScrollText className="size-4" aria-hidden="true" /> Server log
            </Link>
          )
        }
      >
        Monitor
      </PageTitle>
      <div role="tablist" aria-label="Monitor" className="flex gap-1 border-b border-slate-200 dark:border-slate-800">
        {tabs.map(({ id, label, icon: Icon }) => (
          <button
            key={id}
            role="tab"
            id={`monitor-tab-${id}`}
            aria-selected={tab === id}
            aria-controls={`monitor-panel-${id}`}
            onClick={() => setParams(id === "system" ? {} : { tab: id }, { replace: true })}
            className={`-mb-px inline-flex min-h-11 items-center gap-2 border-b-2 px-3 text-sm font-medium ${
              tab === id
                ? "border-sky-600 text-slate-950 dark:border-sky-400 dark:text-white"
                : "border-transparent text-slate-600 hover:text-slate-950 dark:text-slate-400 dark:hover:text-white"
            }`}
          >
            <Icon className="size-4" aria-hidden="true" /> {label}
          </button>
        ))}
      </div>
      <div role="tabpanel" id={`monitor-panel-${tab}`} aria-labelledby={`monitor-tab-${tab}`}>
        {tab === "stats" ? (
          <WatchStatsView />
        ) : (
          <>
            {servers.isSuccess && !active && (
              <Card>
                <p className="text-sm">No servers yet. <Link to="/servers" className="font-medium text-sky-600 dark:text-sky-400">Add a Plex or Silo server</Link> to see its CPU, memory and network.</p>
              </Card>
            )}
            {active && <ServerMonitor key={active.id} server={active} />}
          </>
        )}
      </div>
    </div>
  );
}
