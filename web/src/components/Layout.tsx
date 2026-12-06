import { NavLink, Outlet, useLocation, useNavigate } from "react-router";
import { useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ChartNoAxesCombined, History, Info, LogOut, Menu, MonitorPlay, PanelLeftClose, PanelLeftOpen, ScrollText, Server, Settings, UserRound, Users } from "lucide-react";
import { sidebarCollapsedKey, useFlag } from "../lib/preferences";
import { api, type ServerKind, type ServerStatus } from "../lib/api";
import { kindLabel } from "../lib/labels";
import { useActivity, useLiveUpdates, useServers } from "../lib/hooks";
import { ConnectionBadge, HealthIcon, KindMark } from "./ServerBits";
import { SearchButton, SearchField, useSearchShortcut } from "./GlobalSearch";
import { MenuAction, MenuButton } from "./Sheet";
import { PersonAvatar } from "./PersonAvatar";
import { useStandaloneHeight } from "../lib/viewport";

// The sidebar lists every page. The phone tab bar has room for six: the pages with `tab`, then
// More, which lists the rest.
export const navItems = [
  { to: "/", label: "Now Playing", icon: MonitorPlay, end: true, tab: true },
  { to: "/history", label: "History", icon: History, end: false, tab: true },
  { to: "/insights", label: "Insights", icon: ChartNoAxesCombined, end: false, tab: true },
  { to: "/users", label: "Users", icon: Users, end: false, tab: true },
  { to: "/servers", label: "Servers", icon: Server, end: false, tab: true },
  { to: "/logs", label: "Logs", icon: ScrollText, end: false, tab: false },
  { to: "/settings", label: "Settings", icon: Settings, end: false, tab: false },
  { to: "/about", label: "About", icon: Info, end: false, tab: false },
];
const moreItem = { to: "/more", label: "More", icon: Menu, end: false, tab: true };
const tabItems = [...navItems.filter((item) => item.tab), moreItem];
/// Pages reached from More, which light up the More tab.
const morePaths = navItems.filter((item) => !item.tab).map((item) => item.to);

export function Layout() {
  const appHeight = useStandaloneHeight();
  const servers = useServers();
  useLiveUpdates();
  const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const [collapsed, setCollapsed] = useFlag(sidebarCollapsedKey, false);
  const location = useLocation();
  const me = useQuery({ queryKey: ["me"], queryFn: api.me });
  const [searching, setSearching] = useState(false);
  useSearchShortcut(() => setSearching(true));
  // Streams on every server. Stark already pushes Now Playing to each open tab, so the badge
  // costs no extra reads of Plex or Silo.
  const activity = useActivity();
  const streams = (activity.data?.servers ?? []).reduce((sum, entry) => sum + entry.sessions.length, 0);
  const badgeFor = (to: string) => (to === "/" && streams > 0 ? streams : undefined);
  const badgeLabel = streams === 1 ? "1 active stream" : `${streams} active streams`;

  async function signOut() {
    await api.logout().catch(() => undefined);
    queryClient.clear();
    navigate("/login", { replace: true });
  }

  const versionText = version.data
    ? `Stark ${version.data.version}${version.data.build ? ` build ${version.data.build}` : ""}`
    : "Stark";

  return (
    <div className="fixed inset-0 flex lg:static lg:min-h-dvh" style={appHeight ? { height: appHeight, bottom: "auto" } : undefined}>
      {/* Sidebar: tablets in landscape and desktops. */}
      <aside
        className={`sticky top-0 hidden h-dvh shrink-0 flex-col overflow-y-auto border-r border-slate-200 bg-white py-4 transition-[width] lg:flex dark:border-slate-800 dark:bg-slate-900 ${
          collapsed ? "w-[4.5rem] px-2" : "w-60 px-3"
        }`}
      >
        <NavLink to="/" className={`mb-6 flex min-h-11 items-center gap-2 rounded-lg ${collapsed ? "justify-center" : "px-2"}`} aria-label="Stark, go to Now Playing" title={collapsed ? "Stark" : undefined}>
          <img src="/icon.svg" alt="" className="size-8" />
          {!collapsed && <span className="text-lg font-semibold">Stark</span>}
        </NavLink>
        <nav className="flex flex-col gap-1">
          {navItems.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              title={collapsed ? label : undefined}
              aria-label={collapsed ? label : undefined}
              className={({ isActive }) =>
                `relative flex min-h-11 items-center gap-3 rounded-lg text-sm font-medium ${collapsed ? "justify-center" : "px-3"} ${
                  isActive ? "bg-slate-100 text-slate-950 dark:bg-slate-800 dark:text-white" : "text-slate-600 hover:bg-slate-50 dark:text-slate-400 dark:hover:bg-slate-800/60"
                }`
              }
            >
              <Icon className={collapsed ? "size-5" : "size-4"} aria-hidden="true" />
              {!collapsed && label}
              {badgeFor(to) !== undefined && (
                <span
                  className={`min-w-6 rounded-full bg-sky-600 px-1.5 py-0.5 text-center text-xs font-semibold tabular-nums text-white dark:bg-sky-500 dark:text-slate-950 ${
                    collapsed ? "absolute -right-1 -top-1 min-w-5 px-1 text-[10px]" : "ml-auto"
                  }`}
                >
                  <span aria-hidden="true">{badgeFor(to)}</span>
                  <span className="sr-only">, {badgeLabel}</span>
                </span>
              )}
            </NavLink>
          ))}
        </nav>
        <div className={`mt-auto space-y-2 ${collapsed ? "flex flex-col items-center" : "px-2"}`}>
          <button
            type="button"
            onClick={() => setCollapsed(!collapsed)}
            aria-label={collapsed ? "Expand sidebar" : "Collapse sidebar"}
            title={collapsed ? "Show menu names" : "Icons only"}
            className="inline-flex size-10 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-900 dark:hover:bg-slate-800 dark:hover:text-white"
          >
            {collapsed ? <PanelLeftOpen className="size-5" aria-hidden="true" /> : <PanelLeftClose className="size-5" aria-hidden="true" />}
          </button>
          {!collapsed && (
            <NavLink to="/about" className="block text-xs text-slate-500">
              {versionText}
            </NavLink>
          )}
        </div>
      </aside>

      {/* Phones and tablets in portrait: the shell fills the screen (inset 0, not 100dvh, which iOS
          Home Screen apps size wrongly with viewport-fit=cover, WebKit bug 254868). Only <main>
          scrolls and the tab bar sits below it in the layout, so it can't drift up into the page
          when the page grows (Now Playing's Media). On larger screens the page scrolls as a whole,
          beside the sticky sidebar. */}
      <div className="flex min-h-0 min-w-0 flex-1 flex-col">
        {/* Header: the Servers menu shows every server's health and how Stark reaches it, so it's
            always clear what is connected. Each page chooses its server with its own Server control. */}
        <header className="z-10 shrink-0 border-b border-slate-200 bg-white/90 px-4 pb-2 pt-[max(0.5rem,env(safe-area-inset-top))] backdrop-blur lg:sticky lg:top-0 dark:border-slate-800 dark:bg-slate-900/90">
          <div className="flex items-center gap-3">
            <NavLink to="/" className="shrink-0 lg:hidden" aria-label="Go to Now Playing">
              <img src="/icon.svg" alt="" className="size-7" />
            </NavLink>
            {/* On larger screens the field sits at the right, next to the icons. */}
            {searching && <span className="hidden flex-1 sm:block" />}
            {searching ? (
              <SearchField onClose={() => setSearching(false)} />
            ) : (
              <span className="flex-1 truncate text-base font-semibold">
                {servers.data && servers.data.servers.length === 0 ? "No server connected" : ""}
              </span>
            )}
            {/* While searching, a phone gives the whole bar to the field. */}
            <div className={`shrink-0 items-center ${searching ? "hidden sm:flex" : "flex"}`}>
              {!searching && <SearchButton onOpen={() => setSearching(true)} />}
              {servers.data && servers.data.servers.length > 0 && <ServersMenu servers={servers.data.servers} />}
              {me.data?.signedIn && (
                <ProfileMenu name={me.data.name ?? me.data.username ?? "You"} personId={me.data.avatarPersonId ?? undefined} role={me.data.owner ? "Owner" : me.data.admin ? "Admin" : "User"} automatic={me.data.localNetwork} onSwitch={signOut} />
              )}
            </div>
          </div>
        </header>

        <main id="stark-scroll" className="min-h-0 flex-1 overflow-y-auto overscroll-y-contain px-4 py-5 lg:overflow-visible lg:px-8 lg:pb-8">
          <Outlet />
        </main>

        {/* Bottom tab bar: phones and tablets in portrait. */}
        <nav className="z-10 flex shrink-0 border-t border-slate-200 bg-white/95 pb-[env(safe-area-inset-bottom)] backdrop-blur lg:hidden dark:border-slate-800 dark:bg-slate-900/95">
          {tabItems.map(({ to, label, icon: Icon, end }) => (
            <NavLink
              key={to}
              to={to}
              end={end}
              className={({ isActive }) =>
                `flex min-h-14 min-w-0 flex-1 flex-col items-center justify-center gap-0.5 whitespace-nowrap text-[11px] font-medium tracking-tight ${
                  isActive || (to === "/more" && morePaths.some((path) => location.pathname.startsWith(path))) ? "text-sky-600 dark:text-sky-400" : "text-slate-500"
                }`
              }
            >
              <span className="relative">
                <Icon className="size-5" aria-hidden="true" />
                {badgeFor(to) !== undefined && (
                  <span className="absolute -right-2.5 -top-1.5 min-w-4 rounded-full bg-sky-600 px-1 text-center text-[10px] font-semibold leading-4 tabular-nums text-white ring-2 ring-white dark:bg-sky-500 dark:text-slate-950 dark:ring-slate-900">
                    <span aria-hidden="true">{badgeFor(to)}</span>
                    <span className="sr-only">{badgeLabel}</span>
                  </span>
                )}
              </span>
              {label}
            </NavLink>
          ))}
        </nav>
      </div>
    </div>
  );
}

/// Who is signed in, at the top right of every page: tap for Switch user and Sign out. Both end
/// this session; the sign-in page then shows the profile picker on a home-network device, or the
/// sign-in choices elsewhere.
function ProfileMenu({ name, personId, role, automatic, onSwitch }: {
  name: string;
  personId?: number;
  role: string;
  /// A home-network device with nobody else using Stark: there is no sign-in to end.
  automatic?: boolean;
  onSwitch: () => void;
}) {
  return (
    <MenuButton label={`${name}, ${role.toLowerCase()}. Switch user or sign out`} bare icon={<PersonAvatar personId={personId} name={name} size="size-8" text="text-sm" />}>
      {(close) => (
        <div role="menu">
          <div className="flex items-center gap-3 px-3 pb-3 pt-2">
            <PersonAvatar personId={personId} name={name} size="size-10" />
            <div className="min-w-0">
              <p className="truncate font-semibold">{name}</p>
              <p className="text-xs text-slate-500">{role}</p>
            </div>
          </div>
          {automatic ? (
            <p className="border-t border-slate-200 px-3 pt-2 text-xs text-slate-500 dark:border-slate-700">
              Signed in automatically on your home network. Once you allow other people under Settings, Stark users, this device shows a profile picker.
            </p>
          ) : (
            <div className="border-t border-slate-200 pt-1 dark:border-slate-700">
              <MenuAction icon={<UserRound />} onSelect={() => { close(); onSwitch(); }}>Switch user</MenuAction>
              <MenuAction icon={<LogOut />} onSelect={() => { close(); onSwitch(); }}>Sign out</MenuAction>
            </div>
          )}
        </div>
      )}
    </MenuButton>
  );
}

const kindOrder: ServerKind[] = ["plex", "silo", "jellyfin"];
const healthRank: Record<ServerStatus["health"], number> = { online: 0, unknown: 1, degraded: 2, unauthorized: 3, offline: 3 };

/// Every server Stark watches, at the top right of every page: the icon's dot shows the worst
/// health, and the menu lists the servers by kind (Plex, then Silo, then Jellyfin), each with its
/// health and how Stark reaches it. A server opens its card on the Servers page.
function ServersMenu({ servers }: { servers: ServerStatus[] }) {
  const navigate = useNavigate();
  const worst = Math.max(...servers.map((server) => healthRank[server.health]));
  const dot = worst === 0 ? "bg-emerald-500" : worst === 1 ? "bg-slate-400" : worst === 2 ? "bg-amber-500" : "bg-rose-500";
  const problems = servers.filter((server) => healthRank[server.health] >= 2).length;
  const groups = kindOrder
    .map((kind) => servers.filter((server) => server.kind === kind))
    .filter((group) => group.length > 0);
  return (
    <MenuButton
      bare
      width="max-sm:fixed max-sm:inset-x-4 max-sm:top-[calc(3.75rem+env(safe-area-inset-top))] max-sm:mt-0 max-sm:max-w-none sm:w-80"
      label={problems > 0 ? `Servers: ${problems} need attention` : "Servers"}
      icon={
        <span className="relative">
          <Server className="size-5" aria-hidden="true" />
          <span className={`absolute -right-1 -top-1 size-2.5 rounded-full ring-2 ring-white dark:ring-slate-900 ${dot}`} aria-hidden="true" />
        </span>
      }
    >
      {(close) => (
        <div role="menu" aria-label="Servers">
          {groups.map((group, index) => (
            <div key={group[0].kind} className={index > 0 ? "mt-1 border-t border-slate-200 pt-1 dark:border-slate-700" : ""}>
              <p className="px-3 pb-1 pt-1.5 text-xs font-semibold text-slate-500">{kindLabel[group[0].kind]}</p>
              {group.map((server) => (
                <button
                  key={server.id}
                  role="menuitem"
                  onClick={() => {
                    close();
                    navigate(`/servers#server-${encodeURIComponent(server.id)}`);
                  }}
                  className="flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800"
                >
                  <KindMark kind={server.kind} className="size-5!" />
                  <span className="min-w-0 flex-1 truncate font-semibold">{server.name}</span>
                  <HealthIcon health={server.health} />
                  <ConnectionBadge server={server} />
                </button>
              ))}
            </div>
          ))}
        </div>
      )}
    </MenuButton>
  );
}
