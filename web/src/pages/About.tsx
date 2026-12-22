import { Link } from "react-router";
import { useQuery } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Card, PageTitle } from "../components/Form";

function formatDate(value?: string): string | undefined {
  if (!value) return undefined;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? value : date.toLocaleString([], { dateStyle: "medium", timeStyle: "short" });
}

export function AboutPage() {
  const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });

  const rows: [string, string | undefined][] = [
    ["Version", version.data?.version],
    ["Build", version.data?.build],
    ["Commit", version.data?.commit],
    ["Built", formatDate(version.data?.buildDate)],
  ];

  return (
    <div className="mx-auto max-w-2xl">
      <PageTitle>About Stark</PageTitle>
      <Card>
        <div className="flex items-center gap-3">
          <img src="/icon.svg" alt="" className="size-12" />
          <div>
            <p className="text-lg font-semibold">
              Stark {version.data?.version ?? ""}
              {version.data?.build && <span className="font-normal text-slate-500"> build {version.data.build}</span>}
            </p>
            <p className="text-sm text-slate-600 dark:text-slate-400">Monitor and manage your Plex and Silo servers.</p>
          </div>
        </div>
        <dl className="mt-5 divide-y divide-slate-200 text-sm dark:divide-slate-800">
          {rows.map(([label, value]) => (
            <div key={label} className="flex justify-between gap-4 py-2">
              <dt className="text-slate-500">{label}</dt>
              <dd className="break-all text-right font-mono">{value ?? "Not set"}</dd>
            </div>
          ))}
        </dl>
        <Link to="/changelog" className="mt-4 inline-flex min-h-11 items-center text-sm font-medium text-sky-600 dark:text-sky-400">
          See what's changed
        </Link>
        <p className="mt-2 text-sm text-slate-600 dark:text-slate-400">
          Free software under the AGPL-3.0 licence.{" "}
          <a
            href="https://github.com/ianweatherburn/stark"
            target="_blank"
            rel="noreferrer"
            className="inline-flex min-h-11 items-center font-medium text-sky-600 dark:text-sky-400"
          >
            Source code
          </a>
        </p>
      </Card>
    </div>
  );
}
