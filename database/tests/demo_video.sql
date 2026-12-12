-- ============================================================================================
-- DEMO VIDEO worksheet (whole video 3-5 minutes). One block per step of the lecturer's demo.
-- SQL Developer, connection HBOPAMS: select the lines of ONE step, press F5, read Script Output.
-- Every step 4-9 prints its result with DBMS_OUTPUT, so read it in the Script Output tab.
-- Users: 1 = data.admin (ADMINISTRATOR), 2 = aline.nurse (NURSE, staff 2),
--        9 = grace.recep (RECEPTIONIST, staff 11), 10 = eric.doctor (DOCTOR)
-- Departments: 1 = General Medicine, 2 = Surgery, 3 = Paediatrics, 21 = ICU, 22 = Emergency
-- Steps 6, 7, 8 and 14 end with ROLLBACK (nothing kept), also when something fails. Step 11 stores the real forecast.
-- ============================================================================================

-- ===== STEP 4: the tables and their keys ===================================================
SET SERVEROUTPUT ON SIZE UNLIMITED
DECLARE
    v_tables NUMBER := 0; v_pk NUMBER := 0; v_fk NUMBER := 0; v_uq NUMBER := 0; v_chk NUMBER := 0;
    v_no_pk  NUMBER := 0; v_all_chk NUMBER;
BEGIN
    DBMS_OUTPUT.PUT_LINE('STEP 4 - every table of the HBOPAMS schema and its keys');
    DBMS_OUTPUT.PUT_LINE(RPAD('TABLE', 30) || LPAD('PK', 4) || LPAD('FK', 4) || LPAD('UNIQUE', 8) || LPAD('CHECK', 7));
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 53, '-'));
    FOR t IN (SELECT t.table_name,
                     COUNT(CASE WHEN c.constraint_type = 'P' THEN 1 END) AS pk,
                     COUNT(CASE WHEN c.constraint_type = 'R' THEN 1 END) AS fk,
                     COUNT(CASE WHEN c.constraint_type = 'U' THEN 1 END) AS uq,
                     COUNT(CASE WHEN c.constraint_type = 'C' AND c.constraint_name NOT LIKE 'SYS%' THEN 1 END) AS chk
                FROM user_tables t LEFT JOIN user_constraints c ON c.table_name = t.table_name
               WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'
               GROUP BY t.table_name ORDER BY t.table_name)
    LOOP
        DBMS_OUTPUT.PUT_LINE(RPAD(t.table_name, 30) || LPAD(t.pk, 4) || LPAD(t.fk, 4) || LPAD(t.uq, 8) || LPAD(t.chk, 7));
        v_tables := v_tables + 1; v_pk := v_pk + t.pk; v_fk := v_fk + t.fk; v_uq := v_uq + t.uq; v_chk := v_chk + t.chk;
        IF t.pk = 0 THEN v_no_pk := v_no_pk + 1; END IF;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 53, '-'));
    SELECT COUNT(*) INTO v_all_chk FROM user_constraints c JOIN user_tables t ON t.table_name = c.table_name
     WHERE c.constraint_type = 'C' AND t.table_name NOT LIKE '%\_EXT' ESCAPE '\';
    DBMS_OUTPUT.PUT_LINE('RESULT: ' || v_tables || ' tables, ' || v_pk || ' primary keys, ' || v_fk || ' foreign keys, '
                         || v_uq || ' unique keys.');
    DBMS_OUTPUT.PUT_LINE('RESULT: ' || v_all_chk || ' check constraints = ' || v_chk || ' business rules + '
                         || (v_all_chk - v_chk) || ' NOT NULL columns.');
    DBMS_OUTPUT.PUT_LINE('RESULT: tables without a primary key = ' || v_no_pk
                         || CASE WHEN v_no_pk = 0 THEN ' (every table has one).' END);
END;
/


-- ===== STEP 5: the real data and the load report ===========================================
SET SERVEROUTPUT ON SIZE UNLIMITED
DECLARE
    v_rows NUMBER; v_kept NUMBER; v_run NUMBER;
BEGIN
    DBMS_OUTPUT.PUT_LINE('STEP 5 - the real REM-20 file is read by Oracle and cleaned by PL/SQL');
    SELECT COUNT(*) INTO v_rows FROM stg_rem20_ext;
    SELECT COUNT(*) INTO v_kept FROM bed_monthly_stats;
    DBMS_OUTPUT.PUT_LINE('Rows in the CSV file (read through the external table STG_REM20_EXT): ' || TO_CHAR(v_rows, 'FM999,999'));
    DBMS_OUTPUT.PUT_LINE('Clean monthly rows kept in BED_MONTHLY_STATS                       : ' || TO_CHAR(v_kept, 'FM999,999'));
    DBMS_OUTPUT.PUT_LINE('');
    pkg_rem20_load.print_load_report(1);
    DBMS_OUTPUT.PUT_LINE('');
    SELECT MAX(load_run_id) INTO v_run FROM data_load_runs WHERE load_status = 'COMPLETED';
    DBMS_OUTPUT.PUT_LINE('Three rows the load REJECTED (kept in REJECTED_DATA_ROWS with the reason):');
    FOR r IN (SELECT rejection_reason, DBMS_LOB.SUBSTR(raw_record, 80, 1) AS raw_row
                FROM rejected_data_rows
               WHERE load_run_id = v_run AND rejection_reason NOT LIKE 'Ward not%'
               FETCH FIRST 3 ROWS ONLY)
    LOOP
        DBMS_OUTPUT.PUT_LINE('- Reason: ' || r.rejection_reason);
        DBMS_OUTPUT.PUT_LINE('  Row   : ' || r.raw_row);
    END LOOP;
END;
/


-- ===== STEP 6: break business rules (each one stops with its own message) ==================
SET SERVEROUTPUT ON SIZE UNLIMITED
DECLARE
    v_hn VARCHAR2(30) := 'VID-' || TO_CHAR(SYSTIMESTAMP, 'DDHH24MISS');   -- a new number every run
    p NUMBER; a NUMBER;
    PROCEDURE show (p_what VARCHAR2, p_result VARCHAR2) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 36) || ' -> ' || REGEXP_SUBSTR(p_result, '^[^' || CHR(10) || ']+'));
    END;
BEGIN
    DBMS_OUTPUT.PUT_LINE('STEP 6 - wrong data is refused by the PL/SQL rules (everything is undone at the end)');
    BEGIN pkg_bed_management.register_patient(9, v_hn, 'Jean', 'Demo', DATE '2030-01-01', 'MALE', NULL, p);
    EXCEPTION WHEN OTHERS THEN show('1. Birth date in the future', 'BLOCKED  ' || SQLERRM); END;

    pkg_bed_management.register_patient(9, v_hn, 'Jean', 'Demo', DATE '1990-05-10', 'MALE', NULL, p);
    show('2. Correct registration', 'ACCEPTED patient ' || p || ', hospital number ' || v_hn);

    BEGIN pkg_bed_management.register_patient(9, v_hn, 'Paul', 'Other', DATE '1988-02-01', 'MALE', NULL, p);
    EXCEPTION WHEN OTHERS THEN show('3. Same hospital number again', 'BLOCKED  ' || SQLERRM); END;

    pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    show('4. Correct admission by the nurse', 'ACCEPTED admission ' || a);

    BEGIN pkg_bed_management.admit_patient(2, p, 2, 2, NULL, a);
    EXCEPTION WHEN OTHERS THEN show('5. A second bed for the same patient', 'BLOCKED  ' || SQLERRM); END;

    BEGIN pkg_bed_management.set_alert_threshold(1, 1, 150);
    EXCEPTION WHEN OTHERS THEN show('6. Alert threshold of 150%', 'BLOCKED  ' || SQLERRM); END;
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('ROLLBACK: the test patient and admission are removed again.');
EXCEPTION WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('Stopped: ' || SQLERRM || ' - everything was undone.');
END;
/


-- ===== STEP 7: wrong role and inactive account are stopped =================================
SET SERVEROUTPUT ON SIZE UNLIMITED
DECLARE
    v_hn VARCHAR2(30) := 'VID-' || TO_CHAR(SYSTIMESTAMP, 'DDHH24MISS');
    p NUMBER; a NUMBER;
    PROCEDURE show (p_what VARCHAR2, p_result VARCHAR2) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 40) || ' -> ' || REGEXP_SUBSTR(p_result, '^[^' || CHR(10) || ']+'));
    END;
BEGIN
    DBMS_OUTPUT.PUT_LINE('STEP 7 - pkg_security checks the role and the account on every action');
    pkg_bed_management.register_patient(9, v_hn, 'Marie', 'Demo', DATE '1985-03-02', 'FEMALE', NULL, p);
    show('1. Receptionist registers a patient', 'ACCEPTED patient ' || p);

    BEGIN pkg_bed_management.admit_patient(9, p, 1, 11, NULL, a);
    EXCEPTION WHEN OTHERS THEN show('2. Receptionist tries to admit', 'BLOCKED  ' || SQLERRM); END;

    BEGIN pkg_bed_management.set_alert_threshold(2, 1, 70);
    EXCEPTION WHEN OTHERS THEN show('3. Nurse tries to change a threshold', 'BLOCKED  ' || SQLERRM); END;

    pkg_security.set_user_active(1, 2, 'N');
    show('4. Administrator deactivates the nurse', 'ACCEPTED account aline.nurse is inactive');
    BEGIN pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    EXCEPTION WHEN OTHERS THEN show('5. Inactive nurse tries to admit', 'BLOCKED  ' || SQLERRM); END;

    pkg_security.set_user_active(1, 2, 'Y');
    pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    show('6. Nurse reactivated, admits again', 'ACCEPTED admission ' || a);
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('ROLLBACK: the nurse is active and the test patient is removed again.');
EXCEPTION WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('Stopped: ' || SQLERRM || ' - everything was undone.');
END;
/


-- ===== STEP 8: the 6 triggers fire by themselves ===========================================
-- Each part shows the data BEFORE, does one normal action, and shows what the trigger added.
SET SERVEROUTPUT ON SIZE UNLIMITED
DECLARE
    v_hn     VARCHAR2(30) := 'VID-' || TO_CHAR(SYSTIMESTAMP, 'DDHH24MISS');
    p NUMBER; p2 NUMBER; a NUMBER; v_bed NUMBER; v_room NUMBER; v_room_no VARCHAR2(20);
    v_before NUMBER; v_after NUMBER; v_alert NUMBER; v_free NUMBER; v_occ NUMBER; v_total NUMBER;
    v_text   VARCHAR2(600);
    PROCEDURE say (p_text VARCHAR2) IS BEGIN DBMS_OUTPUT.PUT_LINE(p_text); END;
    PROCEDURE head (p_text VARCHAR2) IS BEGIN DBMS_OUTPUT.PUT_LINE(CHR(10) || p_text); END;
    FUNCTION first_line (p_text VARCHAR2) RETURN VARCHAR2 IS
    BEGIN RETURN REGEXP_SUBSTR(p_text, '^[^' || CHR(10) || ']+'); END;
BEGIN
    say('STEP 8 - the 6 triggers work by themselves (everything is undone at the end)');
    pkg_bed_management.register_patient(9, v_hn || 'A', 'Eric',  'Demo', DATE '1986-07-21', 'MALE',   NULL, p);
    pkg_bed_management.register_patient(9, v_hn || 'B', 'Aline', 'Demo', DATE '1984-01-15', 'FEMALE', NULL, p2);

    -- 1. trg_bed_status_history (AFTER UPDATE OF bed_status ON beds, FOR EACH ROW)
    head('TRIGGER 1  trg_bed_status_history - writes the history of every bed status change');
    SELECT COUNT(*) INTO v_before FROM bed_status_history;
    pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    SELECT COUNT(*) INTO v_after FROM bed_status_history;
    SELECT 'bed ' || b.bed_code || ': ' || h.old_status || ' -> ' || h.new_status
           || ', changed by ' || s.first_name || ' ' || s.last_name || ' (staff ' || h.changed_by_staff_id || ')'
      INTO v_text
      FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
      LEFT JOIN staff s ON s.staff_id = h.changed_by_staff_id
     ORDER BY h.bed_status_history_id DESC FETCH FIRST 1 ROW ONLY;
    say('  Action : the nurse admits a patient (the procedure only updates the bed)');
    say('  Result : history rows ' || v_before || ' -> ' || v_after || '. Trigger wrote: ' || v_text);

    -- 2. trg_validate_admission_bed (BEFORE INSERT OR UPDATE ON admissions, FOR EACH ROW)
    head('TRIGGER 2  trg_validate_admission_bed - blocks an unsafe bed, even in a hand-written INSERT');
    BEGIN
        SELECT MIN(bed_id) INTO v_bed FROM beds WHERE bed_status = 'OCCUPIED';
        INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
        VALUES (p2, 1, v_bed, 2, 'ADMITTED');
        say('  Bed already occupied      -> NOT blocked (unexpected)');
    EXCEPTION WHEN OTHERS THEN say('  Bed already occupied      -> BLOCKED ' || first_line(SQLERRM)); END;
    BEGIN
        SELECT MIN(b.bed_id) INTO v_bed FROM beds b JOIN rooms r ON r.room_id = b.room_id
         WHERE r.department_id = 21 AND b.bed_status = 'AVAILABLE';
        INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
        VALUES (p2, 1, v_bed, 2, 'ADMITTED');
        say('  ICU bed, General Medicine -> NOT blocked (unexpected)');
    EXCEPTION WHEN OTHERS THEN say('  ICU bed, General Medicine -> BLOCKED ' || first_line(SQLERRM)); END;
    BEGIN
        pkg_bed_management.admit_patient(2, p2, 3, 2, NULL, a);
        say('  Adult into Paediatrics    -> NOT blocked (unexpected)');
    EXCEPTION WHEN OTHERS THEN say('  Adult into Paediatrics    -> BLOCKED ' || first_line(SQLERRM)); END;

    -- 3. trg_high_occupancy_alert (AFTER UPDATE OF bed_status ON beds, statement level)
    head('TRIGGER 3  trg_high_occupancy_alert - opens an alert when a department reaches its threshold');
    UPDATE capacity_alerts SET alert_status = 'RESOLVED', resolved_at = SYSTIMESTAMP
     WHERE department_id = 2 AND alert_type = 'HIGH_OCCUPANCY' AND alert_status = 'OPEN';
    SELECT occupied_beds, total_beds INTO v_occ, v_total FROM v_bed_summary WHERE department_id = 2;
    -- threshold just above today's occupancy, so ONE more admission crosses it
    pkg_bed_management.set_alert_threshold(1, 2, GREATEST(1, FLOOR((v_occ + 1) * 100 / v_total)));
    SELECT NVL(MAX(alert_id), 0) INTO v_alert FROM capacity_alerts;
    say('  Before : Surgery ' || v_occ || ' of ' || v_total || ' beds occupied, threshold set to '
        || GREATEST(1, FLOOR((v_occ + 1) * 100 / v_total)) || '%, open alerts = 0');
    pkg_bed_management.admit_patient(2, p2, 2, 2, NULL, a);
    say('  Action : the nurse admits one patient to Surgery');
    FOR r IN (SELECT alert_message FROM capacity_alerts
               WHERE alert_id > v_alert AND alert_type = 'HIGH_OCCUPANCY') LOOP
        say('  Result : trigger opened the alert: ' || r.alert_message);
    END LOOP;

    -- 4. trg_bed_stats_quality (BEFORE INSERT OR UPDATE ON bed_monthly_stats, FOR EACH ROW)
    head('TRIGGER 4  trg_bed_stats_quality - recalculates occupancy % and the quality flag of a REM-20 month');
    SELECT occupied_bed_days || ' of ' || available_bed_days || ' bed-days = ' || occupancy_pct || '%, flag ' || quality_flag
      INTO v_text FROM bed_monthly_stats WHERE stat_id = 1;
    say('  Before : ' || v_text);
    UPDATE bed_monthly_stats SET occupied_bed_days = ROUND(available_bed_days * 1.2) WHERE stat_id = 1;
    say('  Action : UPDATE only occupied_bed_days (to 120% of the available bed-days)');
    SELECT occupied_bed_days || ' of ' || available_bed_days || ' bed-days = ' || occupancy_pct || '%, flag ' || quality_flag
      INTO v_text FROM bed_monthly_stats WHERE stat_id = 1;
    say('  Result : ' || v_text || '  (the trigger filled occupancy % and the flag)');

    -- 5. trg_forecast_capacity_alert (AFTER INSERT ON occupancy_forecasts, FOR EACH ROW)
    head('TRIGGER 5  trg_forecast_capacity_alert - a high FUTURE forecast opens a planning alert');
    UPDATE capacity_alerts SET alert_status = 'RESOLVED', resolved_at = SYSTIMESTAMP
     WHERE department_id = 3 AND alert_type = 'FORECAST_CAPACITY' AND alert_status = 'OPEN';
    SELECT NVL(MAX(alert_id), 0) INTO v_alert FROM capacity_alerts;
    INSERT INTO occupancy_forecasts (hospital_code, area_code, target_year, target_month,
                                     forecast_method, predicted_occupancy_pct, created_by_user_id)
    SELECT hospital_code, area_code, 2099, 1, 'SEASONAL_TREND', 95, 1 FROM departments WHERE department_id = 3;
    say('  Action : INSERT a forecast of 95% for Paediatrics, January 2099 (threshold 85%)');
    FOR r IN (SELECT alert_message FROM capacity_alerts
               WHERE alert_id > v_alert AND alert_type = 'FORECAST_CAPACITY') LOOP
        say('  Result : trigger opened the alert: ' || r.alert_message);
    END LOOP;

    -- 6. trg_room_capacity_alert (AFTER INSERT/UPDATE/DELETE ON beds, statement level)
    head('TRIGGER 6  trg_room_capacity_alert - reminds staff when a room is almost full');
    SELECT room_id, room_number, free_beds INTO v_room, v_room_no, v_free
      FROM v_room_summary
     WHERE free_beds BETWEEN 2 AND 10
     ORDER BY CASE WHEN room_number = 'GM-01' THEN 0 ELSE 1 END, room_number
     FETCH FIRST 1 ROW ONLY;
    UPDATE capacity_alerts SET alert_status = 'RESOLVED', resolved_at = SYSTIMESTAMP
     WHERE room_id = v_room AND alert_status = 'OPEN';
    pkg_bed_management.set_room_threshold(1, v_room, v_free - 1);
    SELECT NVL(MAX(alert_id), 0) INTO v_alert FROM capacity_alerts;
    say('  Before : room ' || v_room_no || ' has ' || v_free || ' free beds, reminder at ' || (v_free - 1) || ' free beds');
    UPDATE beds SET bed_status = 'MAINTENANCE'
     WHERE bed_id = (SELECT MIN(bed_id) FROM beds WHERE room_id = v_room AND bed_status = 'AVAILABLE');
    say('  Action : a plain UPDATE puts one bed of ' || v_room_no || ' in MAINTENANCE (no procedure called)');
    FOR r IN (SELECT alert_message FROM capacity_alerts WHERE alert_id > v_alert AND room_id = v_room) LOOP
        say('  Result : trigger opened the reminder: ' || r.alert_message);
    END LOOP;

    ROLLBACK;
    say(CHR(10) || 'ROLLBACK: all test rows, alerts and changes above are undone.');
EXCEPTION WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('Stopped: ' || SQLERRM || ' - everything was undone.');
END;
/


-- ===== STEP 9: the history - who, what, when ===============================================
SET SERVEROUTPUT ON SIZE UNLIMITED
BEGIN
    DBMS_OUTPUT.PUT_LINE('STEP 9 - the history kept by the system');
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'AUDIT_LOG - the last 8 actions (who, what, when):');
    FOR r IN (SELECT TO_CHAR(a.action_at, 'DD-MON HH24:MI') AS action_at, NVL(u.username, '-') AS username,
                     a.action_name, a.entity_name, SUBSTR(a.details, 1, 60) AS details
                FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
               ORDER BY a.audit_id DESC FETCH FIRST 8 ROWS ONLY)
    LOOP
        DBMS_OUTPUT.PUT_LINE('  ' || r.action_at || '  ' || RPAD(r.username, 13) || RPAD(r.action_name, 20)
                             || RPAD(r.entity_name, 12) || r.details);
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(CHR(10) || 'BED_STATUS_HISTORY - the last 5 bed changes (written by trg_bed_status_history):');
    FOR r IN (SELECT TO_CHAR(h.changed_at, 'DD-MON HH24:MI') AS changed_at, b.bed_code,
                     NVL(h.old_status, '-') AS old_status, h.new_status,
                     NVL(s.first_name || ' ' || s.last_name, '-') AS staff_name
                FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
                LEFT JOIN staff s ON s.staff_id = h.changed_by_staff_id
               ORDER BY h.bed_status_history_id DESC FETCH FIRST 5 ROWS ONLY)
    LOOP
        DBMS_OUTPUT.PUT_LINE('  ' || r.changed_at || '  bed ' || RPAD(r.bed_code, 10) || RPAD(r.old_status, 12)
                             || '-> ' || RPAD(r.new_status, 12) || 'by ' || r.staff_name);
    END LOOP;
END;
/


-- ===== STEP 11: the prediction and how the system uses it ==================================
SET SERVEROUTPUT ON
EXEC pkg_occupancy_forecast.print_method_comparison(1, 2025);
EXEC pkg_occupancy_forecast.forecast_next_month(1);
SELECT department_name, alert_message FROM v_open_alerts WHERE alert_type = 'FORECAST_CAPACITY';


-- ===== STEP 14: live change - lock an account after 3 wrong passwords instead of 5 =========
-- 1. Open security/pkg_security.sql, change  c_max_failed_logins CONSTANT PLS_INTEGER := 5;  to 3
-- 2. Select the whole file, F5 (recompiles the package). 3. Run this block:
SET SERVEROUTPUT ON
DECLARE
    v_user NUMBER; v_error VARCHAR2(400);
BEGIN
    FOR i IN 1 .. 4 LOOP
        pkg_security.login('eric.doctor', 'wrong-password', RPAD('demo-token-', 60, 'x') || i, v_user, v_error);
        DBMS_OUTPUT.PUT_LINE('Wrong password ' || i || ': ' || v_error);
    END LOOP;
    ROLLBACK;
END;
/
-- 4. After the video: put 5 back, F5 again.
