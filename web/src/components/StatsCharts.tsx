import { Link } from "react-router";
import { useEffect, useId, useRef, useState, type ReactNode } from "react";

// Small SVG charts for watch statistics. Like Charts.tsx, no chart library.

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

function niceMax(value: number): number {
  if (value <= 0) return 1;
  const power = 10 ** Math.floor(Math.log10(value));
  for (const step of [1, 2, 2.5, 5, 10]) {
    if (value <= step * power) return step * power;
  }
  return 10 * power;
}

export function ChartCard({ title, children, note, action }: { title: string; children: ReactNode; note?: ReactNode; action?: ReactNode }) {
  const id = useId();
  return (
    <section aria-labelledby={id} className="min-w-0 rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900">
      <div className="mb-2 flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
        <h3 id={id} className="text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400">{title}</h3>
        {action}
      </div>
      {children}
      {note && <p className="mt-2 text-xs text-slate-500">{note}</p>}
    </section>
  );
}

export interface BucketSeries {
  key: string;
  label: string;
  color: string;
  values: number[];
  /** Shade under the line. */
  area?: boolean;
}

/// Lines over days or months, with a crosshair and the values at the pointer in the legend.
export function BucketChart({
  labels,
  series,
  format,
  label,
  idle,
}: {
  /** One per bucket, such as "23 Nov". */
  labels: string[];
  series: BucketSeries[];
  format: (value: number) => string;
  label: string;
  /** What the legend shows without a pointer, per series. */
  idle?: (series: BucketSeries) => string;
}) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const gradient = useId();
  const [hover, setHover] = useState<number | null>(null);
  const height = 160;
  const pad = { top: 8, right: 8, bottom: 22, left: 44 };
  const plotWidth = width - pad.left - pad.right;
  const plotHeight = height - pad.top - pad.bottom;
  const count = labels.length;
  const top = niceMax(Math.max(0, ...series.flatMap((s) => s.values)) * 1.1);
  const x = (index: number) => pad.left + (count <= 1 ? plotWidth / 2 : (index / (count - 1)) * plotWidth);
  const y = (value: number) => pad.top + plotHeight - (Math.min(value, top) / top) * plotHeight;
  const tickIndexes = count <= 1 ? [0] : [...new Set([0, Math.round((count - 1) / 3), Math.round(((count - 1) * 2) / 3), count - 1])];

  function onPointer(event: React.PointerEvent<SVGRectElement>) {
    if (!count) return;
    const bounds = event.currentTarget.getBoundingClientRect();
    const ratio = (event.clientX - bounds.left) / bounds.width;
    setHover(Math.max(0, Math.min(count - 1, Math.round(ratio * (count - 1)))));
  }

  return (
    <div>
      <ul className="mb-1 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600 dark:text-slate-400">
        {hover !== null && <li className="font-medium text-slate-900 dark:text-slate-100">{labels[hover]}</li>}
        {series.map((s) => (
          <li key={s.key} className="inline-flex items-center gap-1.5">
            <span className="inline-block h-0.5 w-3 rounded-full" style={{ background: s.color }} aria-hidden="true" />
            {s.label}
            <span className="font-semibold tabular-nums text-slate-900 dark:text-slate-100">
              {hover !== null ? format(s.values[hover] ?? 0) : idle ? idle(s) : ""}
            </span>
          </li>
        ))}
      </ul>
      <div ref={ref}>
        <svg width={width} height={height} role="img" aria-label={label} className="block overflow-visible">
          <defs>
            <linearGradient id={gradient} x1="0" x2="0" y1="0" y2="1">
              <stop offset="0%" stopColor={series[0]?.color} stopOpacity={0.35} />
              <stop offset="100%" stopColor={series[0]?.color} stopOpacity={0.02} />
            </linearGradient>
          </defs>
          {[0, top / 2, top].map((tick) => (
            <g key={tick}>
              <line x1={pad.left} x2={width - pad.right} y1={y(tick)} y2={y(tick)} className="stroke-slate-200 dark:stroke-slate-800" strokeWidth={1} />
              <text x={pad.left - 6} y={y(tick)} dy="0.32em" textAnchor="end" className="fill-slate-500 text-[10px] tabular-nums">
                {format(tick)}
              </text>
            </g>
          ))}
          {tickIndexes.map((index, position) => (
            <text
              key={index}
              x={x(index)}
              y={height - 6}
              textAnchor={count <= 1 ? "middle" : position === 0 ? "start" : position === tickIndexes.length - 1 ? "end" : "middle"}
              className="fill-slate-500 text-[10px]"
            >
              {labels[index]}
            </text>
          ))}
          {series.map((s) => {
            const line = s.values.map((value, index) => `${index ? "L" : "M"}${x(index).toFixed(1)},${y(value).toFixed(1)}`).join("");
            return (
              <g key={s.key}>
                {s.area && count > 1 && <path d={`${line}L${x(count - 1).toFixed(1)},${y(0)}L${x(0).toFixed(1)},${y(0)}Z`} fill={`url(#${gradient})`} />}
                <path d={line} fill="none" stroke={s.color} strokeWidth={2} strokeLinejoin="round" strokeLinecap="round" />
                {count === 1 && <circle cx={x(0)} cy={y(s.values[0] ?? 0)} r={3} fill={s.color} />}
              </g>
            );
          })}
          {hover !== null && (
            <g>
              <line x1={x(hover)} x2={x(hover)} y1={pad.top} y2={pad.top + plotHeight} className="stroke-slate-400 dark:stroke-slate-500" strokeWidth={1} />
              {series.map((s) => (
                <circle key={s.key} cx={x(hover)} cy={y(s.values[hover] ?? 0)} r={4} fill={s.color} className="stroke-white dark:stroke-slate-900" strokeWidth={2} />
              ))}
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
      </div>
    </div>
  );
}

/// Vertical bars, one per category, such as weekdays or hours.
export function BarChart({ labels, values, color, label, tick }: { labels: string[]; values: number[]; color: string; label: string; tick?: (index: number) => boolean }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const [hover, setHover] = useState<number | null>(null);
  const height = 140;
  const pad = { top: 8, right: 4, bottom: 22, left: 28 };
  const plotWidth = width - pad.left - pad.right;
  const plotHeight = height - pad.top - pad.bottom;
  const top = niceMax(Math.max(0, ...values));
  const slot = plotWidth / Math.max(1, values.length);
  const bar = Math.max(2, Math.min(28, slot * 0.6));
  const y = (value: number) => pad.top + plotHeight - (value / top) * plotHeight;
  return (
    <div ref={ref}>
      <p className="mb-1 h-4 text-xs text-slate-600 dark:text-slate-400" aria-live="polite">
        {hover !== null && (
          <>
            {labels[hover]} <span className="font-semibold tabular-nums text-slate-900 dark:text-slate-100">{values[hover]} {values[hover] === 1 ? "play" : "plays"}</span>
          </>
        )}
      </p>
      <svg width={width} height={height} role="img" aria-label={label} className="block">
        {[0, top / 2, top].map((value) => (
          <g key={value}>
            <line x1={pad.left} x2={width - pad.right} y1={y(value)} y2={y(value)} className="stroke-slate-200 dark:stroke-slate-800" strokeWidth={1} />
            <text x={pad.left - 6} y={y(value)} dy="0.32em" textAnchor="end" className="fill-slate-500 text-[10px] tabular-nums">
              {Number.isInteger(value) ? value : value.toFixed(1)}
            </text>
          </g>
        ))}
        {values.map((value, index) => {
          const center = pad.left + slot * index + slot / 2;
          return (
            <g key={index} onPointerEnter={() => setHover(index)} onPointerDown={() => setHover(index)} onPointerLeave={() => setHover(null)}>
              <rect x={center - slot / 2} y={pad.top} width={slot} height={plotHeight} fill="transparent" />
              {value > 0 && (
                <rect x={center - bar / 2} y={y(value)} width={bar} height={pad.top + plotHeight - y(value)} rx={Math.min(3, bar / 3)} fill={color} opacity={hover === null || hover === index ? 1 : 0.55} />
              )}
              {(tick ? tick(index) : true) && (
                <text x={center} y={height - 6} textAnchor="middle" className="fill-slate-500 text-[10px]">
                  {labels[index]}
                </text>
              )}
            </g>
          );
        })}
      </svg>
    </div>
  );
}

const weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

/// GitHub's contribution greens: empty, then four steps up to the busiest hour.
const heatLevels = [
  "bg-[#ebedf0] dark:bg-[#161b22]",
  "bg-[#9be9a8] dark:bg-[#0e4429]",
  "bg-[#40c463] dark:bg-[#006d32]",
  "bg-[#30a14e] dark:bg-[#26a641]",
  "bg-[#216e39] dark:bg-[#39d353]",
];

/// 0 for none, then 1 to 4 by share of the busiest hour.
function heatLevel(value: number, max: number) {
  if (value <= 0) return 0;
  return Math.min(4, Math.max(1, Math.ceil((value / max) * 4)));
}

/// Plays by weekday and hour, in GitHub's greens, darker (light theme) or brighter (dark) for more.
export function Heatmap({ values }: { values: number[][]; color?: string }) {
  const max = Math.max(1, ...values.flat());
  const [hover, setHover] = useState<{ day: number; hour: number } | null>(null);
  return (
    <div>
      <p className="mb-1 h-4 text-xs text-slate-600 dark:text-slate-400" aria-live="polite">
        {hover && (
          <>
            {weekdays[hover.day]} {String(hover.hour).padStart(2, "0")}:00{" "}
            <span className="font-semibold tabular-nums text-slate-900 dark:text-slate-100">
              {values[hover.day][hover.hour]} {values[hover.day][hover.hour] === 1 ? "play" : "plays"}
            </span>
          </>
        )}
      </p>
      <div className="grid gap-[2px]" style={{ gridTemplateColumns: "2.25rem repeat(24, minmax(0, 1fr))" }} role="img" aria-label="Plays by weekday and hour">
        {values.map((row, day) => (
          <div key={day} className="contents">
            <span className="pr-1 text-[10px] leading-4 text-slate-500">{weekdays[day]}</span>
            {row.map((value, hour) => (
              <span
                key={hour}
                onPointerEnter={() => setHover({ day, hour })}
                onPointerDown={() => setHover({ day, hour })}
                onPointerLeave={() => setHover(null)}
                className={`aspect-square rounded-[2px] ${heatLevels[heatLevel(value, max)]}`}
              />
            ))}
          </div>
        ))}
        <span />
        {Array.from({ length: 24 }, (_, hour) => (
          <span key={hour} className="text-center text-[10px] text-slate-500">{hour % 6 === 0 ? String(hour).padStart(2, "0") : ""}</span>
        ))}
      </div>
      <div className="mt-2 flex items-center justify-end gap-1 text-[10px] text-slate-500">
        Less
        {heatLevels.map((level) => (
          <span key={level} className={`inline-block size-2.5 rounded-[2px] ${level}`} />
        ))}
        More
      </div>
    </div>
  );
}

/// Names with a bar for their share of the largest, and the count beside it.
export function RankedBars({ items, color, unit, empty }: { items: { name: string; count: number; detail?: string }[]; color: string; unit: string; empty: string }) {
  if (!items.length) return <p className="text-sm text-slate-500">{empty}</p>;
  const max = Math.max(...items.map((item) => item.count));
  return (
    <ul className="space-y-2">
      {items.map((item) => (
        <li key={item.name} className="grid grid-cols-[minmax(0,9rem)_1fr_auto] items-center gap-3 text-sm sm:grid-cols-[minmax(0,12rem)_1fr_auto]">
          <span className="truncate" title={item.name}>{item.name}</span>
          <span className="h-2 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800">
            <span className="block h-full rounded-full" style={{ width: `${(item.count / max) * 100}%`, background: color }} />
          </span>
          <span className="text-right text-xs tabular-nums text-slate-600 dark:text-slate-400">
            {item.detail ?? `${item.count} ${item.count === 1 ? unit : `${unit}s`}`}
          </span>
        </li>
      ))}
    </ul>
  );
}

export interface StackPart {
  key: string;
  label: string;
  color: string;
  values: number[];
}

/// Bars with one segment per part (such as Movies and TV), stacked. The legend shows the values
/// at the pointer, or the totals without one.
export function StackedBarChart({ labels, parts, format, label, tick, hoverLabel }: {
  labels: string[];
  parts: StackPart[];
  format: (value: number) => string;
  label: string;
  tick?: (index: number) => boolean;
  /** The bucket's name in the legend, when it differs from its tick label. */
  hoverLabel?: (index: number) => string;
}) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const [hover, setHover] = useState<number | null>(null);
  const height = 170;
  const pad = { top: 8, right: 4, bottom: 22, left: 40 };
  const plotWidth = width - pad.left - pad.right;
  const plotHeight = height - pad.top - pad.bottom;
  const totals = labels.map((_, index) => parts.reduce((sum, part) => sum + (part.values[index] ?? 0), 0));
  const top = niceMax(Math.max(0, ...totals));
  const slot = plotWidth / Math.max(1, labels.length);
  const bar = Math.max(1.5, Math.min(32, slot * 0.7));
  const scale = (value: number) => (value / top) * plotHeight;
  const sums = parts.map((part) => part.values.reduce((sum, value) => sum + value, 0));
  return (
    <div ref={ref}>
      <ul className="mb-1 flex min-h-5 flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600 dark:text-slate-400" aria-live="polite">
        {hover !== null && <li className="font-medium text-slate-900 dark:text-slate-100">{hoverLabel ? hoverLabel(hover) : labels[hover]}</li>}
        {parts.map((part, index) => (
          <li key={part.key} className="inline-flex items-center gap-1.5">
            <span className="inline-block size-2.5 rounded-sm" style={{ background: part.color }} aria-hidden="true" />
            {part.label}
            <span className="font-semibold tabular-nums text-slate-900 dark:text-slate-100">{format(hover !== null ? part.values[hover] ?? 0 : sums[index])}</span>
          </li>
        ))}
      </ul>
      <svg width={width} height={height} role="img" aria-label={label} className="block">
        {(Number.isInteger(top / 2) || top > 1000 ? [0, top / 2, top] : [0, top]).map((value) => (
          <g key={value}>
            <line x1={pad.left} x2={width - pad.right} y1={pad.top + plotHeight - scale(value)} y2={pad.top + plotHeight - scale(value)} className="stroke-slate-200 dark:stroke-slate-800" strokeWidth={1} />
            <text x={pad.left - 6} y={pad.top + plotHeight - scale(value)} dy="0.32em" textAnchor="end" className="fill-slate-500 text-[10px] tabular-nums">
              {format(value)}
            </text>
          </g>
        ))}
        {labels.map((text, index) => {
          const center = pad.left + slot * index + slot / 2;
          let base = pad.top + plotHeight;
          return (
            <g key={index} onPointerEnter={() => setHover(index)} onPointerDown={() => setHover(index)} onPointerLeave={() => setHover(null)}>
              <rect x={center - slot / 2} y={pad.top} width={slot} height={plotHeight} fill="transparent" />
              {parts.map((part) => {
                const value = part.values[index] ?? 0;
                if (value <= 0) return null;
                const h = scale(value);
                base -= h;
                return <rect key={part.key} x={center - bar / 2} y={base} width={bar} height={h} fill={part.color} opacity={hover === null || hover === index ? 1 : 0.55} />;
              })}
              {(tick ? tick(index) : true) && (
                <text x={center} y={height - 6} textAnchor="middle" className="fill-slate-500 text-[10px]">
                  {text}
                </text>
              )}
            </g>
          );
        })}
      </svg>
    </div>
  );
}

/// Horizontal stacked bars, one row per name, longest first.
export function StackedRows({ rows, parts, format, empty }: {
  /** `href` makes the name a link, such as to a person's own statistics. */
  rows: { name: string; values: number[]; href?: string }[];
  parts: { key: string; label: string; color: string }[];
  format: (value: number) => string;
  empty: string;
}) {
  if (rows.length === 0) return <p className="text-sm text-slate-500">{empty}</p>;
  const max = Math.max(1, ...rows.map((row) => row.values.reduce((sum, value) => sum + value, 0)));
  return (
    <div>
      <ul className="mb-2 flex flex-wrap gap-x-4 text-xs text-slate-600 dark:text-slate-400">
        {parts.map((part) => (
          <li key={part.key} className="inline-flex items-center gap-1.5">
            <span className="inline-block size-2.5 rounded-sm" style={{ background: part.color }} aria-hidden="true" />
            {part.label}
          </li>
        ))}
      </ul>
      <ol className="space-y-2">
        {rows.map((row) => {
          const total = row.values.reduce((sum, value) => sum + value, 0);
          return (
            <li key={row.name} className="text-sm">
              <div className="flex items-baseline justify-between gap-2">
                <span className="truncate">
                  {row.href ? (
                    <Link to={row.href} className="underline decoration-slate-300 underline-offset-2 hover:text-sky-700 hover:decoration-sky-500 dark:decoration-slate-600 dark:hover:text-sky-300">
                      {row.name}
                    </Link>
                  ) : (
                    row.name
                  )}
                </span>
                <span className="shrink-0 text-xs tabular-nums text-slate-500">
                  {parts.map((part, index) => `${part.label} ${format(row.values[index] ?? 0)}`).join(" · ")}
                </span>
              </div>
              <div className="mt-1 flex h-2.5 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800" role="img" aria-label={`${row.name}: ${format(total)}`}>
                {parts.map((part, index) => (
                  <span key={part.key} style={{ width: `${((row.values[index] ?? 0) / max) * 100}%`, background: part.color }} />
                ))}
              </div>
            </li>
          );
        })}
      </ol>
    </div>
  );
}
