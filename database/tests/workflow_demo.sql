-- HBOPAMS end-to-end workflow demonstration.
-- Run after install.sql, demo_data/seed_admin_user.sql and demo_data/seed_demo_data.sql
-- (and, for the REM-20 ward age ranges, the REM-20 load + link_demo_departments.sql).
--
-- Every step calls the role procedures; nothing changes BEDS, ADMISSIONS or USERS directly.
-- Each step is committed, as in real use. Refused attempts by the wrong role are shown and
-- checked to leave no change. The script can be run again: the demo accounts are created
-- only if missing, and each run registers a new patient.

SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF
SET LINESIZE 200
SET PAGESIZE 100

VARIABLE v_start_audit  NUMBER
VARIABLE v_start_hist   NUMBER
VARIABLE v_start_alert  NUMBER
VARIABLE v_patient_id   NUMBER
VARIABLE v_request_id   NUMBER
VARIABLE v_admission_id NUMBER
VARIABLE v_bed_id       NUMBER
VARIABLE v_department   NUMBER

DECLARE
    c_ward CONSTANT departments.department_name%TYPE := 'General Medicine';
    v_admin  app_users.user_id%TYPE;
    v_nurse  app_users.user_id%TYPE;
    v_nurse_staff staff.staff_id%TYPE;
    v_recep  app_users.user_id%TYPE;
    v_doctor app_users.user_id%TYPE;
    v_dept   departments.department_id%TYPE;
    v_old_threshold departments.alert_threshold_pct%TYPE;
    v_demo_threshold departments.alert_threshold_pct%TYPE;
    v_patient   patients.patient_id%TYPE;
    v_request   admission_requests.request_id%TYPE;
    v_admission admissions.admission_id%TYPE;
    v_bed       beds.bed_id%TYPE;

    PROCEDURE say (p_text VARCHAR2) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(p_text);
    END say;

    -- Counts of every table the workflow touches; used to prove refused actions change nothing.
    FUNCTION snapshot RETURN VARCHAR2 IS
        v VARCHAR2(400);
    BEGIN
        SELECT (SELECT COUNT(*) FROM patients) || '/' || (SELECT COUNT(*) FROM admission_requests) || '/'
            || (SELECT COUNT(*) FROM admission_requests WHERE request_status = 'PENDING') || '/'
            || (SELECT COUNT(*) FROM admissions) || '/'
            || (SELECT COUNT(*) FROM admissions WHERE admission_status = 'ADMITTED') || '/'
            || (SELECT COUNT(*) FROM beds WHERE bed_status <> 'AVAILABLE') || '/'
            || (SELECT COUNT(*) FROM bed_status_history) || '/' || (SELECT COUNT(*) FROM audit_log) || '/'
            || (SELECT COUNT(*) FROM capacity_alerts) || '/' || (SELECT NVL(SUM(LENGTH(notes)), 0) FROM admissions) || '/'
            || (SELECT SUM(alert_threshold_pct) FROM departments)
          INTO v FROM dual;
        RETURN v;
    END snapshot;

    -- Runs a call that the role rules must refuse. Stops the demo if it is allowed or changes data.
    PROCEDURE expect_refused (p_label VARCHAR2, p_call VARCHAR2) IS
        v_before VARCHAR2(400) := snapshot;
        v_error  VARCHAR2(400);
    BEGIN
        BEGIN
            EXECUTE IMMEDIATE 'DECLARE x NUMBER; BEGIN ' || p_call || ' END;';
        EXCEPTION
            WHEN OTHERS THEN v_error := REGEXP_SUBSTR(SQLERRM, '[^' || CHR(10) || ']+');
        END;
        IF v_error IS NULL THEN
            RAISE_APPLICATION_ERROR(-20900, 'DEMO FAILED: "' || p_label || '" was allowed.');
        ELSIF snapshot <> v_before THEN
            RAISE_APPLICATION_ERROR(-20901, 'DEMO FAILED: "' || p_label || '" left partial changes.');
        END IF;
        say('   refused as expected - ' || p_label || ': ' || v_error);
    END expect_refused;

    -- Returns the demo account, creating it through the administrator procedure if missing.
    FUNCTION demo_user (p_emp VARCHAR2, p_first VARCHAR2, p_last VARCHAR2,
                        p_role VARCHAR2, p_username VARCHAR2) RETURN NUMBER IS
        v_id app_users.user_id%TYPE;
    BEGIN
        SELECT user_id INTO v_id FROM app_users WHERE username = p_username;
        say('   ' || p_username || ' (' || p_role || ') already exists: user ' || v_id);
        RETURN v_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            pkg_security.create_user(v_admin, p_emp, p_first, p_last, p_role, p_username, v_dept, v_id);
            say('   administrator created ' || p_username || ' (' || p_role || '): user ' || v_id);
            RETURN v_id;
    END demo_user;
BEGIN
    SELECT NVL(MAX(audit_id), 0) INTO :v_start_audit FROM audit_log;
    SELECT NVL(MAX(bed_status_history_id), 0) INTO :v_start_hist FROM bed_status_history;
    SELECT NVL(MAX(alert_id), 0) INTO :v_start_alert FROM capacity_alerts;
    SELECT user_id INTO v_admin FROM app_users WHERE username = 'data.admin';
    SELECT user_id, staff_id INTO v_nurse, v_nurse_staff FROM app_users WHERE username = 'aline.nurse';
    SELECT department_id, alert_threshold_pct INTO v_dept, v_old_threshold
      FROM departments WHERE department_name = c_ward;

    say('== Step 0  Administrator: make sure every role has an account');
    v_recep  := demo_user('R-001', 'Grace', 'Mukamana', 'RECEPTIONIST', 'grace.recep');
    v_doctor := demo_user('D-001', 'Eric', 'Habimana', 'DOCTOR', 'eric.doctor');
    COMMIT;
    expect_refused('nurse creates a user',
        'pkg_security.create_user(' || v_nurse || ',''X-1'',''X'',''Y'',''NURSE'',''x.y'',NULL,x);');

    say('== Step 1  Receptionist: register the patient and request a ' || c_ward || ' bed');
    pkg_bed_management.register_patient(v_recep, 'WF-' || TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3'),
        'Claudine', 'Uwimana', DATE '1985-06-15', 'FEMALE', '0788123456', v_patient);
    pkg_bed_management.create_admission_request(v_recep, v_patient, v_dept, 'URGENT', v_request);
    COMMIT;
    say('   patient ' || v_patient || ' registered; request ' || v_request || ' is PENDING');
    expect_refused('nurse registers a patient',
        'pkg_bed_management.register_patient(' || v_nurse || ',''WF-X'',''A'',''B'',NULL,''MALE'',NULL,x);');
    expect_refused('receptionist approves the request',
        'pkg_bed_management.approve_admission_request(' || v_recep || ',' || v_request || ',NULL,x);');

    say('== Step 2  Nurse: approve the request and admit the patient');
    pkg_bed_management.approve_admission_request(v_nurse, v_request, SYSDATE + 3, v_admission);
    COMMIT;
    SELECT bed_id INTO v_bed FROM admissions WHERE admission_id = v_admission;
    say('   admission ' || v_admission || ' in bed ' || v_bed || '; ' || c_ward || ' occupancy now '
        || pkg_bed_management.department_occupancy_pct(v_dept) || '%');
    expect_refused('approve the same request twice',
        'pkg_bed_management.approve_admission_request(' || v_nurse || ',' || v_request || ',NULL,x);');

    say('== Step 3  Doctor: recommend discharge');
    pkg_bed_management.recommend_discharge(v_doctor, v_admission, 'Vital signs stable for 24 hours; can go home.');
    COMMIT;
    say('   recommendation saved in the admission notes');
    expect_refused('doctor discharges the patient (nurse task)',
        'pkg_bed_management.discharge_patient(' || v_doctor || ',' || v_admission || ',NULL);');
    expect_refused('nurse records a discharge recommendation',
        'pkg_bed_management.recommend_discharge(' || v_nurse || ',' || v_admission || ',''x'');');

    say('== Step 4  Administrator: live rule change - lower the ' || c_ward || ' alert threshold');
    expect_refused('nurse changes the threshold',
        'pkg_bed_management.set_alert_threshold(' || v_nurse || ',' || v_dept || ',10);');
    -- The ward has many beds (from the Kaggle data), so the demo threshold is set just below the
    -- current occupancy: the alert opens now, and one discharge brings occupancy back under it.
    v_demo_threshold := GREATEST(1, FLOOR(pkg_bed_management.department_occupancy_pct(v_dept)));
    pkg_bed_management.set_alert_threshold(v_admin, v_dept, v_demo_threshold);
    COMMIT;
    say('   threshold ' || v_old_threshold || '% -> ' || v_demo_threshold || '%; occupancy is '
        || pkg_bed_management.department_occupancy_pct(v_dept) || '%, so a HIGH_OCCUPANCY alert is open');

    say('== Step 5  Nurse: discharge the patient (bed goes to CLEANING)');
    pkg_bed_management.discharge_patient(v_nurse, v_admission, v_nurse_staff);
    COMMIT;
    say('   occupancy is ' || pkg_bed_management.department_occupancy_pct(v_dept) || '%, below ' || v_demo_threshold || '%, so the alert is RESOLVED');
    expect_refused('receptionist confirms cleaning',
        'pkg_bed_management.mark_bed_clean(' || v_recep || ',' || v_bed || ',NULL);');

    say('== Step 6  Nurse: confirm cleaning (bed becomes AVAILABLE)');
    pkg_bed_management.mark_bed_clean(v_nurse, v_bed, v_nurse_staff);
    COMMIT;
    expect_refused('confirm cleaning twice',
        'pkg_bed_management.mark_bed_clean(' || v_nurse || ',' || v_bed || ',NULL);');

    say('== Step 7  Administrator: restore the ' || c_ward || ' threshold');
    pkg_bed_management.set_alert_threshold(v_admin, v_dept, v_old_threshold);
    COMMIT;
    say('   threshold back to ' || v_old_threshold || '%');

    :v_patient_id   := v_patient;
    :v_request_id   := v_request;
    :v_admission_id := v_admission;
    :v_bed_id       := v_bed;
    :v_department   := v_dept;
END;
/

PROMPT
PROMPT == Verification: request, admission and doctor note
COLUMN request_status FORMAT A10
COLUMN reviewed_by FORMAT A12
COLUMN admission_status FORMAT A10
COLUMN notes FORMAT A90 WORD_WRAPPED
SELECT r.request_id, r.request_status, r.priority_level, u.username AS reviewed_by, r.review_note
  FROM admission_requests r JOIN app_users u ON u.user_id = r.reviewed_by_user_id
 WHERE r.request_id = :v_request_id;
SELECT a.admission_id, a.admission_status, a.admitted_at, a.discharged_at, a.notes
  FROM admissions a
 WHERE a.admission_id = :v_admission_id;

PROMPT == Verification: bed history for this run (who changed what)
COLUMN changed_by FORMAT A20
SELECT h.bed_status_history_id, b.bed_code, h.old_status, h.new_status,
       s.first_name || ' ' || s.last_name AS changed_by, h.changed_at
  FROM bed_status_history h
  JOIN beds b ON b.bed_id = h.bed_id
  LEFT JOIN staff s ON s.staff_id = h.changed_by_staff_id
 WHERE h.bed_status_history_id > :v_start_hist
 ORDER BY h.bed_status_history_id;

PROMPT == Verification: audit log for this run
COLUMN username FORMAT A14
COLUMN action_name FORMAT A22
COLUMN entity_name FORMAT A18
COLUMN details FORMAT A60 WORD_WRAPPED
SELECT l.audit_id, u.username, l.action_name, l.entity_name, l.entity_id, l.details
  FROM audit_log l LEFT JOIN app_users u ON u.user_id = l.app_user_id
 WHERE l.audit_id > :v_start_audit
 ORDER BY l.audit_id;

PROMPT == Verification: capacity alerts and live bed summary
COLUMN alert_type FORMAT A18
COLUMN alert_message FORMAT A90 WORD_WRAPPED
SELECT alert_id, department_id, alert_type, alert_status, resolved_at, alert_message
  FROM capacity_alerts ORDER BY alert_id;
SELECT department_name, total_beds, available_beds, occupied_beds, cleaning_beds,
       occupancy_pct, alert_threshold_pct
  FROM v_bed_summary ORDER BY department_id;

PROMPT == Automatic checks
DECLARE
    v_ok    BOOLEAN;
    v_fails PLS_INTEGER := 0;
    v_n     NUMBER;

    PROCEDURE check_that (p_label VARCHAR2, p_ok BOOLEAN) IS
    BEGIN
        IF NOT NVL(p_ok, FALSE) THEN v_fails := v_fails + 1; END IF;
        DBMS_OUTPUT.PUT_LINE(CASE WHEN NVL(p_ok, FALSE) THEN 'PASS ' ELSE 'FAIL ' END || p_label);
    END check_that;

    FUNCTION audited (p_action VARCHAR2, p_entity NUMBER) RETURN NUMBER IS
        n NUMBER;
    BEGIN
        SELECT COUNT(*) INTO n FROM audit_log
         WHERE audit_id > :v_start_audit AND action_name = p_action AND entity_id = p_entity
           AND app_user_id IS NOT NULL;
        RETURN n;
    END audited;
BEGIN
    SELECT COUNT(*) INTO v_n FROM admission_requests WHERE request_id = :v_request_id AND request_status = 'APPROVED';
    check_that('request APPROVED', v_n = 1);
    SELECT COUNT(*) INTO v_n FROM admissions
     WHERE admission_id = :v_admission_id AND admission_status = 'DISCHARGED'
       AND discharged_at IS NOT NULL AND notes LIKE '%Discharge recommended%';
    check_that('admission DISCHARGED and holds the doctor''s recommendation', v_n = 1);
    SELECT COUNT(*) INTO v_n FROM beds WHERE bed_id = :v_bed_id AND bed_status = 'AVAILABLE';
    check_that('bed AVAILABLE again', v_n = 1);
    SELECT COUNT(*) INTO v_n FROM bed_status_history
     WHERE bed_status_history_id > :v_start_hist AND bed_id = :v_bed_id AND changed_by_staff_id IS NOT NULL;
    check_that('bed history: exactly 3 changes (OCCUPIED, CLEANING, AVAILABLE), each with a staff member', v_n = 3);
    check_that('audit: REGISTER x1',              audited('REGISTER', :v_patient_id) = 1);
    check_that('audit: REQUEST x1',               audited('REQUEST', :v_request_id) = 1);
    check_that('audit: APPROVE x1',               audited('APPROVE', :v_request_id) = 1);
    check_that('audit: ADMIT x1',                 audited('ADMIT', :v_admission_id) = 1);
    check_that('audit: DISCHARGE_RECOMMENDED x1', audited('DISCHARGE_RECOMMENDED', :v_admission_id) = 1);
    check_that('audit: DISCHARGE x1',             audited('DISCHARGE', :v_admission_id) = 1);
    check_that('audit: CLEAN_CONFIRMED x1',       audited('CLEAN_CONFIRMED', :v_bed_id) = 1);
    check_that('audit: SET_THRESHOLD x2 (lower, restore)', audited('SET_THRESHOLD', :v_department) = 2);
    SELECT COUNT(*) INTO v_n FROM audit_log WHERE audit_id > :v_start_audit AND app_user_id IS NULL;
    check_that('every audit row of this run names a user', v_n = 0);
    SELECT COUNT(*) INTO v_n FROM capacity_alerts
     WHERE alert_id > :v_start_alert AND department_id = :v_department AND alert_type = 'HIGH_OCCUPANCY';
    check_that('threshold change raised exactly 1 HIGH_OCCUPANCY alert for the ward', v_n = 1);
    SELECT COUNT(*) INTO v_n FROM capacity_alerts
     WHERE alert_id > :v_start_alert AND department_id = :v_department AND alert_type = 'HIGH_OCCUPANCY'
       AND alert_status = 'RESOLVED' AND resolved_at IS NOT NULL AND resolved_by_id IS NOT NULL;
    check_that('that alert was RESOLVED (by the nurse) when occupancy fell after discharge', v_n = 1);
    SELECT COUNT(*) INTO v_n FROM capacity_alerts
     WHERE department_id = :v_department AND alert_type = 'HIGH_OCCUPANCY' AND alert_status = 'OPEN';
    check_that('no stale OPEN HIGH_OCCUPANCY alert left for the ward', v_n = 0);
    SELECT COUNT(*) INTO v_n FROM admissions WHERE admission_status = 'ADMITTED';
    check_that('no patient left in a bed', v_n = 0);
    DBMS_OUTPUT.PUT_LINE(CASE WHEN v_fails = 0 THEN 'WORKFLOW DEMO: ALL CHECKS PASSED'
                              ELSE 'WORKFLOW DEMO: ' || v_fails || ' CHECK(S) FAILED' END);
END;
/
