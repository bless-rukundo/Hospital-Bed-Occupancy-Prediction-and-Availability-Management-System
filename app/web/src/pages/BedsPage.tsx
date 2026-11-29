// Daily work: the bed board, patients, admission requests and admissions.
// Every button calls one PL/SQL procedure through the API; Oracle decides if it is allowed.
import type { FormEvent } from "react";
import { Button, Card, Field, ResultBox, Table, format, inputStyle, useAction, useData } from "../ui";

// Bed status colours always come with the status written as text (never colour alone).
const statusStyle: Record<string, string> = {
  AVAILABLE: "border-l-[#0aac23]",
  OCCUPIED: "border-l-[#257de0]",
  CLEANING: "border-l-[#fbb315]",
  MAINTENANCE: "border-l-[#9c9c9c]",
};

// Reads a submitted form as { fieldName: value }.
function formValues(event: FormEvent<HTMLFormElement>) {
  event.preventDefault();
  const form = event.currentTarget;
  const values = Object.fromEntries(new FormData(form)) as Record<string, string>;
  form.reset();
  return values;
}

export default function BedsPage() {
  const { data, reload } = useData(["departments", "beds", "patients", "requests", "admissions"]);
  const { result, run } = useAction(reload);
  const departments = data.departments ?? [];
  const beds = data.beds ?? [];
  const patients = data.patients ?? [];
  const pending = (data.requests ?? []).filter((r) => r.request_status === "PENDING");
  const active = (data.admissions ?? []).filter((a) => a.admission_status === "ADMITTED");

  const patientOptions = patients.map((p) => (
    <option key={String(p.patient_id)} value={String(p.patient_id)}>
      {p.first_name} {p.last_name} ({p.hospital_number}, age {p.age})
    </option>
  ));
  const departmentOptions = departments.map((d) => (
    <option key={String(d.department_id)} value={String(d.department_id)}>{d.department_name}</option>
  ));

  return (
    <div className="space-y-4">
      <ResultBox result={result} />

      <Card title="Bed board" note="Live status of every bed. A bed in CLEANING must be confirmed clean by a nurse before it can be used again.">
        <div className="grid gap-4 md:grid-cols-3">
          {departments.map((d) => (
            <div key={String(d.department_id)}>
              <div className="mb-2 flex items-baseline justify-between">
                <h3 className="font-semibold">{d.department_name}</h3>
                <span className="text-sm tabular-nums text-[#666666]">
                  {d.occupied_beds}/{d.total_beds} occupied · {d.occupancy_pct}% (alert at {d.alert_threshold_pct}%)
                </span>
              </div>
              <div className="space-y-2">
                {beds.filter((b) => b.department_id === d.department_id).map((b) => (
                  <div key={String(b.bed_id)}
                    className={`flex items-center justify-between rounded-md border border-black/10 border-l-4 bg-white px-3 py-2 ${statusStyle[String(b.bed_status)] ?? ""}`}>
                    <div>
                      <div className="text-sm font-medium">{b.bed_code} <span className="font-normal text-[#666666]">· {b.bed_status}</span></div>
                      {b.patient_name && <div className="text-xs text-[#666666]">{b.patient_name}</div>}
                    </div>
                    {b.bed_status === "CLEANING" && (
                      <Button kind="plain" onClick={() => run(`beds/${b.bed_id}/clean`)}>Mark clean</Button>
                    )}
                  </div>
                ))}
              </div>
            </div>
          ))}
        </div>
      </Card>

      <div className="grid gap-4 md:grid-cols-3">
        <Card title="1. Register a patient" note="Receptionist">
          <form className="space-y-2" onSubmit={(e) => {
            const v = formValues(e);
            run("patients", { hospitalNumber: v.hospitalNumber, firstName: v.firstName, lastName: v.lastName,
                              dateOfBirth: v.dateOfBirth, sex: v.sex });
          }}>
            <Field label="Hospital number"><input name="hospitalNumber" className={inputStyle} /></Field>
            <Field label="First name"><input name="firstName" className={inputStyle} /></Field>
            <Field label="Last name"><input name="lastName" className={inputStyle} /></Field>
            <Field label="Date of birth"><input name="dateOfBirth" type="date" className={inputStyle} /></Field>
            <Field label="Sex">
              <select name="sex" className={inputStyle} defaultValue="UNKNOWN">
                <option>FEMALE</option><option>MALE</option><option>OTHER</option><option>UNKNOWN</option>
              </select>
            </Field>
            <Button type="submit">Register</Button>
          </form>
        </Card>

        <Card title="2. Ask for a bed" note="Receptionist: the request waits for a nurse">
          <form className="space-y-2" onSubmit={(e) => {
            const v = formValues(e);
            run("requests", { patientId: Number(v.patientId), departmentId: Number(v.departmentId), priority: v.priority });
          }}>
            <Field label="Patient"><select name="patientId" className={inputStyle}>{patientOptions}</select></Field>
            <Field label="Department"><select name="departmentId" className={inputStyle}>{departmentOptions}</select></Field>
            <Field label="Priority">
              <select name="priority" className={inputStyle}>
                <option>ROUTINE</option><option>URGENT</option><option>EMERGENCY</option>
              </select>
            </Field>
            <Button type="submit">Send request</Button>
          </form>
        </Card>

        <Card title="3. Admit directly" note="Nurse: Oracle picks a free bed and checks the patient's age">
          <form className="space-y-2" onSubmit={(e) => {
            const v = formValues(e);
            run("admissions", { patientId: Number(v.patientId), departmentId: Number(v.departmentId) });
          }}>
            <Field label="Patient"><select name="patientId" className={inputStyle}>{patientOptions}</select></Field>
            <Field label="Department"><select name="departmentId" className={inputStyle}>{departmentOptions}</select></Field>
            <Button type="submit">Admit</Button>
          </form>
        </Card>
      </div>

      <Card title="Waiting requests" note="Nurse: approve (admits the patient to a free bed) or reject with a reason">
        {pending.length === 0 ? <p className="text-sm text-[#666666]">No waiting requests.</p> : (
          <div className="space-y-2">
            {pending.map((r) => (
              <div key={String(r.request_id)} className="flex flex-wrap items-center gap-2 border-b border-black/5 pb-2 text-sm">
                <span className="mr-auto">
                  #{r.request_id} · <strong>{r.patient_name}</strong> → {r.department_name} · {r.priority_level} · {format(r.requested_at)}
                </span>
                <Button onClick={() => run(`requests/${r.request_id}/approve`)}>Approve</Button>
                <Button kind="plain" onClick={() => {
                  const reason = window.prompt("Why is this request rejected?");
                  if (reason !== null) run(`requests/${r.request_id}/reject`, { reason });
                }}>Reject</Button>
              </div>
            ))}
          </div>
        )}
      </Card>

      <Card title="Patients in a bed now" note="Doctor: recommend discharge. Nurse: discharge (the bed goes to CLEANING).">
        {active.length === 0 ? <p className="text-sm text-[#666666]">No patient is admitted.</p> : (
          <div className="space-y-2">
            {active.map((a) => (
              <div key={String(a.admission_id)} className="flex flex-wrap items-center gap-2 border-b border-black/5 pb-2 text-sm">
                <span className="mr-auto">
                  #{a.admission_id} · <strong>{a.patient_name}</strong> · {a.department_name} bed {a.bed_code} · since {format(a.admitted_at)}
                  {a.notes && <span className="block text-xs text-[#666666]">Notes: {a.notes}</span>}
                </span>
                <Button kind="plain" onClick={() => {
                  const note = window.prompt("Doctor's note for the discharge:");
                  if (note !== null) run(`admissions/${a.admission_id}/recommend`, { note });
                }}>Recommend discharge</Button>
                <Button onClick={() => run(`admissions/${a.admission_id}/discharge`)}>Discharge</Button>
              </div>
            ))}
          </div>
        )}
      </Card>

      <Card title="Patients">
        <Table rows={patients} columns={[["patient_id", "ID"], ["hospital_number", "Hospital no."], ["first_name", "First name"],
          ["last_name", "Last name"], ["age", "Age"], ["sex", "Sex"]]} />
      </Card>
    </div>
  );
}
