-- Adds pkg_rem20_load.sync_incremental (incremental REM-20 loading with MERGE) to a database
-- that was installed BEFORE it existed. A fresh install does not need this: install.sql
-- already compiles the new package.
--
-- Needs upgrades/add_sync_metadata.sql first (DATA_LOAD_RUNS sync columns and
-- BED_MONTHLY_STATS_HISTORY); this script stops if they are missing.
-- No table is changed and no data is touched: it only recompiles pkg_rem20_load.
-- Safe to run more than once.
--
-- Run as HBOPAMS, either in SQL Developer (open this file, press F5 "Run Script")
-- or in SQL*Plus from the database folder:
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_rem20_incremental_sync.sql
-- If SQL Developer cannot find the package file below, open
-- database/packages/pkg_rem20_load.sql yourself, press F5, then run the last query here.

SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE

-- 1. Pre-checks: right schema, step-1 objects present.
DECLARE
    v_cols   PLS_INTEGER;
    v_table  PLS_INTEGER;
    v_status VARCHAR2(4000);
BEGIN
    IF UPPER(SYS_CONTEXT('USERENV', 'SESSION_USER')) <> 'HBOPAMS'
       OR UPPER(SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA')) <> 'HBOPAMS' THEN
        RAISE_APPLICATION_ERROR(-20990,
            'This upgrade must run as the HBOPAMS schema, not as SYSTEM or another user.');
    END IF;

    SELECT COUNT(*) INTO v_cols
      FROM user_tab_columns
     WHERE table_name = 'DATA_LOAD_RUNS'
       AND column_name IN ('SOURCE_HASH', 'SOURCE_MODIFIED_AT', 'INSERTED_ROW_COUNT',
                           'UPDATED_ROW_COUNT', 'UNCHANGED_ROW_COUNT', 'ERROR_MESSAGE');
    SELECT COUNT(*) INTO v_table FROM user_tables WHERE table_name = 'BED_MONTHLY_STATS_HISTORY';
    BEGIN
        SELECT search_condition_vc INTO v_status FROM user_constraints WHERE constraint_name = 'CK_LOAD_STATUS';
    EXCEPTION
        WHEN NO_DATA_FOUND THEN v_status := NULL;
    END;

    IF v_cols < 6 OR v_table = 0 OR INSTR(v_status, 'SKIPPED') = 0 OR v_status IS NULL THEN
        RAISE_APPLICATION_ERROR(-20991,
            'Run upgrades/add_sync_metadata.sql first (sync columns, SKIPPED status, history table).');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Pre-checks OK: step-1 synchronization metadata is present.');
END;
/

WHENEVER SQLERROR CONTINUE

-- 2. The updated package (spec + body). Path is relative to the database folder
--    (run from there, like the other upgrade scripts).
@packages/pkg_rem20_load.sql

-- 3. Result: both lines must say VALID, and SYNC_INCREMENTAL must be listed.
SELECT object_name, object_type, status
  FROM user_objects
 WHERE object_name = 'PKG_REM20_LOAD'
 ORDER BY object_type;

SELECT object_name, procedure_name
  FROM user_procedures
 WHERE object_name = 'PKG_REM20_LOAD'
 ORDER BY procedure_name;
