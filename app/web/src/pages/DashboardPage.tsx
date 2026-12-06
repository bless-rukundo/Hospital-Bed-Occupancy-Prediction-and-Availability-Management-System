// Findings dashboard: each chart reads one approved reporting view through GET /api/findings/...
import {
  Bar, BarChart, CartesianGrid, LabelList, Legend, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from "recharts";
import type { Row } from "../api";
import { useT } from "../i18n";
import { Card, Empty, HowItWorks, Table, useData } from "../ui";
import { chartColors, useTheme } from "../theme";

// Chart colours follow light / dark mode (validated for colour-blind readers in both).
// Text always uses the text colours, never the series colours.
function useChart() {
  const c = chartColors(useTheme().theme);
  return {
    ...c,
    tick: { fill: c.ink2, fontSize: 12 },
    tooltip: {
      contentStyle: { background: c.tooltipBg, border: `1px solid ${c.grid}`, borderRadius: 8, color: c.ink },
      labelStyle: { color: c.ink },
      itemStyle: { color: c.ink },
    },
  };
}

const short = (text: unknown, max = 60) => {
  const s = String(text ?? "");
  return s.length > max ? s.slice(0, max - 1) + "…" : s;
};
const num = (v: unknown) => Number(v ?? 0);

function HorizontalBars({ rows, labelKey, valueKey, unit, height = 340, labelWidth = 220 }: {
  rows: Row[]; labelKey: (r: Row) => string; valueKey: string; unit: string; height?: number; labelWidth?: number;
}) {
  const c = useChart();
  const { t } = useT();
  const data = rows.map((r) => ({ label: labelKey(r), value: num(r[valueKey]) }));
  return (
    <ResponsiveContainer width="100%" height={height}>
      <BarChart data={data} layout="vertical" margin={{ left: 8, right: 48 }}>
        <CartesianGrid horizontal={false} stroke={c.grid} />
        <XAxis type="number" tick={c.tick} stroke={c.axis} unit={unit} />
        <YAxis type="category" dataKey="label" width={labelWidth} stroke={c.axis} interval={0}
          tick={({ x, y, payload }) => (   // one line per name (Recharts would wrap long names)
            <text x={x} y={y} dy={4} textAnchor="end" fontSize={11} fill={c.ink2}>{payload.value}</text>
          )} />
        <Tooltip formatter={(v) => [`${v}${unit}`, t("dash.value")]} cursor={{ fill: c.cursor }} {...c.tooltip} />
        <Bar dataKey="value" fill={c.series[0]} barSize={14} radius={[0, 4, 4, 0]} isAnimationActive={false}>
          <LabelList dataKey="value" position="right" fill={c.ink} fontSize={11} formatter={(v: number) => `${v}${unit}`} />
        </Bar>
      </BarChart>
    </ResponsiveContainer>
  );
}

export default function DashboardPage() {
  const { data, error } = useData([
    "findings/q1", "findings/q2", "findings/q3", "findings/q4", "findings/q5", "findings/methods", "findings/kaggle",
  ]);
  const c = useChart();
  const { t } = useT();
  if (error) return <p className="rounded-xl border border-bad-line bg-bad-bg px-4 py-3 text-sm text-bad-ink">{error}</p>;
  const q1 = data["findings/q1"] ?? [];
  const q2 = data["findings/q2"] ?? [];
  const q3 = data["findings/q3"] ?? [];
  const q4 = data["findings/q4"] ?? [];
  const q5 = data["findings/q5"] ?? [];
  const methods = data["findings/methods"] ?? [];
  const kaggle = data["findings/kaggle"] ?? [];
  if (q1.length === 0) return <Empty>{t("dash.loading")}</Empty>;

  // Q2 as one row per year with one column per care level (3 care levels, to stay readable).
  const levels = [["ADULT", c.series[0]], ["ICU", c.series[1]], ["PEDIATRIC", c.series[2]]] as const;
  const labelOffset = { ADULT: -4, ICU: 12, PEDIATRIC: 4 };   // ADULT and ICU end close together
  const levelName = (level: unknown) => t(`dash.level${String(level)}` as "dash.levelADULT");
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
      title: t("dash.f1Title"),
      value: `${top.occupancy_pct}%`,
      text: t("dash.f1Text", { ward: top.ward_type, hospital: top.hospital_name, over: top.months_over_100, months: top.months_reported }),
    },
    {
      title: t("dash.f2Title"),
      value: `${first?.occupancy_pct}% → ${last?.occupancy_pct}%`,
      text: t("dash.f2Text", { from: first?.occupancy_pct, fromYear: first?.stat_year, to: last?.occupancy_pct, toYear: last?.stat_year }),
    },
    {
      title: t("dash.f3Title"),
      value: t("dash.pts", { value: best?.mae_pct_points }),
      text: t("dash.f3Text", { best: best?.forecast_method, bestMae: best?.mae_pct_points, otherMae: other?.mae_pct_points,
        other: other?.forecast_method, tested: best?.forecasts_tested, year: best?.target_year }),
    },
  ];

  const methodData = [
    { metric: t("dash.mae"), ...Object.fromEntries(methods.map((m) => [m.forecast_method, num(m.mae_pct_points)])) },
    { metric: t("dash.rmse"), ...Object.fromEntries(methods.map((m) => [m.forecast_method, num(m.rmse_pct_points)])) },
  ];

  return (
    <div className="space-y-4">
      <HowItWorks title={t("dash.howTitle")}>
        <p>{t("dash.how1")}</p>
        <p>{t("dash.how2")}</p>
        <p>{t("dash.how3")}</p>
      </HowItWorks>
      <div className="grid gap-4 md:grid-cols-3">
        {findings.map((f, i) => (
          <section key={f.title} className="fade-in rounded-xl border border-line border-t-4 border-t-accent bg-surface p-4 shadow-sm transition hover:-translate-y-0.5 hover:shadow-md">
            <p className="text-xs uppercase tracking-wide text-muted">{t("dash.finding", { n: i + 1 })}</p>
            <h2 className="font-semibold">{f.title}</h2>
            <p className="my-2 text-3xl font-semibold text-accent-text">{f.value}</p>
            <p className="text-sm text-muted">{f.text}</p>
          </section>
        ))}
      </div>

      <Card title={t("dash.q2Title")} note={t("dash.q2Note")}>
        <ResponsiveContainer width="100%" height={300}>
          <LineChart data={trend} margin={{ right: 150, top: 8 }}>
            <CartesianGrid vertical={false} stroke={c.grid} />
            <XAxis dataKey="year" tick={c.tick} stroke={c.axis} />
            <YAxis tick={c.tick} stroke={c.axis} unit="%" domain={[0, 100]} ticks={[0, 25, 50, 75, 100]} />
            <Tooltip formatter={(v, name) => [`${v}%`, levelName(name)]} {...c.tooltip} />
            <Legend formatter={(value) => <span style={{ color: c.ink }}>{levelName(value)}</span>} />
            {levels.map(([level, colour]) => (
              <Line key={level} dataKey={level} stroke={colour} strokeWidth={2} dot={{ r: 4 }} activeDot={{ r: 6 }}
                isAnimationActive={false}>
                <LabelList dataKey={level} content={({ x, y, value, index }) =>
                  index === trend.length - 1
                    ? <text x={Number(x) + 10} y={Number(y) + labelOffset[level]} fontSize={12} fill={c.ink}>{levelName(level)} {value}%</text>
                    : null} />
              </Line>
            ))}
          </LineChart>
        </ResponsiveContainer>
      </Card>

      <Card title={t("dash.q1Title")} note={t("dash.q1Note")}>
        <HorizontalBars rows={q1} labelKey={(r) => short(`${r.hospital_name} · ${r.ward_type}`)} valueKey="occupancy_pct"
          unit="%" labelWidth={400} />
      </Card>
      <Card title={t("dash.q3Title")} note={t("dash.q3Note")}>
        <HorizontalBars rows={q3} labelKey={(r) => short(`${r.hospital_name} · ${r.ward_type}`)} valueKey="pct_months_over_100"
          unit="%" labelWidth={400} />
      </Card>

      <div className="grid gap-4 lg:grid-cols-2">
        <Card title={t("dash.q4Title")} note={t("dash.q4Note")}>
          <HorizontalBars rows={q4.slice(0, 10)} labelKey={(r) => short(r.ward_type)} valueKey="mortality_pct" unit="%" />
        </Card>
        <Card title={t("dash.methodsTitle")} note={t("dash.methodsNote")}>
          <ResponsiveContainer width="100%" height={340}>
            <BarChart data={methodData} margin={{ top: 16 }} barGap={2}>
              <CartesianGrid vertical={false} stroke={c.grid} />
              <XAxis dataKey="metric" tick={c.tick} stroke={c.axis} />
              <YAxis tick={c.tick} stroke={c.axis} />
              <Tooltip formatter={(v, name) => [t("dash.pts", { value: String(v) }), name]} cursor={{ fill: c.cursor }} {...c.tooltip} />
              <Legend formatter={(value) => <span style={{ color: c.ink }}>{value}</span>} />
              {methods.map((m, i) => (
                <Bar key={String(m.forecast_method)} dataKey={String(m.forecast_method)} fill={c.series[i === 0 ? 0 : 1]}
                  barSize={36} radius={[4, 4, 0, 0]} isAnimationActive={false}>
                  <LabelList position="top" fill={c.ink} fontSize={12} />
                </Bar>
              ))}
            </BarChart>
          </ResponsiveContainer>
        </Card>
      </div>

      <Card title={t("dash.kaggleTitle")} note={t("dash.kaggleNote")}>
        <HorizontalBars rows={kaggle} labelKey={(r) => String(r.service)} valueKey="refusal_pct" unit="%" height={200} />
      </Card>

      <Card title={t("dash.q5Title")} note={t("dash.q5Note")}>
        <Table rows={q5} columns={[["target_year", t("dash.colYear")], ["target_month", t("dash.colMonth")], ["hospital_name", t("dash.colHospital")],
          ["ward_type", t("dash.colWard")], ["forecast_method", t("dash.colMethod")], ["predicted_occupancy_pct", t("dash.colPredicted")]]} />
      </Card>
    </div>
  );
}
