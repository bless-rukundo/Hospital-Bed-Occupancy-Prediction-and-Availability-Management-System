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
END pkg_security;
/

SHOW ERRORS PACKAGE
SHOW ERRORS PACKAGE BODY
