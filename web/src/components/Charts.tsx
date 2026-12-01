import { useEffect, useId, useMemo, useRef, useState, type ReactNode } from "react";

// Small SVG charts for Insights > Server health. No chart library: the page draws a few lines, and
// keeping it to plain SVG keeps the app small on phones.

export interface Series {
  key: string;
  label: string;
  /** A CSS colour, normally `var(--series-n)`, defined for light and dark in index.css. */
  color: string;
  values: (number | undefined)[];
}

export interface TimeChartProps {
  title: string;
  /** Times of the readings, milliseconds, oldest first; each series has one value per time. */
  times: number[];
  series: Series[];
  /** Start and end of the visible window, milliseconds. */
  window: [number, number];
  /** Fixed top of the scale, such as 100 for percentages; otherwise fits the data. */
  max?: number;
  format: (value: number) => string;
  /** A gap longer than this (milliseconds) breaks the line instead of joining across it. */
  gap: number;
  note?: ReactNode;
}

function niceMax(value: number): number {
  if (value <= 0) return 1;
  const power = 10 ** Math.floor(Math.log10(value));
  for (const step of [1, 2, 2.5, 5, 10]) {
    if (value <= step * power) return step * power;
  }
  return 10 * power;
}

function useWidth<T extends HTMLElement>(): [React.RefObject<T | null>, number] {
  const ref = useRef<T>(null);
  const [width, setWidth] = useState(320);
  useEffect(() => {
    const element = ref.current;
    if (!element) return;
    const observer = new ResizeObserver((entries) => setWidth(Math.max(200, Math.floor(entries[0].contentRect.width))));
    observer.observe(element);
    return () => observer.disconnect();
  }, []);
  return [ref, width];
}

const timeFormat = (ms: number) => new Date(ms).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
const secondsFormat = (ms: number) => new Date(ms).toLocaleTimeString([], { hour: "numeric", minute: "2-digit", second: "2-digit" });
const dayTimeFormat = (ms: number) => new Date(ms).toLocaleString([], { weekday: "short", hour: "numeric", minute: "2-digit" });
/// Over a day, times need their day; over an hour, seconds don't matter.
const readoutFormat = (span: number) => (span > 26 * 3600_000 ? dayTimeFormat : span > 3600_000 ? timeFormat : secondsFormat);

/// A line chart over time with a crosshair and a readout of every series at the pointer.
export function TimeChart({ title, times, series, window: [start, end], max, format, gap, note }: TimeChartProps) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const titleId = useId();
  const [hover, setHover] = useState<number | null>(null);
  const height = 150;
  const pad = { top: 8, right: 8, bottom: 22, left: 52 };
  const plotWidth = width - pad.left - pad.right;
  const plotHeight = height - pad.top - pad.bottom;

  const visible = useMemo(() => {
    const indexes: number[] = [];
    times.forEach((time, index) => {
      if (time >= start && time <= end) indexes.push(index);
    });
    return indexes;
  }, [times, start, end]);

  const dataMax = Math.max(0, ...visible.flatMap((index) => series.map((s) => s.values[index] ?? 0)));
  const top = max ?? niceMax(dataMax * 1.1);
  const x = (time: number) => pad.left + ((time - start) / Math.max(1, end - start)) * plotWidth;
  const y = (value: number) => pad.top + plotHeight - (Math.min(value, top) / top) * plotHeight;

  const paths = series.map((s) => {
    let d = "";
    let previous: number | undefined;
    for (const index of visible) {
      // A reading without this value (Plex reports CPU and bandwidth for different moments)
      // is skipped; only a gap in time breaks the line.
      const value = s.values[index];
      if (value === undefined) continue;
      const time = times[index];
      const join = previous !== undefined && time - previous <= gap;
      d += `${join ? "L" : "M"}${x(time).toFixed(1)},${y(value).toFixed(1)}`;
      previous = time;
    }
    return d;
  });

  const ticks = [0, top / 2, top];
  const xTicks = [start, start + (end - start) / 2, end];

  function onPointer(event: React.PointerEvent<SVGRectElement>) {
    if (!visible.length) return;
    const bounds = event.currentTarget.getBoundingClientRect();
    const time = start + ((event.clientX - bounds.left) / bounds.width) * (end - start);
    let best = visible[0];
    for (const index of visible) {
      if (Math.abs(times[index] - time) < Math.abs(times[best] - time)) best = index;
    }
    setHover(best);
  }

  // Without a pointer, each series shows its newest value.
  const newestOf = (s: Series) => {
    for (let i = visible.length - 1; i >= 0; i--) if (s.values[visible[i]] !== undefined) return visible[i];
    return undefined;
  };
  const shownFor = (s: Series) => (hover !== null ? hover : newestOf(s));

  return (
    <figure aria-labelledby={titleId} className="min-w-0">
      <div className="mb-1 flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
        <figcaption id={titleId} className="text-sm font-semibold">{title}</figcaption>
        {/* Legend with the value at the pointer (or the newest), so identity is never colour alone. */}
        <ul className="flex flex-wrap gap-x-3 gap-y-1 text-xs text-slate-600 dark:text-slate-400">
          {series.map((s) => (
            <li key={s.key} className="inline-flex items-center gap-1.5">
              <span className="inline-block h-0.5 w-3 rounded-full" style={{ background: s.color }} aria-hidden="true" />
              <span>{s.label}</span>
              <span className="font-semibold tabular-nums text-slate-900 dark:text-slate-100">
                {(() => {
                  const index = shownFor(s);
                  return index !== undefined && s.values[index] !== undefined ? format(s.values[index]!) : "–";
                })()}
              </span>
            </li>
          ))}
        </ul>
      </div>
      <div ref={ref} className="relative">
        <svg width={width} height={height} role="img" aria-label={`${title} chart`} className="block overflow-visible">
          {ticks.map((tick) => (
            <g key={tick}>
              <line x1={pad.left} x2={width - pad.right} y1={y(tick)} y2={y(tick)} className="stroke-slate-200 dark:stroke-slate-800" strokeWidth={1} />
              <text x={pad.left - 6} y={y(tick)} dy="0.32em" textAnchor="end" className="fill-slate-500 text-[10px] tabular-nums">
                {format(tick)}
              </text>
            </g>
          ))}
          {xTicks.map((tick, index) => (
            <text
              key={tick}
              x={x(tick)}
              y={height - 6}
              textAnchor={index === 0 ? "start" : index === 2 ? "end" : "middle"}
              className="fill-slate-500 text-[10px] tabular-nums"
            >
              {index === 2 ? "Now" : end - start <= 120_000 ? `${Math.round((end - tick) / 1000)}s` : end - start > 26 * 3600_000 ? dayTimeFormat(tick) : timeFormat(tick)}
            </text>
          ))}
          {paths.map((d, index) => (
            <path key={series[index].key} d={d} fill="none" stroke={series[index].color} strokeWidth={2} strokeLinejoin="round" strokeLinecap="round" />
          ))}
          {hover !== null && (
            <g>
              <line x1={x(times[hover])} x2={x(times[hover])} y1={pad.top} y2={pad.top + plotHeight} className="stroke-slate-400 dark:stroke-slate-500" strokeWidth={1} />
              {series.map((s) =>
                s.values[hover] !== undefined ? (
                  <circle
                    key={s.key}
                    cx={x(times[hover])}
                    cy={y(s.values[hover]!)}
                    r={4}
                    fill={s.color}
                    className="stroke-white dark:stroke-slate-900"
                    strokeWidth={2}
                  />
                ) : null,
              )}
            </g>
          )}
          <rect
            x={pad.left}
            y={pad.top}
            width={Math.max(0, plotWidth)}
            height={plotHeight}
            fill="transparent"
            onPointerMove={onPointer}
            onPointerDown={onPointer}
            onPointerLeave={() => setHover(null)}
          />
        </svg>
        {hover !== null && (
          <div
            className="pointer-events-none absolute top-0 rounded-md border border-slate-200 bg-white px-2 py-1 text-xs shadow-sm dark:border-slate-700 dark:bg-slate-900"
            style={x(times[hover]) > width / 2 ? { right: width - x(times[hover]) + 8 } : { left: x(times[hover]) + 8 }}
          >
            <p className="tabular-nums text-slate-500">{readoutFormat(end - start)(times[hover])}</p>
            {series.map((s) => (
              <p key={s.key} className="flex items-center gap-1.5 whitespace-nowrap">
                <span className="inline-block size-2 rounded-full" style={{ background: s.color }} aria-hidden="true" />
                {s.label} <span className="font-semibold tabular-nums">{s.values[hover] !== undefined ? format(s.values[hover]!) : "–"}</span>
              </p>
            ))}
          </div>
        )}
      </div>
      {note && <p className="mt-1 text-xs text-slate-500">{note}</p>}
      <details className="mt-1 text-xs">
        <summary className="min-h-8 cursor-pointer py-1 text-slate-500">Readings as a table</summary>
        <div className="max-h-48 overflow-y-auto">
          <table className="w-full text-left tabular-nums">
            <thead className="text-slate-500">
              <tr>
                <th className="py-1 pr-3 font-medium">Time</th>
                {series.map((s) => <th key={s.key} className="py-1 pr-3 font-medium">{s.label}</th>)}
              </tr>
            </thead>
            <tbody>
              {visible.slice(-30).reverse().map((index) => (
                <tr key={times[index]} className="border-t border-slate-100 dark:border-slate-800">
                  <td className="py-1 pr-3">{readoutFormat(end - start)(times[index])}</td>
                  {series.map((s) => <td key={s.key} className="py-1 pr-3">{s.values[index] !== undefined ? format(s.values[index]!) : "–"}</td>)}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </details>
    </figure>
  );
}

/// How full one disk is, as a bar with the numbers beside it.
export function UsageBar({ label, detail, percent, warnAt }: { label: string; detail: string; percent: number; warnAt: number }) {
  const warn = percent >= warnAt;
  const clamped = Math.max(0, Math.min(100, percent));
  return (
    <div>
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 text-sm">
        <span className="font-medium">{label}</span>
        <span className="tabular-nums text-slate-600 dark:text-slate-400">
          {warn && <span className="mr-1 font-semibold text-amber-700 dark:text-amber-300">Nearly full ·</span>}
          {detail}
        </span>
      </div>
      <div
        className="mt-1 h-2 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800"
        role="meter"
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={Math.round(clamped)}
        aria-label={`${label}, ${Math.round(clamped)}% used`}
      >
        <div className={`h-full rounded-full ${warn ? "bg-amber-500" : "bg-[var(--series-1)]"}`} style={{ width: `${clamped}%` }} />
      </div>
    </div>
  );
}
