// Findings dashboard: each chart reads one approved reporting view through GET /api/findings/...
import {
  Bar, BarChart, CartesianGrid, LabelList, Legend, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from "recharts";
import type { Row } from "../api";
import { Card, Table, useData } from "../ui";

// Chart colours (validated for colour-blind readers). Text always uses the text colours, never these.
const BLUE = "#257de0";
const ORANGE = "#f47230";
const AQUA = "#00b894";
const GRID = "#e7e7e7";
const AXIS = "#c2c2c2";
const INK2 = "#666666";
const tick = { fill: INK2, fontSize: 12 };

const short = (text: unknown, max = 60) => {
  const s = String(text ?? "");
  return s.length > max ? s.slice(0, max - 1) + "…" : s;
};
const num = (v: unknown) => Number(v ?? 0);

function HorizontalBars({ rows, labelKey, valueKey, unit, height = 340, labelWidth = 220 }: {
  rows: Row[]; labelKey: (r: Row) => string; valueKey: string; unit: string; height?: number; labelWidth?: number;
}) {
  const data = rows.map((r) => ({ label: labelKey(r), value: num(r[valueKey]) }));
  return (
    <ResponsiveContainer width="100%" height={height}>
      <BarChart data={data} layout="vertical" margin={{ left: 8, right: 48 }}>
        <CartesianGrid horizontal={false} stroke={GRID} />
        <XAxis type="number" tick={tick} stroke={AXIS} unit={unit} />
        <YAxis type="category" dataKey="label" width={labelWidth} stroke={AXIS} interval={0}
          tick={({ x, y, payload }) => (   // one line per name (Recharts would wrap long names)
            <text x={x} y={y} dy={4} textAnchor="end" fontSize={11} fill={INK2}>{payload.value}</text>
          )} />
        <Tooltip formatter={(v) => [`${v}${unit}`, "Value"]} cursor={{ fill: "rgba(0,0,0,0.04)" }} />
        <Bar dataKey="value" fill={BLUE} barSize={14} radius={[0, 4, 4, 0]} isAnimationActive={false}>
          <LabelList dataKey="value" position="right" fill="#191919" fontSize={11} formatter={(v: number) => `${v}${unit}`} />
        </Bar>
      </BarChart>
    </ResponsiveContainer>
  );
}

export default function DashboardPage() {
  const { data, error } = useData([
    "findings/q1", "findings/q2", "findings/q3", "findings/q4", "findings/q5", "findings/methods", "findings/kaggle",
  ]);
  if (error) return <p className="text-sm text-red-800">{error}</p>;
  const q1 = data["findings/q1"] ?? [];
  const q2 = data["findings/q2"] ?? [];
  const q3 = data["findings/q3"] ?? [];
  const q4 = data["findings/q4"] ?? [];
  const q5 = data["findings/q5"] ?? [];
  const methods = data["findings/methods"] ?? [];
  const kaggle = data["findings/kaggle"] ?? [];
  if (q1.length === 0) return <p className="text-sm text-[#666666]">Loading the findings…</p>;

  // Q2 as one row per year with one column per care level (3 care levels, to stay readable).
  const levels = [["ADULT", BLUE], ["ICU", ORANGE], ["PEDIATRIC", AQUA]] as const;
  const labelOffset = { ADULT: -4, ICU: 12, PEDIATRIC: 4 };   // ADULT and ICU end close together
  const years = [...new Set(q2.map((r) => num(r.stat_year)))].sort();
  const trend = years.map((year) => {
    const point: Record<string, number | string> = { year: String(year) };
    for (const [level] of levels) {
      const row = q2.find((r) => num(r.stat_year) === year && r.care_level === level);
      if (row) point[level] = num(row.occupancy_pct);
    }
    return point;
  });

  // The three findings, written from the data.
  const top = q1[0];
  const complete = q2.filter((r) => r.care_level === "ADULT" && r.complete_year === "Y")
    .sort((a, b) => num(a.stat_year) - num(b.stat_year));
  const first = complete[0];
  const last = complete[complete.length - 1];
  const best = methods[0];
  const other = methods[1];
  const findings = [
    {
      title: "Some wards are over full",
      value: `${top.occupancy_pct}%`,
      text: `${top.ward_type} at ${top.hospital_name} had the highest occupancy over the last 12 months, `
        + `and was above 100% in ${top.months_over_100} of ${top.months_reported} months.`,
    },
    {
      title: "Adult wards are getting fuller",
      value: `${first?.occupancy_pct}% → ${last?.occupancy_pct}%`,
      text: `National adult-ward occupancy went from ${first?.occupancy_pct}% in ${first?.stat_year} `
        + `to ${last?.occupancy_pct}% in ${last?.stat_year} (complete years only).`,
    },
    {
      title: "The simpler forecast is more accurate",
      value: `${best?.mae_pct_points} pts`,
      text: `${best?.forecast_method} misses by ${best?.mae_pct_points} percentage points on average (MAE), `
        + `against ${other?.mae_pct_points} for ${other?.forecast_method}, tested on ${best?.forecasts_tested} `
        + `forecasts for ${best?.target_year}. It is the method used for the alerts.`,
    },
  ];

  const methodData = [
    { metric: "MAE (average miss)", ...Object.fromEntries(methods.map((m) => [m.forecast_method, num(m.mae_pct_points)])) },
    { metric: "RMSE (big misses count more)", ...Object.fromEntries(methods.map((m) => [m.forecast_method, num(m.rmse_pct_points)])) },
  ];

  return (
    <div className="space-y-4">
      <div className="grid gap-4 md:grid-cols-3">
        {findings.map((f, i) => (
          <section key={f.title} className="rounded-lg border border-black/10 bg-white p-4">
            <p className="text-sm text-[#666666]">Finding {i + 1}</p>
            <h2 className="font-semibold">{f.title}</h2>
            <p className="my-2 text-3xl font-semibold">{f.value}</p>
            <p className="text-sm text-[#666666]">{f.text}</p>
          </section>
        ))}
      </div>

      <Card title="Q2 · Occupancy per year by type of ward" note="National average occupancy (%). 2026 is not a complete year yet.">
        <ResponsiveContainer width="100%" height={300}>
          <LineChart data={trend} margin={{ right: 120, top: 8 }}>
            <CartesianGrid vertical={false} stroke={GRID} />
            <XAxis dataKey="year" tick={tick} stroke={AXIS} />
            <YAxis tick={tick} stroke={AXIS} unit="%" domain={[0, 100]} ticks={[0, 25, 50, 75, 100]} />
            <Tooltip formatter={(v, name) => [`${v}%`, name]} />
            <Legend formatter={(value) => <span style={{ color: "#191919" }}>{value}</span>} />
            {levels.map(([level, colour]) => (
              <Line key={level} dataKey={level} stroke={colour} strokeWidth={2} dot={{ r: 4 }} activeDot={{ r: 6 }}
                isAnimationActive={false}>
                <LabelList dataKey={level} content={({ x, y, value, index }) =>
                  index === trend.length - 1
                    ? <text x={Number(x) + 10} y={Number(y) + labelOffset[level]} fontSize={12} fill="#191919">{level} {value}%</text>
                    : null} />
              </Line>
            ))}
          </LineChart>
        </ResponsiveContainer>
      </Card>

      <Card title="Q1 · Wards with the highest occupancy" note="Last 12 months, average occupancy (%).">
        <HorizontalBars rows={q1} labelKey={(r) => short(`${r.hospital_name} · ${r.ward_type}`)} valueKey="occupancy_pct"
          unit="%" labelWidth={400} />
      </Card>
      <Card title="Q3 · Wards most often over 100%" note="Share of reported months with more patients than beds (%).">
        <HorizontalBars rows={q3} labelKey={(r) => short(`${r.hospital_name} · ${r.ward_type}`)} valueKey="pct_months_over_100"
          unit="%" labelWidth={400} />
      </Card>

      <div className="grid gap-4 lg:grid-cols-2">
        <Card title="Q4 · Deaths per ward type (latest year)" note="Mortality: deaths per 100 discharges (%). Top 10 ward types.">
          <HorizontalBars rows={q4.slice(0, 10)} labelKey={(r) => short(r.ward_type)} valueKey="mortality_pct" unit="%" />
        </Card>
        <Card title="Forecast methods compared" note="Error in percentage points when predicting 2025. Lower is better.">
          <ResponsiveContainer width="100%" height={340}>
            <BarChart data={methodData} margin={{ top: 16 }} barGap={2}>
              <CartesianGrid vertical={false} stroke={GRID} />
              <XAxis dataKey="metric" tick={tick} stroke={AXIS} />
              <YAxis tick={tick} stroke={AXIS} />
              <Tooltip formatter={(v, name) => [`${v} pts`, name]} cursor={{ fill: "rgba(0,0,0,0.04)" }} />
              <Legend formatter={(value) => <span style={{ color: "#191919" }}>{value}</span>} />
              {methods.map((m, i) => (
                <Bar key={String(m.forecast_method)} dataKey={String(m.forecast_method)} fill={i === 0 ? BLUE : ORANGE}
                  barSize={36} radius={[4, 4, 0, 0]} isAnimationActive={false}>
                  <LabelList position="top" fill="#191919" fontSize={12} />
                </Bar>
              ))}
            </BarChart>
          </ResponsiveContainer>
        </Card>
      </div>

      <Card title="Kaggle · Patients refused per service" note="Share of bed requests that were refused (%), 52 weeks.">
        <HorizontalBars rows={kaggle} labelKey={(r) => String(r.service)} valueKey="refusal_pct" unit="%" height={200} />
      </Card>

      <Card title="Q5 · Wards predicted to be highly occupied" note="Next-month forecast, highest first.">
        <Table rows={q5} columns={[["target_year", "Year"], ["target_month", "Month"], ["hospital_name", "Hospital"],
          ["ward_type", "Ward"], ["forecast_method", "Method"], ["predicted_occupancy_pct", "Predicted %"]]} />
      </Card>
    </div>
  );
}
