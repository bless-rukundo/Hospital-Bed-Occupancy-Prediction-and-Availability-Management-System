-- Automatic action: after bed statuses change, any department whose live occupancy has
-- reached its alert threshold (departments.alert_threshold_pct) gets a HIGH_OCCUPANCY alert.
-- No duplicate: a department that already has an OPEN HIGH_OCCUPANCY alert is not alerted again.
-- Statement-level (no FOR EACH ROW), so it can read BEDS without a mutating-table error.
CREATE OR REPLACE TRIGGER trg_high_occupancy_alert
AFTER UPDATE OF bed_status ON beds
BEGIN
    FOR d IN (SELECT s.department_id, s.department_name, s.occupancy_pct,
                     s.occupied_beds, s.total_beds, s.alert_threshold_pct
                FROM v_bed_summary s
               WHERE s.occupancy_pct >= s.alert_threshold_pct
                 AND NOT EXISTS (SELECT 1
                                   FROM capacity_alerts ca
                                  WHERE ca.department_id = s.department_id
                                    AND ca.alert_type = 'HIGH_OCCUPANCY'
                                    AND ca.alert_status = 'OPEN'))
    LOOP
        INSERT INTO capacity_alerts (department_id, alert_type, occupancy_pct, alert_message)
        VALUES (d.department_id, 'HIGH_OCCUPANCY', d.occupancy_pct,
                d.department_name || ' is at ' || TO_CHAR(d.occupancy_pct, 'FM990.0') || '% occupancy ('
                || d.occupied_beds || ' of ' || d.total_beds || ' beds occupied, threshold '
                || TO_CHAR(d.alert_threshold_pct, 'FM990') || '%).');
    END LOOP;
END;
/
