-- Adds the room reminder (ROOM_ALMOST_FULL / ROOM_FULL alerts) to a database that was installed
-- BEFORE it existed. A fresh install does not need this: install.sql already creates everything.
-- Safe to run more than once: each change is made only if it is missing.
-- Run as HBOPAMS from inside the database folder (the @ paths below are relative to it):
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_room_capacity_alerts.sql
-- Then build the rooms from the Kaggle bed counts: @demo_data/build_rooms_from_kaggle.sql

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET SERVEROUTPUT ON

@00_schema_guard.sql

DECLARE
    PROCEDURE run_if (p_missing BOOLEAN, p_ddl VARCHAR2) IS
    BEGIN
        IF p_missing THEN
            EXECUTE IMMEDIATE p_ddl;
            DBMS_OUTPUT.PUT_LINE('done:    ' || p_ddl);
        ELSE
            DBMS_OUTPUT.PUT_LINE('present: ' || p_ddl);
        END IF;
    END run_if;

    FUNCTION no_column (p_table VARCHAR2, p_column VARCHAR2) RETURN BOOLEAN IS
        v PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v FROM user_tab_columns WHERE table_name = p_table AND column_name = p_column;
        RETURN v = 0;
    END no_column;

    FUNCTION no_constraint (p_name VARCHAR2) RETURN BOOLEAN IS
        v PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v FROM user_constraints WHERE constraint_name = p_name;
        RETURN v = 0;
    END no_constraint;

    FUNCTION no_index (p_name VARCHAR2) RETURN BOOLEAN IS
        v PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v FROM user_indexes WHERE index_name = p_name;
        RETURN v = 0;
    END no_index;

    FUNCTION alert_types_old RETURN BOOLEAN IS
        v VARCHAR2(4000);
    BEGIN
        SELECT search_condition_vc INTO v FROM user_constraints WHERE constraint_name = 'CK_ALERT_TYPE';
        RETURN INSTR(v, 'ROOM_FULL') = 0;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN FALSE;   -- not there: it is created below
    END alert_types_old;
BEGIN
    -- Same definitions as tables/rooms.sql, tables/capacity_alerts.sql,
    -- constraints/table_constraints.sql and indexes/performance_indexes.sql.
    run_if(no_column('ROOMS', 'LOW_BEDS_THRESHOLD'),
           'ALTER TABLE rooms ADD low_beds_threshold NUMBER(2) DEFAULT 2 NOT NULL');
    run_if(no_constraint('CK_ROOM_LOW_BEDS'),
           'ALTER TABLE rooms ADD CONSTRAINT ck_room_low_beds CHECK (low_beds_threshold BETWEEN 1 AND 9)');
    run_if(no_column('CAPACITY_ALERTS', 'ROOM_ID'),
           'ALTER TABLE capacity_alerts ADD room_id NUMBER');
    run_if(no_constraint('FK_ALERT_ROOM'),
           'ALTER TABLE capacity_alerts ADD CONSTRAINT fk_alert_room FOREIGN KEY (room_id) REFERENCES rooms(room_id)');
    IF alert_types_old THEN
        EXECUTE IMMEDIATE 'ALTER TABLE capacity_alerts DROP CONSTRAINT ck_alert_type';
    END IF;
    run_if(no_constraint('CK_ALERT_TYPE'),
           'ALTER TABLE capacity_alerts ADD CONSTRAINT ck_alert_type CHECK (alert_type IN '
           || '(''HIGH_OCCUPANCY'', ''NO_AVAILABLE_BEDS'', ''FORECAST_CAPACITY'', ''ROOM_ALMOST_FULL'', ''ROOM_FULL''))');
    run_if(no_constraint('CK_ALERT_ROOM'),
           'ALTER TABLE capacity_alerts ADD CONSTRAINT ck_alert_room CHECK '
           || '(alert_type NOT IN (''ROOM_ALMOST_FULL'', ''ROOM_FULL'') OR room_id IS NOT NULL)');
    run_if(no_index('IX_ALERT_ROOM'),
           'CREATE INDEX ix_alert_room ON capacity_alerts(room_id, alert_status)');
END;
/

-- The view, the package (new: set_room_threshold, check_room_capacity) and the new trigger.
@views/v_room_summary.sql
@packages/pkg_bed_management.sql
@triggers/trg_room_capacity_alert.sql

-- Stop if anything did not compile.
DECLARE
    v_bad PLS_INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_bad FROM user_objects
     WHERE status = 'INVALID'
       AND object_name IN ('PKG_BED_MANAGEMENT', 'V_ROOM_SUMMARY', 'TRG_ROOM_CAPACITY_ALERT');
    IF v_bad > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, 'Upgrade failed: ' || v_bad || ' object(s) did not compile. See the errors above.');
    END IF;
END;
/

PROMPT [HBOPAMS] Room reminder added. Next: @demo_data/build_rooms_from_kaggle.sql
EXIT SUCCESS
