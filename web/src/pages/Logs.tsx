import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { AlertOctagon, AlertTriangle, Bell, Download, Info, Radio, Bug, ScrollText } from "lucide-react";
import { api, type LogLevel, type LogLine, type ServerStatus } from "../lib/api";
import { useActiveServer, useCan, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Card, ErrorText, PageTitle, Toggle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { EventsPanel } from "./Events";
import { hideRequestsKey, useFlag } from "../lib/preferences";

const levels: { value: LogLevel; label: string }[] = [
  { value: "debug", label: "All" },
  { value: "info", label: "Info" },
  { value: "warning", label: "Warnings" },
  { value: "error", label: "Errors" },
];
const rank: Record<LogLevel, number> = { debug: 0, info: 1, warning: 2, error: 3 };
const keep = 1000;

function LevelMark({ level }: { level: LogLevel }) {
  const className = "mt-0.5 size-3.5 shrink-0";
  switch (level) {
    case "error":
      return <AlertOctagon className={`${className} text-rose-600 dark:text-rose-400`} aria-label="Error" />;
    case "warning":
      return <AlertTriangle className={`${className} text-amber-600 dark:text-amber-400`} aria-label="Warning" />;
    case "debug":
      return <Bug className={`${className} text-slate-400`} aria-label="Debug" />;
    default:
      return <Info className={`${className} text-sky-600 dark:text-sky-400`} aria-label="Info" />;
  }
}

/// Lines for one server, kept while the page is open. Each request asks only for what's new.
function useLogLines(serverId: string) {
  const [lines, setLines] = useState<LogLine[]>([]);
  const newest = useRef<string | undefined>(undefined);
  const query = useQuery({
    queryKey: ["logs", serverId],
    queryFn: async () => {
      const report = await api.logs(serverId, newest.current);
      if (report.reset || report.lines.length) {
        setLines((current) => {
          const next = report.reset ? report.lines : [...current, ...report.lines];
          return next.slice(-keep);
        });
        if (report.lines.length) newest.current = report.lines[report.lines.length - 1].id;
      }
      return report;
    },
    refetchInterval: (state) => (state.state.data?.refreshSeconds ?? 5) * 1000,
    refetchIntervalInBackground: false,
  });
  return { lines, report: query.data, error: query.error };
}

function ServerLogs({ server }: { server: ServerStatus }) {
  const { lines, report, error } = useLogLines(server.id);
  const [minimum, setMinimum] = useState<LogLevel>("info");
  const [filter, setFilter] = useState("");
  const [follow, setFollow] = useState(true);
  const listRef = useRef<HTMLDivElement>(null);
  const [hideRequests, setHideRequests] = useFlag(hideRequestsKey, true);
  const needle = filter.trim().toLowerCase();
  const hasRequests = lines.some((line) => line.isRequest);
  // Warnings and errors always show, even for a request.
  const shown = lines.filter(
    (line) =>
      rank[line.level] >= rank[minimum] &&
      !(hideRequests && line.isRequest && rank[line.level] < rank.warning) &&
      (!needle || line.message.toLowerCase().includes(needle) || line.source?.toLowerCase().includes(needle) || line.detail?.toLowerCase().includes(needle)),
  );

  useLayoutEffect(() => {
    if (follow && listRef.current) listRef.current.scrollTop = listRef.current.scrollHeight;
  }, [shown.length, follow]);

  // Scrolling up stops following; scrolling back to the bottom resumes it.
  function onScroll() {
    const element = listRef.current;
    if (!element) return;
    setFollow(element.scrollHeight - element.scrollTop - element.clientHeight < 24);
  }

  useEffect(() => setFollow(true), [server.id]);

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <KindMark kind={server.kind} />
          <h2 className="text-base font-semibold">{server.name}</h2>
          {report?.live && (
            <span className="inline-flex items-center gap-1 rounded-full bg-emerald-100 px-2 py-0.5 text-xs font-medium text-emerald-900 dark:bg-emerald-500/15 dark:text-emerald-200">
              <Radio className="size-3" aria-hidden="true" /> Live
            </span>
          )}
        </div>
        {server.kind === "plex" && (
          <a href={api.logArchiveUrl(server.id)} className="inline-flex min-h-11 items-center gap-2 text-sm font-medium text-sky-600 dark:text-sky-400" download>
            <Download className="size-4" aria-hidden="true" /> Download Plex log files
          </a>
        )}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <div className="inline-flex rounded-lg border border-slate-300 p-0.5 text-sm dark:border-slate-700" role="group" aria-label="Levels shown">
          {levels.map((option) => (
            <button
              key={option.value}
              onClick={() => setMinimum(option.value)}
              aria-pressed={minimum === option.value}
              className={`min-h-10 rounded-md px-3 font-medium ${
                minimum === option.value ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-600 dark:text-slate-400"
              }`}
            >
              {option.label}
            </button>
          ))}
        </div>
        <input
          type="search"
          value={filter}
          onChange={(event) => setFilter(event.target.value)}
          placeholder="Filter"
          aria-label="Filter log lines"
          className="min-h-11 min-w-0 flex-1 rounded-lg border border-slate-300 bg-white px-3 text-base sm:max-w-xs dark:border-slate-700 dark:bg-slate-950"
        />
        <Toggle label="Hide API requests" checked={hideRequests} onChange={setHideRequests} />
      </div>
      {hideRequests && hasRequests && (
        <p className="text-xs text-slate-500">
          API requests are hidden, including Stark's own reads while this page is open. Requests that end in a warning or error still show.
        </p>
      )}
      <ErrorText error={error} />
      {report?.problem && (
        <p className="rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200">{report.problem}</p>
      )}
      <Card className="p-0">
        <div
          ref={listRef}
          onScroll={onScroll}
          className="h-[60dvh] overflow-y-auto px-3 py-2 font-mono text-xs leading-5"
          role="log"
          aria-live="polite"
          aria-label={`${server.name} log`}
        >
          {shown.length === 0 && <p className="py-6 text-center font-sans text-sm text-slate-500">{lines.length ? "No lines match." : "No log lines yet."}</p>}
          {shown.map((line) => (
            <div key={line.id} className="flex gap-2 border-b border-slate-100 py-0.5 last:border-0 dark:border-slate-800/60">
              <LevelMark level={line.level} />
              <time className="shrink-0 tabular-nums text-slate-500" dateTime={line.at}>
                {new Date(line.at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23" })}
              </time>
              <p className="min-w-0 flex-1 whitespace-pre-wrap break-words">
                {line.source && <span className="text-slate-500">{line.source} </span>}
                {line.message}
                {line.detail && <span className="text-slate-500"> {line.detail}</span>}
              </p>
            </div>
          ))}
        </div>
      </Card>
      {!follow && (
        <button onClick={() => setFollow(true)} className="min-h-11 text-sm font-medium text-sky-600 dark:text-sky-400">Jump to newest</button>
      )}
      <p className="text-xs text-slate-500">
        {report?.note ?? `Stark reads new lines from ${server.name} every ${report?.refreshSeconds ?? 5} seconds while this tab is open.`} Stark keeps the newest {keep} lines on this page.
      </p>
    </div>
  );
}

const tabs = [
  { id: "events", label: "Events", icon: Bell },
  { id: "server", label: "Server log", icon: ScrollText },
] as const;
type Tab = (typeof tabs)[number]["id"];

function ServerLogPanel() {
  const servers = useServers();
  const active = useActiveServer(servers.data?.servers);
  return (
    <>
      {servers.isSuccess && !active && (
        <Card>
          <p className="text-sm">No servers yet. <Link to="/servers" className="font-medium text-sky-600 dark:text-sky-400">Add a Plex or Silo server</Link> to read its log.</p>
        </Card>
      )}
      {active && (
        <div className="mb-3 flex justify-end"><ServerPicker allowAll={false} /></div>
      )}
      {active && <ServerLogs key={active.id} server={active} />}
    </>
  );
}

/// Events (Stark's own alerts) and the chosen server's log, one tab each. The tab is in the
/// address (`?tab=server`), so a link or a reload opens the same one. Only the open tab asks
/// for anything, so the server log is read only while its tab is showing.
export function LogsPage() {
  const [params, setParams] = useSearchParams();
  const monitoring = useCan("monitoring");
  const tab: Tab = monitoring && params.get("tab") === "server" ? "server" : "events";
  return (
    <div className="space-y-4">
      <PageTitle>Logs</PageTitle>
      <div role="tablist" aria-label="Logs" className="flex gap-1 border-b border-slate-200 dark:border-slate-800">
        {tabs.filter(({ id }) => monitoring || id === "events").map(({ id, label, icon: Icon }) => (
          <button
            key={id}
            role="tab"
            id={`logs-tab-${id}`}
            aria-selected={tab === id}
            aria-controls={`logs-panel-${id}`}
            onClick={() => setParams(id === "events" ? {} : { tab: id }, { replace: true })}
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
      <div role="tabpanel" id={`logs-panel-${tab}`} aria-labelledby={`logs-tab-${tab}`}>
        {tab === "events" ? <EventsPanel /> : <ServerLogPanel />}
      </div>
    </div>
  );
}
