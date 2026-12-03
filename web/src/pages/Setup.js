import { jsx as _jsx, Fragment as _Fragment, jsxs as _jsxs } from "react/jsx-runtime";
import { useState } from "react";
import { Navigate, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "../lib/api";
import { AuthShell } from "../components/AuthShell";
import { Button, ErrorText, Field } from "../components/Form";
export function SetupPage() {
    const status = useQuery({ queryKey: ["setupStatus"], queryFn: api.setupStatus });
    const queryClient = useQueryClient();
    const navigate = useNavigate();
    const [setupCode, setSetupCode] = useState("");
    const [username, setUsername] = useState("");
    const [password, setPassword] = useState("");
    const [confirm, setConfirm] = useState("");
    const [localError, setLocalError] = useState(null);
    const setup = useMutation({
        mutationFn: () => api.setup(setupCode.trim(), username.trim(), password),
        onSuccess: (result) => {
            // Seed the cache so the auth gate sees the new session at once instead of a stale answer.
            queryClient.setQueryData(["me"], result);
            queryClient.setQueryData(["setupStatus"], { needsSetup: false, version: status.data?.version ?? "" });
            navigate("/", { replace: true });
        },
    });
    if (status.data && !status.data.needsSetup)
        return _jsx(Navigate, { to: "/", replace: true });
    function submit(event) {
        event.preventDefault();
        setLocalError(null);
        if (password.length < 12)
            return setLocalError("Use a password of at least 12 characters.");
        if (password !== confirm)
            return setLocalError("The passwords don't match.");
        setup.mutate();
    }
    return (_jsx(AuthShell, { title: "Set up Stark", subtitle: "Create the owner account. This is the only account in this release, and it keeps working even if you later sign in with Plex or Silo.", children: _jsxs("form", { onSubmit: submit, className: "space-y-4", children: [_jsx(Field, { label: "Setup code", value: setupCode, onChange: (event) => setSetupCode(event.target.value), autoComplete: "one-time-code", autoCapitalize: "characters", placeholder: "XXXX-XXXX-XXXX", required: true, hint: _jsxs(_Fragment, { children: ["Stark prints this code in its container log when it starts without an owner, for example with", " ", _jsx("code", { className: "font-mono", children: "docker logs stark" }), ". It proves you control the server."] }) }), _jsx(Field, { label: "Username", value: username, onChange: (event) => setUsername(event.target.value), autoComplete: "username", autoCapitalize: "none", minLength: 3, maxLength: 64, required: true }), _jsx(Field, { label: "Password", type: "password", value: password, onChange: (event) => setPassword(event.target.value), autoComplete: "new-password", minLength: 12, required: true, hint: "At least 12 characters. A passphrase works well." }), _jsx(Field, { label: "Confirm password", type: "password", value: confirm, onChange: (event) => setConfirm(event.target.value), autoComplete: "new-password", required: true }), _jsx(ErrorText, { error: localError ?? setup.error }), _jsx(Button, { type: "submit", disabled: setup.isPending, className: "w-full", children: setup.isPending ? "Creating account…" : "Create owner account" })] }) }));
}
