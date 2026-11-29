// Administrator work: users (activate / deactivate), alert thresholds, alerts and the audit log.
import { Button, Card, ResultBox, Table, useAction, useData } from "../ui";

export default function AdminPage({ onUsersChanged }: { onUsersChanged: () => void }) {
  const { data, reload } = useData(["users", "departments", "alerts", "audit"]);
  const { result, run } = useAction(() => {
    reload();
    onUsersChanged();
  });

  return (
    <div className="space-y-4">
      <ResultBox result={result} />

      <div className="grid gap-4 md:grid-cols-2">
        <Card title="Users" note="An inactive user can no longer do anything: Oracle refuses every action (ORA-20020).">
          <div className="space-y-2">
            {(data.users ?? []).map((u) => (
              <div key={String(u.user_id)} className="flex items-center gap-2 border-b border-black/5 pb-2 text-sm">
                <span className="mr-auto">
                  <strong>{u.username}</strong> · {u.roles} ·{" "}
                  <span className={u.active_flag === "Y" ? "text-[#006c10]" : "text-red-700"}>
                    {u.active_flag === "Y" ? "✓ active" : "✕ inactive"}
                  </span>
                </span>
                {u.active_flag === "Y"
                  ? <Button kind="plain" onClick={() => run(`users/${u.user_id}/active`, { active: false })}>Deactivate</Button>
                  : <Button onClick={() => run(`users/${u.user_id}/active`, { active: true })}>Activate</Button>}
              </div>
            ))}
          </div>
        </Card>

        <Card title="Alert thresholds" note="A HIGH_OCCUPANCY alert is created automatically (trigger) when a department reaches its threshold.">
          <div className="space-y-2">
            {(data.departments ?? []).map((d) => (
              <form key={String(d.department_id)} className="flex items-center gap-2 border-b border-black/5 pb-2 text-sm"
                onSubmit={(e) => {
                  e.preventDefault();
                  const value = new FormData(e.currentTarget).get("threshold");
                  run(`departments/${d.department_id}/threshold`, { threshold: Number(value) });
                }}>
                <span className="mr-auto"><strong>{d.department_name}</strong> · now {d.occupancy_pct}% occupied</span>
                <input name="threshold" type="number" defaultValue={String(d.alert_threshold_pct)}
                  className="w-20 rounded-md border border-black/15 px-2 py-1 text-right tabular-nums" />
                <span>%</span>
                <Button type="submit" kind="plain">Save</Button>
              </form>
            ))}
          </div>
        </Card>
      </div>

      <Card title="Capacity alerts" note="Created by the triggers trg_high_occupancy_alert and trg_forecast_capacity_alert.">
        <Table rows={data.alerts ?? []} columns={[["alert_id", "ID"], ["created_at", "Created"], ["department_name", "Department"],
          ["alert_type", "Type"], ["alert_status", "Status"], ["alert_message", "Message"]]} />
      </Card>

      <Card title="Audit log" note="Every important action, with the user who did it and the exact time (latest first).">
        <Table rows={data.audit ?? []} columns={[["action_at", "Time"], ["username", "User"], ["action_name", "Action"],
          ["entity_name", "Table"], ["entity_id", "Row ID"], ["details", "Details"]]} />
      </Card>
    </div>
  );
}
