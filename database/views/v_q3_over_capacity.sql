-- Q3: Which wards run over 100 % occupancy most often (all years)?
CREATE OR REPLACE VIEW v_q3_over_capacity AS
SELECT hospital_code,
       hospital_name,
       health_service,
       area_code,
       ward_type,
       care_level,
       COUNT(*) AS months_reported,
       SUM(CASE WHEN occupancy_pct > 100 THEN 1 ELSE 0 END) AS months_over_100,
       ROUND(SUM(CASE WHEN occupancy_pct > 100 THEN 1 ELSE 0 END) / COUNT(*) * 100, 1) AS pct_months_over_100,
       MAX(occupancy_pct) AS max_occupancy_pct
  FROM v_rem20_monthly
 WHERE usable_for_analysis = 'Y'
 GROUP BY hospital_code, hospital_name, health_service, area_code, ward_type, care_level;
