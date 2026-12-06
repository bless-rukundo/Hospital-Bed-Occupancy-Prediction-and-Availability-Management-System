-- Shared setup for the proof scripts: output settings and the demo users, staff and wards.
-- IDs are looked up by name, so the scripts work on any install.
SET SERVEROUTPUT ON SIZE UNLIMITED
SET FEEDBACK OFF VERIFY OFF LINESIZE 200 PAGESIZE 100 TRIMOUT ON
ROLLBACK;

COLUMN admin_id    NEW_VALUE admin_id    NOPRINT
COLUMN nurse_id    NEW_VALUE nurse_id    NOPRINT
COLUMN recep_id    NEW_VALUE recep_id    NOPRINT
COLUMN doctor_id   NEW_VALUE doctor_id   NOPRINT
COLUMN nurse_staff NEW_VALUE nurse_staff NOPRINT
SELECT MAX(CASE WHEN username = 'data.admin'  THEN user_id END)  AS admin_id,
       MAX(CASE WHEN username = 'aline.nurse' THEN user_id END)  AS nurse_id,
       MAX(CASE WHEN username = 'grace.recep' THEN user_id END)  AS recep_id,
       MAX(CASE WHEN username = 'eric.doctor' THEN user_id END)  AS doctor_id,
       MAX(CASE WHEN username = 'aline.nurse' THEN staff_id END) AS nurse_staff
  FROM app_users;

COLUMN medical     NEW_VALUE medical     NOPRINT
COLUMN surgical    NEW_VALUE surgical    NOPRINT
COLUMN paediatrics NEW_VALUE paediatrics NOPRINT
SELECT MAX(CASE WHEN department_name = 'General Medicine' THEN department_id END) AS medical,
       MAX(CASE WHEN department_name = 'Surgery'          THEN department_id END) AS surgical,
       MAX(CASE WHEN department_name = 'Paediatrics'      THEN department_id END) AS paediatrics
  FROM departments;
