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
        p_new_user_id     OUT app_users.user_id%TYPE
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
        p_new_user_id     OUT app_users.user_id%TYPE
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

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_admin_user_id, 'APP_USERS', p_user_id,
                CASE v_active WHEN 'Y' THEN 'ACTIVATE_USER' ELSE 'DEACTIVATE_USER' END, NULL);
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_set_active;
            RAISE;
    END set_user_active;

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
