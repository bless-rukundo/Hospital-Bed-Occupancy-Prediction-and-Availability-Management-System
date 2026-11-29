-- Demonstration-only: link the three demo departments to real REM-20 wards of
-- Hospital Regional Dr. Juan Noé Crevani (Arica, code 101100), so forecasts made from real
-- history can raise alerts in the live system.
-- Run after seed_demo_data.sql and after the REM-20 load.

UPDATE departments SET hospital_code = '101100', area_code = '402' WHERE department_name = 'Medical';
UPDATE departments SET hospital_code = '101100', area_code = '404' WHERE department_name = 'Surgical';
UPDATE departments SET hospital_code = '101100', area_code = '410' WHERE department_name = 'Paediatrics';
COMMIT;

SELECT d.department_name, d.alert_threshold_pct, h.hospital_name, a.area_name_en
  FROM departments d
  JOIN hospitals h ON h.hospital_code = d.hospital_code
  JOIN functional_areas a ON a.area_code = d.area_code
 ORDER BY d.department_name;
