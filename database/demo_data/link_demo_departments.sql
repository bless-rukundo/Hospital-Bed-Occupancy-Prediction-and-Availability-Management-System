-- Demonstration-only: link the live departments to real REM-20 wards of
-- Hospital Regional Dr. Juan Noé Crevani (Arica, code 101100), so forecasts made from real
-- history can raise alerts in the live system, and the ward's age range applies (trigger rule 5).
-- Emergency is not linked: REM-20 has no emergency ward type, so it accepts every age.
-- Run after build_rooms_from_kaggle.sql and after the REM-20 load. Safe to run again.

UPDATE departments SET hospital_code = '101100', area_code = '402' WHERE department_name = 'General Medicine';
UPDATE departments SET hospital_code = '101100', area_code = '404' WHERE department_name = 'Surgery';
UPDATE departments SET hospital_code = '101100', area_code = '405' WHERE department_name = 'ICU';
UPDATE departments SET hospital_code = '101100', area_code = '410' WHERE department_name = 'Paediatrics';
COMMIT;

SELECT d.department_name, d.alert_threshold_pct, h.hospital_name, a.area_name_en
  FROM departments d
  JOIN hospitals h ON h.hospital_code = d.hospital_code
  JOIN functional_areas a ON a.area_code = d.area_code
 ORDER BY d.department_name;
