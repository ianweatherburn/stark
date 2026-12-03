import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
import { useEffect, useId, useMemo, useRef, useState } from "react";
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
const timeFormat = (ms) => new Date(ms).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
const secondsFormat = (ms) => new Date(ms).toLocaleTimeString([], { hour: "numeric", minute: "2-digit", second: "2-digit" });
const dayTimeFormat = (ms) => new Date(ms).toLocaleString([], { weekday: "short", hour: "numeric", minute: "2-digit" });
/// Over a day, times need their day; over an hour, seconds don't matter.
const readoutFormat = (span) => (span > 26 * 3600_000 ? dayTimeFormat : span > 3600_000 ? timeFormat : secondsFormat);
/// A line chart over time with a crosshair and a readout of every series at the pointer.
export function TimeChart({ title, times, series, window: [start, end], max, format, gap, note }) {
    const [ref, width] = useWidth();
    const titleId = useId();
    const [hover, setHover] = useState(null);
    const height = 150;
    const pad = { top: 8, right: 8, bottom: 22, left: 52 };
    const plotWidth = width - pad.left - pad.right;
    const plotHeight = height - pad.top - pad.bottom;
    const visible = useMemo(() => {
        const indexes = [];
        times.forEach((time, index) => {
            if (time >= start && time <= end)
                indexes.push(index);
        });
        return indexes;
    }, [times, start, end]);
    const dataMax = Math.max(0, ...visible.flatMap((index) => series.map((s) => s.values[index] ?? 0)));
    const top = max ?? niceMax(dataMax * 1.1);
    const x = (time) => pad.left + ((time - start) / Math.max(1, end - start)) * plotWidth;
    const y = (value) => pad.top + plotHeight - (Math.min(value, top) / top) * plotHeight;
    const paths = series.map((s) => {
        let d = "";
        let previous;
        for (const index of visible) {
            // A reading without this value (Plex reports CPU and bandwidth for different moments)
            // is skipped; only a gap in time breaks the line.
            const value = s.values[index];
            if (value === undefined)
                continue;
            const time = times[index];
            const join = previous !== undefined && time - previous <= gap;
            d += `${join ? "L" : "M"}${x(time).toFixed(1)},${y(value).toFixed(1)}`;
            previous = time;
        }
        return d;
    });
    const ticks = [0, top / 2, top];
    const xTicks = [start, start + (end - start) / 2, end];
    function onPointer(event) {
        if (!visible.length)
            return;
        const bounds = event.currentTarget.getBoundingClientRect();
        const time = start + ((event.clientX - bounds.left) / bounds.width) * (end - start);
        let best = visible[0];
        for (const index of visible) {
            if (Math.abs(times[index] - time) < Math.abs(times[best] - time))
                best = index;
        }
        setHover(best);
    }
    // Without a pointer, each series shows its newest value.
    const newestOf = (s) => {
        for (let i = visible.length - 1; i >= 0; i--)
            if (s.values[visible[i]] !== undefined)
                return visible[i];
        return undefined;
    };
    const shownFor = (s) => (hover !== null ? hover : newestOf(s));
    return (_jsxs("figure", { "aria-labelledby": titleId, className: "min-w-0", children: [_jsxs("div", { className: "mb-1 flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1", children: [_jsx("figcaption", { id: titleId, className: "text-sm font-semibold", children: title }), _jsx("ul", { className: "flex flex-wrap gap-x-3 gap-y-1 text-xs text-slate-600 dark:text-slate-400", children: series.map((s) => (_jsxs("li", { className: "inline-flex items-center gap-1.5", children: [_jsx("span", { className: "inline-block h-0.5 w-3 rounded-full", style: { background: s.color }, "aria-hidden": "true" }), _jsx("span", { children: s.label }), _jsx("span", { className: "font-semibold tabular-nums text-slate-900 dark:text-slate-100", children: (() => {
                                        const index = shownFor(s);
                                        return index !== undefined && s.values[index] !== undefined ? format(s.values[index]) : "–";
                                    })() })] }, s.key))) })] }), _jsxs("div", { ref: ref, className: "relative", children: [_jsxs("svg", { width: width, height: height, role: "img", "aria-label": `${title} chart`, className: "block overflow-visible", children: [ticks.map((tick) => (_jsxs("g", { children: [_jsx("line", { x1: pad.left, x2: width - pad.right, y1: y(tick), y2: y(tick), className: "stroke-slate-200 dark:stroke-slate-800", strokeWidth: 1 }), _jsx("text", { x: pad.left - 6, y: y(tick), dy: "0.32em", textAnchor: "end", className: "fill-slate-500 text-[10px] tabular-nums", children: format(tick) })] }, tick))), xTicks.map((tick, index) => (_jsx("text", { x: x(tick), y: height - 6, textAnchor: index === 0 ? "start" : index === 2 ? "end" : "middle", className: "fill-slate-500 text-[10px] tabular-nums", children: index === 2 ? "Now" : end - start <= 120_000 ? `${Math.round((end - tick) / 1000)}s` : end - start > 26 * 3600_000 ? dayTimeFormat(tick) : timeFormat(tick) }, tick))), paths.map((d, index) => (_jsx("path", { d: d, fill: "none", stroke: series[index].color, strokeWidth: 2, strokeLinejoin: "round", strokeLinecap: "round" }, series[index].key))), hover !== null && (_jsxs("g", { children: [_jsx("line", { x1: x(times[hover]), x2: x(times[hover]), y1: pad.top, y2: pad.top + plotHeight, className: "stroke-slate-400 dark:stroke-slate-500", strokeWidth: 1 }), series.map((s) => s.values[hover] !== undefined ? (_jsx("circle", { cx: x(times[hover]), cy: y(s.values[hover]), r: 4, fill: s.color, className: "stroke-white dark:stroke-slate-900", strokeWidth: 2 }, s.key)) : null)] })), _jsx("rect", { x: pad.left, y: pad.top, width: Math.max(0, plotWidth), height: plotHeight, fill: "transparent", onPointerMove: onPointer, onPointerDown: onPointer, onPointerLeave: () => setHover(null) })] }), hover !== null && (_jsxs("div", { className: "pointer-events-none absolute top-0 rounded-md border border-slate-200 bg-white px-2 py-1 text-xs shadow-sm dark:border-slate-700 dark:bg-slate-900", style: x(times[hover]) > width / 2 ? { right: width - x(times[hover]) + 8 } : { left: x(times[hover]) + 8 }, children: [_jsx("p", { className: "tabular-nums text-slate-500", children: readoutFormat(end - start)(times[hover]) }), series.map((s) => (_jsxs("p", { className: "flex items-center gap-1.5 whitespace-nowrap", children: [_jsx("span", { className: "inline-block size-2 rounded-full", style: { background: s.color }, "aria-hidden": "true" }), s.label, " ", _jsx("span", { className: "font-semibold tabular-nums", children: s.values[hover] !== undefined ? format(s.values[hover]) : "–" })] }, s.key)))] }))] }), note && _jsx("p", { className: "mt-1 text-xs text-slate-500", children: note }), _jsxs("details", { className: "mt-1 text-xs", children: [_jsx("summary", { className: "min-h-8 cursor-pointer py-1 text-slate-500", children: "Readings as a table" }), _jsx("div", { className: "max-h-48 overflow-y-auto", children: _jsxs("table", { className: "w-full text-left tabular-nums", children: [_jsx("thead", { className: "text-slate-500", children: _jsxs("tr", { children: [_jsx("th", { className: "py-1 pr-3 font-medium", children: "Time" }), series.map((s) => _jsx("th", { className: "py-1 pr-3 font-medium", children: s.label }, s.key))] }) }), _jsx("tbody", { children: visible.slice(-30).reverse().map((index) => (_jsxs("tr", { className: "border-t border-slate-100 dark:border-slate-800", children: [_jsx("td", { className: "py-1 pr-3", children: readoutFormat(end - start)(times[index]) }), series.map((s) => _jsx("td", { className: "py-1 pr-3", children: s.values[index] !== undefined ? format(s.values[index]) : "–" }, s.key))] }, times[index]))) })] }) })] })] }));
}
/// How full one disk is, as a bar with the numbers beside it.
export function UsageBar({ label, detail, percent, warnAt }) {
    const warn = percent >= warnAt;
    const clamped = Math.max(0, Math.min(100, percent));
    return (_jsxs("div", { children: [_jsxs("div", { className: "flex flex-wrap items-baseline justify-between gap-x-3 text-sm", children: [_jsx("span", { className: "font-medium", children: label }), _jsxs("span", { className: "tabular-nums text-slate-600 dark:text-slate-400", children: [warn && _jsx("span", { className: "mr-1 font-semibold text-amber-700 dark:text-amber-300", children: "Nearly full \u00B7" }), detail] })] }), _jsx("div", { className: "mt-1 h-2 overflow-hidden rounded-full bg-slate-200 dark:bg-slate-800", role: "meter", "aria-valuemin": 0, "aria-valuemax": 100, "aria-valuenow": Math.round(clamped), "aria-label": `${label}, ${Math.round(clamped)}% used`, children: _jsx("div", { className: `h-full rounded-full ${warn ? "bg-amber-500" : "bg-[var(--series-1)]"}`, style: { width: `${clamped}%` } }) })] }));
}
