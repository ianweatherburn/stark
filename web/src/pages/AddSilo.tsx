import { KindMark } from "../components/ServerBits";
import { useState, type FormEvent } from "react";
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

  function submit(event: FormEvent) {
    event.preventDefault();
    add.mutate();
  }

  return (
    <div className="mx-auto max-w-2xl">
      <Link to="/servers" className="mb-3 inline-flex min-h-11 items-center gap-1 text-sm text-slate-600 dark:text-slate-400">
        <ArrowLeft className="size-4" aria-hidden="true" /> Servers
      </Link>
      <PageTitle><span className="inline-flex items-center gap-3"><KindMark kind="silo" className="size-8" /> Add a Silo server</span></PageTitle>

      <Card className="mb-4">
        <h2 className="text-base font-semibold">First, create an admin API key in Silo</h2>
        <p className="mt-1 text-sm text-slate-600 dark:text-slate-400">
          Stark needs an <strong>unscoped admin API key</strong>. Without admin access Silo won't share its logs, CPU and memory statistics, or
          let Stark stop and pause streams.
        </p>
        <ol className="mt-3 list-decimal space-y-1.5 pl-5 text-sm">
          <li>Sign in to Silo with an administrator account.</li>
          <li>Find API keys in Silo's settings and create a new key named "Stark".</li>
          <li>
            Make it an <strong>account key</strong>, not a profile key. Silo never gives a profile key admin access, even on the primary profile.
          </li>
          <li>Leave the scopes empty, so the key is unscoped and can reach the admin monitoring routes.</li>
          <li>
            Copy the key. It starts with <code className="font-mono">sa_</code> and Silo shows it only once.
          </li>
        </ol>
        <p className="mt-3 text-xs text-slate-500">
          Stark encrypts the key before saving it and never sends it back to your browser. You can revoke it in Silo at any time.
        </p>
      </Card>

      <Card>
        <form onSubmit={submit} className="space-y-4">
          <Field
            label="Silo server address"
            type="url"
            value={url}
            onChange={(event) => setUrl(event.target.value)}
            placeholder="http://192.168.1.20:8096"
            autoCapitalize="none"
            inputMode="url"
            required
            hint="The address you open Silo at on your network, including the port. If Stark runs on the same Docker network, the container name works too."
          />
          <Field
            label="Admin API key"
            type="password"
            value={apiKey}
            onChange={(event) => setApiKey(event.target.value)}
            placeholder="sa_…"
            autoComplete="off"
            autoCapitalize="none"
            spellCheck={false}
            required
          />
          <Field
            label="Friendly name (optional)"
            value={name}
            onChange={(event) => setName(event.target.value)}
            maxLength={60}
            hint="Shown everywhere in Stark instead of the server's address. Leave it empty to use the address. You can change it later with Rename."
          />
          <ErrorText error={add.error} />
          <Button type="submit" disabled={add.isPending}>
            {add.isPending ? "Checking the server…" : "Add Silo server"}
          </Button>
        </form>
      </Card>
    </div>
  );
}
