// Administrator work: users (activate / deactivate, set password, see locked accounts),
// alert thresholds, the occupancy forecast, alerts and the audit log.
import { Rich, useT } from "../i18n";
import { Badge, Button, Card, HowItWorks, ResultBox, StatTile, Table, format, useAction, useData } from "../ui";

export default function AdminPage() {
  const { t, tv, roles } = useT();
  const { data, reload } = useData(["users", "departments", "rooms", "alerts", "audit", "findings/methods"]);
  const { result, run, busy, clear } = useAction(reload);
  const users = data.users ?? [];
  const alerts = data.alerts ?? [];
  const methods = data["findings/methods"] ?? [];   // the two methods, lowest error first
  const openForecastAlerts = alerts.filter((a) => a.alert_type === "FORECAST_CAPACITY" && a.alert_status === "OPEN").length;

  return (
    <div className="space-y-4">
      <ResultBox result={result} onClose={clear} />

      <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
        <StatTile label={t("admin.users")} value={users.length} />
        <StatTile label={t("admin.active")} value={users.filter((u) => u.active_flag === "Y").length} tone="text-ok-ink" />
        <StatTile label={t("admin.inactive")} value={users.filter((u) => u.active_flag === "N").length} hint={t("admin.inactiveHint")} tone="text-bad-ink" />
        <StatTile label={t("admin.alerts")} value={alerts.length} hint={t("admin.alertsHint")} />
      </div>

      <HowItWorks>
        <p><Rich text={t("admin.how1")} /></p>
        <p>{t("admin.how2")}</p>
        <p>{t("admin.how3")}</p>
        <p>{t("admin.how4")}</p>
        <p>{t("admin.how5")}</p>
        <p>{t("admin.how6")}</p>
        <p>{t("admin.how7")}</p>
      </HowItWorks>

      <div className="grid gap-4 lg:grid-cols-[1.35fr_1fr]">
        <Card title={t("admin.users")} role={tv("role", "ADMINISTRATOR")} note={t("admin.usersNote")}>
          <div className="space-y-2">
            {users.map((u) => (
              <div key={String(u.user_id)} className="flex items-center gap-2 rounded-lg border border-line px-3 py-2 text-sm">
                <span className="mr-auto">
                  <span className="flex flex-wrap items-center gap-2">
                    <strong>{u.username}</strong> <Badge tone="plain">{roles(u.roles)}</Badge>
                    {u.active_flag === "Y" ? <Badge tone="ok">{t("admin.isActive")}</Badge> : <Badge tone="bad">{t("admin.isInactive")}</Badge>}
                    {u.locked_flag === "Y" && <Badge tone="bad">{t("admin.locked")}</Badge>}
                  </span>
                  <span className="block text-xs text-muted">
                    {u.last_login_at ? t("admin.lastLogin", { time: format(u.last_login_at) }) : t("admin.neverLoggedIn")}
                    {Number(u.failed_login_count) > 0 && ` · ${t("admin.failed", { count: u.failed_login_count })}`}
                  </span>
                </span>
                <Button kind="plain" disabled={busy} onClick={() => {
                  const password = window.prompt(t("admin.passwordPrompt", { user: u.username }));
                  if (password !== null) run(`users/${u.user_id}/password`, { password }, () => t("ok.password", { id: u.username }));
                }}>{t("admin.setPassword")}</Button>
                {u.active_flag === "Y"
                  ? <Button kind="danger" disabled={busy} onClick={() => run(`users/${u.user_id}/active`, { active: false }, () => t("ok.userInactive", { id: u.username }))}>{t("admin.deactivate")}</Button>
                  : <Button disabled={busy} onClick={() => run(`users/${u.user_id}/active`, { active: true }, () => t("ok.userActive", { id: u.username }))}>{t("admin.activate")}</Button>}
              </div>
            ))}
          </div>
        </Card>

        <Card title={t("admin.thresholds")} role={tv("role", "ADMINISTRATOR")} note={t("admin.thresholdsNote")}>
          <div className="space-y-2">
            {(data.departments ?? []).map((d) => (
              <form key={String(d.department_id)} className="flex items-center gap-2 rounded-lg border border-line px-3 py-2 text-sm"
                onSubmit={(e) => {
                  e.preventDefault();
                  const value = new FormData(e.currentTarget).get("threshold");
                  run(`departments/${d.department_id}/threshold`, { threshold: Number(value) }, () => t("ok.threshold", { value: Number(value) }));
                }}>
                <span className="mr-auto">
                  <strong>{d.department_name}</strong>
                  <span className="block text-xs text-muted">{t("admin.nowOccupied", { pct: d.occupancy_pct })}</span>
                </span>
                <input name="threshold" type="number" min={1} max={100} defaultValue={String(d.alert_threshold_pct)}
                  className="w-20 rounded-lg border border-line bg-surface px-2 py-1 text-right tabular-nums text-ink" />
                <span>%</span>
                <Button type="submit" kind="plain" disabled={busy}>{t("admin.save")}</Button>
              </form>
            ))}
          </div>
        </Card>
      </div>

      <Card title={t("admin.forecast")} role={tv("role", "ADMINISTRATOR")} note={t("admin.forecastNote")}>
        <div className="grid gap-4 md:grid-cols-[1.4fr_1fr]">
          {/* The two methods, as Oracle compared them on the backtest year (v_forecast_method_comparison). */}
          <div className="space-y-2">
            {methods.map((m, i) => (
              <div key={String(m.forecast_method)} className="rounded-lg border border-line px-3 py-2 text-sm">
                <span className="flex flex-wrap items-center gap-2">
                  <strong className="font-mono text-[0.95em]">{m.forecast_method}</strong>
                  {i === 0 && <Badge tone="ok">{t("admin.forecastBestBadge")}</Badge>}
                </span>
                <span className="block text-xs text-muted">
                  {t(m.forecast_method === "MOVING_AVG_3" ? "admin.methodMovingAvg" : "admin.methodSeasonal")}
                </span>
                <span className="block text-xs text-muted">
                  {t("admin.forecastError", { mae: m.mae_pct_points, rmse: m.rmse_pct_points, year: m.target_year, tested: m.forecasts_tested })}
                </span>
              </div>
            ))}
          </div>
          <form className="flex flex-col gap-2 rounded-lg border border-line px-3 py-3 text-sm"
            onSubmit={(e) => {
              e.preventDefault();
              const method = String(new FormData(e.currentTarget).get("method") ?? "");
              run("forecast", { method }, (_id, a) => t("ok.forecast", { month: a.month, method: a.method, count: a.predictions, alerts: a.alerts }));
            }}>
            <label htmlFor="forecast-method" className="font-medium">{t("admin.forecastMethod")}</label>
            <select id="forecast-method" name="method" defaultValue=""
              className="rounded-lg border border-line bg-surface px-3 py-2 text-ink">
              <option value="">{t("admin.forecastBest")}</option>
              <option value="MOVING_AVG_3">MOVING_AVG_3</option>
              <option value="SEASONAL_TREND">SEASONAL_TREND</option>
            </select>
            <span className="text-xs text-muted">{t("admin.forecastOpen", { count: openForecastAlerts })}</span>
            <Button type="submit" disabled={busy}>{busy ? t("admin.forecastRunning") : t("admin.forecastRun")}</Button>
          </form>
        </div>
      </Card>

      <Card title={t("admin.roomThresholds")} role={tv("role", "ADMINISTRATOR")} note={t("admin.roomThresholdsNote")}>
        <div className="grid max-h-96 gap-2 overflow-y-auto sm:grid-cols-2 lg:grid-cols-3">
          {(data.rooms ?? []).map((r) => (
            <form key={String(r.room_id)} className="flex items-center gap-2 rounded-lg border border-line px-3 py-2 text-sm"
              onSubmit={(e) => {
                e.preventDefault();
                const value = Number(new FormData(e.currentTarget).get("threshold"));
                run(`rooms/${r.room_id}/threshold`, { threshold: value },
                  () => t("ok.roomThreshold", { room: r.room_number, value }));
              }}>
              <span className="mr-auto">
                <strong>{r.room_number}</strong>{" "}
                <Badge tone={r.room_state === "FULL" ? "bad" : r.room_state === "ALMOST_FULL" ? "warn" : "plain"}>
                  {tv("roomState", r.room_state)}
                </Badge>
                <span className="block text-xs text-muted">
                  {r.department_name} · {t("rooms.freeOf", { free: r.free_beds, total: r.total_beds })}
                </span>
              </span>
              <input name="threshold" type="number" min={1} max={9} defaultValue={String(r.low_beds_threshold)}
                aria-label={`${r.room_number}: ${t("admin.freeBeds")}`}
                className="w-14 rounded-lg border border-line bg-surface px-2 py-1 text-right tabular-nums text-ink" />
              <Button type="submit" kind="plain" disabled={busy}>{t("admin.save")}</Button>
            </form>
          ))}
        </div>
      </Card>

      <Card title={t("admin.alerts")} note={t("admin.alertsNote")}>
        <Table search rows={alerts} columns={[["alert_id", t("admin.colId")], ["created_at", t("admin.colCreated")], ["department_name", t("admin.colDepartment")], ["room_number", t("admin.colRoom")],
          ["alert_type", t("admin.colType")], ["alert_status", t("admin.colStatus")], ["alert_message", t("admin.colMessage")]]} />
      </Card>

      <Card title={t("admin.audit")} note={t("admin.auditNote")}>
        {/* Own scroll area: the log can hold many rows, the page stays short. */}
        <div className="max-h-[36rem] overflow-y-auto">
          <Table search rows={data.audit ?? []} columns={[["action_at", t("admin.colTime")], ["username", t("admin.colUser")], ["action_name", t("admin.colAction")],
            ["entity_name", t("admin.colTable")], ["entity_id", t("admin.colRowId")], ["details", t("admin.colDetails")]]} />
        </div>
      </Card>
    </div>
  );
}
