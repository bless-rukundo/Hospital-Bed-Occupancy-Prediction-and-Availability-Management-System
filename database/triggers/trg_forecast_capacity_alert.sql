-- Automatic action: when a forecast for a FUTURE month is stored, every live department
-- linked to that REM-20 hospital ward gets a FORECAST_CAPACITY alert if the predicted
-- occupancy reaches the department's alert threshold.
-- No duplicate: a department that already has an OPEN forecast alert is not alerted again.
CREATE OR REPLACE TRIGGER trg_forecast_capacity_alert
AFTER INSERT ON occupancy_forecasts
FOR EACH ROW
WHEN (NEW.actual_occupancy_pct IS NULL)
BEGIN
    FOR d IN (SELECT dep.department_id, dep.department_name, dep.alert_threshold_pct
                FROM departments dep
               WHERE dep.hospital_code = :NEW.hospital_code
                 AND dep.area_code = :NEW.area_code
                 AND :NEW.predicted_occupancy_pct >= dep.alert_threshold_pct
                 AND NOT EXISTS (SELECT 1
                                   FROM capacity_alerts ca
                                  WHERE ca.department_id = dep.department_id
                                    AND ca.alert_type = 'FORECAST_CAPACITY'
                                    AND ca.alert_status = 'OPEN'))
    LOOP
        INSERT INTO capacity_alerts (department_id, alert_type, occupancy_pct, alert_message)
        VALUES (d.department_id, 'FORECAST_CAPACITY', LEAST(:NEW.predicted_occupancy_pct, 999.99),
                'Forecast for ' || :NEW.target_year || '-' || LPAD(:NEW.target_month, 2, '0') || ': '
                || d.department_name || ' is predicted to reach '
                || TO_CHAR(:NEW.predicted_occupancy_pct, 'FM990.0') || '% occupancy (threshold '
                || TO_CHAR(d.alert_threshold_pct, 'FM990') || '%, method ' || :NEW.forecast_method
                || '). Plan extra beds or transfers.');
    END LOOP;
END;
/
