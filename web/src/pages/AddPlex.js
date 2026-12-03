import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { KindMark } from "../components/ServerBits";
import { useEffect, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft, ExternalLink } from "lucide-react";
import { api, ApiError } from "../lib/api";
import { setActiveServer } from "../lib/hooks";
import { scopeLabel } from "../lib/labels";
import { Button, Card, ErrorText, Field, PageTitle } from "../components/Form";
const methods = [
    { id: "redirect", label: "Sign in with Plex", help: "Opens Plex's own sign-in page in a new tab. Best on this device." },
    { id: "link", label: "Link code", help: "Shows a 4-character code to enter at plex.tv/link on any device already signed in to Plex." },
    { id: "password", label: "Plex password", help: "Type your Plex account details here. Stark passes them to plex.tv once and never stores them." },
];
/// Polls a Plex PIN until it is approved or expires, then hands back the sign-in id.
function usePinPolling(pinId, onApproved) {
    const [expired, setExpired] = useState(false);
    const approved = useRef(onApproved);
    approved.current = onApproved;
    const status = useQuery({
        queryKey: ["plexPin", pinId],
        queryFn: () => api.plexPinStatus(pinId),
        enabled: pinId !== null && !expired,
        refetchInterval: 2000,
        refetchIntervalInBackground: true,
        gcTime: 0,
    });
    useEffect(() => {
        if (status.data?.status === "approved" && status.data.signInId)
            approved.current(status.data.signInId);
        if (status.data?.status === "expired")
            setExpired(true);
    }, [status.data]);
    useEffect(() => setExpired(false), [pinId]);
    return { expired, error: status.error };
}
function PinSignIn({ mode, onSignedIn }) {
    const [pin, setPin] = useState(null);
    const [error, setError] = useState(null);
    const polling = usePinPolling(pin?.pinId ?? null, onSignedIn);
    async function start() {
        setError(null);
        // Open the tab synchronously inside the click so browsers don't block it as a pop-up.
        const tab = mode === "redirect" ? window.open("about:blank", "_blank") : null;
        try {
            const created = await api.startPlexPin(mode);
            setPin(created);
            if (tab && created.authUrl)
                tab.location.href = created.authUrl;
        }
        catch (failure) {
            tab?.close();
            setError(failure);
        }
    }
    if (!pin || polling.expired) {
        return (_jsxs("div", { className: "space-y-3", children: [polling.expired && _jsx("p", { className: "text-sm text-amber-700 dark:text-amber-300", children: "That code expired. Start again." }), _jsx(ErrorText, { error: error }), _jsx(Button, { onClick: start, children: mode === "redirect" ? "Open Plex sign-in" : "Get a link code" })] }));
    }
    return (_jsxs("div", { className: "space-y-3", children: [mode === "link" ? (_jsxs(_Fragment, { children: [_jsxs("p", { className: "text-sm", children: ["On a device signed in to Plex, go to", " ", _jsx("a", { href: "https://plex.tv/link", target: "_blank", rel: "noreferrer", className: "font-medium text-sky-600 underline dark:text-sky-400", children: "plex.tv/link" }), " ", "and enter:"] }), _jsx("p", { className: "font-mono text-4xl font-bold tracking-[0.3em]", "aria-live": "polite", children: pin.code })] })) : (_jsxs("p", { className: "text-sm", children: ["Approve Stark in the Plex tab, then come back here.", " ", pin.authUrl && (_jsxs("a", { href: pin.authUrl, target: "_blank", rel: "noreferrer", className: "inline-flex items-center gap-1 font-medium text-sky-600 underline dark:text-sky-400", children: ["Reopen it ", _jsx(ExternalLink, { className: "size-3.5", "aria-hidden": "true" })] }))] })), _jsx("p", { className: "text-sm text-slate-500", "aria-live": "polite", children: "Waiting for Plex to confirm\u2026" }), _jsx(ErrorText, { error: polling.error })] }));
}
function PasswordSignIn({ onSignedIn }) {
    const [login, setLogin] = useState("");
    const [password, setPassword] = useState("");
    const [code, setCode] = useState("");
    const signIn = useMutation({
        mutationFn: () => api.plexPasswordSignIn(login.trim(), password, code.trim() || undefined),
        onSuccess: (result) => onSignedIn(result.signInId),
    });
    function submit(event) {
        event.preventDefault();
        signIn.mutate();
    }
    return (_jsxs("form", { onSubmit: submit, className: "space-y-4", children: [_jsx(Field, { label: "Plex email or username", value: login, onChange: (event) => setLogin(event.target.value), autoComplete: "username", autoCapitalize: "none", required: true }), _jsx(Field, { label: "Plex password", type: "password", value: password, onChange: (event) => setPassword(event.target.value), autoComplete: "current-password", required: true }), _jsx(Field, { label: "Two-factor code (if you use one)", value: code, onChange: (event) => setCode(event.target.value), inputMode: "numeric", autoComplete: "one-time-code", pattern: "[0-9]{6}", maxLength: 6 }), _jsx(ErrorText, { error: signIn.error }), _jsx(Button, { type: "submit", disabled: signIn.isPending, children: signIn.isPending ? "Signing in…" : "Sign in to Plex" })] }));
}
function ChooseServer({ signInId, onRestart }) {
    const queryClient = useQueryClient();
    const navigate = useNavigate();
    const choices = useQuery({ queryKey: ["plexServers", signInId], queryFn: () => api.plexServers(signInId), gcTime: 0 });
    const [address, setAddress] = useState("");
    const [friendlyName, setFriendlyName] = useState("");
    const add = useMutation({
        mutationFn: (clientIdentifier) => api.addPlexServer(signInId, clientIdentifier, address.trim() || undefined, friendlyName.trim() || undefined),
        onSuccess: async (result) => {
            setActiveServer(result.server.id);
            await queryClient.invalidateQueries({ queryKey: ["servers"] });
            navigate("/servers");
        },
    });
    if (choices.isPending)
        return _jsx("p", { className: "text-sm text-slate-500", children: "Finding servers on your Plex account\u2026" });
    if (choices.isError) {
        const expired = choices.error instanceof ApiError && choices.error.status === 410;
        return (_jsxs("div", { className: "space-y-3", children: [_jsx(ErrorText, { error: choices.error }), expired && _jsx(Button, { onClick: onRestart, children: "Sign in again" })] }));
    }
    const { account, servers } = choices.data;
    return (_jsxs("div", { className: "space-y-4", children: [_jsxs("p", { className: "text-sm", children: ["Signed in as ", _jsx("strong", { children: account.name }), "."] }), !account.hasPlexPass && (_jsx("p", { className: "rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-900 dark:bg-amber-500/10 dark:text-amber-200", children: "This account doesn't have Plex Pass. Stark can still show what's playing, history and logs, but stopping streams, messaging viewers, and CPU and bandwidth statistics need Plex Pass. Stark marks each one on the server card." })), servers.length === 0 && _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "No Plex servers were found on this account." }), servers.length > 0 && (_jsx(Field, { label: "Server address on your network (optional)", value: address, onChange: (event) => setAddress(event.target.value), placeholder: "192.168.1.50:32400", autoCapitalize: "none", spellCheck: false, inputMode: "url", hint: "Fill this in if Stark would otherwise end up on Plex's relay, which is common when Plex runs in Docker. Enter the IP address or host name Stark can reach Plex at, and the port (32400 by default). Stark checks it before adding the server." })), servers.length > 0 && (_jsx(Field, { label: "Friendly name (optional)", value: friendlyName, onChange: (event) => setFriendlyName(event.target.value), maxLength: 60, hint: "Shown everywhere in Stark instead of the server's own name. Leave it empty to use the name Plex reports. You can change it later with Rename." })), _jsx("ul", { className: "space-y-3", children: servers.map((server) => {
                    const disabled = !server.owned || server.alreadyAdded || add.isPending;
                    const reason = server.alreadyAdded
                        ? "Already added."
                        : !server.owned
                            ? "Shared with you. Stark needs a server you own, because monitoring needs the server owner's access."
                            : null;
                    return (_jsx("li", { className: "rounded-lg border border-slate-200 p-3 dark:border-slate-800", children: _jsxs("div", { className: "flex flex-wrap items-center justify-between gap-3", children: [_jsxs("div", { className: "min-w-0", children: [_jsx("p", { className: "font-semibold", children: server.name }), _jsxs("p", { className: "text-xs text-slate-500", children: [server.version ? `Plex ${server.version} · ` : "", server.connections.map((connection) => scopeLabel[connection.scope]).filter((value, index, all) => all.indexOf(value) === index).join(", ") ||
                                                    "No addresses published"] }), reason && _jsx("p", { className: "mt-1 text-xs text-slate-500", children: reason })] }), _jsx(Button, { onClick: () => add.mutate(server.clientIdentifier), disabled: disabled, children: add.isPending && add.variables === server.clientIdentifier ? "Connecting…" : "Add" })] }) }, server.clientIdentifier));
                }) }), _jsx(ErrorText, { error: add.error }), _jsx("p", { className: "text-xs text-slate-500", children: "Stark tries the address you entered first, then your server's local and remote addresses, and uses Plex's relay only if nothing else answers. Its card shows which one it picked, and you can change the address there later." })] }));
}
export function AddPlexPage() {
    const [method, setMethod] = useState("redirect");
    const [signInId, setSignInId] = useState(null);
    return (_jsxs("div", { className: "mx-auto max-w-2xl", children: [_jsxs(Link, { to: "/servers", className: "mb-3 inline-flex min-h-11 items-center gap-1 text-sm text-slate-600 dark:text-slate-400", children: [_jsx(ArrowLeft, { className: "size-4", "aria-hidden": "true" }), " Servers"] }), _jsx(PageTitle, { children: _jsxs("span", { className: "inline-flex items-center gap-3", children: [_jsx(KindMark, { kind: "plex", className: "size-8" }), " Add a Plex server"] }) }), _jsx(Card, { children: signInId ? (_jsx(ChooseServer, { signInId: signInId, onRestart: () => setSignInId(null) })) : (_jsxs("div", { className: "space-y-5", children: [_jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: "Plex servers don't have their own passwords; every sign-in goes through your plex.tv account. Any method works: after you sign in, you pick your server and can enter its address on your network (for example 192.168.1.50:32400). Choose how to sign in:" }), _jsx("div", { role: "tablist", className: "grid gap-2 sm:grid-cols-3", children: methods.map((item) => (_jsx("button", { role: "tab", "aria-selected": method === item.id, onClick: () => setMethod(item.id), className: `min-h-11 rounded-lg border px-3 py-2 text-sm font-medium ${method === item.id
                                    ? "border-amber-400 bg-amber-50 text-slate-950 dark:bg-amber-400/10 dark:text-amber-100"
                                    : "border-slate-200 text-slate-600 dark:border-slate-800 dark:text-slate-400"}`, children: item.label }, item.id))) }), _jsx("p", { className: "text-sm text-slate-600 dark:text-slate-400", children: methods.find((item) => item.id === method)?.help }), method === "password" ? (_jsx(PasswordSignIn, { onSignedIn: setSignInId })) : (_jsx(PinSignIn, { mode: method, onSignedIn: setSignInId }, method))] })) })] }));
}
