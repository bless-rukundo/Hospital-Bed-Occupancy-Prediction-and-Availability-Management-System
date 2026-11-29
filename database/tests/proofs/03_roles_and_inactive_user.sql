-- PROOF 3: roles are checked on every action, and an inactive user cannot act.
-- Everything is undone with ROLLBACK at the end.
@@_setup.sql
COLUMN username  FORMAT A16
COLUMN role_name FORMAT A16

PROMPT
PROMPT ===== The users and their roles =====
SELECT u.user_id, u.username, r.role_name, u.active_flag
  FROM app_users u JOIN user_roles r ON r.user_id = u.user_id
 ORDER BY u.user_id;

VARIABLE p_id NUMBER
BEGIN
    pkg_bed_management.register_patient(&recep_id, 'PROOF-ROLE-1', 'Paul', 'Test', DATE '1992-01-15', 'MALE', NULL, :p_id);
END;
/

PROMPT
PROMPT ===== 1. Wrong role: the RECEPTIONIST tries to admit a patient (a NURSE job) =====
DECLARE
    v_admission NUMBER;
BEGIN
    pkg_bed_management.admit_patient(&recep_id, :p_id, &medical, &nurse_staff, NULL, v_admission);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 2. Wrong role: the NURSE tries to change an alert threshold (an ADMINISTRATOR job) =====
BEGIN
    pkg_bed_management.set_alert_threshold(&nurse_id, &medical, 50);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 3. A user id that does not exist =====
BEGIN
    pkg_bed_management.set_alert_threshold(99999, &medical, 50);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 4. The ADMINISTRATOR deactivates the nurse =====
BEGIN
    pkg_security.set_user_active(&admin_id, &nurse_id, 'N');
END;
/
SELECT user_id, username, active_flag FROM app_users WHERE user_id = &nurse_id;

PROMPT
PROMPT ===== 5. The INACTIVE nurse tries to admit a patient =====
DECLARE
    v_admission NUMBER;
BEGIN
    pkg_bed_management.admit_patient(&nurse_id, :p_id, &medical, &nurse_staff, NULL, v_admission);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 6. The administrator reactivates the nurse, who can now admit =====
DECLARE
    v_admission NUMBER;
BEGIN
    pkg_security.set_user_active(&admin_id, &nurse_id, 'Y');
    pkg_bed_management.admit_patient(&nurse_id, :p_id, &medical, &nurse_staff, NULL, v_admission);
    DBMS_OUTPUT.PUT_LINE('ALLOWED: admission ' || v_admission || ' created by the active nurse');
END;
/

PROMPT
PROMPT ===== 7. The administrator tries to deactivate his own account =====
BEGIN
    pkg_security.set_user_active(&admin_id, &admin_id, 'N');
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

ROLLBACK;
PROMPT
PROMPT ROLLBACK done: all test changes were undone (the nurse is active again).
