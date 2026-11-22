-- Automatic action: after bed statuses change, any department whose live occupancy has
-- reached its alert threshold (departments.alert_threshold_pct) gets a HIGH_OCCUPANCY alert.
-- No duplicate: a department that already has an OPEN HIGH_OCCUPANCY alert is not alerted again.
-- When occupancy falls back below the threshold, the OPEN alert is marked RESOLVED.
-- Statement-level (no FOR EACH ROW), so it can read BEDS without a mutating-table error.
-- The check itself is shared with pkg_bed_management.set_alert_threshold.
CREATE OR REPLACE TRIGGER trg_high_occupancy_alert
AFTER UPDATE OF bed_status ON beds
BEGIN
    pkg_bed_management.check_high_occupancy;
END;
/
