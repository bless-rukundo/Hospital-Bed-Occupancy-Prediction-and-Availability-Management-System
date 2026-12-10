-- PROOF 2: each of the 5 triggers fires automatically (the 6th, the room reminder, is in 06_room_reminder.sql).
-- Everything is undone with ROLLBACK at the end, so the script can be run again and again.
@@_setup.sql
COLUMN trigger_name     FORMAT A28
COLUMN table_name       FORMAT A20
COLUMN triggering_event FORMAT A20
COLUMN bed_code         FORMAT A10
COLUMN alert_type       FORMAT A18
COLUMN alert_message    FORMAT A90

PROMPT
PROMPT ===== The triggers in the database =====
SELECT trigger_name, table_name, triggering_event, status FROM user_triggers ORDER BY trigger_name;

-- Two test patients (removed again by the ROLLBACK at the end)
VARIABLE p_adult NUMBER
VARIABLE p_adult2 NUMBER
BEGIN
    pkg_bed_management.register_patient(&recep_id, 'PROOF-ADULT-1', 'Jean', 'Test', DATE '1990-03-10', 'MALE', NULL, :p_adult);
    pkg_bed_management.register_patient(&recep_id, 'PROOF-ADULT-2', 'Marie', 'Test', DATE '1985-07-21', 'FEMALE', NULL, :p_adult2);
END;
/

PROMPT
PROMPT ===== TRIGGER 1: trg_bed_status_history =====
PROMPT The nurse admits a patient. We never write to BED_STATUS_HISTORY ourselves:
DECLARE
    v_admission NUMBER;
BEGIN
    pkg_bed_management.admit_patient(&nurse_id, :p_adult, &medical, &nurse_staff, NULL, v_admission);
END;
/
SELECT h.bed_status_history_id, b.bed_code, h.old_status, h.new_status, h.changed_by_staff_id,
       TO_CHAR(h.changed_at, 'YYYY-MM-DD HH24:MI:SS') AS changed_at
  FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
 WHERE h.bed_status_history_id = (SELECT MAX(bed_status_history_id) FROM bed_status_history);

PROMPT
PROMPT ===== TRIGGER 2: trg_validate_admission_bed =====
PROMPT a) Insert an admission directly into a bed that is already OCCUPIED:
BEGIN
    INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
    SELECT :p_adult2, &medical, bed_id, &nurse_staff, 'ADMITTED'
      FROM beds WHERE bed_status = 'OCCUPIED' AND ROWNUM = 1;
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED by the trigger: ' || SQLERRM);
END;
/
PROMPT b) Insert an admission directly with a bed that belongs to ANOTHER department (an ICU bed for General Medicine):
DECLARE
    v_bed NUMBER;
BEGIN
    SELECT MIN(b.bed_id) INTO v_bed FROM beds b JOIN rooms r ON r.room_id = b.room_id JOIN departments d ON d.department_id = r.department_id
     WHERE d.department_name = 'ICU' AND b.bed_status = 'AVAILABLE';
    INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
    VALUES (:p_adult2, &medical, v_bed, &nurse_staff, 'ADMITTED');
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED by the trigger: ' || SQLERRM);
END;
/
PROMPT c) Admit an adult into the Paediatrics ward (ages 0-14):
DECLARE
    v_admission NUMBER;
BEGIN
    pkg_bed_management.admit_patient(&nurse_id, :p_adult2, &paediatrics, &nurse_staff, NULL, v_admission);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED by the trigger: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== TRIGGER 3: trg_high_occupancy_alert =====
PROMPT Surgery has 53 beds (Kaggle data), so one patient adds about 1.9 points of occupancy.
PROMPT The administrator sets the Surgery alert level just above today's occupancy (no alert yet);
PROMPT admitting 1 patient crosses it and the trigger must create an alert:
DECLARE
    v_admission NUMBER;
    v_level     NUMBER;
BEGIN
    v_level := TRUNC(pkg_bed_management.department_occupancy_pct(&surgical)) + 1;
    pkg_bed_management.set_alert_threshold(&admin_id, &surgical, v_level);
    DBMS_OUTPUT.PUT_LINE('Surgery occupancy ' || pkg_bed_management.department_occupancy_pct(&surgical)
                         || '%, alert level set to ' || v_level || '%.');
    pkg_bed_management.admit_patient(&nurse_id, :p_adult2, &surgical, &nurse_staff, NULL, v_admission);
    DBMS_OUTPUT.PUT_LINE('After the admission: ' || pkg_bed_management.department_occupancy_pct(&surgical) || '%.');
END;
/
SELECT alert_id, alert_type, alert_status, alert_message
  FROM capacity_alerts
 WHERE department_id = &surgical AND alert_type = 'HIGH_OCCUPANCY' AND alert_status = 'OPEN';

PROMPT
PROMPT ===== TRIGGER 4: trg_bed_stats_quality =====
PROMPT One REM-20 month before the change:
COLUMN stat_id NEW_VALUE stat_id
SELECT stat_id, occupied_bed_days, available_bed_days, occupancy_pct, quality_flag
  FROM bed_monthly_stats WHERE stat_id = (SELECT MIN(stat_id) FROM bed_monthly_stats WHERE quality_flag = 'OK');
PROMPT We change only OCCUPIED_BED_DAYS to 120% of the available days.
PROMPT The trigger recalculates OCCUPANCY_PCT and the QUALITY_FLAG by itself:
UPDATE bed_monthly_stats SET occupied_bed_days = ROUND(available_bed_days * 1.2) WHERE stat_id = &stat_id;
SELECT stat_id, occupied_bed_days, available_bed_days, occupancy_pct, quality_flag
  FROM bed_monthly_stats WHERE stat_id = &stat_id;

PROMPT
PROMPT ===== TRIGGER 5: trg_forecast_capacity_alert =====
PROMPT We store a forecast saying the Paediatrics ward will be 95% full in January 2099:
INSERT INTO occupancy_forecasts (hospital_code, area_code, target_year, target_month,
                                 forecast_method, predicted_occupancy_pct, created_by_user_id)
SELECT hospital_code, area_code, 2099, 1, 'SEASONAL_TREND', 95, &admin_id
  FROM departments WHERE department_id = &paediatrics;
SELECT alert_id, alert_type, alert_status, alert_message
  FROM capacity_alerts
 WHERE department_id = &paediatrics AND alert_type = 'FORECAST_CAPACITY' AND alert_status = 'OPEN';

ROLLBACK;
PROMPT
PROMPT ROLLBACK done: all test changes were undone.
