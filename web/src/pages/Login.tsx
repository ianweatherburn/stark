import { useState, type FormEvent } from "react";
import { Navigate, useLocation, useNavigate } from "react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "../lib/api";
import { AuthShell } from "../components/AuthShell";
import { Button, ErrorText, Field } from "../components/Form";

export function LoginPage() {
  const status = useQuery({ queryKey: ["setupStatus"], queryFn: api.setupStatus });
  // Devices on a local network (STARK_LOCAL_NETWORKS) are already signed in, so skip this page.
  const me = useQuery({ queryKey: ["me"], queryFn: api.me, enabled: status.data?.needsSetup === false, staleTime: 0 });
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const location = useLocation();
  const from = (location.state as { from?: string } | null)?.from ?? "/";
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");

  const login = useMutation({
    mutationFn: () => api.login(username.trim(), password),
    onSuccess: (result) => {
      queryClient.setQueryData(["me"], result);
      navigate(from.startsWith("/") && !from.startsWith("//") ? from : "/", { replace: true });
    },
  });

  if (status.data?.needsSetup) return <Navigate to="/setup" replace />;
  if (me.data?.signedIn) return <Navigate to={from.startsWith("/") && !from.startsWith("//") ? from : "/"} replace />;

  function submit(event: FormEvent) {
    event.preventDefault();
    login.mutate();
  }

  return (
    <AuthShell title="Sign in to Stark">
      <form onSubmit={submit} className="space-y-4">
        <Field label="Username" value={username} onChange={(event) => setUsername(event.target.value)} autoComplete="username" autoCapitalize="none" required />
        <Field label="Password" type="password" value={password} onChange={(event) => setPassword(event.target.value)} autoComplete="current-password" required />
        <ErrorText error={login.error} />
        <Button type="submit" disabled={login.isPending} className="w-full">
          {login.isPending ? "Signing in…" : "Sign in"}
        </Button>
      </form>
      {status.data && <p className="mt-4 text-center text-xs text-slate-500">Stark {status.data.version}</p>}
    </AuthShell>
  );
}
