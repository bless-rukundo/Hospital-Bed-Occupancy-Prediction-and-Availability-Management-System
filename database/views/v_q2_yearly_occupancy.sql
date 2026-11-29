-- Q2: How did occupancy change year by year for each care level (e.g. ICU, including COVID 2020-21)?
-- COMPLETE_YEAR = 'N' marks a year that does not have all 12 months yet (2026).
CREATE OR REPLACE VIEW v_q2_yearly_occupancy AS
SELECT stat_year,
       care_level,
       COUNT(DISTINCT stat_month) AS months_in_data,
       CASE WHEN COUNT(DISTINCT stat_month) = 12 THEN 'Y' ELSE 'N' END AS complete_year,
       COUNT(DISTINCT hospital_code) AS hospitals,
       ROUND(SUM(occupied_bed_days) / SUM(available_bed_days) * 100, 2) AS occupancy_pct,
       SUM(discharges) AS discharges,
       ROUND(SUM(deaths) / NULLIF(SUM(discharges), 0) * 100, 2) AS mortality_pct
  FROM v_rem20_monthly
 WHERE usable_for_analysis = 'Y'
 GROUP BY stat_year, care_level;
