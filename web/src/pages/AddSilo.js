import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { KindMark } from "../components/ServerBits";
import { useState } from "react";
import { Link, useNavigate } from "react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { ArrowLeft } from "lucide-react";
import { api } from "../lib/api";
import { setActiveServer } from "../lib/hooks";
import { Button, Card, ErrorText, Field, PageTitle } from "../components/Form";
export function AddSiloPage() {
    const queryClient = useQueryClient();
    const navigate = useNavigate();
    const [url, setUrl] = useState("");
    const [apiKey, setApiKey] = useState("");
    const [name, setName] = useState("");
    const add = useMutation({
        mutationFn: () => api.addSiloServer(url.trim(), apiKey.trim(), name.trim() || undefined),
        onSuccess: async (result) => {
            setActiveServer(result.server.id);
            await queryClient.invalidateQueries({ queryKey: ["servers"] });
            navigate("/servers");
        },
    });
    function submit(event) {
        event.preventDefault();
        add.mutate();
    }
    return (_jsxs("div", { className: "mx-auto max-w-2xl", children: [_jsxs(Link, { to: "/servers", className: "mb-3 inline-flex min-h-11 items-center gap-1 text-sm text-slate-600 dark:text-slate-400", children: [_jsx(ArrowLeft, { className: "size-4", "aria-hidden": "true" }), " Servers"] }), _jsx(PageTitle, { children: _jsxs("span", { className: "inline-flex items-center gap-3", children: [_jsx(KindMark, { kind: "silo", className: "size-8" }), " Add a Silo server"] }) }), _jsxs(Card, { className: "mb-4", children: [_jsx("h2", { className: "text-base font-semibold", children: "First, create an admin API key in Silo" }), _jsxs("p", { className: "mt-1 text-sm text-slate-600 dark:text-slate-400", children: ["Stark needs an ", _jsx("strong", { children: "unscoped admin API key" }), ". Without admin access Silo won't share its logs, CPU and memory statistics, or let Stark stop and pause streams."] }), _jsxs("ol", { className: "mt-3 list-decimal space-y-1.5 pl-5 text-sm", children: [_jsx("li", { children: "Sign in to Silo with an administrator account." }), _jsx("li", { children: "Find API keys in Silo's settings and create a new key named \"Stark\"." }), _jsxs("li", { children: ["Make it an ", _jsx("strong", { children: "account key" }), ", not a profile key. Silo never gives a profile key admin access, even on the primary profile."] }), _jsx("li", { children: "Leave the scopes empty, so the key is unscoped and can reach the admin monitoring routes." }), _jsxs("li", { children: ["Copy the key. It starts with ", _jsx("code", { className: "font-mono", children: "sa_" }), " and Silo shows it only once."] })] }), _jsx("p", { className: "mt-3 text-xs text-slate-500", children: "Stark encrypts the key before saving it and never sends it back to your browser. You can revoke it in Silo at any time." })] }), _jsx(Card, { children: _jsxs("form", { onSubmit: submit, className: "space-y-4", children: [_jsx(Field, { label: "Silo server address", type: "url", value: url, onChange: (event) => setUrl(event.target.value), placeholder: "http://192.168.1.20:8096", autoCapitalize: "none", inputMode: "url", required: true, hint: "The address you open Silo at on your network, including the port. If Stark runs on the same Docker network, the container name works too." }), _jsx(Field, { label: "Admin API key", type: "password", value: apiKey, onChange: (event) => setApiKey(event.target.value), placeholder: "sa_\u2026", autoComplete: "off", autoCapitalize: "none", spellCheck: false, required: true }), _jsx(Field, { label: "Friendly name (optional)", value: name, onChange: (event) => setName(event.target.value), maxLength: 60, hint: "Shown everywhere in Stark instead of the server's address. Leave it empty to use the address. You can change it later with Rename." }), _jsx(ErrorText, { error: add.error }), _jsx(Button, { type: "submit", disabled: add.isPending, children: add.isPending ? "Checking the server…" : "Add Silo server" })] }) })] }));
}
