-- Q5: What occupancy is predicted for next month, and which wards will cross 85 %?
CREATE OR REPLACE VIEW v_q5_occupancy_forecast AS
SELECT f.target_year,
       f.target_month,
       f.hospital_code,
       h.hospital_name,
       hs.sss_name AS health_service,
       f.area_code,
       a.area_name_en AS ward_type,
       a.care_level,
       f.forecast_method,
       f.predicted_occupancy_pct,
       CASE WHEN f.predicted_occupancy_pct >= 85 THEN 'Y' ELSE 'N' END AS predicted_high_occupancy,
       f.created_at
  FROM occupancy_forecasts f
  JOIN hospitals h ON h.hospital_code = f.hospital_code
  JOIN health_services hs ON hs.sss_code = h.sss_code
  JOIN functional_areas a ON a.area_code = f.area_code
 WHERE f.actual_occupancy_pct IS NULL;
