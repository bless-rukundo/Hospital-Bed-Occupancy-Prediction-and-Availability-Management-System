-- PROOF 4: every important action is written to AUDIT_LOG with who did it and when.
-- Everything is undone with ROLLBACK at the end.
@@_setup.sql
COLUMN action_at   FORMAT A23
COLUMN username    FORMAT A14
COLUMN action_name FORMAT A22
COLUMN entity_name FORMAT A20
COLUMN details     FORMAT A70

COLUMN start_audit NEW_VALUE start_audit NOPRINT
SELECT NVL(MAX(audit_id), 0) AS start_audit FROM audit_log;

PROMPT
PROMPT ===== We run a small workflow: register -> admit -> doctor note -> discharge -> clean =====
DECLARE
    v_patient   NUMBER;
    v_admission NUMBER;
    v_bed       NUMBER;
BEGIN
    pkg_bed_management.register_patient(&recep_id, 'PROOF-AUDIT-1', 'Alice', 'Test', DATE '1980-11-02', 'FEMALE', NULL, v_patient);
    pkg_bed_management.admit_patient(&nurse_id, v_patient, &medical, &nurse_staff, NULL, v_admission);
    pkg_bed_management.recommend_discharge(&doctor_id, v_admission, 'Recovered, can go home.');
    pkg_bed_management.discharge_patient(&nurse_id, v_admission, &nurse_staff);
    SELECT bed_id INTO v_bed FROM admissions WHERE admission_id = v_admission;
    pkg_bed_management.mark_bed_clean(&nurse_id, v_bed, &nurse_staff);
    DBMS_OUTPUT.PUT_LINE('Workflow finished for patient ' || v_patient || ', admission ' || v_admission);
END;
/

PROMPT
PROMPT ===== The audit rows these actions created (with timestamp and user) =====
SELECT TO_CHAR(a.action_at, 'YYYY-MM-DD HH24:MI:SS.FF3') AS action_at,
       u.username, a.action_name, a.entity_name, a.entity_id, a.details
  FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
 WHERE a.audit_id > &start_audit
 ORDER BY a.audit_id;

ROLLBACK;
PROMPT
PROMPT ROLLBACK done: all test changes were undone.
