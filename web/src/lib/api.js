// Typed client for Stark's own API. Every call goes to the same origin with the session cookie;
// Plex and Silo tokens never reach the browser.
export class ApiError extends Error {
    status;
    constructor(status, message) {
        super(message);
        this.status = status;
    }
}
function statsQuery(period, server, who = "everyone", media = "all") {
    const query = new URLSearchParams({ period, server, tz: String(-new Date().getTimezoneOffset()) });
    if (who !== "everyone")
        query.set("who", who);
    if (media !== "all")
        query.set("media", media);
    return query.toString();
}
export function avatarUrl(personId) {
    return `/api/people/${personId}/avatar`;
}
async function request(method, path, body, signal) {
    const response = await fetch(path, {
        method,
        signal,
        credentials: "same-origin",
        headers: body === undefined ? { Accept: "application/json" } : { Accept: "application/json", "Content-Type": "application/json" },
        body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (!response.ok) {
        let message = `Request failed (${response.status})`;
        try {
            const data = await response.json();
            if (data?.error?.message)
                message = data.error.message;
        }
        catch {
            // Not JSON; keep the generic message.
        }
        throw new ApiError(response.status, message);
    }
    // 202 and 204 replies (counting libraries, for one) carry no body; Safari's JSON error for an empty body
    // reads "The string did not match the expected pattern".
    const text = await response.text();
    return (text ? JSON.parse(text) : undefined);
}
export const api = {
    setupStatus: () => request("GET", "/api/setup/status"),
    setup: (setupCode, username, password) => request("POST", "/api/setup", { setupCode, username, password }),
    login: (username, password) => request("POST", "/api/auth/login", { username, password }),
    logout: () => request("POST", "/api/auth/logout", {}),
    signInProviders: () => request("GET", "/api/auth/providers"),
    startPlexLogin: () => request("POST", "/api/auth/plex/start", {}),
    pollPlexLogin: (id) => request("POST", `/api/auth/plex/${encodeURIComponent(id)}`, {}),
    startSiloLogin: (serverId) => request("POST", "/api/auth/silo/start", { serverId }),
    pollSiloLogin: (id) => request("POST", `/api/auth/silo/${encodeURIComponent(id)}`, {}),
    cancelSiloLogin: (id) => request("POST", `/api/auth/silo/${encodeURIComponent(id)}/cancel`, {}),
    me: () => request("GET", "/api/auth/me"),
    profiles: () => request("GET", "/api/auth/profiles"),
    pickProfile: (personId, pin) => request("POST", "/api/auth/profiles/pick", { personId, pin }),
    setPin: (pin, password) => request("PUT", "/api/auth/pin", { pin, password }),
    connectPlexHome: (pin) => request("PUT", "/api/auth/plex-home", { pin }),
    starkUsers: () => request("GET", "/api/stark/users"),
    setStarkUser: (personId, allowed, admin) => request("PUT", `/api/stark/users/${personId}`, { allowed, admin }),
    setPermissions: (everyone) => request("PUT", "/api/stark/permissions", { everyone }),
    changePassword: (currentPassword, newPassword) => request("POST", "/api/auth/password", { currentPassword, newPassword }),
    version: () => request("GET", "/api/system/version"),
    changelog: () => request("GET", "/api/system/changelog"),
    servers: () => request("GET", "/api/servers"),
    refreshServer: (id) => request("POST", `/api/servers/${encodeURIComponent(id)}/refresh`, {}),
    removeServer: (id) => request("DELETE", `/api/servers/${encodeURIComponent(id)}`),
    startPlexPin: (mode, forwardUrl) => request("POST", "/api/plex/pins", { mode, forwardUrl }),
    plexPinStatus: (pinId) => request("GET", `/api/plex/pins/${pinId}`),
    plexPasswordSignIn: (login, password, verificationCode) => request("POST", "/api/plex/signin", { login, password, verificationCode }),
    plexServers: (signInId) => request("GET", `/api/plex/signins/${encodeURIComponent(signInId)}/servers`),
    addPlexServer: (signInId, clientIdentifier, address, friendlyName) => request("POST", `/api/plex/signins/${encodeURIComponent(signInId)}/servers`, { clientIdentifier, address, friendlyName }),
    setServerName: (id, name) => request("PUT", `/api/servers/${encodeURIComponent(id)}/name`, { name }),
    setServerAddress: (id, address) => request("PUT", `/api/servers/${encodeURIComponent(id)}/address`, { address }),
    addSiloServer: (url, apiKey, name) => request("POST", "/api/silo/servers", { url, apiKey, name }),
    activity: () => request("GET", "/api/activity"),
    mediaDetails: (serverId, itemId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}`),
    person: (serverId, personId, name, photo) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/people/${encodeURIComponent(personId)}?${new URLSearchParams({ name, ...(photo ? { photo } : {}) })}`),
    stopSession: (serverId, sessionId, reason) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/sessions/stop`, { sessionId, reason }),
    pauseSession: (serverId, sessionId, paused) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/sessions/pause`, { sessionId, paused }),
    messageSession: (serverId, sessionId, message) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/sessions/message`, { sessionId, message }),
    resources: (serverId, after) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/resources${after !== undefined ? `?after=${after}` : ""}`),
    conversions: (serverId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/conversions`),
    browse: (serverId, library, kind, filter, next) => {
        // encodeURIComponent, not URLSearchParams: Stark's server reads "+" as a plus sign, not a space.
        const parts = [`kind=${kind}`];
        if (filter)
            parts.push(`filter=${encodeURIComponent(filter.key)}`, `value=${encodeURIComponent(filter.value)}`);
        if (next)
            parts.push(`next=${encodeURIComponent(next)}`);
        return request("GET", `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/items?${parts.join("&")}`);
    },
    browseFilters: (serverId, library, kind) => request("GET", `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/filters?kind=${kind}`),
    browseFilterValues: (serverId, library, kind, filter) => request("GET", `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/filters/${encodeURIComponent(filter)}?kind=${kind}`),
    browseCollections: (serverId, library, next) => request("GET", `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/collections${next ? `?next=${encodeURIComponent(next)}` : ""}`),
    browseChildren: (serverId, library, id, kind, next) => request("GET", `/api/features/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(library)}/children/${encodeURIComponent(id)}?kind=${kind}${next ? `&next=${encodeURIComponent(next)}` : ""}`),
    libraries: (serverId) => request("GET", `/api/features/${encodeURIComponent(serverId)}/libraries`),
    saveLibraryLayout: (serverId, layout) => request("PUT", `/api/features/${encodeURIComponent(serverId)}/libraries/layout`, layout),
    countLibraries: (serverId) => request("POST", `/api/features/${encodeURIComponent(serverId)}/libraries/count`),
    recentlyAdded: (serverId, type) => request("GET", `/api/features/${encodeURIComponent(serverId)}/recent?type=${type}`),
    updates: () => request("GET", "/api/updates"),
    saveUpdateSettings: (settings) => request("PUT", "/api/updates/settings", settings),
    checkUpdates: () => request("POST", "/api/updates/check"),
    linkSettings: () => request("GET", "/api/settings/links"),
    saveLinkSettings: (settings) => request("PUT", "/api/settings/links", settings),
    resourceHistory: (serverId, hours) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/resources/history?hours=${hours}`),
    logs: (serverId, after) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/logs${after ? `?after=${encodeURIComponent(after)}` : ""}`),
    logArchiveUrl: (serverId) => `/api/servers/${encodeURIComponent(serverId)}/logs/archive`,
    liveConnection: (serverId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/live`),
    setSiloEventsKey: (serverId, apiKey) => request("PUT", `/api/servers/${encodeURIComponent(serverId)}/silo/events-key`, { apiKey }),
    statsOverview: (period, server, who, media) => request("GET", `/api/stats/overview?${statsQuery(period, server, who, media)}`),
    statsTitle: (period, server, type, title, year) => request("GET", 
    // encodeURIComponent, not URLSearchParams: Stark's server reads "+" as a plus sign, not a space.
    `/api/stats/title?${statsQuery(period, server)}&type=${type}&title=${encodeURIComponent(title)}${year !== undefined ? `&year=${year}` : ""}`),
    listLookup: (serverId, items) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/lists/lookup`, { items }),
    setFavorite: (serverId, itemId, on) => request("PUT", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/favorite`, { on }),
    collections: (serverId, itemId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/collections`),
    setInCollection: (serverId, itemId, collectionId, on) => request(on ? "PUT" : "DELETE", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/collections/${encodeURIComponent(collectionId)}`),
    createCollection: (serverId, itemId, title) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/collections`, { title }),
    rating: (serverId, itemId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/rating`),
    setRating: (serverId, itemId, rating, context) => request("PUT", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/rating`, { rating, context }),
    ratingParents: (serverId, itemId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/parents`),
    statsRatings: (period, server, who, media) => request("GET", `/api/stats/ratings?${statsQuery(period, server, who, media)}`),
    statsRatedTitles: (period, server, who, media, rating) => request("GET", `/api/stats/ratings/titles?${statsQuery(period, server, who, media)}${rating ? `&rating=${rating}` : ""}`),
    statsPersonLookup: (serverId, userId, name) => request("GET", `/api/stats/person-lookup?server=${encodeURIComponent(serverId)}&name=${encodeURIComponent(name)}${userId ? `&user=${encodeURIComponent(userId)}` : ""}`),
    statsPerson: (period, server, id) => request("GET", `/api/stats/people/${id}?${statsQuery(period, server)}`),
    statsPeople: (period, server) => request("GET", `/api/stats/people?${statsQuery(period, server)}`),
    statsLibraries: (period, server, who, media) => request("GET", `/api/stats/libraries?${statsQuery(period, server, who, media)}`),
    linkAccount: (accountId, personId) => request("POST", `/api/stats/accounts/${accountId}/link`, { personId }),
    renamePerson: (personId, name) => request("PUT", `/api/stats/people/${personId}`, { name }),
    /** Sets a person's alias; an empty string clears it. */
    setAlias: (personId, alias) => request("PUT", `/api/stats/people/${personId}`, { alias }),
    setPersonHidden: (personId, hidden) => request("PUT", `/api/stats/people/${personId}`, { hidden }),
    serverActivity: (serverId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/activity`),
    cancelActivity: (serverId, activityId) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/activity/${encodeURIComponent(activityId)}/cancel`),
    serverTasks: (serverId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/tasks`),
    runTask: (serverId, taskId, stop = false) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/tasks/${encodeURIComponent(taskId)}/${stop ? "stop" : "run"}`),
    serverMaintenance: (serverId, action, message) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/maintenance/${encodeURIComponent(action)}`, action === "restart" ? { message } : undefined),
    historyForItem: (serverId, itemId) => request("GET", `/api/history/item?server=${encodeURIComponent(serverId)}&item=${encodeURIComponent(itemId)}`),
    itemAction: (serverId, itemId, action) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/${action}`, {}),
    artwork: (serverId, itemId, kind, show) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/artwork?kind=${kind}${show ? "&show=1" : ""}`),
    useArtwork: (serverId, itemId, kind, choice) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/artwork`, { kind, choice }),
    uploadArtwork: (serverId, itemId, kind, data) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/artwork/upload`, { kind, data }),
    search: (query, signal) => request("GET", `/api/search?q=${encodeURIComponent(query)}`, undefined, signal),
    matches: (serverId, itemId, title, year) => {
        const query = new URLSearchParams();
        if (title)
            query.set("title", title);
        if (year)
            query.set("year", String(year));
        const suffix = query.toString();
        return request("GET", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/match${suffix ? `?${suffix}` : ""}`);
    },
    applyMatch: (serverId, itemId, choice) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/items/${encodeURIComponent(itemId)}/match`, { choice }),
    libraryAction: (serverId, libraryId, action) => request("POST", `/api/servers/${encodeURIComponent(serverId)}/libraries/${encodeURIComponent(libraryId)}/${action}`),
    serverDevices: (serverId) => request("GET", `/api/servers/${encodeURIComponent(serverId)}/devices`),
    removeDevice: (serverId, deviceId, userId) => request("DELETE", `/api/servers/${encodeURIComponent(serverId)}/devices/${encodeURIComponent(deviceId)}${userId ? `?user=${encodeURIComponent(userId)}` : ""}`),
    history: (who, server, before, q, person) => request("GET", `/api/history?who=${who}&server=${encodeURIComponent(server)}${before ? `&before=${encodeURIComponent(before)}` : ""}${q ? `&q=${encodeURIComponent(q)}` : ""}${person !== undefined ? `&person=${person}` : ""}`),
    historyDetail: (id) => request("GET", `/api/history/${id}`),
    users: (period, server) => request("GET", `/api/users?period=${period}&server=${encodeURIComponent(server)}`),
    manage: (serverId) => request("GET", `/api/manage/${encodeURIComponent(serverId)}`),
    managedUser: (serverId, userId) => request("GET", `/api/manage/${encodeURIComponent(serverId)}/users/${encodeURIComponent(userId)}`),
    saveManagedUser: (serverId, userId, body) => request("PUT", `/api/manage/${encodeURIComponent(serverId)}/users/${encodeURIComponent(userId)}`, body),
    removeManagedUser: (serverId, userId) => request("DELETE", `/api/manage/${encodeURIComponent(serverId)}/users/${encodeURIComponent(userId)}`),
    invite: (serverId, body) => request("POST", `/api/manage/${encodeURIComponent(serverId)}/invites`, body),
    cancelInvite: (serverId, inviteId) => request("DELETE", `/api/manage/${encodeURIComponent(serverId)}/invites/${encodeURIComponent(inviteId)}`),
    events: (serverId) => request("GET", `/api/events/alerts${serverId ? `?server=${encodeURIComponent(serverId)}` : ""}`),
    clearEvents: (serverId) => request("DELETE", `/api/events/alerts${serverId ? `?server=${encodeURIComponent(serverId)}` : ""}`),
    alertSettings: () => request("GET", "/api/settings/alerts"),
    updateAlerts: (alerts) => request("PUT", "/api/settings/alerts", { alerts }),
    plexWebhook: () => request("GET", "/api/settings/webhooks/plex"),
    regeneratePlexWebhook: () => request("POST", "/api/settings/webhooks/plex/secret", {}),
    notifications: () => request("GET", "/api/settings/notifications"),
    updateNotifications: (appriseKey, appriseTag) => request("PUT", "/api/settings/notifications", { appriseKey, appriseTag }),
    setAttachPosters: (attachPosters) => request("PUT", "/api/settings/notifications/posters", { attachPosters }),
    testNotification: () => request("POST", "/api/settings/notifications/test", {}),
};
