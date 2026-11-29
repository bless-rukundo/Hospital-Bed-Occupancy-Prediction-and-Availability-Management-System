-- Q4: Which ward types have the highest mortality and the longest average stay? (per year)
CREATE OR REPLACE VIEW v_q4_ward_type_outcomes AS
SELECT stat_year,
       area_code,
       ward_type,
       care_level,
       COUNT(DISTINCT hospital_code) AS hospitals,
       SUM(discharges) AS discharges,
       SUM(deaths) AS deaths,
       ROUND(SUM(deaths) / NULLIF(SUM(discharges), 0) * 100, 2) AS mortality_pct,
       ROUND(SUM(stay_days) / NULLIF(SUM(discharges), 0), 2) AS avg_length_of_stay_days,
       ROUND(SUM(occupied_bed_days) / SUM(available_bed_days) * 100, 2) AS occupancy_pct
  FROM v_rem20_monthly
 WHERE usable_for_analysis = 'Y'
 GROUP BY stat_year, area_code, ward_type, care_level;
