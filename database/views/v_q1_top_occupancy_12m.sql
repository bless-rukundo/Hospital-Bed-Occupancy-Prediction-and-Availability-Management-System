-- Q1: Which hospitals and wards had the highest occupancy in the last 12 months of data?
-- "Last 12 months" is counted back from the latest month in the data.
-- Only wards with at least 6 usable months are ranked, so one busy month cannot dominate.
CREATE OR REPLACE VIEW v_q1_top_occupancy_12m AS
WITH latest AS (
    SELECT MAX(stat_year * 12 + stat_month - 1) AS last_p FROM bed_monthly_stats
),
ward AS (
    SELECT m.hospital_code, m.hospital_name, m.health_service, m.area_code, m.ward_type, m.care_level,
           COUNT(*) AS months_reported,
           ROUND(AVG(m.avg_available_beds), 1) AS avg_beds,
           ROUND(SUM(m.occupied_bed_days) / SUM(m.available_bed_days) * 100, 2) AS occupancy_pct,
           SUM(CASE WHEN m.occupancy_pct > 100 THEN 1 ELSE 0 END) AS months_over_100
      FROM v_rem20_monthly m
     CROSS JOIN latest l
     WHERE m.usable_for_analysis = 'Y'
       AND m.stat_year * 12 + m.stat_month - 1 > l.last_p - 12
     GROUP BY m.hospital_code, m.hospital_name, m.health_service, m.area_code, m.ward_type, m.care_level
    HAVING COUNT(*) >= 6
)
SELECT RANK() OVER (ORDER BY occupancy_pct DESC) AS occupancy_rank, ward.*
  FROM ward;
