"use client";

import { Bar, BarChart, CartesianGrid, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis, type TooltipContentProps } from "recharts";
import type { NameType, ValueType } from "recharts/types/component/DefaultTooltipContent";

/**
 * Chart colours, checked with the dataviz validator against the card surface (#1A1714, dark): both pass the
 * lightness band, chroma floor, colour-blind separation and contrast. Amber is the default single series; blue is
 * the second series. Cream text and gold-for-wins stay as in DESIGN.md.
 */
export const SERIES_COLORS = ["#B3893A", "#6C88D0"] as const;

export interface Series {
  key: string;
  label: string;
}

const AXIS = { stroke: "#6E665C", fontSize: 11, tickLine: false, axisLine: false } as const;

function dayLabel(day: string) {
  return new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${day}T00:00:00Z`));
}

function ChartTooltip({ active, payload, label }: TooltipContentProps<ValueType, NameType>) {
  if (!active || !payload?.length) return null;
  return (
    <div className="rounded-[12px] border border-hairline-strong bg-raised px-3 py-2 text-xs shadow-xl">
      <div className="mb-1 font-semibold text-foam">{dayLabel(String(label))}</div>
      {payload.map((p) => (
        <div key={String(p.dataKey)} className="flex items-center gap-2 text-foam-muted">
          <span className="inline-block h-2 w-2 rounded-full" style={{ background: p.color }} />
          {p.name}: <span className="font-semibold tabular-nums text-foam">{p.value ?? "–"}</span>
        </div>
      ))}
    </div>
  );
}

/**
 * Values over days on one axis: bars (stacked when there are two series) or lines. A legend shows only for two
 * series; one series is named by the card title. A table view sits under every chart (see NumbersTable).
 */
export function TimeChart({
  data,
  series,
  kind = "bar",
  height = 220,
  domain,
}: {
  data: Record<string, string | number | null>[];
  series: Series[];
  kind?: "bar" | "line";
  height?: number;
  domain?: [number, number];
}) {
  const legend =
    series.length > 1 ? (
      <ul className="mb-2 flex flex-wrap gap-4 text-xs text-foam-muted">
        {series.map((s, i) => (
          <li key={s.key} className="flex items-center gap-1.5">
            <span className="inline-block h-2.5 w-2.5 rounded-[3px]" style={{ background: SERIES_COLORS[i] }} />
            {s.label}
          </li>
        ))}
      </ul>
    ) : null;
  const common = {
    data,
    margin: { top: 4, right: 4, bottom: 0, left: -18 },
  };
  const grid = <CartesianGrid vertical={false} stroke="rgba(255,255,255,0.06)" />;
  const x = <XAxis dataKey="day" tickFormatter={dayLabel} minTickGap={24} {...AXIS} />;
  const y = <YAxis allowDecimals={false} width={44} domain={domain} {...AXIS} />;
  const tooltip = <Tooltip content={ChartTooltip} cursor={{ fill: "rgba(255,255,255,0.04)", stroke: "rgba(255,255,255,0.12)" }} />;

  return (
    <div>
      {legend}
      <div style={{ height }} role="img" aria-label={`Chart of ${series.map((s) => s.label).join(" and ")} per day`}>
        <ResponsiveContainer width="100%" height="100%">
          {kind === "bar" ? (
            <BarChart {...common} barCategoryGap={2}>
              {grid}
              {x}
              {y}
              {tooltip}
              {series.map((s, i) => (
                <Bar
                  key={s.key}
                  dataKey={s.key}
                  name={s.label}
                  stackId={series.length > 1 ? "a" : undefined}
                  fill={SERIES_COLORS[i]}
                  radius={i === series.length - 1 ? [4, 4, 0, 0] : 0}
                  stroke="#1A1714"
                  strokeWidth={series.length > 1 ? 1 : 0}
                  isAnimationActive={false}
                />
              ))}
            </BarChart>
          ) : (
            <LineChart {...common}>
              {grid}
              {x}
              {y}
              {tooltip}
              {series.map((s, i) => (
                <Line
                  key={s.key}
                  dataKey={s.key}
                  name={s.label}
                  stroke={SERIES_COLORS[i]}
                  strokeWidth={2}
                  dot={data.length <= 31 ? { r: 2.5, strokeWidth: 0, fill: SERIES_COLORS[i] } : false}
                  activeDot={{ r: 4, stroke: "#1A1714", strokeWidth: 2 }}
                  connectNulls
                  isAnimationActive={false}
                />
              ))}
            </LineChart>
          )}
        </ResponsiveContainer>
      </div>
    </div>
  );
}
