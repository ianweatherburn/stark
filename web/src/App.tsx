import type { ReactNode } from "react";
import { Navigate, Route, Routes, useLocation, useParams } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { api, type Permission } from "./lib/api";
import { useCan } from "./lib/hooks";
import { Layout } from "./components/Layout";
import { PersonStatsPage, TitleStatsPage } from "./pages/StatsDetail";
import { SetupPage } from "./pages/Setup";
import { LoginPage } from "./pages/Login";
import { ServersPage } from "./pages/Servers";
import { AddPlexPage } from "./pages/AddPlex";
import { AddSiloPage } from "./pages/AddSilo";
import { AboutPage } from "./pages/About";
import { ChangelogPage } from "./pages/Changelog";
import { SettingsPage } from "./pages/Settings";
import { NowPlayingPage } from "./pages/NowPlaying";
import { AlertsPage } from "./pages/Alerts";
import { InsightsPage } from "./pages/Insights";
import { LogsPage } from "./pages/Logs";
import { LibraryLayoutPage } from "./pages/Library";
import { LinkAccountsPage } from "./pages/LinkAccounts";
import { LibraryChildrenPage, LibraryCollectionsPage, LibraryStatsPage, LibraryTitlesPage } from "./pages/LibraryBrowse";
import { HistoryPage } from "./pages/History";
import { UsersPage } from "./pages/Users";
import { ManageUsersPage } from "./pages/ManageUsers";
import { MorePage } from "./pages/More";

function Splash({ children }: { children: ReactNode }) {
  return <div className="flex min-h-dvh items-center justify-center p-6 text-sm text-slate-500">{children}</div>;
}

/// Sends the person to first-run setup or sign-in before any protected page renders.
function AuthGate({ children }: { children: ReactNode }) {
  const location = useLocation();
  const setup = useQuery({ queryKey: ["setupStatus"], queryFn: api.setupStatus });
  const me = useQuery({ queryKey: ["me"], queryFn: api.me, enabled: setup.data?.needsSetup === false });

  if (setup.isPending) return <Splash>Loading Stark…</Splash>;
  if (setup.isError) return <Splash>Stark is not responding. Check that the container is running.</Splash>;
  if (setup.data.needsSetup) return <Navigate to="/setup" replace />;
  if (me.isPending) return <Splash>Loading Stark…</Splash>;
  if (!me.data?.signedIn) return <Navigate to="/login" replace state={{ from: location.pathname }} />;
  return <>{children}</>;
}

/// A page only some Stark users may open: anyone else lands on Now Playing. The server refuses
/// them anyway; this keeps them from a page that can only show errors.
function Allowed({ to, children }: { to: Permission | "admin"; children: ReactNode }) {
  return useCan(to) ? <>{children}</> : <Navigate to="/" replace />;
}

/// Monitor and Features became Insights in 0.6.0; old links and bookmarks land in the right place.
function MonitorRedirect() {
  const location = useLocation();
  const params = new URLSearchParams(location.search);
  if (params.get("tab") !== "stats") return <Navigate to="/insights?tab=health" replace />;
  if (params.get("view") === "users") return <Navigate to="/users/link" replace />;
  params.delete("tab");
  params.delete("view");
  const query = params.toString();
  return <Navigate to={`/insights${query ? `?${query}` : ""}`} replace />;
}

function FeaturesRedirect() {
  const tab = new URLSearchParams(useLocation().search).get("tab");
  if (tab === "libraries") return <Navigate to="/insights?tab=library" replace />;
  if (tab === "recent") return <Navigate to="/insights?tab=library&view=recent" replace />;
  return <Navigate to="/insights" replace />;
}

function KeepQuery({ to }: { to: string }) {
  const { id } = useParams();
  const location = useLocation();
  return <Navigate to={`${to.replace(":id", id ?? "")}${location.search}`} replace />;
}

export function App() {
  return (
    <Routes>
      <Route path="/setup" element={<SetupPage />} />
      <Route path="/login" element={<LoginPage />} />
      <Route
        element={
          <AuthGate>
            <Layout />
          </AuthGate>
        }
      >
        <Route index element={<NowPlayingPage />} />
        <Route path="history" element={<HistoryPage />} />
        <Route path="users" element={<UsersPage />} />
        <Route path="users/manage" element={<Allowed to="user_management"><ManageUsersPage /></Allowed>} />
        <Route path="more" element={<MorePage />} />
        <Route path="insights" element={<InsightsPage />} />
        <Route path="insights/title" element={<TitleStatsPage />} />
        <Route path="insights/user/:id" element={<PersonStatsPage />} />
        <Route path="insights/libraries/edit" element={<Allowed to="admin"><LibraryLayoutPage /></Allowed>} />
        <Route path="insights/library/:server/:library" element={<LibraryTitlesPage />} />
        <Route path="insights/library/:server/:library/collections" element={<LibraryCollectionsPage />} />
        <Route path="insights/library/:server/:library/stats" element={<LibraryStatsPage />} />
        <Route path="insights/library/:server/:library/children/:id" element={<LibraryChildrenPage />} />
        <Route path="users/link" element={<Allowed to="user_management"><LinkAccountsPage /></Allowed>} />
        <Route path="monitor" element={<MonitorRedirect />} />
        <Route path="monitor/stats/title" element={<KeepQuery to="/insights/title" />} />
        <Route path="monitor/stats/user/:id" element={<KeepQuery to="/insights/user/:id" />} />
        <Route path="features" element={<FeaturesRedirect />} />
        <Route path="features/libraries/edit" element={<Navigate to="/insights/libraries/edit" replace />} />
        <Route path="logs" element={<LogsPage />} />
        <Route path="servers" element={<ServersPage />} />
        <Route path="events" element={<Navigate to="/logs" replace />} />
        <Route path="alerts" element={<Allowed to="admin"><AlertsPage /></Allowed>} />
        <Route path="servers/add/plex" element={<Allowed to="admin"><AddPlexPage /></Allowed>} />
        <Route path="servers/add/silo" element={<Allowed to="admin"><AddSiloPage /></Allowed>} />
        <Route path="changelog" element={<ChangelogPage />} />
        <Route path="about" element={<AboutPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  );
}
