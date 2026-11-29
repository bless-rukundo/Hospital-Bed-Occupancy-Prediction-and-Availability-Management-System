-- Kaggle findings per service: bed demand, refusals, satisfaction, morale and patient stays.
CREATE OR REPLACE VIEW v_kaggle_service_demand AS
SELECT w.service,
       COUNT(*)                                                        AS weeks,
       ROUND(AVG(w.available_beds), 1)                                 AS avg_available_beds,
       SUM(w.patients_requested)                                       AS patients_requested,
       SUM(w.patients_admitted)                                        AS patients_admitted,
       SUM(w.patients_refused)                                         AS patients_refused,
       ROUND(100 * SUM(w.patients_refused) / NULLIF(SUM(w.patients_requested), 0), 1) AS refusal_pct,
       SUM(CASE WHEN w.patients_refused > 0 THEN 1 ELSE 0 END)         AS weeks_with_refusals,
       ROUND(AVG(w.patient_satisfaction), 1)                           AS avg_patient_satisfaction,
       ROUND(AVG(w.staff_morale), 1)                                   AS avg_staff_morale,
       s.stays                                                         AS patient_stays,
       s.avg_length_of_stay_days,
       s.avg_age
  FROM kaggle_service_weeks w
  LEFT JOIN (SELECT service, COUNT(*) AS stays,
                    ROUND(AVG(length_of_stay_days), 1) AS avg_length_of_stay_days,
                    ROUND(AVG(age), 1) AS avg_age
               FROM kaggle_patient_stays
              GROUP BY service) s ON s.service = w.service
 GROUP BY w.service, s.stays, s.avg_length_of_stay_days, s.avg_age;
