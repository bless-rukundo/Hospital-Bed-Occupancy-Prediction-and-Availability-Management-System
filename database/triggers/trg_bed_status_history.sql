-- Automatic action: every bed status change is stored with the staff member who made it
-- (taken from pkg_security, which remembers the user that passed the role check).
CREATE OR REPLACE TRIGGER trg_bed_status_history
AFTER UPDATE OF bed_status ON beds
FOR EACH ROW
WHEN (OLD.bed_status <> NEW.bed_status)
BEGIN
    INSERT INTO bed_status_history (bed_id, old_status, new_status, changed_by_staff_id, change_reason)
    VALUES (:NEW.bed_id, :OLD.bed_status, :NEW.bed_status, pkg_security.current_staff_id,
            'Status changed through application workflow');
END;
/
