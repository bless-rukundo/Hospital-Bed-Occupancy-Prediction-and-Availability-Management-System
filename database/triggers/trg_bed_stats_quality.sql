-- Automatic action: whenever a REM-20 monthly row is inserted or its counts change,
-- calculate the occupancy % ourselves and assign one quality flag.
-- Flags are checked from most to least serious; a row gets the first that applies.
CREATE OR REPLACE TRIGGER trg_bed_stats_quality
BEFORE INSERT OR UPDATE OF occupied_bed_days, available_bed_days, stay_days, discharges, avg_available_beds
ON bed_monthly_stats
FOR EACH ROW
BEGIN
    IF :NEW.available_bed_days > 0 THEN
        :NEW.occupancy_pct := ROUND(:NEW.occupied_bed_days / :NEW.available_bed_days * 100, 2);
    ELSE
        :NEW.occupancy_pct := NULL;  -- the table's check constraint rejects this row anyway
    END IF;

    :NEW.quality_flag :=
        CASE
            WHEN :NEW.occupancy_pct > 150                                THEN 'SUSPECT'
            WHEN :NEW.avg_available_beds > 500                           THEN 'OUTLIER'
            WHEN :NEW.discharges > 0 AND :NEW.stay_days = 0              THEN 'INCONSISTENT'
            WHEN :NEW.occupancy_pct > 100                                THEN 'OVER_CAPACITY'
            WHEN :NEW.discharges > 0
                 AND :NEW.stay_days / :NEW.discharges > 365              THEN 'LONG_STAY'
            ELSE 'OK'
        END;
END;
/
