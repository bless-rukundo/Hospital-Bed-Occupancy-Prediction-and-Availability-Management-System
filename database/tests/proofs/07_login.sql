-- PROOF 7: login with password, account lock after 5 wrong passwords, sessions, logout,
-- inactive users refused. Everything is undone with ROLLBACK at the end
-- (the demo passwords and accounts are exactly as before).
@@_setup.sql
COLUMN username  FORMAT A14
COLUMN action    FORMAT A16
COLUMN details   FORMAT A70

-- Remember where the audit log stands, so step 8 shows only this proof's rows.
COLUMN start_audit NEW_VALUE start_audit NOPRINT
SELECT NVL(MAX(audit_id), 0) AS start_audit FROM audit_log;

-- Tokens normally come from the website/API (random). Here: fixed test values.
DEFINE tok1 = 'proof-token-one-0123456789abcdefghijklmnop'
DEFINE tok2 = 'proof-token-two-0123456789abcdefghijklmnop'
DEFINE tok3 = 'proof-token-three-0123456789abcdefghijklmn'

PROMPT
PROMPT ===== 0. The administrator gives the nurse a known password for this proof =====
BEGIN
    pkg_security.set_password(&admin_id, &nurse_id, 'ProofPass-2026');
    DBMS_OUTPUT.PUT_LINE('Password set. Stored: only a salted hash, never the password:');
END;
/
SELECT username, password_salt, SUBSTR(password_hash, 1, 24) || '...' AS password_hash
  FROM app_users WHERE user_id = &nurse_id;

PROMPT
PROMPT ===== 1. Correct password: login works and the session knows the user =====
DECLARE
    v_user NUMBER; v_error VARCHAR2(400);
BEGIN
    pkg_security.login('aline.nurse', 'ProofPass-2026', '&tok1', v_user, v_error);
    DBMS_OUTPUT.PUT_LINE('login -> user ' || v_user || NVL2(v_error, ', error: ' || v_error, ''));
    DBMS_OUTPUT.PUT_LINE('session_user_id(token) -> ' || pkg_security.session_user_id('&tok1'));
END;
/

PROMPT
PROMPT ===== 2. Five wrong passwords: the fifth locks the account =====
DECLARE
    v_user NUMBER; v_error VARCHAR2(400); v_count NUMBER; v_locked CHAR(1);
BEGIN
    FOR i IN 1 .. 5 LOOP
        pkg_security.login('aline.nurse', 'wrong-' || i, '&tok2', v_user, v_error);
        SELECT failed_login_count, locked_flag INTO v_count, v_locked FROM app_users WHERE user_id = &nurse_id;
        DBMS_OUTPUT.PUT_LINE('try ' || i || ': ' || v_error || '  (failed=' || v_count || ', locked=' || v_locked || ')');
    END LOOP;
END;
/

PROMPT
PROMPT ===== 3. Locked: even the CORRECT password is refused, and the open session stops working =====
DECLARE
    v_user NUMBER; v_error VARCHAR2(400);
BEGIN
    pkg_security.login('aline.nurse', 'ProofPass-2026', '&tok2', v_user, v_error);
    DBMS_OUTPUT.PUT_LINE('login -> ' || NVL(TO_CHAR(v_user), 'REFUSED: ' || v_error));
    BEGIN
        DBMS_OUTPUT.PUT_LINE('session -> user ' || pkg_security.session_user_id('&tok1') || '  NOT BLOCKED');
    EXCEPTION
        WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('session -> BLOCKED: ' || SQLERRM);
    END;
END;
/

PROMPT
PROMPT ===== 4. Only an ADMINISTRATOR can set a password: the doctor tries, then the admin =====
DECLARE
    v_user NUMBER; v_error VARCHAR2(400);
BEGIN
    BEGIN
        pkg_security.set_password(&doctor_id, &nurse_id, 'DoctorTry-2026');
        DBMS_OUTPUT.PUT_LINE('doctor -> NOT BLOCKED - this should not happen');
    EXCEPTION
        WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('doctor -> BLOCKED: ' || SQLERRM);
    END;
    BEGIN
        pkg_security.set_password(&admin_id, &nurse_id, 'short');
        DBMS_OUTPUT.PUT_LINE('short password -> NOT BLOCKED - this should not happen');
    EXCEPTION
        WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('short password -> BLOCKED: ' || SQLERRM);
    END;
    pkg_security.set_password(&admin_id, &nurse_id, 'NewProofPass-2026');
    pkg_security.login('aline.nurse', 'NewProofPass-2026', '&tok2', v_user, v_error);
    DBMS_OUTPUT.PUT_LINE('admin set a new password (account unlocked) -> login: user ' || v_user);
END;
/

PROMPT
PROMPT ===== 5. Logout: the token no longer works =====
BEGIN
    pkg_security.logout('&tok2');
    DBMS_OUTPUT.PUT_LINE('session -> user ' || pkg_security.session_user_id('&tok2') || '  NOT BLOCKED');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('after logout -> BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 6. Inactive user: logged out at once and cannot log in, even with the right password =====
DECLARE
    v_user NUMBER; v_error VARCHAR2(400);
BEGIN
    pkg_security.login('aline.nurse', 'NewProofPass-2026', '&tok3', v_user, v_error);
    DBMS_OUTPUT.PUT_LINE('logged in again -> user ' || v_user);
    pkg_security.set_user_active(&admin_id, &nurse_id, 'N');
    BEGIN
        DBMS_OUTPUT.PUT_LINE('session -> user ' || pkg_security.session_user_id('&tok3') || '  NOT BLOCKED');
    EXCEPTION
        WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('session after deactivation -> BLOCKED: ' || SQLERRM);
    END;
    pkg_security.login('aline.nurse', 'NewProofPass-2026', 'proof-token-four-0123456789abcdefghijklm', v_user, v_error);
    DBMS_OUTPUT.PUT_LINE('login -> ' || NVL(TO_CHAR(v_user), 'REFUSED: ' || v_error));
END;
/

PROMPT
PROMPT ===== 7. Unknown username: same message as a wrong password (no hint which one was wrong) =====
DECLARE
    v_user NUMBER; v_error VARCHAR2(400);
BEGIN
    pkg_security.login('nobody.here', 'whatever123', 'proof-token-five-0123456789abcdefghijklm', v_user, v_error);
    DBMS_OUTPUT.PUT_LINE('login -> ' || NVL(TO_CHAR(v_user), 'REFUSED: ' || v_error));
END;
/

PROMPT
PROMPT ===== 8. Everything above is in the audit log (no password is ever written there) =====
SELECT a.action_name AS action, u.username, a.details
  FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
 WHERE a.action_name IN ('LOGIN', 'LOGIN_FAILED', 'LOGOUT', 'SET_PASSWORD', 'DEACTIVATE_USER')
   AND a.audit_id > &start_audit
 ORDER BY a.audit_id;

ROLLBACK;
PROMPT
PROMPT ROLLBACK done: all test changes were undone (the nurse has her demo password and is active).
