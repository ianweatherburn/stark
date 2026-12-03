import { useEffect, useRef } from "react";
import { Link, useSearchParams } from "react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { AlertOctagon, AlertTriangle, BellOff, CheckCircle2, Info, Send, SlidersHorizontal } from "lucide-react";
import { api, type EventRecord, type StatsPeriod } from "../lib/api";
import { Segmented, periods } from "./WatchStats";
import { useCan, useEvents, useServerChoice, useServers } from "../lib/hooks";
import { ServerPicker } from "../components/ServerPicker";
import { Button, Card, ErrorText } from "../components/Form";

function SeverityIcon({ severity }: { severity: EventRecord["severity"] }) {
  const className = "mt-0.5 size-5 shrink-0";
  switch (severity) {
    case "failure":
      return <AlertOctagon className={`${className} text-rose-500`} aria-label="Problem" />;
    case "warning":
      return <AlertTriangle className={`${className} text-amber-500`} aria-label="Warning" />;
    case "success":
      return <CheckCircle2 className={`${className} text-emerald-500`} aria-label="Good" />;
    default:
      return <Info className={`${className} text-sky-500`} aria-label="Information" />;
  }
}

function appriseNote(value: string): { text: string; problem: boolean } | undefined {
  if (value === "sent") return { text: "Sent to Apprise", problem: false };
  if (value === "throttled") return { text: "Not sent to Apprise: too many in 10 minutes", problem: true };
  if (value === "no_apprise") return { text: "Not sent: Apprise isn't set up", problem: true };
  if (value.startsWith("failed: ")) return { text: `Apprise failed: ${value.slice(8)}`, problem: true };
  return undefined;
}

function dayLabel(date: Date): string {
  const today = new Date();
  const yesterday = new Date();
  yesterday.setDate(today.getDate() - 1);
  if (date.toDateString() === today.toDateString()) return "Today";
  if (date.toDateString() === yesterday.toDateString()) return "Yesterday";
  return date.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long" });
}

/// The Events tab of the Logs page: alerts sent to the Events list, newest first.
export function EventsPanel() {
  const servers = useServers();
  const list0 = servers.data?.servers ?? [];
  const choice = useServerChoice(list0);
  const scope = choice === "all" || list0.length < 2 ? undefined : choice;
  const active = list0.find((server) => server.id === scope);
  // The same periods as History and Insights, kept in the address; Events start at All.
  const [params, setParams] = useSearchParams();
  const period = (periods.some((p) => p.value === params.get("period")) ? params.get("period") : "all") as StatsPeriod;
  const setPeriod = (value: StatsPeriod) =>
    setParams((current) => {
      const next = new URLSearchParams(current);
      if (value === "all") next.delete("period");
      else next.set("period", value);
      return next;
    }, { replace: true });
  const events = useEvents(scope, period);
  const admin = useCan("admin");
  const queryClient = useQueryClient();
  const clear = useMutation({
    mutationFn: () => api.clearEvents(scope),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ["events"] }),
  });
  const list = events.data?.pages.flatMap((page) => page.events) ?? [];

  // Load the next, older page as the end of the list scrolls into view.
  const sentinel = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const element = sentinel.current;
    if (!element || !events.hasNextPage) return;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting) && !events.isFetchingNextPage) events.fetchNextPage();
    }, { rootMargin: "400px" });
    observer.observe(element);
    return () => observer.disconnect();
  }, [events.hasNextPage, events.isFetchingNextPage, events.fetchNextPage, list.length]);

  const groups: { day: string; items: EventRecord[] }[] = [];
  for (const event of list) {
    const day = dayLabel(new Date(event.at));
    const last = groups[groups.length - 1];
    if (last?.day === day) last.items.push(event);
    else groups.push({ day, items: [event] });
  }

  return (
    <div className="max-w-3xl space-y-4">
      <div className="flex flex-wrap items-center justify-end gap-2">
        <span className="mr-auto"><ServerPicker allowAll /></span>
        {admin && <Link
          to="/alerts"
          className="inline-flex min-h-11 items-center gap-2 rounded-lg border border-slate-300 bg-white px-4 text-sm font-semibold hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:hover:bg-slate-800"
        >
          <SlidersHorizontal className="size-4" aria-hidden="true" /> Choose alerts
        </Link>}
        {admin && list.length > 0 && (
          <Button
            variant="secondary"
            onClick={() => {
              if (window.confirm(scope ? `Clear ${active?.name}'s events?` : "Clear every event?")) clear.mutate();
            }}
            disabled={clear.isPending}
          >
            Clear
          </Button>
        )}
      </div>
      <Segmented value={period} options={periods} onChange={setPeriod} label="Time period" />
      <ErrorText error={events.error ?? clear.error} />
      {events.isSuccess && list.length === 0 && (
        <Card>
          <div className="flex gap-3">
            <BellOff className="size-5 shrink-0 text-slate-400" aria-hidden="true" />
            <p className="text-sm text-slate-600 dark:text-slate-400">
              {period !== "all" ? "No events in this period. " : scope ? `No events from ${active?.name} yet. ` : "No events yet. "}{period !== "all" ? null : admin ? (
                <>Alerts appear here only when you turn on "Events" for them under{" "}
                  <Link to="/alerts" className="font-medium text-sky-600 dark:text-sky-400">Settings, Notifications</Link>.</>
              ) : "Alerts about your own streams, ratings and hearts appear here."}
            </p>
          </div>
        </Card>
      )}
      <div className="space-y-5">
        {groups.map((group) => (
          <section key={group.day}>
            <h2 className="mb-2 text-xs font-semibold uppercase tracking-wide text-slate-500">{group.day}</h2>
            <Card className="divide-y divide-slate-200 p-0! dark:divide-slate-800">
              {group.items.map((event) => {
                const note = appriseNote(event.apprise);
                return (
                  <article key={event.id} className="flex gap-3 px-4 py-3">
                    <SeverityIcon severity={event.severity} />
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-baseline justify-between gap-x-3">
                        <p className="font-medium">{event.title}</p>
                        <time dateTime={event.at} className="text-xs text-slate-500">
                          {new Date(event.at).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })}
                        </time>
                      </div>
                      <p className="text-sm text-slate-600 dark:text-slate-400">{event.body}</p>
                      {note && (
                        <p className={`mt-1 inline-flex items-center gap-1 text-xs ${note.problem ? "text-amber-700 dark:text-amber-300" : "text-slate-500"}`}>
                          <Send className="size-3" aria-hidden="true" /> {note.text}
                        </p>
                      )}
                    </div>
                  </article>
                );
              })}
            </Card>
          </section>
        ))}
      </div>
      <div ref={sentinel} />
      {events.hasNextPage && (
        <div className="flex justify-center">
          <Button variant="secondary" onClick={() => events.fetchNextPage()} disabled={events.isFetchingNextPage}>
            {events.isFetchingNextPage ? "Loading…" : "Load more"}
          </Button>
        </div>
      )}
    </div>
  );
}
