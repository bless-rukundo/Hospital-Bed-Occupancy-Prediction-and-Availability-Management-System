// Read-only routes (GET). They only SELECT from tables and the approved reporting views.
//
// publicReads: totals only (beds per department/room, findings charts) - no names, no login needed.
// reads:       personal or internal data - login needed, and each route says which roles may read it
//              (data protection: a receptionist does not see the audit log, an administrator does
//              not see patients).
import { Router } from "express";
import { query } from "./db.js";
import { allowRoles } from "./auth.js";

export const publicReads = Router();
export const reads = Router();

reads.get("/users", allowRoles("ADMINISTRATOR"), async (_req, res) => {
  res.json(await query(`
    SELECT u.user_id, u.username, u.active_flag, u.locked_flag, u.failed_login_count,
           u.last_login_at, u.staff_id, s.first_name || ' ' || s.last_name AS full_name,
           (SELECT LISTAGG(r.role_name, ', ') WITHIN GROUP (ORDER BY r.role_name)
              FROM user_roles r WHERE r.user_id = u.user_id) AS roles
      FROM app_users u LEFT JOIN staff s ON s.staff_id = u.staff_id
     ORDER BY u.user_id`));
});

publicReads.get("/departments", async (_req, res) => {
  res.json(await query(`SELECT * FROM v_bed_summary ORDER BY department_name`));
});

// Rooms: total, free, occupied and cleaning beds, the room reminder threshold and state
// (OK, ALMOST_FULL, FULL), and the id of the room's OPEN reminder alert, if any.
publicReads.get("/rooms", async (_req, res) => {
  res.json(await query(`
    SELECT s.*,
           (SELECT MAX(a.alert_id) FROM capacity_alerts a
             WHERE a.room_id = s.room_id AND a.alert_status = 'OPEN'
               AND a.alert_type IN ('ROOM_ALMOST_FULL', 'ROOM_FULL')) AS open_alert_id
      FROM v_room_summary s
     ORDER BY s.department_name, s.room_number`));
});

// Any logged-in user: the bed board (shows the patient in each bed).
reads.get("/beds", async (_req, res) => {
  res.json(await query(`
    SELECT b.bed_id, b.bed_code, b.bed_status, b.last_status_at, r.room_id, r.room_number,
           d.department_id, d.department_name,
           (SELECT p.first_name || ' ' || p.last_name
              FROM admissions a JOIN patients p ON p.patient_id = a.patient_id
             WHERE a.bed_id = b.bed_id AND a.admission_status = 'ADMITTED') AS patient_name
      FROM beds b
      JOIN rooms r ON r.room_id = b.room_id
      JOIN departments d ON d.department_id = r.department_id
     ORDER BY d.department_name, r.room_number, b.bed_code`));
});

reads.get("/patients", allowRoles("RECEPTIONIST", "NURSE", "DOCTOR"), async (_req, res) => {
  res.json(await query(`
    SELECT patient_id, hospital_number, first_name, last_name, date_of_birth, sex, phone_number,
           TRUNC(MONTHS_BETWEEN(SYSDATE, date_of_birth) / 12) AS age
      FROM patients ORDER BY patient_id DESC`));
});

reads.get("/admissions", allowRoles("NURSE", "DOCTOR"), async (_req, res) => {
  res.json(await query(`
    SELECT a.admission_id, a.admission_status, a.admitted_at, a.discharged_at, a.notes,
           p.patient_id, p.first_name || ' ' || p.last_name AS patient_name,
           d.department_name, b.bed_code
      FROM admissions a
      JOIN patients p ON p.patient_id = a.patient_id
      JOIN departments d ON d.department_id = a.department_id
      LEFT JOIN beds b ON b.bed_id = a.bed_id
     ORDER BY a.admission_id DESC
     FETCH FIRST 50 ROWS ONLY`));
});

reads.get("/requests", allowRoles("RECEPTIONIST", "NURSE"), async (_req, res) => {
  res.json(await query(`
    SELECT r.request_id, r.request_status, r.priority_level, r.requested_at, r.review_note,
           p.first_name || ' ' || p.last_name AS patient_name, d.department_name
      FROM admission_requests r
      JOIN patients p ON p.patient_id = r.patient_id
      JOIN departments d ON d.department_id = r.department_id
     ORDER BY r.request_id DESC
     FETCH FIRST 50 ROWS ONLY`));
});

reads.get("/alerts", allowRoles("ADMINISTRATOR"), async (_req, res) => {
  res.json(await query(`
    SELECT a.alert_id, a.alert_type, a.alert_status, a.occupancy_pct, a.alert_message,
           a.created_at, a.resolved_at, d.department_name, r.room_number
      FROM capacity_alerts a JOIN departments d ON d.department_id = a.department_id
      LEFT JOIN rooms r ON r.room_id = a.room_id
     ORDER BY a.alert_id DESC
     FETCH FIRST 50 ROWS ONLY`));
});

reads.get("/audit", allowRoles("ADMINISTRATOR"), async (_req, res) => {
  res.json(await query(`
    SELECT a.audit_id, a.action_at, a.action_name, a.entity_name, a.entity_id, a.details, u.username
      FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
     ORDER BY a.audit_id DESC
     FETCH FIRST 100 ROWS ONLY`));
});

// Findings dashboard: one approved view (or a summary of it) per chart.
const findings: Record<string, string> = {
  // Q1: the 10 wards with the highest occupancy over the last 12 months
  q1: `SELECT * FROM v_q1_top_occupancy_12m WHERE occupancy_rank <= 10 ORDER BY occupancy_rank`,
  // Q2: occupancy per year and care level
  q2: `SELECT * FROM v_q2_yearly_occupancy ORDER BY stat_year, care_level`,
  // Q3: the 10 wards most often over 100 % occupancy
  q3: `SELECT * FROM v_q3_over_capacity ORDER BY pct_months_over_100 DESC, max_occupancy_pct DESC
       FETCH FIRST 10 ROWS ONLY`,
  // Q4: mortality and length of stay per ward type, latest year
  q4: `SELECT * FROM v_q4_ward_type_outcomes
        WHERE stat_year = (SELECT MAX(stat_year) FROM v_q4_ward_type_outcomes)
        ORDER BY mortality_pct DESC`,
  // Q5: wards predicted to be highly occupied next month
  q5: `SELECT * FROM v_q5_occupancy_forecast WHERE predicted_high_occupancy = 'Y'
        ORDER BY predicted_occupancy_pct DESC FETCH FIRST 15 ROWS ONLY`,
  // National occupancy trend per month and care level
  national: `SELECT stat_year, stat_month, care_level, occupancy_pct
               FROM v_national_monthly_occupancy ORDER BY period_start, care_level`,
  // The two forecast methods compared (MAE / RMSE)
  methods: `SELECT * FROM v_forecast_method_comparison ORDER BY mae_pct_points`,
  // Kaggle: demand and refusals per service
  kaggle: `SELECT * FROM v_kaggle_service_demand ORDER BY refusal_pct DESC`,
};

publicReads.get("/findings/:name", async (req, res) => {
  const sql = findings[req.params.name];
  if (!sql) {
    res.status(404).json({ error: `Unknown finding "${req.params.name}"` });
    return;
  }
  res.json(await query(sql));
});
