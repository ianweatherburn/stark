import { Link, useSearchParams } from "react-router";
import { BarChart3, Gauge, Library, ScrollText } from "lucide-react";
import type { ServerStatus } from "../lib/api";
import { useActiveServer, useCan, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Card, PageTitle } from "../components/Form";
import { KindMark } from "../components/ServerBits";
import { LibrariesInfo, LibrariesView, RecentlyAddedView } from "./Library";
import { ServerMonitor } from "./ServerHealth";
import { Segmented, StatsView } from "./WatchStats";

// Insights: Stats (watch statistics from Stark's own history, every server at once), Library
// (the chosen server's libraries and newest additions) and Server health (the chosen
// server's CPU, memory, network and disks). Only the open tab asks for anything.

const tabs = [
  { id: "stats", label: "Stats", icon: BarChart3 },
  { id: "library", label: "Library", icon: Library },
  { id: "health", label: "Server health", icon: Gauge },
] as const;
type Tab = (typeof tabs)[number]["id"];

export function InsightsPage() {
  const servers = useServers();
  const active = useActiveServer(servers.data?.servers);
  const [params, setParams] = useSearchParams();
  // Server health is for everyone; its link to the server's own log needs the Monitoring permission.
  const canMonitor = useCan("monitoring");
  const shownTabs = tabs;
  const tab: Tab = shownTabs.some((t) => t.id === params.get("tab")) ? (params.get("tab") as Tab) : "stats";
  return (
    <div className="space-y-4">
      <PageTitle
        action={
          <div className="flex items-center gap-3">
            {tab === "health" && active && canMonitor && (
              <Link to="/logs?tab=server" className="inline-flex min-h-11 items-center gap-2 text-sm font-medium text-sky-600 dark:text-sky-400">
                <ScrollText className="size-4" aria-hidden="true" /> Server log
              </Link>
            )}
            <ServerPicker allowAll={tab === "stats"} />
          </div>
        }
      >
        Insights
      </PageTitle>
      <div role="tablist" aria-label="Insights" className="-mx-4 flex gap-1 overflow-x-auto border-b border-slate-200 px-4 lg:mx-0 lg:px-0 dark:border-slate-800">
        {shownTabs.map(({ id, label, icon: Icon }) => (
          <button
            key={id}
            role="tab"
            id={`insights-tab-${id}`}
            aria-selected={tab === id}
            aria-controls={`insights-panel-${id}`}
            onClick={() => setParams(id === "stats" ? {} : { tab: id }, { replace: true })}
            className={`-mb-px inline-flex min-h-11 shrink-0 items-center gap-2 border-b-2 px-3 text-sm font-medium ${
              tab === id
                ? "border-sky-600 text-slate-950 dark:border-sky-400 dark:text-white"
                : "border-transparent text-slate-600 hover:text-slate-950 dark:text-slate-400 dark:hover:text-white"
            }`}
          >
            <Icon className="size-4" aria-hidden="true" /> {label}
          </button>
        ))}
      </div>
      <div role="tabpanel" id={`insights-panel-${tab}`} aria-labelledby={`insights-tab-${tab}`}>
        {tab === "stats" && <StatsView />}
        {tab !== "stats" && (
          <>
            {servers.isSuccess && !active && (
              <Card>
                <p className="text-sm">
                  No servers yet. <Link to="/servers" className="font-medium text-sky-600 dark:text-sky-400">Add a Plex or Silo server</Link> first.
                </p>
              </Card>
            )}
            {active && tab === "health" && <ServerMonitor key={active.id} server={active} />}
            {active && tab === "library" && active.health === "offline" && (
              <Card><p className="text-sm">{active.name} is offline, so Stark can't read it right now.</p></Card>
            )}
            {active && tab === "library" && active.health !== "offline" && <LibraryTab key={active.id} server={active} />}
          </>
        )}
      </div>
    </div>
  );
}

const libraryViews = [
  { value: "libraries", label: "Libraries" },
  { value: "recent", label: "Recently added" },
] as const;
type LibraryViewID = (typeof libraryViews)[number]["value"];

/// The chosen server: its libraries, or what was added to it most recently.
function LibraryTab({ server }: { server: ServerStatus }) {
  const [params, setParams] = useSearchParams();
  const view: LibraryViewID = params.get("view") === "recent" ? "recent" : "libraries";
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <Segmented
          label="Library view"
          value={view}
          options={[...libraryViews]}
          onChange={(value) => setParams(value === "libraries" ? { tab: "library" } : { tab: "library", view: value }, { replace: true })}
        />
        <span className="inline-flex items-center gap-1.5 text-sm text-slate-600 dark:text-slate-400">
          <KindMark kind={server.kind} /> {server.name}
          {view === "libraries" && <LibrariesInfo server={server} />}
        </span>
      </div>
      {view === "libraries" ? <LibrariesView server={server} /> : <RecentlyAddedView server={server} />}
    </div>
  );
}
