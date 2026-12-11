-- ============================================================================================
-- DEMO VIDEO worksheet (whole video 3-5 minutes). One block per step of the lecturer's demo.
-- SQL Developer, connection HBOPAMS: select the lines of ONE step, press F5, read Script Output.
-- Users: 1 = data.admin (ADMINISTRATOR), 2 = aline.nurse (NURSE, staff 2),
--        9 = grace.recep (RECEPTIONIST, staff 11), 10 = eric.doctor (DOCTOR)
-- Departments: 1 = General Medicine, 2 = Surgery, 3 = Paediatrics, 21 = ICU, 22 = Emergency
-- Steps 6, 7, 8 and 14 end with ROLLBACK (nothing kept). Step 11 stores the real forecast.
-- ============================================================================================

-- ===== STEP 4: the tables and their keys ===================================================
SELECT t.table_name,
       COUNT(CASE WHEN c.constraint_type = 'P' THEN 1 END) AS pk,
       COUNT(CASE WHEN c.constraint_type = 'R' THEN 1 END) AS fk,
       COUNT(CASE WHEN c.constraint_type = 'C' AND c.constraint_name NOT LIKE 'SYS%' THEN 1 END) AS chk
  FROM user_tables t LEFT JOIN user_constraints c ON c.table_name = t.table_name
 WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'
 GROUP BY t.table_name ORDER BY t.table_name;

SELECT (SELECT COUNT(*) FROM user_tables WHERE table_name NOT LIKE '%\_EXT' ESCAPE '\') AS tables,
       (SELECT COUNT(*) FROM user_constraints WHERE constraint_type = 'P') AS primary_keys,
       (SELECT COUNT(*) FROM user_constraints WHERE constraint_type = 'R') AS foreign_keys,
       (SELECT COUNT(*) FROM user_tables t WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'
           AND NOT EXISTS (SELECT 1 FROM user_constraints c
                            WHERE c.table_name = t.table_name AND c.constraint_type = 'P')) AS tables_without_pk
  FROM dual;


-- ===== STEP 5: the real data and the load report ===========================================
SET SERVEROUTPUT ON
SELECT COUNT(*) AS rows_in_csv_file FROM stg_rem20_ext;
EXEC pkg_rem20_load.print_load_report(1);
SELECT rejection_reason, DBMS_LOB.SUBSTR(raw_record, 90, 1) AS raw_row_from_the_file
  FROM rejected_data_rows
 WHERE load_run_id = (SELECT MAX(load_run_id) FROM data_load_runs WHERE load_status = 'COMPLETED')
   AND rejection_reason NOT LIKE 'Ward not%'
 FETCH FIRST 3 ROWS ONLY;


-- ===== STEP 6: break business rules (each one stops with its own message) ==================
SET SERVEROUTPUT ON
DECLARE
    p NUMBER; a NUMBER;
    PROCEDURE show (p_what VARCHAR2, p_error VARCHAR2) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 34) || ' -> ' || REGEXP_SUBSTR(p_error, '^[^' || CHR(10) || ']+'));
    END;
BEGIN
    BEGIN pkg_bed_management.register_patient(9, 'VID-001', 'Jean', 'Demo', DATE '2030-01-01', 'MALE', NULL, p);
    EXCEPTION WHEN OTHERS THEN show('Birth date in the future', SQLERRM); END;

    pkg_bed_management.register_patient(9, 'VID-001', 'Jean', 'Demo', DATE '1990-05-10', 'MALE', NULL, p);
    show('Correct registration', 'OK, patient ' || p);

    BEGIN pkg_bed_management.register_patient(9, 'VID-001', 'Paul', 'Other', DATE '1988-02-01', 'MALE', NULL, p);
    EXCEPTION WHEN OTHERS THEN show('Same hospital number again', SQLERRM); END;

    pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    show('Correct admission by the nurse', 'OK, admission ' || a);

    BEGIN pkg_bed_management.admit_patient(2, p, 2, 2, NULL, a);
    EXCEPTION WHEN OTHERS THEN show('A second bed for the same patient', SQLERRM); END;

    BEGIN pkg_bed_management.set_alert_threshold(1, 1, 150);
    EXCEPTION WHEN OTHERS THEN show('Alert threshold of 150%', SQLERRM); END;
    ROLLBACK;
END;
/


-- ===== STEP 7: wrong role and inactive account are stopped =================================
SET SERVEROUTPUT ON
DECLARE
    p NUMBER; a NUMBER;
    PROCEDURE show (p_what VARCHAR2, p_error VARCHAR2) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 38) || ' -> ' || REGEXP_SUBSTR(p_error, '^[^' || CHR(10) || ']+'));
    END;
BEGIN
    pkg_bed_management.register_patient(9, 'VID-002', 'Marie', 'Demo', DATE '1985-03-02', 'FEMALE', NULL, p);

    BEGIN pkg_bed_management.admit_patient(9, p, 1, 11, NULL, a);
    EXCEPTION WHEN OTHERS THEN show('Receptionist tries to admit', SQLERRM); END;

    BEGIN pkg_bed_management.set_alert_threshold(2, 1, 70);
    EXCEPTION WHEN OTHERS THEN show('Nurse tries to change a threshold', SQLERRM); END;

    pkg_security.set_user_active(1, 2, 'N');
    show('Administrator deactivates the nurse', 'OK');
    BEGIN pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    EXCEPTION WHEN OTHERS THEN show('Inactive nurse tries to admit', SQLERRM); END;

    pkg_security.set_user_active(1, 2, 'Y');
    pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    show('Nurse reactivated, admits again', 'OK, admission ' || a);
    ROLLBACK;
END;
/


-- ===== STEP 8: the 6 triggers fire by themselves ===========================================
SET SERVEROUTPUT ON
DECLARE
    p NUMBER; p2 NUMBER; a NUMBER; v_bed NUMBER; v_room NUMBER; v_text VARCHAR2(400);
    PROCEDURE show (p_what VARCHAR2, p_text VARCHAR2) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 30) || ' -> ' || REGEXP_SUBSTR(p_text, '^[^' || CHR(10) || ']+'));
    END;
BEGIN
    pkg_bed_management.register_patient(9, 'VID-003', 'Eric', 'Demo', DATE '1986-07-21', 'MALE', NULL, p);
    pkg_bed_management.register_patient(9, 'VID-004', 'Aline', 'Demo', DATE '1984-01-15', 'FEMALE', NULL, p2);

    -- 1. trg_bed_status_history: a bed changes status -> a history row with the staff member
    pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
    SELECT 'bed ' || b.bed_code || ' ' || h.old_status || ' -> ' || h.new_status || ', staff ' || h.changed_by_staff_id
      INTO v_text FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
     ORDER BY h.bed_status_history_id DESC FETCH FIRST 1 ROW ONLY;
    show('1 history row written', v_text);

    -- 2. trg_validate_admission_bed: unsafe admissions are blocked, even a hand-written INSERT
    BEGIN
        SELECT MIN(bed_id) INTO v_bed FROM beds WHERE bed_status = 'OCCUPIED';
        INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
        VALUES (p2, 1, v_bed, 2, 'ADMITTED');
    EXCEPTION WHEN OTHERS THEN show('2 occupied bed', SQLERRM); END;
    BEGIN
        SELECT MIN(b.bed_id) INTO v_bed FROM beds b JOIN rooms r ON r.room_id = b.room_id
         WHERE r.department_id = 21 AND b.bed_status = 'AVAILABLE';
        INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
        VALUES (p2, 1, v_bed, 2, 'ADMITTED');
    EXCEPTION WHEN OTHERS THEN show('2 ICU bed for General Medicine', SQLERRM); END;
    BEGIN pkg_bed_management.admit_patient(2, p2, 3, 2, NULL, a);
    EXCEPTION WHEN OTHERS THEN show('2 adult into Paediatrics', SQLERRM); END;

    -- 3. trg_high_occupancy_alert: Surgery's alert at 1%, one admission crosses it
    pkg_bed_management.set_alert_threshold(1, 2, 1);
    pkg_bed_management.admit_patient(2, p2, 2, 2, NULL, a);
    SELECT alert_message INTO v_text FROM capacity_alerts
     WHERE department_id = 2 AND alert_type = 'HIGH_OCCUPANCY' AND alert_status = 'OPEN';
    show('3 high occupancy alert', v_text);

    -- 4. trg_bed_stats_quality: a REM-20 month changes to 120% -> recalculated and flagged
    UPDATE bed_monthly_stats SET occupied_bed_days = ROUND(available_bed_days * 1.2) WHERE stat_id = 1;
    SELECT occupancy_pct || '% -> flag ' || quality_flag INTO v_text FROM bed_monthly_stats WHERE stat_id = 1;
    show('4 REM-20 month recalculated', v_text);

    -- 5. trg_forecast_capacity_alert: a forecast of 95% for Paediatrics -> forecast alert
    INSERT INTO occupancy_forecasts (hospital_code, area_code, target_year, target_month,
                                     forecast_method, predicted_occupancy_pct, created_by_user_id)
    SELECT hospital_code, area_code, 2099, 1, 'SEASONAL_TREND', 95, 1 FROM departments WHERE department_id = 3;
    SELECT alert_message INTO v_text FROM capacity_alerts
     WHERE department_id = 3 AND alert_type = 'FORECAST_CAPACITY' AND alert_status = 'OPEN';
    show('5 forecast alert', v_text);

    -- 6. trg_room_capacity_alert: room GM-01's reminder set to 9 free beds -> almost full
    SELECT room_id INTO v_room FROM rooms WHERE room_number = 'GM-01';
    pkg_bed_management.set_room_threshold(1, v_room, 9);
    SELECT alert_message INTO v_text FROM capacity_alerts WHERE room_id = v_room AND alert_status = 'OPEN';
    show('6 room reminder', v_text);
    ROLLBACK;
END;
/


-- ===== STEP 9: the history - who, what, when ===============================================
SELECT TO_CHAR(a.action_at, 'DD-MON HH24:MI') AS action_at, u.username, a.action_name,
       a.entity_name, SUBSTR(a.details, 1, 70) AS details
  FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
 ORDER BY a.audit_id DESC FETCH FIRST 8 ROWS ONLY;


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
