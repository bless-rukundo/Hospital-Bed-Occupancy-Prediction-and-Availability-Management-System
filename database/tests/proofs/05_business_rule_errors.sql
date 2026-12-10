-- PROOF 5: wrong data and broken business rules stop with a clear error message.
-- Everything is undone with ROLLBACK at the end.
@@_setup.sql

VARIABLE p1 NUMBER
VARIABLE p2 NUMBER
VARIABLE p3 NUMBER
VARIABLE p4 NUMBER
BEGIN
    pkg_bed_management.register_patient(&recep_id, 'PROOF-RULE-1', 'Eric', 'One',   DATE '1991-04-01', 'MALE',   NULL, :p1);
    -- Three children, for the full-ward test in the Paediatrics demo ward (ages 0-14).
    pkg_bed_management.register_patient(&recep_id, 'PROOF-RULE-2', 'Ange', 'Two',   ADD_MONTHS(TRUNC(SYSDATE), -12 * 6), 'FEMALE', NULL, :p2);
    pkg_bed_management.register_patient(&recep_id, 'PROOF-RULE-3', 'Yves', 'Three', ADD_MONTHS(TRUNC(SYSDATE), -12 * 8), 'MALE',   NULL, :p3);
    pkg_bed_management.register_patient(&recep_id, 'PROOF-RULE-4', 'Rose', 'Four',  ADD_MONTHS(TRUNC(SYSDATE), -12 * 10), 'FEMALE', NULL, :p4);
END;
/

PROMPT
PROMPT ===== 1. Register a patient born in the future =====
DECLARE v NUMBER;
BEGIN
    pkg_bed_management.register_patient(&recep_id, 'PROOF-RULE-9', 'Baby', 'Future', SYSDATE + 30, 'MALE', NULL, v);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 2. Register the same hospital number twice =====
DECLARE v NUMBER;
BEGIN
    pkg_bed_management.register_patient(&recep_id, 'PROOF-RULE-1', 'Copy', 'Patient', DATE '1990-01-01', 'MALE', NULL, v);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 3. Give one patient two beds at the same time =====
DECLARE v NUMBER;
BEGIN
    pkg_bed_management.admit_patient(&nurse_id, :p1, &medical, &nurse_staff, NULL, v);
    DBMS_OUTPUT.PUT_LINE('First admission OK: admission ' || v);
    pkg_bed_management.admit_patient(&nurse_id, :p1, &surgical, &nurse_staff, NULL, v);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 4. Admit a patient when the ward is full (the Paediatrics demo ward has 2 beds) =====
DECLARE v NUMBER;
BEGIN
    pkg_bed_management.admit_patient(&nurse_id, :p2, &paediatrics, &nurse_staff, NULL, v);
    pkg_bed_management.admit_patient(&nurse_id, :p3, &paediatrics, &nurse_staff, NULL, v);
    DBMS_OUTPUT.PUT_LINE('Paediatrics is now full (2 of 2 beds).');
    pkg_bed_management.admit_patient(&nurse_id, :p4, &paediatrics, &nurse_staff, NULL, v);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 5. Mark a bed "clean" when it is not in CLEANING =====
DECLARE v_bed NUMBER;
BEGIN
    SELECT MIN(bed_id) INTO v_bed FROM beds WHERE bed_status = 'AVAILABLE';
    pkg_bed_management.mark_bed_clean(&nurse_id, v_bed, &nurse_staff);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 6. Set an alert threshold of 150% =====
BEGIN
    pkg_bed_management.set_alert_threshold(&admin_id, &medical, 150);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 7. Put a bed in a status that does not exist (check constraint) =====
BEGIN
    UPDATE beds SET bed_status = 'BROKEN' WHERE ROWNUM = 1;
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED - this should not happen');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 8. A patient waiting for a bed is admitted directly: the waiting request closes itself =====
DECLARE
    v_patient NUMBER; v_request NUMBER; v_admission NUMBER;
    v_status  VARCHAR2(20); v_note VARCHAR2(500);
BEGIN
    pkg_bed_management.register_patient(&recep_id, 'PROOF-RULE-8', 'Rose', 'Eight', DATE '1993-06-01', 'FEMALE', NULL, v_patient);
    pkg_bed_management.create_admission_request(&recep_id, v_patient, &surgical, 'URGENT', v_request);
    pkg_bed_management.admit_patient(&nurse_id, v_patient, &medical, &nurse_staff, NULL, v_admission);
    SELECT request_status, review_note INTO v_status, v_note FROM admission_requests WHERE request_id = v_request;
    DBMS_OUTPUT.PUT_LINE('Request ' || v_request || ' is now ' || v_status || ': ' || v_note);
END;
/

ROLLBACK;
PROMPT
PROMPT ROLLBACK done: all test changes were undone.
