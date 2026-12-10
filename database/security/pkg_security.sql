-- Central authorization. Every public operational procedure calls assert_role.
-- assert_role also remembers who passed the check, so triggers (for example the bed
-- history trigger) can record which user and staff member made a change.
CREATE OR REPLACE PACKAGE pkg_security AS
    PROCEDURE assert_role (
        p_user_id       IN app_users.user_id%TYPE,
        p_required_role IN user_roles.role_name%TYPE
    );

    -- The user / staff member who last passed assert_role in this session (NULL if none).
    FUNCTION current_user_id  RETURN app_users.user_id%TYPE;
    FUNCTION current_staff_id RETURN staff.staff_id%TYPE;

    -- ===== Login =====
    c_max_failed_logins CONSTANT PLS_INTEGER := 5;   -- wrong passwords in a row before the account locks
    c_session_hours     CONSTANT PLS_INTEGER := 8;   -- a login lasts one working shift
    c_min_password_len  CONSTANT PLS_INTEGER := 8;

    -- Checks username + password. p_token is a random value made by the API (at least 32
    -- characters); only its hash is stored. On success: o_user_id is set and a session starts.
    -- On failure: o_user_id is NULL, o_error says why, and the failure is still saved
    -- (failed-login counter, lock after 5, audit row) - that is why this does not raise.
    PROCEDURE login (
        p_username IN  app_users.username%TYPE,
        p_password IN  VARCHAR2,
        p_token    IN  VARCHAR2,
        o_user_id  OUT app_users.user_id%TYPE,
        o_error    OUT VARCHAR2
    );

    -- Ends the session of this token (nothing happens if it is already ended).
    PROCEDURE logout (p_token IN VARCHAR2);

    -- The user who owns a valid session. Raises -20026 if the token is unknown, ended or
    -- expired, or the user has since been deactivated or locked.
    FUNCTION session_user_id (p_token IN VARCHAR2) RETURN app_users.user_id%TYPE;

    -- ADMINISTRATOR: sets a user's password. Also unlocks the account and ends its sessions.
    PROCEDURE set_password (
        p_admin_user_id IN app_users.user_id%TYPE,
        p_user_id       IN app_users.user_id%TYPE,
        p_new_password  IN VARCHAR2
    );

    -- ===== ADMINISTRATOR: application user management =====
    -- Creates the staff record, the login and its first role in one step.
    PROCEDURE create_user (
        p_admin_user_id   IN app_users.user_id%TYPE,
        p_employee_number IN staff.employee_number%TYPE,
        p_first_name      IN staff.first_name%TYPE,
        p_last_name       IN staff.last_name%TYPE,
        p_role_name       IN user_roles.role_name%TYPE,
        p_username        IN app_users.username%TYPE,
        p_department_id   IN staff.department_id%TYPE DEFAULT NULL,
        p_new_user_id     OUT app_users.user_id%TYPE,
        p_password        IN VARCHAR2 DEFAULT NULL   -- first password (can also be set later)
    );

    -- p_active = 'N' deactivates (the user can no longer act), 'Y' reactivates.
    PROCEDURE set_user_active (
        p_admin_user_id IN app_users.user_id%TYPE,
        p_user_id       IN app_users.user_id%TYPE,
        p_active        IN app_users.active_flag%TYPE
    );

    PROCEDURE assign_role (
        p_admin_user_id IN app_users.user_id%TYPE,
        p_user_id       IN app_users.user_id%TYPE,
        p_role_name     IN user_roles.role_name%TYPE
    );
END pkg_security;
/

CREATE OR REPLACE PACKAGE BODY pkg_security AS
    g_user_id  app_users.user_id%TYPE;
    g_staff_id staff.staff_id%TYPE;

    PROCEDURE assert_role (
        p_user_id       IN app_users.user_id%TYPE,
        p_required_role IN user_roles.role_name%TYPE
    ) AS
        v_active     app_users.active_flag%TYPE;
        v_staff_id   app_users.staff_id%TYPE;
        v_role_count PLS_INTEGER;
    BEGIN
        -- Forget the previous user first, so a failed check never leaves an old identity behind.
        g_user_id  := NULL;
        g_staff_id := NULL;

        SELECT active_flag, staff_id INTO v_active, v_staff_id
          FROM app_users
         WHERE user_id = p_user_id;

        IF v_active <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20020, 'Access denied: this user account is inactive.');
        END IF;

        SELECT COUNT(*) INTO v_role_count
          FROM user_roles
         WHERE user_id = p_user_id
           AND role_name = p_required_role;

        IF v_role_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20021,
                'Access denied: ' || p_required_role || ' role is required for this action.');
        END IF;

        g_user_id  := p_user_id;
        g_staff_id := v_staff_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20022, 'Access denied: user account was not found.');
    END assert_role;

    FUNCTION current_user_id RETURN app_users.user_id%TYPE IS
    BEGIN
        RETURN g_user_id;
    END current_user_id;

    FUNCTION current_staff_id RETURN staff.staff_id%TYPE IS
    BEGIN
        RETURN g_staff_id;
    END current_staff_id;

    -- ===================== LOGIN =====================

    -- SHA-256 of a text, as 64 hex characters. STANDARD_HASH is a SQL function, so it runs
    -- through a SELECT (DBMS_CRYPTO is not granted to this schema).
    FUNCTION sha256 (p_text IN VARCHAR2) RETURN VARCHAR2 IS
        v_hash VARCHAR2(64);
    BEGIN
        SELECT RAWTOHEX(STANDARD_HASH(p_text, 'SHA256')) INTO v_hash FROM dual;
        RETURN v_hash;
    END sha256;

    -- Password hash: salt + password, hashed 1000 times. The salt (different for every user)
    -- makes two equal passwords give different hashes; repeating makes guessing slow.
    FUNCTION hash_password (p_password IN VARCHAR2, p_salt IN VARCHAR2) RETURN VARCHAR2 IS
        v_hash VARCHAR2(64) := sha256(p_salt || p_password);
    BEGIN
        FOR i IN 2 .. 1000 LOOP
            v_hash := sha256(v_hash || p_salt);
        END LOOP;
        RETURN v_hash;
    END hash_password;

    PROCEDURE check_token (p_token IN VARCHAR2) IS
    BEGIN
        IF p_token IS NULL OR LENGTH(p_token) < 32 THEN
            RAISE_APPLICATION_ERROR(-20028, 'Invalid session token.');
        END IF;
    END check_token;

    PROCEDURE write_audit (
        p_user_id IN app_users.user_id%TYPE,
        p_entity  IN NUMBER,
        p_action  IN audit_log.action_name%TYPE,
        p_details IN VARCHAR2
    ) IS
    BEGIN
        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'APP_USERS', p_entity, p_action, SUBSTR(p_details, 1, 1000));
    END write_audit;

    -- Ends every open session of a user (password change, deactivation).
    PROCEDURE end_sessions (p_user_id IN app_users.user_id%TYPE) IS
    BEGIN
        UPDATE user_sessions
           SET ended_at = SYSTIMESTAMP
         WHERE user_id = p_user_id
           AND ended_at IS NULL;
    END end_sessions;

    PROCEDURE login (
        p_username IN  app_users.username%TYPE,
        p_password IN  VARCHAR2,
        p_token    IN  VARCHAR2,
        o_user_id  OUT app_users.user_id%TYPE,
        o_error    OUT VARCHAR2
    ) IS
        e_unknown_user   EXCEPTION;
        e_wrong_password EXCEPTION;
        e_locked         EXCEPTION;
        e_no_password    EXCEPTION;
        e_inactive       EXCEPTION;

        v_user       app_users%ROWTYPE;
        v_username   app_users.username%TYPE := LOWER(TRIM(p_username));
        v_token_hash user_sessions.token_hash%TYPE;
    BEGIN
        o_user_id := NULL;
        o_error   := NULL;
        check_token(p_token);

        BEGIN
            SELECT * INTO v_user FROM app_users WHERE username = v_username FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN RAISE e_unknown_user;
        END;

        -- Order matters: a locked account is refused before the password is even checked,
        -- and "inactive" is only revealed to someone who knows the password.
        IF v_user.locked_flag = 'Y' THEN
            RAISE e_locked;
        END IF;
        IF v_user.password_hash IS NULL THEN
            RAISE e_no_password;
        END IF;
        IF p_password IS NULL
           OR hash_password(p_password, v_user.password_salt) <> v_user.password_hash THEN
            RAISE e_wrong_password;
        END IF;
        IF v_user.active_flag <> 'Y' THEN
            RAISE e_inactive;
        END IF;

        -- Success: reset the counter and start a session.
        UPDATE app_users
           SET failed_login_count = 0,
               last_login_at      = SYSTIMESTAMP
         WHERE user_id = v_user.user_id;

        -- (private functions cannot be called inside SQL, so the hash is computed first)
        v_token_hash := sha256(p_token);
        INSERT INTO user_sessions (user_id, token_hash, expires_at)
        VALUES (v_user.user_id, v_token_hash, SYSTIMESTAMP + NUMTODSINTERVAL(c_session_hours, 'HOUR'));

        write_audit(v_user.user_id, v_user.user_id, 'LOGIN', v_username || ' logged in');
        o_user_id := v_user.user_id;
    EXCEPTION
        WHEN e_unknown_user THEN
            -- Same message as a wrong password: the screen never tells which one was wrong.
            o_error := 'Wrong username or password.';
            write_audit(NULL, 0, 'LOGIN_FAILED', 'Unknown username: ' || SUBSTR(v_username, 1, 60));
        WHEN e_wrong_password THEN
            UPDATE app_users
               SET failed_login_count = failed_login_count + 1,
                   locked_flag = CASE WHEN failed_login_count + 1 >= c_max_failed_logins
                                      THEN 'Y' ELSE locked_flag END
             WHERE user_id = v_user.user_id
            RETURNING failed_login_count, locked_flag
                 INTO v_user.failed_login_count, v_user.locked_flag;
            o_error := 'Wrong username or password.';
            write_audit(NULL, v_user.user_id, 'LOGIN_FAILED',
                        v_username || ': wrong password (' || v_user.failed_login_count || ' of '
                        || c_max_failed_logins || ')'
                        || CASE WHEN v_user.locked_flag = 'Y' THEN ', account LOCKED' END);
        WHEN e_locked THEN
            o_error := 'This account is locked after ' || c_max_failed_logins
                       || ' wrong passwords. Ask an administrator to set a new password.';
            write_audit(NULL, v_user.user_id, 'LOGIN_FAILED', v_username || ': account is locked');
        WHEN e_no_password THEN
            o_error := 'No password has been set for this account. Ask an administrator.';
            write_audit(NULL, v_user.user_id, 'LOGIN_FAILED', v_username || ': no password set');
        WHEN e_inactive THEN
            o_error := 'This account is inactive. Ask an administrator.';
            write_audit(NULL, v_user.user_id, 'LOGIN_FAILED', v_username || ': account is inactive');
    END login;

    PROCEDURE logout (p_token IN VARCHAR2) IS
        v_user_id    app_users.user_id%TYPE;
        v_token_hash user_sessions.token_hash%TYPE;
    BEGIN
        check_token(p_token);
        v_token_hash := sha256(p_token);
        UPDATE user_sessions
           SET ended_at = SYSTIMESTAMP
         WHERE token_hash = v_token_hash
           AND ended_at IS NULL
        RETURNING user_id INTO v_user_id;

        IF v_user_id IS NOT NULL THEN
            write_audit(v_user_id, v_user_id, 'LOGOUT', NULL);
        END IF;
    END logout;

    FUNCTION session_user_id (p_token IN VARCHAR2) RETURN app_users.user_id%TYPE IS
        v_user_id    app_users.user_id%TYPE;
        v_token_hash user_sessions.token_hash%TYPE;
    BEGIN
        check_token(p_token);
        v_token_hash := sha256(p_token);
        SELECT s.user_id INTO v_user_id
          FROM user_sessions s
          JOIN app_users u ON u.user_id = s.user_id
         WHERE s.token_hash = v_token_hash
           AND s.ended_at IS NULL
           AND s.expires_at > SYSTIMESTAMP
           AND u.active_flag = 'Y'
           AND u.locked_flag = 'N';
        RETURN v_user_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20026, 'Your session has ended or expired. Please log in again.');
    END session_user_id;

    -- Stores a new salted hash; used by set_password and create_user.
    PROCEDURE store_password (p_user_id IN app_users.user_id%TYPE, p_password IN VARCHAR2) IS
        v_salt app_users.password_salt%TYPE := RAWTOHEX(SYS_GUID());
        v_hash app_users.password_hash%TYPE;
    BEGIN
        IF p_password IS NULL OR LENGTH(p_password) < c_min_password_len THEN
            RAISE_APPLICATION_ERROR(-20027,
                'The password must have at least ' || c_min_password_len || ' characters.');
        END IF;
        v_hash := hash_password(p_password, v_salt);
        UPDATE app_users
           SET password_salt      = v_salt,
               password_hash      = v_hash,
               failed_login_count = 0,
               locked_flag        = 'N'
         WHERE user_id = p_user_id;
    END store_password;

    -- ===================== ADMINISTRATOR =====================

    PROCEDURE check_role_name (p_role_name IN user_roles.role_name%TYPE) IS
    BEGIN
        IF p_role_name IS NULL OR p_role_name NOT IN ('RECEPTIONIST', 'NURSE', 'DOCTOR', 'ADMINISTRATOR') THEN
            RAISE_APPLICATION_ERROR(-20040, 'Role must be RECEPTIONIST, NURSE, DOCTOR or ADMINISTRATOR.');
        END IF;
    END check_role_name;

    PROCEDURE check_user_exists (p_user_id IN app_users.user_id%TYPE) IS
        v_count PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v_count FROM app_users WHERE user_id = p_user_id;
        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20045, 'User ' || p_user_id || ' does not exist.');
        END IF;
    END check_user_exists;

    PROCEDURE create_user (
        p_admin_user_id   IN app_users.user_id%TYPE,
        p_employee_number IN staff.employee_number%TYPE,
        p_first_name      IN staff.first_name%TYPE,
        p_last_name       IN staff.last_name%TYPE,
        p_role_name       IN user_roles.role_name%TYPE,
        p_username        IN app_users.username%TYPE,
        p_department_id   IN staff.department_id%TYPE DEFAULT NULL,
        p_new_user_id     OUT app_users.user_id%TYPE,
        p_password        IN VARCHAR2 DEFAULT NULL
    ) AS
        v_role     user_roles.role_name%TYPE := UPPER(TRIM(p_role_name));
        v_staff_id staff.staff_id%TYPE;
        v_count    PLS_INTEGER;
    BEGIN
        SAVEPOINT before_create_user;
        assert_role(p_admin_user_id, 'ADMINISTRATOR');
        check_role_name(v_role);

        IF TRIM(p_employee_number) IS NULL OR TRIM(p_first_name) IS NULL
           OR TRIM(p_last_name) IS NULL OR TRIM(p_username) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20041, 'Employee number, first name, last name and username are required.');
        END IF;
        IF p_department_id IS NOT NULL THEN
            SELECT COUNT(*) INTO v_count FROM departments WHERE department_id = p_department_id;
            IF v_count = 0 THEN
                RAISE_APPLICATION_ERROR(-20006, 'Department ' || p_department_id || ' does not exist.');
            END IF;
        END IF;

        INSERT INTO staff (department_id, employee_number, first_name, last_name, staff_role)
        VALUES (p_department_id, TRIM(p_employee_number), TRIM(p_first_name), TRIM(p_last_name), v_role)
        RETURNING staff_id INTO v_staff_id;

        INSERT INTO app_users (staff_id, username)
        VALUES (v_staff_id, LOWER(TRIM(p_username)))
        RETURNING user_id INTO p_new_user_id;

        INSERT INTO user_roles (user_id, role_name, assigned_by_id)
        VALUES (p_new_user_id, v_role, p_admin_user_id);

        IF p_password IS NOT NULL THEN
            store_password(p_new_user_id, p_password);
        END IF;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_admin_user_id, 'APP_USERS', p_new_user_id, 'CREATE_USER',
                'Created ' || LOWER(TRIM(p_username)) || ' (' || TRIM(p_employee_number) || ') with role ' || v_role);
    EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN
            ROLLBACK TO before_create_user;
            RAISE_APPLICATION_ERROR(-20042, 'Employee number or username already exists.');
        WHEN OTHERS THEN
            ROLLBACK TO before_create_user;
            RAISE;
    END create_user;

    PROCEDURE set_user_active (
        p_admin_user_id IN app_users.user_id%TYPE,
        p_user_id       IN app_users.user_id%TYPE,
        p_active        IN app_users.active_flag%TYPE
    ) AS
        v_active app_users.active_flag%TYPE := UPPER(p_active);
    BEGIN
        SAVEPOINT before_set_active;
        assert_role(p_admin_user_id, 'ADMINISTRATOR');

        IF v_active IS NULL OR v_active NOT IN ('Y', 'N') THEN
            RAISE_APPLICATION_ERROR(-20043, 'Active flag must be Y or N.');
        END IF;
        IF p_user_id = p_admin_user_id AND v_active = 'N' THEN
            RAISE_APPLICATION_ERROR(-20044, 'You cannot deactivate your own account.');
        END IF;
        check_user_exists(p_user_id);

        UPDATE app_users SET active_flag = v_active WHERE user_id = p_user_id;
        IF v_active = 'N' THEN
            end_sessions(p_user_id);   -- a deactivated user is logged out at once
        END IF;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_admin_user_id, 'APP_USERS', p_user_id,
                CASE v_active WHEN 'Y' THEN 'ACTIVATE_USER' ELSE 'DEACTIVATE_USER' END, NULL);
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_set_active;
            RAISE;
    END set_user_active;

    PROCEDURE set_password (
        p_admin_user_id IN app_users.user_id%TYPE,
        p_user_id       IN app_users.user_id%TYPE,
        p_new_password  IN VARCHAR2
    ) AS
    BEGIN
        SAVEPOINT before_set_password;
        assert_role(p_admin_user_id, 'ADMINISTRATOR');
        check_user_exists(p_user_id);

        store_password(p_user_id, p_new_password);   -- also unlocks the account
        end_sessions(p_user_id);                      -- old logins stop working

        -- The password is never written to the audit log.
        write_audit(p_admin_user_id, p_user_id, 'SET_PASSWORD', 'Password set; account unlocked');
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_set_password;
            RAISE;
    END set_password;

    PROCEDURE assign_role (
        p_admin_user_id IN app_users.user_id%TYPE,
        p_user_id       IN app_users.user_id%TYPE,
        p_role_name     IN user_roles.role_name%TYPE
    ) AS
        v_role user_roles.role_name%TYPE := UPPER(TRIM(p_role_name));
    BEGIN
        SAVEPOINT before_assign_role;
        assert_role(p_admin_user_id, 'ADMINISTRATOR');
        check_role_name(v_role);
        check_user_exists(p_user_id);

        INSERT INTO user_roles (user_id, role_name, assigned_by_id)
        VALUES (p_user_id, v_role, p_admin_user_id);

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_admin_user_id, 'APP_USERS', p_user_id, 'ASSIGN_ROLE', v_role);
    EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN
            ROLLBACK TO before_assign_role;
            RAISE_APPLICATION_ERROR(-20046, 'User ' || p_user_id || ' already has the ' || v_role || ' role.');
        WHEN OTHERS THEN
            ROLLBACK TO before_assign_role;
            RAISE;
    END assign_role;
END pkg_security;
/

SHOW ERRORS PACKAGE
SHOW ERRORS PACKAGE BODY
