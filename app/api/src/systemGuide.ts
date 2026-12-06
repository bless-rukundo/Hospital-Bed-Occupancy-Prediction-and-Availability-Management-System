// The facts the chatbot may use to explain HBOPAMS itself ("what is this system?", "what can a nurse do?").
// The model explains ONLY from this text, so it cannot invent features. Keep it true when the project changes.
export const SYSTEM_GUIDE = `
HBOPAMS = Hospital Bed Occupancy Prediction and Availability Management System. A final-year project
prototype (INSY 8311, Database Development with PL/SQL). It helps hospital staff see which beds are
free, manage admissions, and plan capacity using real historical data and predictions.
Oracle Database (21c) is the source of truth: every business rule and permission check is written in PL/SQL.
It is a prototype with demonstration patients, not a live hospital system.

Parts of the system:
1. Bed management (live): 5 departments. ICU, Emergency, General Medicine and Surgery have the number of
   beds given by the Kaggle data (latest week: 22, 26, 65 and 53 = 166 beds); the Kaggle data has no rooms,
   so the beds are grouped into rooms of at most 10. Paediatrics is a small demo ward (1 room, 2 beds).
   Patients are demonstration data.
   A bed goes AVAILABLE -> OCCUPIED -> CLEANING -> AVAILABLE. Receptionists register patients and ask for
   a bed; nurses approve requests, admit and discharge patients and mark beds clean; doctors recommend
   discharges; administrators manage users, activate/deactivate accounts and set alert thresholds.
2. Security: each user has a role. Oracle checks the role and that the account is active before every
   action; an inactive user is refused (ORA-20020). Every action is written to an audit log with a timestamp.
3. Triggers: record every bed status change in a history table; refuse admitting into a bed that is not
   available or a patient whose age does not fit the department (for example an adult in Paediatrics);
   flag months where reported occupancy is over 100%; raise a capacity alert when a department passes its
   occupancy threshold or when a forecast is high; and a room reminder: when a room has only 2 free beds
   left (the administrator can change this number per room) it raises ROOM_ALMOST_FULL, and ROOM_FULL when
   no bed is free. The reminder closes by itself when beds are freed.
4. Historical data: the Chile Ministry of Health REM-20 data, monthly bed-days, discharges and deaths for
   every public hospital ward in Chile from 2014 to 2026 (169,555 rows accepted, 3,202 rejected with a
   reason), and a Kaggle hospital-bed dataset (7,870 rows: patients, weekly service demand, staff).
5. Prediction: next-month occupancy for each ward with two PL/SQL methods (3-month moving average and
   seasonal trend). They were compared on a backtest year with MAE and RMSE; high forecasts raise alerts.
6. Findings dashboard (web app): charts answering five questions: the fullest wards in the last 12 months,
   yearly occupancy by care level, wards most often over capacity, outcomes by ward type, and the forecast.
7. Web app (React + TypeScript + Tailwind, with a Node + Express API): pages "Beds & patients",
   "Findings dashboard", "Administration" and "Ask the system". Oracle's error messages are shown
   unchanged, so users see the real rule that stopped them.
8. This assistant ("Ask the system"): turns a question into one SQL SELECT on approved reporting views
   only, checks it, runs it read-only in Oracle, and answers from the returned rows. It cannot change
   data and cannot see patient names, user accounts or the audit log.
`.trim();
