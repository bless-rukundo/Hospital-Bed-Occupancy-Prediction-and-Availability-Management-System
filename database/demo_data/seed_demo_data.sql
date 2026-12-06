-- Demonstration-only data: the demo nurse, one patient, and the small Paediatrics department.
-- The rooms and beds of General Medicine, Surgery, ICU and Emergency are NOT typed in here:
-- build_rooms_from_kaggle.sql creates them from the Kaggle bed counts (run it next).
-- Paediatrics is not a Kaggle service; it is kept as a demo ward (1 room, 2 beds) so the
-- age rule (an adult cannot be admitted to a children's ward) can be shown.

INSERT INTO departments (department_name, alert_threshold_pct) VALUES ('General Medicine', 85);
INSERT INTO departments (department_name, alert_threshold_pct) VALUES ('Surgery', 80);
INSERT INTO departments (department_name, alert_threshold_pct) VALUES ('Paediatrics', 85);

INSERT INTO rooms (department_id, room_number, room_type)
SELECT department_id, 'P-301', 'GENERAL' FROM departments WHERE department_name = 'Paediatrics';

INSERT INTO beds (room_id, bed_code)
SELECT room_id, 'P301-A' FROM rooms WHERE room_number = 'P-301';
INSERT INTO beds (room_id, bed_code)
SELECT room_id, 'P301-B' FROM rooms WHERE room_number = 'P-301';

INSERT INTO staff (department_id, employee_number, first_name, last_name, staff_role)
SELECT department_id, 'N-001', 'Aline', 'Uwase', 'NURSE' FROM departments WHERE department_name = 'General Medicine';

INSERT INTO app_users (staff_id, username)
SELECT staff_id, 'aline.nurse' FROM staff WHERE employee_number = 'N-001';

INSERT INTO user_roles (user_id, role_name)
SELECT user_id, 'NURSE' FROM app_users WHERE username = 'aline.nurse';

INSERT INTO patients (hospital_number, first_name, last_name, date_of_birth, sex)
VALUES ('DEMO-0001', 'Jean', 'Mugisha', DATE '1988-05-12', 'MALE');

COMMIT;

-- Next: @demo_data/build_rooms_from_kaggle.sql, then @demo_data/link_demo_departments.sql
