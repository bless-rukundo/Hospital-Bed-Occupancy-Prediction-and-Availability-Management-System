// Action routes (POST). Every change goes through a PL/SQL package procedure,
// so the role checks, business rules, triggers and audit log in Oracle always apply.
// The acting user is the logged-in user (from the session token, see auth.ts), never a value
// the browser chooses. Oracle then checks that user's role and that the account is active.
import { Router, type Request } from "express";
import { callPlsql, OUT_NUMBER, query } from "./db.js";

export const actions = Router();

const actingUser = (req: Request): number => req.user!.userId;
// The staff record linked to the acting user (needed for admit, discharge and cleaning).
const staffOf = (req: Request): number | null => req.user!.staffId;

// RECEPTIONIST: register a patient
actions.post("/patients", async (req, res) => {
  const b = req.body;
  const out = await callPlsql(
    `BEGIN pkg_bed_management.register_patient(:u, :hosp, :first, :last, TO_DATE(:dob, 'YYYY-MM-DD'),
                                               NVL(:sex, 'UNKNOWN'), :phone, :id); END;`,
    { u: actingUser(req), hosp: b.hospitalNumber, first: b.firstName, last: b.lastName,
      dob: b.dateOfBirth, sex: b.sex, phone: b.phone || null, id: OUT_NUMBER });
  res.json({ message: `Patient ${out.id} registered`, id: out.id });
});

// RECEPTIONIST: ask for a bed
actions.post("/requests", async (req, res) => {
  const b = req.body;
  const out = await callPlsql(
    `BEGIN pkg_bed_management.create_admission_request(:u, :p, :d, NVL(:prio, 'ROUTINE'), :id); END;`,
    { u: actingUser(req), p: b.patientId, d: b.departmentId, prio: b.priority, id: OUT_NUMBER });
  res.json({ message: `Admission request ${out.id} created`, id: out.id });
});

// NURSE: approve a request (admits the patient to an available bed)
actions.post("/requests/:id/approve", async (req, res) => {
  const out = await callPlsql(
    `BEGIN pkg_bed_management.approve_admission_request(:u, :r, NULL, :id); END;`,
    { u: actingUser(req), r: Number(req.params.id), id: OUT_NUMBER });
  res.json({ message: `Request approved: admission ${out.id} created`, id: out.id });
});

// NURSE: reject a request with a reason
actions.post("/requests/:id/reject", async (req, res) => {
  await callPlsql(`BEGIN pkg_bed_management.reject_admission_request(:u, :r, :reason); END;`,
    { u: actingUser(req), r: Number(req.params.id), reason: req.body.reason });
  res.json({ message: `Request ${req.params.id} rejected` });
});

// NURSE: admit a patient directly
actions.post("/admissions", async (req, res) => {
  const out = await callPlsql(
    `BEGIN pkg_bed_management.admit_patient(:u, :p, :d, :s, NULL, :id); END;`,
    { u: actingUser(req), p: req.body.patientId, d: req.body.departmentId, s: staffOf(req), id: OUT_NUMBER });
  res.json({ message: `Patient admitted: admission ${out.id}`, id: out.id });
});

// DOCTOR: recommend discharge
actions.post("/admissions/:id/recommend", async (req, res) => {
  await callPlsql(`BEGIN pkg_bed_management.recommend_discharge(:u, :a, :note); END;`,
    { u: actingUser(req), a: Number(req.params.id), note: req.body.note });
  res.json({ message: `Discharge recommended for admission ${req.params.id}` });
});

// NURSE: discharge (the bed goes to CLEANING)
actions.post("/admissions/:id/discharge", async (req, res) => {
  await callPlsql(`BEGIN pkg_bed_management.discharge_patient(:u, :a, :s); END;`,
    { u: actingUser(req), a: Number(req.params.id), s: staffOf(req) });
  res.json({ message: `Admission ${req.params.id} discharged; the bed is now CLEANING` });
});

// NURSE: confirm a bed is clean (CLEANING -> AVAILABLE)
actions.post("/beds/:id/clean", async (req, res) => {
  await callPlsql(`BEGIN pkg_bed_management.mark_bed_clean(:u, :b, :s); END;`,
    { u: actingUser(req), b: Number(req.params.id), s: staffOf(req) });
  res.json({ message: `Bed ${req.params.id} is AVAILABLE again` });
});

// ADMINISTRATOR: change a department's alert threshold
actions.post("/departments/:id/threshold", async (req, res) => {
  await callPlsql(`BEGIN pkg_bed_management.set_alert_threshold(:u, :d, :t); END;`,
    { u: actingUser(req), d: Number(req.params.id), t: req.body.threshold });
  res.json({ message: `Alert threshold set to ${req.body.threshold}%` });
});

// ADMINISTRATOR: change a room reminder (alert when this many free beds or fewer are left)
actions.post("/rooms/:id/threshold", async (req, res) => {
  await callPlsql(`BEGIN pkg_bed_management.set_room_threshold(:u, :r, :t); END;`,
    { u: actingUser(req), r: Number(req.params.id), t: req.body.threshold });
  res.json({ message: `Room reminder set to ${req.body.threshold} free beds` });
});

// ADMINISTRATOR: activate or deactivate a user
actions.post("/users/:id/active", async (req, res) => {
  const flag = req.body.active ? "Y" : "N";
  await callPlsql(`BEGIN pkg_security.set_user_active(:u, :target, :flag); END;`,
    { u: actingUser(req), target: Number(req.params.id), flag });
  res.json({ message: `User ${req.params.id} is now ${flag === "Y" ? "active" : "inactive"}` });
});

// ADMINISTRATOR: set a user's password (also unlocks a locked account and ends its sessions)
actions.post("/users/:id/password", async (req, res) => {
  await callPlsql(`BEGIN pkg_security.set_password(:u, :target, :password); END;`,
    { u: actingUser(req), target: Number(req.params.id), password: String(req.body.password ?? "") });
  res.json({ message: `Password set for user ${req.params.id}; the account is unlocked` });
});

// ADMINISTRATOR: forecast next month's occupancy of every REM-20 ward (pkg_occupancy_forecast).
// No method chosen = Oracle uses the method with the lowest error in the backtest. Oracle closes
// the alerts of the earlier forecast, and the trigger trg_forecast_capacity_alert raises new ones.
actions.post("/forecast", async (req, res) => {
  const method = ["MOVING_AVG_3", "SEASONAL_TREND"].includes(req.body.method) ? req.body.method : null;
  await callPlsql(`BEGIN pkg_occupancy_forecast.forecast_next_month(:u, :m); END;`,
    { u: actingUser(req), m: method });
  // What was just stored, for the message on the page (read only).
  const [done] = await query(
    `SELECT target_year || '-' || LPAD(target_month, 2, '0') AS month, forecast_method AS method,
            COUNT(*) AS predictions,
            (SELECT COUNT(*) FROM capacity_alerts
              WHERE alert_type = 'FORECAST_CAPACITY' AND alert_status = 'OPEN') AS alerts
       FROM occupancy_forecasts
      WHERE actual_occupancy_pct IS NULL
      GROUP BY target_year, target_month, forecast_method
      ORDER BY target_year DESC, target_month DESC
      FETCH FIRST 1 ROW ONLY`);
  res.json({ message: `Forecast for ${done.month} stored with ${done.method}: ${done.predictions} ward predictions, `
    + `${done.alerts} forecast alert(s) open`, id: Number(done.predictions), ...done });
});
