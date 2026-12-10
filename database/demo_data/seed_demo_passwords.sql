-- Demonstration-only: fixed passwords for the four demo users, so the website login can be shown.
-- Run after the four demo users exist (the last one is created by tests/workflow_demo.sql) and,
-- on an older database, after upgrades/add_login.sql. Safe to run again: it simply sets the same passwords (and unlocks the accounts).
--
--   username      password       role
--   data.admin    Admin@2026     ADMINISTRATOR
--   aline.nurse   Nurse@2026     NURSE
--   grace.recep   Recep@2026     RECEPTIONIST
--   eric.doctor   Doctor@2026    DOCTOR
--
-- Only the salted hash is stored; the passwords above live only in this demo file.

SET SERVEROUTPUT ON

DECLARE
    v_admin app_users.user_id%TYPE;

    PROCEDURE set_for (p_username VARCHAR2, p_password VARCHAR2) IS
        v_user app_users.user_id%TYPE;
    BEGIN
        SELECT user_id INTO v_user FROM app_users WHERE username = p_username;
        pkg_security.set_password(v_admin, v_user, p_password);
        DBMS_OUTPUT.PUT_LINE('Password set for ' || p_username);
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            DBMS_OUTPUT.PUT_LINE('Skipped ' || p_username || ': user does not exist');
    END set_for;
BEGIN
    SELECT u.user_id INTO v_admin
      FROM app_users u JOIN user_roles r ON r.user_id = u.user_id
     WHERE u.username = 'data.admin' AND r.role_name = 'ADMINISTRATOR';

    set_for('data.admin',  'Admin@2026');
    set_for('aline.nurse', 'Nurse@2026');
    set_for('grace.recep', 'Recep@2026');
    set_for('eric.doctor', 'Doctor@2026');
    COMMIT;
END;
/

SELECT username, CASE WHEN password_hash IS NOT NULL THEN 'Y' ELSE 'N' END AS has_password,
       locked_flag, active_flag
  FROM app_users
 ORDER BY user_id;
