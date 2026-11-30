import type { CapabilityRequirement, ConnectionScope, ServerHealth, ServerKind } from "./api";

export const kindLabel: Record<ServerKind, string> = {
  plex: "Plex",
  silo: "Silo",
  jellyfin: "Jellyfin",
};

export const scopeLabel: Record<ConnectionScope, string> = {
  local: "Local",
  remote: "Remote",
  relay: "Relay",
  overlay: "Overlay",
};

export const scopeHelp: Record<ConnectionScope, string> = {
  local: "Direct connection on your network.",
  remote: "Direct connection over the internet.",
  relay: "Through Plex's relay service, which limits bandwidth. Stark could not reach the server directly.",
  overlay: "Through an overlay network such as Tailscale.",
};

export const healthLabel: Record<ServerHealth, string> = {
  unknown: "Checking",
  online: "Online",
  degraded: "Degraded",
  offline: "Offline",
  unauthorized: "Sign-in needed",
};

export const capabilityLabel: Record<string, string> = {
  activity: "Now playing",
  realtimeEvents: "Live events",
  history: "History",
  terminateStream: "Stop streams",
  pauseResumeStream: "Pause and resume streams",
  messageStream: "Message viewers",
  resourceStatistics: "CPU, memory and network charts",
  bandwidthStatistics: "Bandwidth",
  logs: "Logs",
  libraryRefresh: "Library refresh",
};

export const requirementLabel: Record<CapabilityRequirement, string> = {
  plexPass: "Needs Plex Pass",
  adminCredential: "Needs an admin key",
  notSupported: "Not supported by this server",
};
