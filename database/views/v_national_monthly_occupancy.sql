-- National occupancy per month and care level (for trend charts).
-- Occupancy is weighted: total occupied bed-days / total available bed-days.
CREATE OR REPLACE VIEW v_national_monthly_occupancy AS
SELECT stat_year,
       stat_month,
       period_start,
       care_level,
       COUNT(*) AS wards_reporting,
       ROUND(SUM(avg_available_beds)) AS avg_beds_available,
       ROUND(SUM(occupied_bed_days) / SUM(available_bed_days) * 100, 2) AS occupancy_pct
  FROM v_rem20_monthly
 WHERE usable_for_analysis = 'Y'
 GROUP BY stat_year, stat_month, period_start, care_level;
