// Typed client for Stark's own API. Every call goes to the same origin with the session cookie;
// Plex and Silo tokens never reach the browser.

export type ServerKind = "plex" | "silo" | "jellyfin";
export type ConnectionScope = "local" | "remote" | "relay" | "overlay";
export type ServerHealth = "unknown" | "online" | "degraded" | "offline" | "unauthorized";
export type CapabilityRequirement = "plexPass" | "adminCredential" | "notSupported";

export interface ServerConnection {
  url: string;
  scope: ConnectionScope;
  /** True for an address the person entered. */
  manual?: boolean;
}

export interface ConnectionProbe {
  connection: ServerConnection;
  latencyMilliseconds?: number;
  failure?: string;
}

export interface CapabilityState {
  capability: string;
  available: boolean;
  requirement?: CapabilityRequirement;
}

export interface ServerStatus {
  id: string;
  kind: ServerKind;
  name: string;
  version?: string;
  health: ServerHealth;
  activeConnection?: ServerConnection;
  latencyMilliseconds?: number;
  probes: ConnectionProbe[];
  capabilities: CapabilityState[];
  checkedAt?: string;
  message?: string;
}

export interface BuildInfo {
  version: string;
  build?: string;
  commit?: string;
  buildDate?: string;
}

export interface ChangelogRelease {
  version: string;
  date?: string;
  sections: { title: string; items: string[] }[];
}

export interface PlexServerChoice {
  clientIdentifier: string;
  name: string;
  version?: string;
  owned: boolean;
  alreadyAdded: boolean;
  connections: ServerConnection[];
}

export class ApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

async function request<T>(method: string, path: string, body?: unknown): Promise<T> {
  const response = await fetch(path, {
    method,
    credentials: "same-origin",
    headers: body === undefined ? { Accept: "application/json" } : { Accept: "application/json", "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (!response.ok) {
    let message = `Request failed (${response.status})`;
    try {
      const data = await response.json();
      if (data?.error?.message) message = data.error.message;
    } catch {
      // Not JSON; keep the generic message.
    }
    throw new ApiError(response.status, message);
  }
  if (response.status === 204) return undefined as T;
  return (await response.json()) as T;
}

export const api = {
  setupStatus: () => request<{ needsSetup: boolean; version: string }>("GET", "/api/setup/status"),
  setup: (setupCode: string, username: string, password: string) =>
    request<{ signedIn: boolean; username?: string }>("POST", "/api/setup", { setupCode, username, password }),
  login: (username: string, password: string) =>
    request<{ signedIn: boolean; username?: string }>("POST", "/api/auth/login", { username, password }),
  logout: () => request<void>("POST", "/api/auth/logout", {}),
  me: () => request<{ signedIn: boolean; username?: string }>("GET", "/api/auth/me"),
  changePassword: (currentPassword: string, newPassword: string) =>
    request<void>("POST", "/api/auth/password", { currentPassword, newPassword }),

  version: () => request<BuildInfo>("GET", "/api/system/version"),
  changelog: () => request<{ releases: ChangelogRelease[] }>("GET", "/api/system/changelog"),

  servers: () => request<{ servers: ServerStatus[] }>("GET", "/api/servers"),
  refreshServer: (id: string) => request<{ server: ServerStatus }>("POST", `/api/servers/${encodeURIComponent(id)}/refresh`, {}),
  removeServer: (id: string) => request<void>("DELETE", `/api/servers/${encodeURIComponent(id)}`),

  startPlexPin: (mode: "redirect" | "link", forwardUrl?: string) =>
    request<{ pinId: number; code: string; authUrl?: string; linkUrl?: string; expiresInSeconds: number }>(
      "POST", "/api/plex/pins", { mode, forwardUrl },
    ),
  plexPinStatus: (pinId: number) =>
    request<{ status: "pending" | "approved" | "expired"; signInId?: string }>("GET", `/api/plex/pins/${pinId}`),
  plexPasswordSignIn: (login: string, password: string, verificationCode?: string) =>
    request<{ signInId: string }>("POST", "/api/plex/signin", { login, password, verificationCode }),
  plexServers: (signInId: string) =>
    request<{ account: { name: string; hasPlexPass: boolean }; servers: PlexServerChoice[] }>(
      "GET", `/api/plex/signins/${encodeURIComponent(signInId)}/servers`,
    ),
  addPlexServer: (signInId: string, clientIdentifier: string, address?: string) =>
    request<{ server: ServerStatus }>("POST", `/api/plex/signins/${encodeURIComponent(signInId)}/servers`, { clientIdentifier, address }),
  setServerAddress: (id: string, address: string | null) =>
    request<{ server: ServerStatus }>("PUT", `/api/servers/${encodeURIComponent(id)}/address`, { address }),

  addSiloServer: (url: string, apiKey: string, name?: string) =>
    request<{ server: ServerStatus }>("POST", "/api/silo/servers", { url, apiKey, name }),
};
