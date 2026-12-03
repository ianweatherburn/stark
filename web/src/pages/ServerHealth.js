import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
// Insights > Server health: the chosen server's CPU, memory, network and disks. It reads
// the server only while it shows.
import { useEffect, useRef, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { CalendarClock, Check } from "lucide-react";
import { api } from "../lib/api";
import { kindLabel, requirementLabel } from "../lib/labels";
import { Card, ErrorText } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { TimeChart, UsageBar } from "../components/Charts";
const windows = [
    { minutes: 1, label: "1 min" },
    { minutes: 5, label: "5 min" },
    { minutes: 15, label: "15 min" },
    { minutes: 30, label: "30 min" },
];
const ranges = [
    { value: "live", label: "Realtime" },
    { value: 12, label: "Last 12 hours" },
    { value: 24, label: "Last 24 hours" },
    { value: 168, label: "Last 7 days" },
];
/// The calendar button, top right, that picks Realtime or a span of history.
function RangeMenu({ value, onChange }) {
    const [open, setOpen] = useState(false);
    const ref = useRef(null);
    useEffect(() => {
        if (!open)
            return;
        const close = (event) => {
            if (event instanceof KeyboardEvent ? event.key === "Escape" : !ref.current?.contains(event.target))
                setOpen(false);
        };
        document.addEventListener("mousedown", close);
        document.addEventListener("keydown", close);
        return () => {
            document.removeEventListener("mousedown", close);
            document.removeEventListener("keydown", close);
        };
    }, [open]);
    const current = ranges.find((range) => range.value === value);
    return (_jsxs("div", { ref: ref, className: "relative", children: [_jsxs("button", { onClick: () => setOpen(!open), "aria-haspopup": "menu", "aria-expanded": open, "aria-label": `Time shown: ${current.label}`, title: current.label, className: "inline-flex min-h-11 items-center gap-2 rounded-lg border border-slate-300 px-3 text-sm font-medium hover:bg-slate-100 dark:border-slate-700 dark:hover:bg-slate-800", children: [_jsx(CalendarClock, { className: "size-4", "aria-hidden": "true" }), _jsx("span", { className: "hidden sm:inline", children: current.label })] }), open && (_jsx("div", { role: "menu", className: "absolute right-0 z-20 mt-1 w-48 rounded-lg border border-slate-200 bg-white p-1 shadow-lg dark:border-slate-700 dark:bg-slate-900", children: ranges.map((range) => (_jsxs("button", { role: "menuitemradio", "aria-checked": range.value === value, onClick: () => {
                        onChange(range.value);
                        setOpen(false);
                    }, className: "flex min-h-11 w-full items-center justify-between rounded-md px-3 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800", children: [range.label, range.value === value && _jsx(Check, { className: "size-4 text-sky-600 dark:text-sky-400", "aria-hidden": "true" })] }, String(range.value)))) }))] }));
}
const percent = (value) => `${Math.round(value)}%`;
function bits(value) {
    if (value >= 1e9)
        return `${(value / 1e9).toFixed(1)} Gbps`;
    if (value >= 1e6)
        return `${(value / 1e6).toFixed(value >= 1e7 ? 0 : 1)} Mbps`;
    if (value >= 1e3)
        return `${Math.round(value / 1e3)} kbps`;
    return `${Math.round(value)} bps`;
}
function gigabytes(value) {
    return value >= 1024 ? `${(value / 1024).toFixed(1)} TB` : `${Math.round(value)} GB`;
}
function diskLabel(disk) {
    if (disk.scratch)
        return "Transcode folder";
    if (disk.role.startsWith("library-"))
        return `Library disk ${disk.role.slice("library-".length)}`;
    return disk.role;
}
/// Readings for one server, kept while the page is open. Each request asks only for what's new.
function useResourceHistory(server, enabled = true) {
    const [samples, setSamples] = useState([]);
    const cursor = useRef(undefined);
    const serverId = server?.id;
    useEffect(() => {
        setSamples([]);
        cursor.current = undefined;
    }, [serverId]);
    const query = useQuery({
        queryKey: ["resources", serverId],
        enabled: !!serverId && enabled,
        queryFn: async () => {
            const report = await api.resources(serverId, cursor.current);
            cursor.current = report.cursor;
            if (report.reset || report.samples.length) {
                setSamples((current) => {
                    // Stark sends readings added or changed since the last cursor, which can be for moments
                    // before the newest one; each replaces any reading the page has for the same moment.
                    const byTime = new Map(report.reset ? [] : current.map((sample) => [sample.at, sample]));
                    for (const sample of report.samples)
                        byTime.set(sample.at, sample);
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
export function ServerMonitor({ server }) {
    const [minutes, setMinutes] = useState(5);
    const [span, setSpan] = useState("live");
    const [now, setNow] = useState(Date.now());
    const live = useResourceHistory(server, span === "live");
    // History comes from Stark's database, so viewing it reads no server.
    const past = useQuery({
        queryKey: ["resource-history", server.id, span],
        queryFn: () => api.resourceHistory(server.id, span),
        enabled: span !== "live",
        refetchInterval: 60_000,
    });
    const isLive = span === "live";
    const samples = isLive ? live.samples : (past.data?.samples ?? []);
    const report = live.report;
    const error = isLive ? live.error : past.error;
    const loading = isLive ? live.loading : past.isPending;
    useEffect(() => {
        const timer = window.setInterval(() => setNow(Date.now()), 2000);
        return () => window.clearInterval(timer);
    }, []);
    const times = samples.map((sample) => Date.parse(sample.at));
    const range = [now - (isLive ? minutes * 60 * 1000 : span * 3600_000), now];
    const gap = isLive ? (report?.refreshSeconds ?? 6) * 3 * 1000 : (past.data?.bucketSeconds ?? 60) * 3 * 1000;
    const name = server.kind === "plex" ? "Plex Media Server" : kindLabel[server.kind];
    const pick = (get) => samples.map(get);
    const has = (get) => samples.some((sample) => get(sample) !== undefined);
    const latest = samples[samples.length - 1];
    const gpuCount = Math.max(0, ...samples.map((sample) => sample.gpus?.length ?? 0));
    const charts = [];
    if (has((s) => s.cpuPercent) || has((s) => s.processCPUPercent)) {
        charts.push(_jsx(TimeChart, { title: "CPU", times: times, window: range, max: 100, gap: gap, format: percent, series: [
                { key: "host", label: "System", color: "var(--chart-cpu-system)", values: pick((s) => s.cpuPercent) },
                { key: "process", label: name, color: `var(--chart-cpu-${server.kind})`, values: pick((s) => s.processCPUPercent) },
            ], note: latest?.load1 !== undefined && latest.cores ? `Load ${latest.load1.toFixed(2)} on ${latest.cores} cores.` : undefined }, "cpu"));
    }
    if (has((s) => s.memoryPercent) || has((s) => s.processMemoryPercent)) {
        charts.push(_jsx(TimeChart, { title: "RAM", times: times, window: range, max: 100, gap: gap, format: percent, series: [
                { key: "host", label: "System", color: "var(--chart-ram-system)", values: pick((s) => s.memoryPercent) },
                { key: "process", label: name, color: `var(--chart-ram-${server.kind})`, values: pick((s) => s.processMemoryPercent) },
            ], note: latest?.memoryUsedMB !== undefined && latest.memoryTotalMB
                ? `${(latest.memoryUsedMB / 1024).toFixed(1)} GB used of ${(latest.memoryTotalMB / 1024).toFixed(1)} GB.`
                : undefined }, "memory"));
    }
    if (has((s) => s.lanOutBps) || has((s) => s.wanOutBps)) {
        charts.push(_jsx(TimeChart, { title: "Bandwidth", times: times, window: range, gap: gap, format: bits, series: [
                { key: "lan", label: "LAN", color: "var(--chart-net-lan)", values: pick((s) => s.lanOutBps) },
                { key: "wan", label: "WAN", color: "var(--chart-net-wan)", values: pick((s) => s.wanOutBps) },
            ], note: "What Plex sent to players on your network (LAN) and outside it (WAN)." }, "bandwidth"));
    }
    if (has((s) => s.networkInBps) || has((s) => s.networkOutBps)) {
        charts.push(_jsx(TimeChart, { title: "Network", times: times, window: range, gap: gap, format: bits, series: [
                { key: "in", label: "In", color: "var(--chart-net-lan)", values: pick((s) => s.networkInBps) },
                { key: "out", label: "Out", color: "var(--chart-net-wan)", values: pick((s) => s.networkOutBps) },
            ], note: "Everything on Silo's network, not only streams." }, "network"));
    }
    for (let index = 0; index < gpuCount; index++) {
        const gpu = latest?.gpus?.[index];
        const label = [gpu?.vendor?.toUpperCase(), gpu?.device].filter(Boolean).join(" ");
        charts.push(_jsx(TimeChart, { title: gpuCount > 1 ? `GPU ${index + 1}` : "GPU", times: times, window: range, max: 100, gap: gap, format: percent, series: [
                { key: "busy", label: "Busy", color: "var(--chart-gpu-busy)", values: pick((s) => s.gpus?.[index]?.busyPercent) },
                { key: "video", label: "Video engine", color: "var(--chart-gpu-video)", values: pick((s) => s.gpus?.[index]?.videoPercent) },
            ], note: [
                label,
                gpu?.sessions !== undefined ? `${gpu.sessions} hardware ${gpu.sessions === 1 ? "stream" : "streams"}` : undefined,
                gpu?.memoryUsedMB !== undefined && gpu.memoryTotalMB ? `VRAM ${Math.round(gpu.memoryUsedMB)} of ${Math.round(gpu.memoryTotalMB)} MB` : undefined,
            ].filter(Boolean).join(" · ") || undefined }, `gpu-${index}`));
    }
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("div", { className: "flex flex-wrap items-center justify-between gap-3", children: [_jsxs("div", { className: "flex items-center gap-2", children: [_jsx(KindMark, { kind: server.kind }), _jsx("h2", { className: "text-base font-semibold", children: server.name })] }), _jsxs("div", { className: "flex items-center gap-2", children: [isLive && _jsx("div", { className: "inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700", role: "group", "aria-label": "Minutes shown", children: windows.map((option) => (_jsx("button", { onClick: () => setMinutes(option.minutes), "aria-pressed": minutes === option.minutes, className: `min-h-10 rounded-md px-3 font-medium ${minutes === option.minutes ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"}`, children: option.label }, option.minutes))) }), _jsx(RangeMenu, { value: span, onChange: setSpan })] })] }), _jsx(ErrorText, { error: error }), report?.problem && (_jsxs("p", { className: "rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200", children: [report.requirement && _jsxs("span", { className: "font-semibold", children: [requirementLabel[report.requirement], ". "] }), report.problem] })), loading && _jsx("p", { className: "text-sm text-slate-500", children: isLive ? `Reading ${server.name}…` : "Loading history…" }), !isLive && past.data && past.data.samples.length === 0 && (_jsxs("p", { className: "text-sm text-slate-500", children: ["No history yet. Stark records ", server.name, " once a minute from now on and keeps 7 days."] })), charts.length > 0 && _jsx("div", { className: "grid gap-4 xl:grid-cols-2", children: charts.map((chart) => _jsx(Card, { children: chart }, chart.key)) }), isLive && report?.disks && report.disks.length > 0 && (_jsxs(Card, { children: [_jsx("h3", { className: "mb-3 text-sm font-semibold", children: "Disk space" }), _jsx("div", { className: "space-y-3", children: report.disks.map((disk) => (_jsx(UsageBar, { label: diskLabel(disk), detail: `${gigabytes(disk.totalGB - disk.usedGB)} free of ${gigabytes(disk.totalGB)}${disk.stale ? " (last reading)" : ""}`, percent: (disk.usedGB / disk.totalGB) * 100, warnAt: 90 }, disk.role))) })] })), server.kind === "plex" && !report?.problem && (_jsx("p", { className: "text-xs text-slate-500", children: "Plex doesn't report GPU use or disk space through its API, so Stark can't chart them for Plex." })), _jsx("p", { className: "text-xs text-slate-500", children: isLive
                    ? `While this page is open, Stark reads ${server.name} every ${report?.refreshSeconds ?? 5} seconds. Otherwise it reads it once a minute and keeps 7 days of history.`
                    : `From Stark's own history: one reading a minute${past.data && past.data.bucketSeconds > 60 ? `, averaged over ${past.data.bucketSeconds / 60} minutes per point` : ""}. Viewing it doesn't ask ${server.name} for anything.` })] }));
}
