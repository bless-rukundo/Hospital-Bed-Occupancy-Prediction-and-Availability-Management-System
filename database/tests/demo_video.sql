-- ============================================================================================
-- DEMO VIDEO: the SQL Developer part, one block per step of the lecturer's demo.
-- How: open this file in SQL Developer (connection HBOPAMS), SELECT the lines of one step
--      and press F5 (Run Script). Read the "Script Output" tab.
-- Users in this database: 1 = data.admin (ADMINISTRATOR), 2 = aline.nurse (NURSE, staff 2),
--                         9 = grace.recep (RECEPTIONIST), 10 = eric.doctor (DOCTOR)
-- Departments: 1 = General Medicine, 2 = Surgery, 3 = Paediatrics, 21 = ICU, 22 = Emergency
-- Steps 6-9 and 14 end with ROLLBACK: nothing they do is kept, so they can be run again.
-- Steps 5 and 11 are real actions (data load, forecast) and are kept; running again is safe.
-- ============================================================================================


-- ===== STEP 4: the tables and constraints exist =============================================
SELECT t.table_name,
       COUNT(CASE WHEN c.constraint_type = 'P' THEN 1 END) AS pk,
       COUNT(CASE WHEN c.constraint_type = 'R' THEN 1 END) AS fk,
       COUNT(CASE WHEN c.constraint_type = 'U' THEN 1 END) AS uq,
       COUNT(CASE WHEN c.constraint_type = 'C' AND c.constraint_name NOT LIKE 'SYS%' THEN 1 END) AS chk,
       t.num_rows
  FROM user_tables t
  LEFT JOIN user_constraints c ON c.table_name = t.table_name
 WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'          -- external tables (read the files) have no keys
 GROUP BY t.table_name, t.num_rows
 ORDER BY t.table_name;

-- Totals, and the proof that no table is missing a primary key (must return 0)
SELECT constraint_type, COUNT(*) FROM user_constraints
 WHERE constraint_type IN ('P', 'R', 'U') GROUP BY constraint_type;
SELECT COUNT(*) AS tables_without_pk FROM user_tables t
 WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'
   AND NOT EXISTS (SELECT 1 FROM user_constraints c WHERE c.table_name = t.table_name AND c.constraint_type = 'P');


-- ===== STEP 5: load the real data and show the load report (about 1 minute) ================
SET SERVEROUTPUT ON
-- The external table reads the CSV file directly (raw, nothing cleaned yet):
SELECT COUNT(*) AS rows_in_the_csv_file FROM stg_rem20_ext;

VARIABLE run NUMBER
EXEC pkg_rem20_load.sync_incremental(1, :run);
EXEC pkg_rem20_load.print_load_report(1, :run);

-- Bad rows are never deleted: each one is kept with the reason it was rejected.
SELECT rejection_reason, COUNT(*) AS rows_rejected
  FROM rejected_data_rows WHERE load_run_id = :run
 GROUP BY rejection_reason ORDER BY 2 DESC;


-- ===== STEP 6: break business rules on purpose, then do it correctly =======================
SET SERVEROUTPUT ON
VARIABLE p NUMBER
VARIABLE a NUMBER
-- Rule: a birth date cannot be in the future
EXEC pkg_bed_management.register_patient(9, 'VID-001', 'Jean', 'Demo', DATE '2030-01-01', 'MALE', NULL, :p);
-- Correct: the receptionist registers the patient
EXEC pkg_bed_management.register_patient(9, 'VID-001', 'Jean', 'Demo', DATE '1990-05-10', 'MALE', NULL, :p);
-- Rule: the hospital number must be unique
EXEC pkg_bed_management.register_patient(9, 'VID-001', 'Paul', 'Other', DATE '1988-02-01', 'MALE', NULL, :p);
-- Correct: the nurse admits him to General Medicine (Oracle picks a free bed)
EXEC pkg_bed_management.admit_patient(2, :p, 1, 2, NULL, :a);
-- Rule: one patient cannot hold two beds
EXEC pkg_bed_management.admit_patient(2, :p, 2, 2, NULL, :a);
-- Rule: a bed that is not being cleaned cannot be "confirmed clean" (bed 4 is AVAILABLE)
EXEC pkg_bed_management.mark_bed_clean(2, 4, 2);
-- Rule: an alert threshold must be between 1 and 100
EXEC pkg_bed_management.set_alert_threshold(1, 1, 150);
ROLLBACK;


-- ===== STEP 7: wrong role and inactive account are stopped =================================
SET SERVEROUTPUT ON
VARIABLE p NUMBER
VARIABLE a NUMBER
EXEC pkg_bed_management.register_patient(9, 'VID-002', 'Marie', 'Demo', DATE '1985-03-02', 'FEMALE', NULL, :p);
-- Wrong role: the RECEPTIONIST (9) tries to admit (a NURSE job)
EXEC pkg_bed_management.admit_patient(9, :p, 1, 11, NULL, :a);
-- Wrong role: the NURSE (2) tries to change a threshold (an ADMINISTRATOR job)
EXEC pkg_bed_management.set_alert_threshold(2, 1, 70);
-- The ADMINISTRATOR deactivates the nurse ...
EXEC pkg_security.set_user_active(1, 2, 'N');
-- ... and now the inactive nurse cannot do anything
EXEC pkg_bed_management.admit_patient(2, :p, 1, 2, NULL, :a);
-- Reactivated, she can admit again
EXEC pkg_security.set_user_active(1, 2, 'Y');
EXEC pkg_bed_management.admit_patient(2, :p, 1, 2, NULL, :a);
PRINT a
ROLLBACK;


-- ===== STEP 8: the 6 triggers fire by themselves ==========================================
SET SERVEROUTPUT ON
SELECT trigger_name, table_name, triggering_event FROM user_triggers ORDER BY 1;

VARIABLE p NUMBER
VARIABLE p2 NUMBER
VARIABLE a NUMBER
EXEC pkg_bed_management.register_patient(9, 'VID-003', 'Eric', 'Demo', DATE '1986-07-21', 'MALE', NULL, :p);
EXEC pkg_bed_management.register_patient(9, 'VID-004', 'Aline', 'Demo', DATE '1984-01-15', 'FEMALE', NULL, :p2);

-- TRIGGER 1 trg_bed_status_history. Event: a bed changes status (the nurse admits).
EXEC pkg_bed_management.admit_patient(2, :p, 1, 2, NULL, :a);
SELECT h.bed_status_history_id, b.bed_code, h.old_status, h.new_status, h.changed_by_staff_id, h.changed_at
  FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
 ORDER BY h.bed_status_history_id DESC FETCH FIRST 1 ROW ONLY;

-- TRIGGER 2 trg_validate_admission_bed. Event: an admission is inserted.
-- a) directly into a bed that is already OCCUPIED (even without the package) -> blocked
INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
SELECT :p2, 1, bed_id, 2, 'ADMITTED' FROM beds WHERE bed_status = 'OCCUPIED' AND ROWNUM = 1;
-- b) with a bed of ANOTHER department (an ICU bed for General Medicine) -> blocked
INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
SELECT :p2, 1, MIN(b.bed_id), 2, 'ADMITTED' FROM beds b JOIN rooms r ON r.room_id = b.room_id
 WHERE r.department_id = 21 AND b.bed_status = 'AVAILABLE';
-- c) an adult (40 years) into Paediatrics (ages 0-14) -> blocked
EXEC pkg_bed_management.admit_patient(2, :p2, 3, 2, NULL, :a);

-- TRIGGER 3 trg_high_occupancy_alert. Event: occupancy reaches the department's threshold.
-- The administrator sets Surgery's alert at 1%, then one admission crosses it:
EXEC pkg_bed_management.set_alert_threshold(1, 2, 1);
EXEC pkg_bed_management.admit_patient(2, :p2, 2, 2, NULL, :a);
SELECT alert_type, alert_status, alert_message FROM capacity_alerts
 WHERE department_id = 2 AND alert_type = 'HIGH_OCCUPANCY' AND alert_status = 'OPEN';

-- TRIGGER 4 trg_bed_stats_quality. Event: a REM-20 month's numbers change.
SELECT stat_id, occupied_bed_days, available_bed_days, occupancy_pct, quality_flag FROM bed_monthly_stats WHERE stat_id = 1;
UPDATE bed_monthly_stats SET occupied_bed_days = ROUND(available_bed_days * 1.2) WHERE stat_id = 1;
SELECT stat_id, occupied_bed_days, available_bed_days, occupancy_pct, quality_flag FROM bed_monthly_stats WHERE stat_id = 1;

-- TRIGGER 5 trg_forecast_capacity_alert. Event: a forecast reaches the threshold.
INSERT INTO occupancy_forecasts (hospital_code, area_code, target_year, target_month, forecast_method, predicted_occupancy_pct, created_by_user_id)
SELECT hospital_code, area_code, 2099, 1, 'SEASONAL_TREND', 95, 1 FROM departments WHERE department_id = 3;
SELECT alert_type, alert_status, alert_message FROM capacity_alerts
 WHERE department_id = 3 AND alert_type = 'FORECAST_CAPACITY' AND alert_status = 'OPEN';

-- TRIGGER 6 trg_room_capacity_alert. Event: a room gets close to full.
-- The administrator sets room GM-01's reminder to 9 free beds; it has fewer free beds, so the alert comes at once.
VARIABLE room NUMBER
EXEC SELECT room_id INTO :room FROM rooms WHERE room_number = 'GM-01';
EXEC pkg_bed_management.set_room_threshold(1, :room, 9);
SELECT alert_type, alert_status, alert_message FROM capacity_alerts
 WHERE room_id = :room AND alert_status = 'OPEN';
ROLLBACK;


-- ===== STEP 9: the history - who did what, and when =======================================
SELECT a.audit_id, TO_CHAR(a.action_at, 'YYYY-MM-DD HH24:MI:SS') AS action_at, u.username,
       a.action_name, a.entity_name, a.entity_id, a.details
  FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
 ORDER BY a.audit_id DESC FETCH FIRST 15 ROWS ONLY;
-- Every bed status change, with the staff member:
SELECT h.changed_at, b.bed_code, h.old_status, h.new_status, s.first_name || ' ' || s.last_name AS changed_by
  FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
  LEFT JOIN staff s ON s.staff_id = h.changed_by_staff_id
 ORDER BY h.bed_status_history_id DESC FETCH FIRST 10 ROWS ONLY;


-- ===== STEP 11: the prediction, and how the system uses it ================================
SET SERVEROUTPUT ON
-- Two methods compared on the same 2025 months (MAE = average error in % points)
EXEC pkg_occupancy_forecast.print_method_comparison(1, 2025);
-- Only the administrator may forecast
EXEC pkg_occupancy_forecast.forecast_next_month(2);
-- The administrator forecasts next month with the best method; the trigger raises the alerts
EXEC pkg_occupancy_forecast.forecast_next_month(1);
SELECT d.department_name, ca.alert_status, ca.alert_message
  FROM capacity_alerts ca JOIN departments d ON d.department_id = ca.department_id
 WHERE ca.alert_type = 'FORECAST_CAPACITY' AND ca.alert_status = 'OPEN';
-- The wards predicted to be fullest next month (the view behind dashboard question 5)
SELECT hospital_name, ward_type, predicted_occupancy_pct, predicted_high_occupancy
  FROM v_q5_occupancy_forecast ORDER BY predicted_occupancy_pct DESC FETCH FIRST 10 ROWS ONLY;


-- ===== STEP 14 (live change practice): lock an account after N wrong passwords ============
-- 1. Open security/pkg_security.sql, change  c_max_failed_logins CONSTANT PLS_INTEGER := 5;  to 3
-- 2. Select the whole file, F5 (recompiles the package)
-- 3. Run this block: the account is now locked after the 3rd wrong password
SET SERVEROUTPUT ON
DECLARE
    v_user  NUMBER;
    v_error VARCHAR2(400);
BEGIN
    FOR i IN 1 .. 6 LOOP
        pkg_security.login('eric.doctor', 'wrong-password', RPAD('demo-token-', 60, 'x') || i, v_user, v_error);
        DBMS_OUTPUT.PUT_LINE('Wrong password ' || i || ': ' || v_error);
    END LOOP;
END;
/
ROLLBACK;
-- 4. Put 5 back and F5 again after the demo.
