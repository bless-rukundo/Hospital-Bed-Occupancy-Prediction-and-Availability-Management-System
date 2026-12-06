-- PROOF 6: the room reminder (trigger trg_room_capacity_alert).
-- Patients are admitted into the Emergency department one by one. Oracle fills the room of the
-- next free bed; when only 2 beds are left the trigger raises ROOM_ALMOST_FULL, when none is left
-- it raises ROOM_FULL, and when a bed is free again the alerts change by themselves.
-- Everything is undone with ROLLBACK at the end, so the script can be run again and again.
@@_setup.sql
COLUMN room_number   FORMAT A8
COLUMN room_state    FORMAT A12
COLUMN alert_type    FORMAT A17
COLUMN alert_status  FORMAT A9
COLUMN alert_message FORMAT A110

VARIABLE room_id   NUMBER
VARIABLE last_adm  NUMBER
VARIABLE start_alert NUMBER
VARIABLE emergency NUMBER
BEGIN
    SELECT department_id INTO :emergency FROM departments WHERE department_name = 'Emergency';
    SELECT NVL(MAX(alert_id), 0) INTO :start_alert FROM capacity_alerts;
    -- The room Oracle will use next: the one holding the first free bed of the department.
    SELECT b.room_id INTO :room_id
      FROM beds b JOIN rooms r ON r.room_id = b.room_id
     WHERE r.department_id = :emergency
       AND b.bed_id = (SELECT MIN(b2.bed_id) FROM beds b2 JOIN rooms r2 ON r2.room_id = b2.room_id
                        WHERE r2.department_id = :emergency AND b2.bed_status = 'AVAILABLE');
END;
/

PROMPT
PROMPT ===== The room before the test (its reminder is at 2 free beds) =====
SELECT room_number, department_name, total_beds, free_beds, occupied_beds, low_beds_threshold, room_state
  FROM v_room_summary WHERE room_id = :room_id;

PROMPT
PROMPT ===== 1. Admit patients until only 2 beds are free =====
DECLARE
    v_patient NUMBER;
    v_state   v_room_summary.room_state%TYPE;
    v_free    NUMBER;
    v_i       PLS_INTEGER := 0;
BEGIN
    LOOP
        SELECT room_state, free_beds INTO v_state, v_free FROM v_room_summary WHERE room_id = :room_id;
        EXIT WHEN v_state = 'ALMOST_FULL' OR v_i >= 15;
        v_i := v_i + 1;
        pkg_bed_management.register_patient(&recep_id, 'PROOF-ROOM-' || v_i, 'Room', 'Test ' || v_i,
                                            DATE '1980-01-01', 'UNKNOWN', NULL, v_patient);
        pkg_bed_management.admit_patient(&nurse_id, v_patient, :emergency, &nurse_staff, NULL, :last_adm);
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(v_i || ' patients admitted; free beds in the room now: ' || v_free);
END;
/
SELECT alert_type, alert_status, alert_message
  FROM capacity_alerts WHERE room_id = :room_id AND alert_id > :start_alert ORDER BY alert_id;

PROMPT
PROMPT ===== 2. Admit until the room is full =====
DECLARE
    v_patient NUMBER;
    v_free    NUMBER;
    v_i       PLS_INTEGER := 100;
BEGIN
    LOOP
        SELECT free_beds INTO v_free FROM v_room_summary WHERE room_id = :room_id;
        EXIT WHEN v_free = 0 OR v_i >= 115;
        v_i := v_i + 1;
        pkg_bed_management.register_patient(&recep_id, 'PROOF-ROOM-' || v_i, 'Room', 'Test ' || v_i,
                                            DATE '1980-01-01', 'UNKNOWN', NULL, v_patient);
        pkg_bed_management.admit_patient(&nurse_id, v_patient, :emergency, &nurse_staff, NULL, :last_adm);
    END LOOP;
END;
/
PROMPT The ALMOST_FULL alert is RESOLVED and a ROOM_FULL alert is OPEN:
SELECT alert_type, alert_status, alert_message
  FROM capacity_alerts WHERE room_id = :room_id AND alert_id > :start_alert ORDER BY alert_id;

PROMPT
PROMPT ===== 3. Discharge one patient, then confirm the bed is clean =====
PROMPT (while the bed is CLEANING it cannot take a patient, so the room stays full)
BEGIN
    pkg_bed_management.discharge_patient(&nurse_id, :last_adm, &nurse_staff);
END;
/
SELECT room_number, free_beds, occupied_beds, cleaning_beds, room_state FROM v_room_summary WHERE room_id = :room_id;
DECLARE
    v_bed NUMBER;
BEGIN
    SELECT bed_id INTO v_bed FROM admissions WHERE admission_id = :last_adm;
    pkg_bed_management.mark_bed_clean(&nurse_id, v_bed, &nurse_staff);
END;
/
PROMPT One bed is free again: ROOM_FULL is RESOLVED and a new ROOM_ALMOST_FULL alert is OPEN:
SELECT alert_type, alert_status, alert_message
  FROM capacity_alerts WHERE room_id = :room_id AND alert_id > :start_alert ORDER BY alert_id;

PROMPT
PROMPT ===== 4. Only the administrator can change a room reminder =====
BEGIN
    pkg_bed_management.set_room_threshold(&nurse_id, :room_id, 3);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/
BEGIN
    pkg_bed_management.set_room_threshold(&admin_id, :room_id, 0);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/
BEGIN
    pkg_bed_management.set_room_threshold(&admin_id, :room_id, 3);
    DBMS_OUTPUT.PUT_LINE('Administrator set the reminder to 3 free beds.');
END;
/
SELECT action_name, details FROM audit_log
 WHERE entity_name = 'ROOMS' AND entity_id = :room_id AND action_name = 'SET_ROOM_THRESHOLD'
   AND audit_id = (SELECT MAX(audit_id) FROM audit_log);

ROLLBACK;
PROMPT
PROMPT ROLLBACK done: all test changes were undone.
