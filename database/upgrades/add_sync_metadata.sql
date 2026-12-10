-- Adds data-synchronization metadata to a database that was installed BEFORE it existed.
-- A fresh install does not need this: install.sql already creates everything.
--
--   1. DATA_LOAD_RUNS gets: source_hash, source_modified_at, inserted/updated/unchanged
--      row counts, error_message, and the new status SKIPPED ("source unchanged, nothing loaded").
--   2. New table BED_MONTHLY_STATS_HISTORY keeps the previous values of a REM-20 monthly row
--      whenever a later synchronization run revises it, so history is never overwritten.
--
-- Existing rows are kept: the new count columns start at 0, the other new columns are empty.
-- Safe to run more than once: each change is made only if it is missing.
-- No loading procedure is changed by this script.
--
-- Run as HBOPAMS, either in SQL Developer (open this file, press F5 "Run Script")
-- or in SQL*Plus from the database folder:
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_sync_metadata.sql

SET SERVEROUTPUT ON

DECLARE
    PROCEDURE run_if (p_missing BOOLEAN, p_ddl VARCHAR2) IS
    BEGIN
        IF p_missing THEN
            EXECUTE IMMEDIATE p_ddl;
            DBMS_OUTPUT.PUT_LINE('done:    ' || SUBSTR(p_ddl, 1, 200));
        ELSE
            DBMS_OUTPUT.PUT_LINE('present: ' || SUBSTR(p_ddl, 1, 200));
        END IF;
    END run_if;

    FUNCTION no_table (p_table VARCHAR2) RETURN BOOLEAN IS
        v PLS_INTEGER;
    BEGIN
        SELECT COUNT(*) INTO v FROM user_tables WHERE table_name = p_table;
        RETURN v = 0;
    END no_table;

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

    -- TRUE when CK_LOAD_STATUS exists but does not yet allow SKIPPED.
    FUNCTION status_check_old RETURN BOOLEAN IS
        v VARCHAR2(4000);
    BEGIN
        SELECT search_condition_vc INTO v FROM user_constraints WHERE constraint_name = 'CK_LOAD_STATUS';
        RETURN INSTR(v, 'SKIPPED') = 0;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN FALSE;   -- not there: it is created below
    END status_check_old;
BEGIN
    -- Same check as 00_schema_guard.sql: only the HBOPAMS schema may be changed.
    IF UPPER(SYS_CONTEXT('USERENV', 'SESSION_USER')) <> 'HBOPAMS'
       OR UPPER(SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA')) <> 'HBOPAMS' THEN
        RAISE_APPLICATION_ERROR(-20990,
            'This upgrade must run as the HBOPAMS schema, not as SYSTEM or another user.');
    END IF;

    ------------------------------------------------------------------
    -- 1. DATA_LOAD_RUNS: synchronization metadata
    --    Same definitions as tables/data_load_runs.sql and constraints/table_constraints.sql.
    ------------------------------------------------------------------
    run_if(no_column('DATA_LOAD_RUNS', 'SOURCE_HASH'),
           'ALTER TABLE data_load_runs ADD source_hash VARCHAR2(128)');
    run_if(no_column('DATA_LOAD_RUNS', 'SOURCE_MODIFIED_AT'),
           'ALTER TABLE data_load_runs ADD source_modified_at TIMESTAMP');
    run_if(no_column('DATA_LOAD_RUNS', 'INSERTED_ROW_COUNT'),
           'ALTER TABLE data_load_runs ADD inserted_row_count NUMBER DEFAULT 0 NOT NULL');
    run_if(no_column('DATA_LOAD_RUNS', 'UPDATED_ROW_COUNT'),
           'ALTER TABLE data_load_runs ADD updated_row_count NUMBER DEFAULT 0 NOT NULL');
    run_if(no_column('DATA_LOAD_RUNS', 'UNCHANGED_ROW_COUNT'),
           'ALTER TABLE data_load_runs ADD unchanged_row_count NUMBER DEFAULT 0 NOT NULL');
    run_if(no_column('DATA_LOAD_RUNS', 'ERROR_MESSAGE'),
           'ALTER TABLE data_load_runs ADD error_message VARCHAR2(4000)');

    -- Replace the status check so it also allows SKIPPED (existing values stay valid).
    IF status_check_old THEN
        EXECUTE IMMEDIATE 'ALTER TABLE data_load_runs DROP CONSTRAINT ck_load_status';
        DBMS_OUTPUT.PUT_LINE('done:    dropped old CK_LOAD_STATUS (no SKIPPED)');
    END IF;
    run_if(no_constraint('CK_LOAD_STATUS'),
           'ALTER TABLE data_load_runs ADD CONSTRAINT ck_load_status CHECK '
           || '(load_status IN (''RUNNING'', ''COMPLETED'', ''FAILED'', ''SKIPPED''))');
    run_if(no_constraint('CK_LOAD_SYNC_COUNTS'),
           'ALTER TABLE data_load_runs ADD CONSTRAINT ck_load_sync_counts CHECK '
           || '(inserted_row_count >= 0 AND updated_row_count >= 0 AND unchanged_row_count >= 0)');
    -- A completed sync of the same source with the same hash can be found quickly.
    run_if(no_index('IX_LOAD_SOURCE_HASH'),
           'CREATE INDEX ix_load_source_hash ON data_load_runs(source_name, source_hash)');

    ------------------------------------------------------------------
    -- 2. BED_MONTHLY_STATS_HISTORY: previous values of revised REM-20 rows
    --    Same definitions as tables/bed_monthly_stats_history.sql,
    --    constraints/table_constraints.sql and indexes/performance_indexes.sql.
    ------------------------------------------------------------------
    run_if(no_table('BED_MONTHLY_STATS_HISTORY'),
           'CREATE TABLE bed_monthly_stats_history (
                history_id NUMBER GENERATED BY DEFAULT AS IDENTITY,
                stat_id NUMBER NOT NULL,
                hospital_code VARCHAR2(10) NOT NULL,
                area_code VARCHAR2(5) NOT NULL,
                stat_year NUMBER(4) NOT NULL,
                stat_month NUMBER(2) NOT NULL,
                occupied_bed_days NUMBER(7) NOT NULL,
                available_bed_days NUMBER(7) NOT NULL,
                stay_days NUMBER(7) NOT NULL,
                discharges NUMBER(6) NOT NULL,
                deaths NUMBER(6) NOT NULL,
                transfers NUMBER(6) NOT NULL,
                avg_available_beds NUMBER(7,2),
                source_occupancy_pct NUMBER(7,2),
                occupancy_pct NUMBER(7,2),
                quality_flag VARCHAR2(20) NOT NULL,
                previous_load_run_id NUMBER NOT NULL,
                revised_by_load_run_id NUMBER NOT NULL,
                revised_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL
            )');
    run_if(no_constraint('PK_BED_STATS_HISTORY'),
           'ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT pk_bed_stats_history PRIMARY KEY (history_id)');
    run_if(no_constraint('FK_STATS_HIST_PREV_LOAD'),
           'ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT fk_stats_hist_prev_load '
           || 'FOREIGN KEY (previous_load_run_id) REFERENCES data_load_runs(load_run_id)');
    run_if(no_constraint('FK_STATS_HIST_REVISED_LOAD'),
           'ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT fk_stats_hist_revised_load '
           || 'FOREIGN KEY (revised_by_load_run_id) REFERENCES data_load_runs(load_run_id)');
    run_if(no_constraint('CK_STATS_HIST_MONTH'),
           'ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT ck_stats_hist_month CHECK (stat_month BETWEEN 1 AND 12)');
    run_if(no_index('IX_STATS_HIST_PERIOD'),
           'CREATE INDEX ix_stats_hist_period ON bed_monthly_stats_history'
           || '(hospital_code, area_code, stat_year, stat_month, revised_at)');
    run_if(no_index('IX_STATS_HIST_PREV_LOAD'),
           'CREATE INDEX ix_stats_hist_prev_load ON bed_monthly_stats_history(previous_load_run_id)');
    run_if(no_index('IX_STATS_HIST_REVISED_LOAD'),
           'CREATE INDEX ix_stats_hist_revised_load ON bed_monthly_stats_history(revised_by_load_run_id)');

    DBMS_OUTPUT.PUT_LINE('[HBOPAMS] Synchronization metadata added.');
END;
/

-- The packages that use DATA_LOAD_RUNS are recompiled automatically on next use; this makes
-- it happen now so any problem shows immediately (expected: no rows from the query below).
ALTER PACKAGE pkg_rem20_load COMPILE;
ALTER PACKAGE pkg_rem20_load COMPILE BODY;
ALTER PACKAGE pkg_kaggle_load COMPILE;
ALTER PACKAGE pkg_kaggle_load COMPILE BODY;

SELECT object_name, object_type, status
  FROM user_objects
 WHERE status = 'INVALID'
 ORDER BY object_name;
