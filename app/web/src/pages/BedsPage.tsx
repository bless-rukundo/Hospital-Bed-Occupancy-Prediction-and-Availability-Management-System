// Daily work: the bed board, patients, admission requests and admissions.
// Every button calls one PL/SQL procedure through the API; Oracle decides if it is allowed.
// Each role only sees its own work (and only loads the data it may read):
//   RECEPTIONIST register patients, ask for beds      NURSE  approve/reject, admit, discharge, clean
//   DOCTOR       recommend discharge
// Texts follow the chosen language; the values sent to Oracle (AVAILABLE, EMERGENCY, FEMALE...) stay the same.
import { useState, type FormEvent } from "react";
import { hasRole, type Me, type Row } from "../api";
import { Rich, useT } from "../i18n";
import RoomMap, { Legend } from "./RoomMap";
import { Badge, Button, Card, Empty, Field, HowItWorks, ResultBox, StatTile, Table, format, inputStyle, useAction, useData } from "../ui";

const filters = ["ALL", "AVAILABLE", "OCCUPIED", "CLEANING"] as const;
const sexes = ["FEMALE", "MALE", "OTHER", "UNKNOWN"];
const priorities = ["ROUTINE", "URGENT", "EMERGENCY"];

// Reads a submitted form as { fieldName: value }.
function formValues(event: FormEvent<HTMLFormElement>) {
  event.preventDefault();
  const form = event.currentTarget;
  const values = Object.fromEntries(new FormData(form)) as Record<string, string>;
  form.reset();
  return values;
}

export default function BedsPage({ me }: { me: Me }) {
  const { t, tv } = useT();
  const isReceptionist = hasRole(me, "RECEPTIONIST");
  const isNurse = hasRole(me, "NURSE");
  const isDoctor = hasRole(me, "DOCTOR");
  const { data, reload, loading } = useData([
    "departments", "beds", "patients",
    ...(isReceptionist || isNurse ? ["requests"] : []),
    ...(isNurse || isDoctor ? ["admissions"] : []),
  ]);
  // Rooms are loaded on their own: if the room view is not installed yet, the rest of the page still works.
  const roomData = useData(["rooms"]);
  const { result, run, busy, clear } = useAction(() => {
    reload();
    roomData.reload();
  });
  const [filter, setFilter] = useState<(typeof filters)[number]>("ALL");
  const departments = data.departments ?? [];
  const beds = data.beds ?? [];
  const rooms = roomData.data.rooms ?? [];
  // Rooms in the reminder state: full rooms first, then the ones with the fewest free beds.
  const reminders = rooms.filter((r) => r.room_state === "FULL" || r.room_state === "ALMOST_FULL")
    .sort((a, b) => Number(a.free_beds) - Number(b.free_beds));
  const patients = data.patients ?? [];
  const pending = (data.requests ?? []).filter((r) => r.request_status === "PENDING");
  const active = (data.admissions ?? []).filter((a) => a.admission_status === "ADMITTED");
  const count = (status: string) => beds.filter((b) => b.bed_status === status).length;
  const working = t("common.working");
  const reminderText = (r: Row) => {
    const vars = { room: r.room_number, department: r.department_name, free: r.free_beds, total: r.total_beds,
                   occupied: r.occupied_beds, cleaning: r.cleaning_beds };
    if (r.room_state !== "FULL") return t("rooms.almostFull", vars);
    return t(Number(r.cleaning_beds) > 0 ? "rooms.fullCleaning" : "rooms.full", vars);
  };

  const patientOptions = patients.map((p) => (
    <option key={String(p.patient_id)} value={String(p.patient_id)}>
      {t("beds.patientOption", { name: `${p.first_name} ${p.last_name}`, number: p.hospital_number, age: p.age })}
    </option>
  ));
  const departmentOptions = departments.map((d) => (
    <option key={String(d.department_id)} value={String(d.department_id)}>{d.department_name}</option>
  ));

  if (loading) return <Empty>{t("beds.loading")}</Empty>;

  return (
    <div className="space-y-4">
      <ResultBox result={result} onClose={clear} />

      <div className="grid grid-cols-2 gap-3 md:grid-cols-5">
        <StatTile label={t("beds.tileBeds")} value={beds.length} hint={t("beds.tileBedsHint", { rooms: rooms.length, count: departments.length })} />
        <StatTile label={t("status.AVAILABLE")} value={count("AVAILABLE")} hint={t("beds.tileAvailableHint")} tone="text-ok-ink" />
        <StatTile label={t("status.OCCUPIED")} value={count("OCCUPIED")} hint={t("beds.tileOccupiedHint", { count: count("OCCUPIED") })} tone="text-accent-text" />
        <StatTile label={t("status.CLEANING")} value={count("CLEANING")} hint={t("beds.tileCleaningHint")} tone="text-warn-ink" />
        {(isReceptionist || isNurse) && <StatTile label={t("beds.tileWaiting")} value={pending.length} hint={t("beds.tileWaitingHint")} />}
      </div>

      <HowItWorks title={t("beds.howTitle")}>
        <ol className="list-decimal space-y-1 pl-5">
          <li><Rich text={t("beds.how1")} /></li>
          <li><Rich text={t("beds.how2")} /></li>
          <li><Rich text={t("beds.how3")} /></li>
          <li><Rich text={t("beds.how4")} /></li>
          <li><Rich text={t("beds.how5")} /></li>
          <li><Rich text={t("beds.how6")} /></li>
        </ol>
        <p className="text-muted">{t("beds.howTry")}</p>
      </HowItWorks>

      {!roomData.error && <Card title={t("rooms.remindersTitle")} note={t("rooms.remindersNote")}>
        {reminders.length === 0 ? <Empty>{t("rooms.noReminders")}</Empty> : (
          <ul className="space-y-2">
            {reminders.map((r) => {
              const full = r.room_state === "FULL";
              return (
                <li key={String(r.room_id)} role="alert"
                  className={`flex flex-wrap items-start gap-2 rounded-lg border px-3 py-2 text-sm ${
                    full ? "border-bad-line bg-bad-bg text-bad-ink" : "border-warn-line bg-warn-bg text-warn-ink"}`}>
                  <span aria-hidden>{full ? "⛔" : "⚠️"}</span>
                  <span className="mr-auto">{reminderText(r)}</span>
                  {r.open_alert_id && <span className="text-xs opacity-80">{t("rooms.alertNo", { id: r.open_alert_id })}</span>}
                </li>
              );
            })}
          </ul>
        )}
      </Card>}

      <Card title={t("beds.board")} note={t("beds.boardNote")}
        right={
          <div className="flex flex-wrap gap-1" role="group" aria-label={t("beds.showBeds")}>
            {filters.map((f) => (
              <button key={f} onClick={() => setFilter(f)}
                className={`rounded-full px-3 py-1 text-xs font-medium transition ${
                  filter === f ? "bg-accent text-white" : "bg-surface-2 text-ink hover:bg-line"}`}>
                {f === "ALL" ? t("beds.filterAll", { count: beds.length }) : t("beds.filterOne", { status: tv("status", f), count: count(f) })}
              </button>
            ))}
          </div>
        }>
        {roomData.error ? (
          <p className="rounded-xl border border-warn-line bg-warn-bg px-4 py-3 text-sm text-warn-ink">{t("rooms.missing")}</p>
        ) : (
          <>
            <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
              <Legend />
              <span className="text-xs text-muted">👆 {t("rooms.clickHint")}</span>
            </div>
            <RoomMap departments={departments} rooms={rooms} beds={beds} filter={filter} busy={busy}
              onClean={isNurse ? (b) => run(`beds/${b.bed_id}/clean`, {}, () => t("ok.clean", { id: b.bed_code })) : undefined} />
            <p className="mt-3 text-xs text-muted">ℹ️ {t("rooms.source")}</p>
          </>
        )}
      </Card>

      {(isReceptionist || isNurse) && <div className="grid gap-4 md:grid-cols-2">
        {isReceptionist && <Card title={t("beds.registerTitle")} role={tv("role", "RECEPTIONIST")} note={t("beds.registerNote")}>
          <form className="space-y-2" onSubmit={(e) => {
            const v = formValues(e);
            run("patients", { hospitalNumber: v.hospitalNumber, firstName: v.firstName, lastName: v.lastName,
                              dateOfBirth: v.dateOfBirth, sex: v.sex }, (id) => t("ok.patient", { id }));
          }}>
            <Field label={t("beds.hospitalNumber")}>
              <input name="hospitalNumber" required placeholder={t("beds.hospitalNumberExample")} className={inputStyle} />
            </Field>
            <div className="grid grid-cols-2 gap-2">
              <Field label={t("beds.firstName")}><input name="firstName" required className={inputStyle} /></Field>
              <Field label={t("beds.lastName")}><input name="lastName" required className={inputStyle} /></Field>
            </div>
            <Field label={t("beds.dateOfBirth")} hint={t("beds.dateOfBirthHint")}>
              <input name="dateOfBirth" type="date" required className={inputStyle} />
            </Field>
            <Field label={t("beds.sex")}>
              <select name="sex" className={inputStyle} defaultValue="UNKNOWN">
                {sexes.map((s) => <option key={s} value={s}>{tv("sex", s)}</option>)}
              </select>
            </Field>
            <Button type="submit" disabled={busy}>{busy ? working : t("beds.register")}</Button>
          </form>
        </Card>}

        {isReceptionist && <Card title={t("beds.requestTitle")} role={tv("role", "RECEPTIONIST")} note={t("beds.requestNote")}>
          <form className="space-y-2" onSubmit={(e) => {
            const v = formValues(e);
            run("requests", { patientId: Number(v.patientId), departmentId: Number(v.departmentId), priority: v.priority },
              (id) => t("ok.request", { id }));
          }}>
            <Field label={t("beds.patient")}><select name="patientId" className={inputStyle}>{patientOptions}</select></Field>
            <Field label={t("beds.department")}><select name="departmentId" className={inputStyle}>{departmentOptions}</select></Field>
            <Field label={t("beds.priority")}>
              <select name="priority" className={inputStyle}>
                {priorities.map((p) => <option key={p} value={p}>{tv("priority", p)}</option>)}
              </select>
            </Field>
            <Button type="submit" disabled={busy}>{busy ? working : t("beds.sendRequest")}</Button>
          </form>
        </Card>}

        {isNurse && <Card title={t("beds.admitTitle")} role={tv("role", "NURSE")} note={t("beds.admitNote")}>
          <form className="space-y-2" onSubmit={(e) => {
            const v = formValues(e);
            run("admissions", { patientId: Number(v.patientId), departmentId: Number(v.departmentId) },
              (id) => t("ok.admitted", { id }));
          }}>
            <Field label={t("beds.patient")}><select name="patientId" className={inputStyle}>{patientOptions}</select></Field>
            <Field label={t("beds.department")} hint={t("beds.admitHint")}>
              <select name="departmentId" className={inputStyle}>{departmentOptions}</select>
            </Field>
            <Button type="submit" disabled={busy}>{busy ? working : t("beds.admit")}</Button>
          </form>
        </Card>}

        {isNurse && <Card title={t("beds.waitingTitle")} role={tv("role", "NURSE")} note={t("beds.waitingNote")}>
          {pending.length === 0 ? <Empty>{t("beds.noWaiting")}</Empty> : (
            <div className="space-y-2">
              {pending.map((r) => (
                <div key={String(r.request_id)} className="flex flex-wrap items-center gap-2 rounded-lg border border-line px-3 py-2 text-sm">
                  <span className="mr-auto">
                    <span className="text-muted">#{r.request_id}</span> <strong>{r.patient_name}</strong> → {r.department_name}{" "}
                    <Badge tone={r.priority_level === "EMERGENCY" ? "bad" : r.priority_level === "URGENT" ? "warn" : "plain"}>
                      {tv("priority", r.priority_level)}
                    </Badge>
                    <span className="block text-xs text-muted">{t("beds.asked", { time: format(r.requested_at) })}</span>
                  </span>
                  <Button disabled={busy}
                    onClick={() => run(`requests/${r.request_id}/approve`, {}, (id) => t("ok.approved", { id }))}>
                    {t("beds.approve")}
                  </Button>
                  <Button kind="danger" disabled={busy} onClick={() => {
                    const reason = window.prompt(t("beds.rejectPrompt"));
                    if (reason !== null) run(`requests/${r.request_id}/reject`, { reason }, () => t("ok.rejected", { id: r.request_id }));
                  }}>{t("beds.reject")}</Button>
                </div>
              ))}
            </div>
          )}
        </Card>}
      </div>}

      {(isNurse || isDoctor) && <Card title={t("beds.inBedTitle")} role={t("beds.inBedRoles")} note={t("beds.inBedNote")}>
        {active.length === 0 ? <Empty>{t("beds.noneAdmitted")}</Empty> : (
          <div className="space-y-2">
            {active.map((a) => (
              <div key={String(a.admission_id)} className="flex flex-wrap items-center gap-2 rounded-lg border border-line px-3 py-2 text-sm">
                <span className="mr-auto">
                  <span className="text-muted">#{a.admission_id}</span> <strong>{a.patient_name}</strong> ·{" "}
                  {t("beds.inBed", { department: a.department_name, bed: a.bed_code })}
                  <span className="block text-xs text-muted">{t("beds.since", { time: format(a.admitted_at) })}</span>
                  {a.notes && <span className="block text-xs text-muted">{t("beds.doctorNote", { note: a.notes })}</span>}
                </span>
                {isDoctor && <Button kind="plain" disabled={busy} onClick={() => {
                  const note = window.prompt(t("beds.notePrompt"));
                  if (note !== null) run(`admissions/${a.admission_id}/recommend`, { note }, () => t("ok.recommended", { id: a.admission_id }));
                }}>{t("beds.recommend")}</Button>}
                {isNurse && <Button disabled={busy}
                  onClick={() => run(`admissions/${a.admission_id}/discharge`, {}, () => t("ok.discharged", { id: a.admission_id }))}>
                  {t("beds.discharge")}
                </Button>}
              </div>
            ))}
          </div>
        )}
      </Card>}

      <Card title={t("beds.patientsTitle")} note={t("beds.patientsNote")}>
        <Table search rows={patients.map((p) => ({ ...p, sex: tv("sex", p.sex) }))}
          columns={[["patient_id", t("beds.colId")], ["hospital_number", t("beds.colHospitalNo")], ["first_name", t("beds.firstName")],
            ["last_name", t("beds.lastName")], ["age", t("beds.colAge")], ["sex", t("beds.sex")]]} />
      </Card>
    </div>
  );
}
