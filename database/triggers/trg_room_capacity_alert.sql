-- Automatic action (room reminder): after beds change, every room that is almost full
-- (free beds <= rooms.low_beds_threshold) gets a ROOM_ALMOST_FULL alert, and every room with
-- no free bed gets a ROOM_FULL alert. When beds become free again the alert is RESOLVED.
-- No duplicate: a room keeps at most one OPEN alert of each type.
-- Statement-level (no FOR EACH ROW), so it can read BEDS without a mutating-table error.
-- The check itself is shared with pkg_bed_management.set_room_threshold.
CREATE OR REPLACE TRIGGER trg_room_capacity_alert
AFTER INSERT OR DELETE OR UPDATE OF bed_status, room_id ON beds
BEGIN
    pkg_bed_management.check_room_capacity;
END;
/
