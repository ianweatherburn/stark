import { jsx as _jsx, jsxs as _jsxs, Fragment as _Fragment } from "react/jsx-runtime";
import { Link } from "react-router";
import { useEffect, useId, useRef, useState } from "react";
// Small SVG charts for watch statistics. Like Charts.tsx, no chart library.
function useWidth() {
    const ref = useRef(null);
    const [width, setWidth] = useState(320);
    useEffect(() => {
        const element = ref.current;
        if (!element)
            return;
        const observer = new ResizeObserver((entries) => setWidth(Math.max(200, Math.floor(entries[0].contentRect.width))));
        observer.observe(element);
        return () => observer.disconnect();
    }, []);
    return [ref, width];
}
function niceMax(value) {
    if (value <= 0)
        return 1;
    const power = 10 ** Math.floor(Math.log10(value));
    for (const step of [1, 2, 2.5, 5, 10]) {
        if (value <= step * power)
            return step * power;
    }
    return 10 * power;
}
export function ChartCard({ title, children, note, action }) {
    const id = useId();
    return (_jsxs("section", { "aria-labelledby": id, className: "min-w-0 rounded-xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-800 dark:bg-slate-900", children: [_jsxs("div", { className: "mb-2 flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1", children: [_jsx("h3", { id: id, className: "text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400", children: title }), action] }), children, note && _jsx("p", { className: "mt-2 text-xs text-slate-500", children: note })] }));
}
/// Lines over days or months, with a crosshair and the values at the pointer in the legend.
export function BucketChart({ labels, series, format, label, idle, }) {
    const [ref, width] = useWidth();
    const gradient = useId();
    const [hover, setHover] = useState(null);
    const height = 160;
    const pad = { top: 8, right: 8, bottom: 22, left: 44 };
    const plotWidth = width - pad.left - pad.right;
    const plotHeight = height - pad.top - pad.bottom;
    const count = labels.length;
    const top = niceMax(Math.max(0, ...series.flatMap((s) => s.values)) * 1.1);
    const x = (index) => pad.left + (count <= 1 ? plotWidth / 2 : (index / (count - 1)) * plotWidth);
    const y = (value) => pad.top + plotHeight - (Math.min(value, top) / top) * plotHeight;
    const tickIndexes = count <= 1 ? [0] : [...new Set([0, Math.round((count - 1) / 3), Math.round(((count - 1) * 2) / 3), count - 1])];
    function onPointer(event) {
        if (!count)
            return;
        const bounds = event.currentTarget.getBoundingClientRect();
        const ratio = (event.clientX - bounds.left) / bounds.width;
        setHover(Math.max(0, Math.min(count - 1, Math.round(ratio * (count - 1)))));
    }
    return (_jsxs("div", { children: [_jsxs("ul", { className: "mb-1 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600 dark:text-slate-400", children: [hover !== null && _jsx("li", { className: "font-medium text-slate-900 dark:text-slate-100", children: labels[hover] }), series.map((s) => (_jsxs("li", { className: "inline-flex items-center gap-1.5", children: [_jsx("span", { className: "inline-block h-0.5 w-3 rounded-full", style: { background: s.color }, "aria-hidden": "true" }), s.label, _jsx("span", { className: "font-semibold tabular-nums text-slate-900 dark:text-slate-100", children: hover !== null ? format(s.values[hover] ?? 0) : idle ? idle(s) : "" })] }, s.key)))] }), _jsx("div", { ref: ref, children: _jsxs("svg", { width: width, height: height, role: "img", "aria-label": label, className: "block overflow-visible", children: [_jsx("defs", { children: _jsxs("linearGradient", { id: gradient, x1: "0", x2: "0", y1: "0", y2: "1", children: [_jsx("stop", { offset: "0%", stopColor: series[0]?.color, stopOpacity: 0.35 }), _jsx("stop", { offset: "100%", stopColor: series[0]?.color, stopOpacity: 0.02 })] }) }), [0, top / 2, top].map((tick) => (_jsxs("g", { children: [_jsx("line", { x1: pad.left, x2: width - pad.right, y1: y(tick), y2: y(tick), className: "stroke-slate-200 dark:stroke-slate-800", strokeWidth: 1 }), _jsx("text", { x: pad.left - 6, y: y(tick), dy: "0.32em", textAnchor: "end", className: "fill-slate-500 text-[10px] tabular-nums", children: format(tick) })] }, tick))), tickIndexes.map((index, position) => (_jsx("text", { x: x(index), y: height - 6, textAnchor: count <= 1 ? "middle" : position === 0 ? "start" : position === tickIndexes.length - 1 ? "end" : "middle", className: "fill-slate-500 text-[10px]", children: labels[index] }, index))), series.map((s) => {
                            const line = s.values.map((value, index) => `${index ? "L" : "M"}${x(index).toFixed(1)},${y(value).toFixed(1)}`).join("");
                            return (_jsxs("g", { children: [s.area && count > 1 && _jsx("path", { d: `${line}L${x(count - 1).toFixed(1)},${y(0)}L${x(0).toFixed(1)},${y(0)}Z`, fill: `url(#${gradient})` }), _jsx("path", { d: line, fill: "none", stroke: s.color, strokeWidth: 2, strokeLinejoin: "round", strokeLinecap: "round" }), count === 1 && _jsx("circle", { cx: x(0), cy: y(s.values[0] ?? 0), r: 3, fill: s.color })] }, s.key));
                        }), hover !== null && (_jsxs("g", { children: [_jsx("line", { x1: x(hover), x2: x(hover), y1: pad.top, y2: pad.top + plotHeight, className: "stroke-slate-400 dark:stroke-slate-500", strokeWidth: 1 }), series.map((s) => (_jsx("circle", { cx: x(hover), cy: y(s.values[hover] ?? 0), r: 4, fill: s.color, className: "stroke-white dark:stroke-slate-900", strokeWidth: 2 }, s.key)))] })), _jsx("rect", { x: pad.left, y: pad.top, width: Math.max(0, plotWidth), height: plotHeight, fill: "transparent", onPointerMove: onPointer, onPointerDown: onPointer, onPointerLeave: () => setHover(null) })] }) })] }));
}
/// Vertical bars, one per category, such as weekdays or hours.
export function BarChart({ labels, values, color, label, tick }) {
    const [ref, width] = useWidth();
    const [hover, setHover] = useState(null);
    const height = 140;
    const pad = { top: 8, right: 4, bottom: 22, left: 28 };
    const plotWidth = width - pad.left - pad.right;
    const plotHeight = height - pad.top - pad.bottom;
    const top = niceMax(Math.max(0, ...values));
    const slot = plotWidth / Math.max(1, values.length);
    const bar = Math.max(2, Math.min(28, slot * 0.6));
    const y = (value) => pad.top + plotHeight - (value / top) * plotHeight;
    return (_jsxs("div", { ref: ref, children: [_jsx("p", { className: "mb-1 h-4 text-xs text-slate-600 dark:text-slate-400", "aria-live": "polite", children: hover !== null && (_jsxs(_Fragment, { children: [labels[hover], " ", _jsxs("span", { className: "font-semibold tabular-nums text-slate-900 dark:text-slate-100", children: [values[hover], " ", values[hover] === 1 ? "play" : "plays"] })] })) }), _jsxs("svg", { width: width, height: height, role: "img", "aria-label": label, className: "block", children: [[0, top / 2, top].map((value) => (_jsxs("g", { children: [_jsx("line", { x1: pad.left, x2: width - pad.right, y1: y(value), y2: y(value), className: "stroke-slate-200 dark:stroke-slate-800", strokeWidth: 1 }), _jsx("text", { x: pad.left - 6, y: y(value), dy: "0.32em", textAnchor: "end", className: "fill-slate-500 text-[10px] tabular-nums", children: Number.isInteger(value) ? value : value.toFixed(1) })] }, value))), values.map((value, index) => {
                        const center = pad.left + slot * index + slot / 2;
                        return (_jsxs("g", { onPointerEnter: () => setHover(index), onPointerDown: () => setHover(index), onPointerLeave: () => setHover(null), children: [_jsx("rect", { x: center - slot / 2, y: pad.top, width: slot, height: plotHeight, fill: "transparent" }), value > 0 && (_jsx("rect", { x: center - bar / 2, y: y(value), width: bar, height: pad.top + plotHeight - y(value), rx: Math.min(3, bar / 3), fill: color, opacity: hover === null || hover === index ? 1 : 0.55 })), (tick ? tick(index) : true) && (_jsx("text", { x: center, y: height - 6, textAnchor: "middle", className: "fill-slate-500 text-[10px]", children: labels[index] }))] }, index));
                    })] })] }));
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
function heatLevel(value, max) {
    if (value <= 0)
        return 0;
    return Math.min(4, Math.max(1, Math.ceil((value / max) * 4)));
}
/// Plays by weekday and hour, in GitHub's greens, darker (light theme) or brighter (dark) for more.
export function Heatmap({ values }) {
    const max = Math.max(1, ...values.flat());
    const [hover, setHover] = useState(null);
    return (_jsxs("div", { children: [_jsx("p", { className: "mb-1 h-4 text-xs text-slate-600 dark:text-slate-400", "aria-live": "polite", children: hover && (_jsxs(_Fragment, { children: [weekdays[hover.day], " ", String(hover.hour).padStart(2, "0"), ":00", " ", _jsxs("span", { className: "font-semibold tabular-nums text-slate-900 dark:text-slate-100", children: [values[hover.day][hover.hour], " ", values[hover.day][hover.hour] === 1 ? "play" : "plays"] })] })) }), _jsxs("div", { className: "grid gap-[2px]", style: { gridTemplateColumns: "2.25rem repeat(24, minmax(0, 1fr))" }, role: "img", "aria-label": "Plays by weekday and hour", children: [values.map((row, day) => (_jsxs("div", { className: "contents", children: [_jsx("span", { className: "pr-1 text-[10px] leading-4 text-slate-500", children: weekdays[day] }), row.map((value, hour) => (_jsx("span", { onPointerEnter: () => setHover({ day, hour }), onPointerDown: () => setHover({ day, hour }), onPointerLeave: () => setHover(null), className: `aspect-square rounded-[2px] ${heatLevels[heatLevel(value, max)]}` }, hour)))] }, day))), _jsx("span", {}), Array.from({ length: 24 }, (_, hour) => (_jsx("span", { className: "text-center text-[10px] text-slate-500", children: hour % 6 === 0 ? String(hour).padStart(2, "0") : "" }, hour)))] }), _jsxs("div", { className: "mt-2 flex items-center justify-end gap-1 text-[10px] text-slate-500", children: ["Less", heatLevels.map((level) => (_jsx("span", { className: `inline-block size-2.5 rounded-[2px] ${level}` }, level))), "More"] })] }));
}
/// Names with a bar for their share of the largest, and the count beside it.
export function RankedBars({ items, color, unit, empty }) {
    if (!items.length)
        return _jsx("p", { className: "text-sm text-slate-500", children: empty });
    const max = Math.max(...items.map((item) => item.count));
    return (_jsx("ul", { className: "space-y-2", children: items.map((item) => (_jsxs("li", { className: "grid grid-cols-[minmax(0,9rem)_1fr_auto] items-center gap-3 text-sm sm:grid-cols-[minmax(0,12rem)_1fr_auto]", children: [_jsx("span", { className: "truncate", title: item.name, children: item.name }), _jsx("span", { className: "h-2 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800", children: _jsx("span", { className: "block h-full rounded-full", style: { width: `${(item.count / max) * 100}%`, background: color } }) }), _jsx("span", { className: "text-right text-xs tabular-nums text-slate-600 dark:text-slate-400", children: item.detail ?? `${item.count} ${item.count === 1 ? unit : `${unit}s`}` })] }, item.name))) }));
}
/// Bars with one segment per part (such as Movies and TV), stacked. The legend shows the values
/// at the pointer, or the totals without one.
export function StackedBarChart({ labels, parts, format, label, tick, hoverLabel }) {
    const [ref, width] = useWidth();
    const [hover, setHover] = useState(null);
    const height = 170;
    const pad = { top: 8, right: 4, bottom: 22, left: 40 };
    const plotWidth = width - pad.left - pad.right;
    const plotHeight = height - pad.top - pad.bottom;
    const totals = labels.map((_, index) => parts.reduce((sum, part) => sum + (part.values[index] ?? 0), 0));
    const top = niceMax(Math.max(0, ...totals));
    const slot = plotWidth / Math.max(1, labels.length);
    const bar = Math.max(1.5, Math.min(32, slot * 0.7));
    const scale = (value) => (value / top) * plotHeight;
    const sums = parts.map((part) => part.values.reduce((sum, value) => sum + value, 0));
    return (_jsxs("div", { ref: ref, children: [_jsxs("ul", { className: "mb-1 flex min-h-5 flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600 dark:text-slate-400", "aria-live": "polite", children: [hover !== null && _jsx("li", { className: "font-medium text-slate-900 dark:text-slate-100", children: hoverLabel ? hoverLabel(hover) : labels[hover] }), parts.map((part, index) => (_jsxs("li", { className: "inline-flex items-center gap-1.5", children: [_jsx("span", { className: "inline-block size-2.5 rounded-sm", style: { background: part.color }, "aria-hidden": "true" }), part.label, _jsx("span", { className: "font-semibold tabular-nums text-slate-900 dark:text-slate-100", children: format(hover !== null ? part.values[hover] ?? 0 : sums[index]) })] }, part.key)))] }), _jsxs("svg", { width: width, height: height, role: "img", "aria-label": label, className: "block", children: [(Number.isInteger(top / 2) || top > 1000 ? [0, top / 2, top] : [0, top]).map((value) => (_jsxs("g", { children: [_jsx("line", { x1: pad.left, x2: width - pad.right, y1: pad.top + plotHeight - scale(value), y2: pad.top + plotHeight - scale(value), className: "stroke-slate-200 dark:stroke-slate-800", strokeWidth: 1 }), _jsx("text", { x: pad.left - 6, y: pad.top + plotHeight - scale(value), dy: "0.32em", textAnchor: "end", className: "fill-slate-500 text-[10px] tabular-nums", children: format(value) })] }, value))), labels.map((text, index) => {
                        const center = pad.left + slot * index + slot / 2;
                        let base = pad.top + plotHeight;
                        return (_jsxs("g", { onPointerEnter: () => setHover(index), onPointerDown: () => setHover(index), onPointerLeave: () => setHover(null), children: [_jsx("rect", { x: center - slot / 2, y: pad.top, width: slot, height: plotHeight, fill: "transparent" }), parts.map((part) => {
                                    const value = part.values[index] ?? 0;
                                    if (value <= 0)
                                        return null;
                                    const h = scale(value);
                                    base -= h;
                                    return _jsx("rect", { x: center - bar / 2, y: base, width: bar, height: h, fill: part.color, opacity: hover === null || hover === index ? 1 : 0.55 }, part.key);
                                }), (tick ? tick(index) : true) && (_jsx("text", { x: center, y: height - 6, textAnchor: "middle", className: "fill-slate-500 text-[10px]", children: text }))] }, index));
                    })] })] }));
}
/// Horizontal stacked bars, one row per name, longest first.
export function StackedRows({ rows, parts, format, empty }) {
    if (rows.length === 0)
        return _jsx("p", { className: "text-sm text-slate-500", children: empty });
    const max = Math.max(1, ...rows.map((row) => row.values.reduce((sum, value) => sum + value, 0)));
    return (_jsxs("div", { children: [_jsx("ul", { className: "mb-2 flex flex-wrap gap-x-4 text-xs text-slate-600 dark:text-slate-400", children: parts.map((part) => (_jsxs("li", { className: "inline-flex items-center gap-1.5", children: [_jsx("span", { className: "inline-block size-2.5 rounded-sm", style: { background: part.color }, "aria-hidden": "true" }), part.label] }, part.key))) }), _jsx("ol", { className: "space-y-2", children: rows.map((row) => {
                    const total = row.values.reduce((sum, value) => sum + value, 0);
                    return (_jsxs("li", { className: "text-sm", children: [_jsxs("div", { className: "flex items-baseline justify-between gap-2", children: [_jsx("span", { className: "truncate", children: row.href ? (_jsx(Link, { to: row.href, className: "underline decoration-slate-300 underline-offset-2 hover:text-sky-700 hover:decoration-sky-500 dark:decoration-slate-600 dark:hover:text-sky-300", children: row.name })) : (row.name) }), _jsx("span", { className: "shrink-0 text-xs tabular-nums text-slate-500", children: parts.map((part, index) => `${part.label} ${format(row.values[index] ?? 0)}`).join(" · ") })] }), _jsx("div", { className: "mt-1 flex h-2.5 overflow-hidden rounded-full bg-slate-100 dark:bg-slate-800", role: "img", "aria-label": `${row.name}: ${format(total)}`, children: parts.map((part, index) => (_jsx("span", { style: { width: `${((row.values[index] ?? 0) / max) * 100}%`, background: part.color } }, part.key))) })] }, row.name));
                }) })] }));
}
