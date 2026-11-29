-- Demonstration-only: one ADMINISTRATOR account, needed to run the REM-20 data load
-- (pkg_rem20_load checks this role). Safe to run once after install.sql.

INSERT INTO staff (department_id, employee_number, first_name, last_name, staff_role)
VALUES (NULL, 'A-001', 'Data', 'Administrator', 'ADMINISTRATOR');

INSERT INTO app_users (staff_id, username)
SELECT staff_id, 'data.admin' FROM staff WHERE employee_number = 'A-001';

INSERT INTO user_roles (user_id, role_name)
SELECT user_id, 'ADMINISTRATOR' FROM app_users WHERE username = 'data.admin';

COMMIT;

SELECT u.user_id, u.username, r.role_name
  FROM app_users u JOIN user_roles r ON r.user_id = u.user_id
 WHERE u.username = 'data.admin';
