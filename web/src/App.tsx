import type { ReactNode } from "react";
import { Navigate, Route, Routes, useLocation } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { api } from "./lib/api";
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
import { MonitorPage } from "./pages/Monitor";
import { LogsPage } from "./pages/Logs";
import { FeaturesPage, LibraryLayoutPage } from "./pages/Features";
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
        <Route path="users/manage" element={<ManageUsersPage />} />
        <Route path="more" element={<MorePage />} />
        <Route path="monitor" element={<MonitorPage />} />
        <Route path="monitor/stats/title" element={<TitleStatsPage />} />
        <Route path="monitor/stats/user/:id" element={<PersonStatsPage />} />
        <Route path="features" element={<FeaturesPage />} />
        <Route path="features/libraries/edit" element={<LibraryLayoutPage />} />
        <Route path="logs" element={<LogsPage />} />
        <Route path="servers" element={<ServersPage />} />
        <Route path="events" element={<Navigate to="/logs" replace />} />
        <Route path="alerts" element={<AlertsPage />} />
        <Route path="servers/add/plex" element={<AddPlexPage />} />
        <Route path="servers/add/silo" element={<AddSiloPage />} />
        <Route path="changelog" element={<ChangelogPage />} />
        <Route path="about" element={<AboutPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  );
}
