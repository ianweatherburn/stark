import { useQuery } from "@tanstack/react-query";
import { api } from "../lib/api";
import { Card, ErrorText, PageTitle } from "../components/Form";

export function ChangelogPage() {
  const changelog = useQuery({ queryKey: ["changelog"], queryFn: api.changelog, staleTime: Infinity });
  const version = useQuery({ queryKey: ["version"], queryFn: api.version, staleTime: Infinity });

  return (
    <div className="mx-auto max-w-3xl">
      <PageTitle>Changelog</PageTitle>
      <ErrorText error={changelog.error} />
      {changelog.isPending && <p className="text-sm text-slate-500">Loading…</p>}
      <div className="space-y-4">
        {changelog.data?.releases.filter((release) => release.sections.length > 0).map((release) => {
          const current = release.version === version.data?.version;
          return (
            <Card key={release.version}>
              <div className="flex flex-wrap items-baseline gap-2">
                <h2 className="text-lg font-semibold">{release.version}</h2>
                {release.date && <span className="text-sm text-slate-500">{release.date}</span>}
                {current && <span className="rounded-full bg-sky-100 px-2 py-0.5 text-xs font-medium text-sky-900 dark:bg-sky-500/20 dark:text-sky-200">This version</span>}
              </div>
              {release.sections.map((section) => (
                <div key={section.title} className="mt-3">
                  <h3 className="text-sm font-semibold text-slate-600 dark:text-slate-400">{section.title}</h3>
                  <ul className="mt-1 list-disc space-y-1 pl-5 text-sm">
                    {section.items.map((item, index) => (
                      <li key={index}>{item}</li>
                    ))}
                  </ul>
                </div>
              ))}
            </Card>
          );
        })}
      </div>
    </div>
  );
}
