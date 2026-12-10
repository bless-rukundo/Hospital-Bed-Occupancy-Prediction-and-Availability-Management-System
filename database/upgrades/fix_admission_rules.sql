-- Two fixes to the admission rules, for a database installed BEFORE them.
-- A fresh install does not need this: install.sql already loads the fixed package and trigger.
--
--   1. pkg_bed_management.admit_patient: when the nurse admits a patient directly, the patient's
--      requests that are still PENDING are CANCELLED (with a note and an audit row). Before, they
--      stayed in the nurse's waiting list and approving them failed (ORA-20015).
--   2. trg_validate_admission_bed: the bed must belong to the department of the admission
--      (ORA-20007). Before, an INSERT written by hand could use a bed of another department.
--
-- It also cancels, once, the requests that are already in that state (patient in a bed but a
-- request still PENDING), recorded as done by the administrator data.admin.
-- Safe to run more than once. Run as HBOPAMS from the database folder:
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/fix_admission_rules.sql

@packages/pkg_bed_management.sql
@triggers/trg_validate_admission_bed.sql

SET SERVEROUTPUT ON
DECLARE
    v_admin app_users.user_id%TYPE;
    v_count PLS_INTEGER := 0;
BEGIN
    SELECT user_id INTO v_admin FROM app_users WHERE username = 'data.admin';
    FOR r IN (SELECT q.request_id, a.admission_id
                FROM admission_requests q
                JOIN admissions a ON a.patient_id = q.patient_id AND a.admission_status = 'ADMITTED'
               WHERE q.request_status = 'PENDING')
    LOOP
        UPDATE admission_requests
           SET request_status = 'CANCELLED', reviewed_by_user_id = v_admin, reviewed_at = SYSTIMESTAMP,
               review_note = 'Patient admitted directly (admission ' || r.admission_id || ')'
         WHERE request_id = r.request_id;
        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (v_admin, 'ADMISSION_REQUESTS', r.request_id, 'CANCEL',
                'Cancelled: patient admitted directly (admission ' || r.admission_id || ')');
        v_count := v_count + 1;
    END LOOP;
    COMMIT;
    DBMS_OUTPUT.PUT_LINE(v_count || ' waiting request(s) of patients already in a bed cancelled.');
END;
/

EXEC DBMS_UTILITY.COMPILE_SCHEMA(schema => USER, compile_all => FALSE);
SELECT object_name, object_type, status FROM user_objects WHERE status <> 'VALID';
PROMPT (no rows above = every object is valid)
