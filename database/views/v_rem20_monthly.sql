-- Base English view of the cleaned REM-20 data: one row per hospital, ward type and month.
-- Every other REM-20 view and the AI feature read from here, never from the raw tables.
-- USABLE_FOR_ANALYSIS = 'N' for SUSPECT (> 150 % occupancy) and OUTLIER rows.
CREATE OR REPLACE VIEW v_rem20_monthly AS
SELECT s.stat_id,
       s.stat_year,
       s.stat_month,
       TO_DATE(s.stat_year || '-' || s.stat_month || '-01', 'YYYY-MM-DD') AS period_start,
       s.hospital_code,
       h.hospital_name,
       h.sss_code,
       hs.sss_name AS health_service,
       s.area_code,
       a.area_name_en AS ward_type,
       a.care_level,
       s.occupied_bed_days,
       s.available_bed_days,
       s.avg_available_beds,
       s.occupancy_pct,
       s.stay_days,
       s.discharges,
       s.deaths,
       s.transfers,
       ROUND(s.stay_days / NULLIF(s.discharges, 0), 2) AS avg_length_of_stay_days,
       ROUND(s.deaths / NULLIF(s.discharges, 0) * 100, 2) AS mortality_pct,
       ROUND(s.discharges / NULLIF(s.avg_available_beds, 0), 2) AS bed_turnover,
       s.quality_flag,
       CASE WHEN s.quality_flag IN ('SUSPECT', 'OUTLIER') THEN 'N' ELSE 'Y' END AS usable_for_analysis
  FROM bed_monthly_stats s
  JOIN hospitals h ON h.hospital_code = s.hospital_code
  JOIN health_services hs ON hs.sss_code = h.sss_code
  JOIN functional_areas a ON a.area_code = s.area_code;
