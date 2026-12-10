-- Verification of pkg_rem20_load.sync_incremental (Step 2: incremental REM-20 loading).
-- Run as HBOPAMS in SQL Developer, ONE BLOCK AT A TIME (select the block, press F5),
-- after upgrades/add_rem20_incremental_sync.sql.
--
-- WHAT COMMITS: sync_incremental COMMITs (it must, so a failed run stays visible).
-- V1, V2 and V3 therefore cannot be rolled back. Everything else here only reads,
-- except V8, which is refused before it writes anything.
-- V1 assumes the file in REM20_DIR is still the file you loaded originally.
-- Each non-skipped sync reads the whole file (about 169,555 rows): allow a few minutes.

SET SERVEROUTPUT ON

-- =====================================================================================
-- V0. Baseline - write these numbers down (read only)
-- =====================================================================================
SELECT COUNT(*) AS monthly_rows FROM bed_monthly_stats;
SELECT COUNT(*) AS history_rows FROM bed_monthly_stats_history;
SELECT (SELECT COUNT(*) FROM health_services)       AS services,
       (SELECT COUNT(*) FROM hospitals)             AS hospitals,
       (SELECT COUNT(*) FROM hospital_name_aliases) AS aliases,
       (SELECT COUNT(*) FROM functional_areas)      AS areas
  FROM dual;
SELECT load_run_id, source_name, load_status, source_row_count, loaded_row_count, rejected_row_count
  FROM data_load_runs
 WHERE source_name LIKE 'MINSAL/DEIS REM-20%'
 ORDER BY load_run_id;

-- =====================================================================================
-- V1. Sync with the SAME file: nothing may change.          COMMITS: 1 run row, staging copy,
--                                                           rejects of this run, 1 audit row
-- =====================================================================================
DECLARE
    v_admin NUMBER;
    v_run   NUMBER;
BEGIN
    SELECT MIN(user_id) INTO v_admin FROM user_roles WHERE role_name = 'ADMINISTRATOR';
    pkg_rem20_load.sync_incremental(v_admin, v_run, p_source_hash => 'STEP2-VERIFY-SAME-FILE');
    pkg_rem20_load.print_load_report(v_admin, v_run);
END;
/

-- =====================================================================================
-- V2. Same hash again: must be SKIPPED, the file is not read.  COMMITS: 1 run row, 1 audit row
-- =====================================================================================
DECLARE
    v_admin NUMBER;
    v_run   NUMBER;
BEGIN
    SELECT MIN(user_id) INTO v_admin FROM user_roles WHERE role_name = 'ADMINISTRATOR';
    pkg_rem20_load.sync_incremental(v_admin, v_run, p_source_hash => 'STEP2-VERIFY-SAME-FILE');
    pkg_rem20_load.print_load_report(v_admin, v_run);
END;
/

-- =====================================================================================
-- V3. Simulate a source correction and a new month, then sync (no hash = full compare).
--     Row A (lowest stat_id) : our copy gets 1 discharge too many -> sync must UPDATE it back
--                              and keep the wrong values in BED_MONTHLY_STATS_HISTORY.
--     Row B (highest stat_id): deleted, as if never loaded         -> sync must INSERT it again.
--
--     COMMITS: the test change to A and the deletion of B are committed by the sync's
--     first COMMIT, then the sync's own work (run row, staging copy, history row,
--     A restored, B re-inserted, audit row) is committed at its end.
--
--     BEFORE running: the block prints the COMPLETE original rows A and B first.
--     COPY THAT OUTPUT somewhere safe - it is what the recovery below needs.
-- =====================================================================================
DECLARE
    v_admin NUMBER;
    v_run   NUMBER;
    v_a     bed_monthly_stats%ROWTYPE;
    v_b     bed_monthly_stats%ROWTYPE;
    v_a2    bed_monthly_stats%ROWTYPE;
    v_b2    bed_monthly_stats%ROWTYPE;

    PROCEDURE show (p_label IN VARCHAR2, r IN bed_monthly_stats%ROWTYPE) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE(p_label);
        DBMS_OUTPUT.PUT_LINE('  stat_id=' || r.stat_id || '  load_run_id=' || r.load_run_id);
        DBMS_OUTPUT.PUT_LINE('  key: hospital_code=''' || r.hospital_code || ''' area_code=''' || r.area_code
                             || ''' stat_year=' || r.stat_year || ' stat_month=' || r.stat_month);
        DBMS_OUTPUT.PUT_LINE('  occupied_bed_days=' || r.occupied_bed_days
                             || ' available_bed_days=' || r.available_bed_days
                             || ' stay_days=' || r.stay_days
                             || ' discharges=' || r.discharges
                             || ' deaths=' || r.deaths
                             || ' transfers=' || r.transfers);
        DBMS_OUTPUT.PUT_LINE('  avg_available_beds=' || NVL(TO_CHAR(r.avg_available_beds), 'NULL')
                             || ' source_occupancy_pct=' || NVL(TO_CHAR(r.source_occupancy_pct), 'NULL')
                             || ' occupancy_pct=' || NVL(TO_CHAR(r.occupancy_pct), 'NULL')
                             || ' quality_flag=' || r.quality_flag);
    END show;
BEGIN
    SELECT MIN(user_id) INTO v_admin FROM user_roles WHERE role_name = 'ADMINISTRATOR';
    SELECT * INTO v_a FROM bed_monthly_stats WHERE stat_id = (SELECT MIN(stat_id) FROM bed_monthly_stats);
    SELECT * INTO v_b FROM bed_monthly_stats WHERE stat_id = (SELECT MAX(stat_id) FROM bed_monthly_stats);

    DBMS_OUTPUT.PUT_LINE('===== ORIGINAL ROWS (keep this output for recovery) =====');
    show('Row A (will get discharges + 1):', v_a);
    show('Row B (will be deleted):', v_b);
    DBMS_OUTPUT.PUT_LINE('==========================================================');

    UPDATE bed_monthly_stats SET discharges = discharges + 1 WHERE stat_id = v_a.stat_id;
    DELETE FROM bed_monthly_stats WHERE stat_id = v_b.stat_id;

    pkg_rem20_load.sync_incremental(v_admin, v_run);
    pkg_rem20_load.print_load_report(v_admin, v_run);

    SELECT * INTO v_a2 FROM bed_monthly_stats
     WHERE hospital_code = v_a.hospital_code AND area_code = v_a.area_code
       AND stat_year = v_a.stat_year AND stat_month = v_a.stat_month;
    SELECT * INTO v_b2 FROM bed_monthly_stats
     WHERE hospital_code = v_b.hospital_code AND area_code = v_b.area_code
       AND stat_year = v_b.stat_year AND stat_month = v_b.stat_month;

    show('Row A after the sync:', v_a2);
    show('Row B after the sync:', v_b2);

    DBMS_OUTPUT.PUT_LINE('A restored : ' || CASE WHEN v_a2.discharges = v_a.discharges
                                                  AND v_a2.occupied_bed_days = v_a.occupied_bed_days
                                                  AND v_a2.quality_flag = v_a.quality_flag
                                                 THEN 'OK' ELSE 'WRONG' END);
    DBMS_OUTPUT.PUT_LINE('A stat_id  : ' || CASE WHEN v_a2.stat_id = v_a.stat_id THEN 'OK (kept)' ELSE 'WRONG' END
                         || ', load_run_id now ' || v_a2.load_run_id || ' (sync run ' || v_run || ')');
    DBMS_OUTPUT.PUT_LINE('B restored : ' || CASE WHEN v_b2.occupied_bed_days = v_b.occupied_bed_days
                                                  AND v_b2.available_bed_days = v_b.available_bed_days
                                                  AND v_b2.discharges = v_b.discharges
                                                  AND v_b2.deaths = v_b.deaths
                                                  AND v_b2.quality_flag = v_b.quality_flag
                                                 THEN 'OK (re-inserted, new stat_id ' || v_b2.stat_id || ')'
                                                 ELSE 'WRONG' END);
END;
/

-- -------------------------------------------------------------------------------------
-- RECOVERY for V3 (only needed if the V3 sync FAILED after printing the original rows)
-- -------------------------------------------------------------------------------------
-- Why: the sync commits A's test change and B's deletion at its start. If the sync then
-- fails, its ROLLBACK cannot undo those two test changes.
--
-- 1. See why it failed:
--      SELECT load_run_id, load_status, error_message FROM data_load_runs
--       WHERE load_run_id = (SELECT MAX(load_run_id) FROM data_load_runs);
-- 2. Preferred: fix the cause, then run the sync again (no hash). The file is the source,
--    so A is set back to the file's values and B is inserted again:
--      DECLARE v_admin NUMBER; v_run NUMBER;
--      BEGIN
--          SELECT MIN(user_id) INTO v_admin FROM user_roles WHERE role_name = 'ADMINISTRATOR';
--          pkg_rem20_load.sync_incremental(v_admin, v_run);
--          pkg_rem20_load.print_load_report(v_admin, v_run);
--      END;
--      /
--    Expected: inserted 1, updated 1.
-- 3. Manual fallback (if the sync cannot run), using the values printed before the change:
--      UPDATE bed_monthly_stats SET discharges = <A discharges> WHERE stat_id = <A stat_id>;
--      INSERT INTO bed_monthly_stats (load_run_id, hospital_code, area_code, stat_year, stat_month,
--             occupied_bed_days, available_bed_days, stay_days, discharges, deaths, transfers,
--             avg_available_beds, source_occupancy_pct)
--      VALUES (<B load_run_id>, '<B hospital_code>', '<B area_code>', <B stat_year>, <B stat_month>,
--             <B occupied_bed_days>, <B available_bed_days>, <B stay_days>, <B discharges>,
--             <B deaths>, <B transfers>, <B avg_available_beds>, <B source_occupancy_pct>);
--      COMMIT;
--    (occupancy_pct and quality_flag are recalculated by TRG_BED_STATS_QUALITY;
--     B gets a new stat_id, which nothing refers to.)

-- =====================================================================================
-- V4. History row written by V3 (read only): holds the WRONG value (1 discharge too many)
-- =====================================================================================
SELECT h.history_id, h.stat_id, h.hospital_code, h.area_code, h.stat_year, h.stat_month,
       h.discharges AS old_discharges, b.discharges AS current_discharges,
       h.previous_load_run_id, h.revised_by_load_run_id, h.revised_at
  FROM bed_monthly_stats_history h
  JOIN bed_monthly_stats b
    ON b.hospital_code = h.hospital_code AND b.area_code = h.area_code
   AND b.stat_year = h.stat_year AND b.stat_month = h.stat_month
 ORDER BY h.history_id;

-- =====================================================================================
-- V5. All sync runs: counts must add up (read only)
-- =====================================================================================
SELECT load_run_id, load_status, source_hash, source_row_count, loaded_row_count, rejected_row_count,
       inserted_row_count AS ins, updated_row_count AS upd, unchanged_row_count AS unch,
       CASE WHEN load_status = 'SKIPPED' THEN 'n/a'
            WHEN load_status <> 'COMPLETED' THEN load_status
            WHEN source_row_count = loaded_row_count + rejected_row_count
             AND loaded_row_count = inserted_row_count + updated_row_count + unchanged_row_count
            THEN 'OK' ELSE 'MISMATCH' END AS counts_check,
       error_message
  FROM data_load_runs
 WHERE source_name = 'MINSAL/DEIS REM-20 hospital bed indicators (incremental sync)'
 ORDER BY load_run_id;

-- =====================================================================================
-- V6. No duplicates, nothing lost (read only) - compare with V0
-- =====================================================================================
SELECT hospital_code, area_code, stat_year, stat_month, COUNT(*) AS copies
  FROM bed_monthly_stats
 GROUP BY hospital_code, area_code, stat_year, stat_month
HAVING COUNT(*) > 1;
SELECT COUNT(*) AS monthly_rows FROM bed_monthly_stats;
SELECT (SELECT COUNT(*) FROM health_services)       AS services,
       (SELECT COUNT(*) FROM hospitals)             AS hospitals,
       (SELECT COUNT(*) FROM hospital_name_aliases) AS aliases,
       (SELECT COUNT(*) FROM functional_areas)      AS areas
  FROM dual;

-- =====================================================================================
-- V7. Audit trail (read only)
-- =====================================================================================
SELECT audit_id, action_name, entity_id, details
  FROM audit_log
 WHERE action_name IN ('REM20_SYNC', 'REM20_SYNC_SKIPPED')
 ORDER BY audit_id;

-- =====================================================================================
-- V8. Role rule: a non-administrator is refused and no run row is created.
--     Nothing is committed (the role check fails before any write).
-- =====================================================================================
DECLARE
    v_user   NUMBER;
    v_run    NUMBER;
    v_before NUMBER;
    v_after  NUMBER;
BEGIN
    SELECT MIN(u.user_id) INTO v_user
      FROM app_users u
     WHERE NOT EXISTS (SELECT 1 FROM user_roles r
                        WHERE r.user_id = u.user_id AND r.role_name = 'ADMINISTRATOR');
    IF v_user IS NULL THEN
        DBMS_OUTPUT.PUT_LINE('V8 skipped: no non-administrator user exists.');
        RETURN;
    END IF;
    SELECT COUNT(*) INTO v_before FROM data_load_runs;
    BEGIN
        pkg_rem20_load.sync_incremental(v_user, v_run);
        DBMS_OUTPUT.PUT_LINE('V8 WRONG: sync was allowed for user ' || v_user);
    EXCEPTION
        WHEN OTHERS THEN
            DBMS_OUTPUT.PUT_LINE('V8 OK, refused: ' || SQLERRM);
    END;
    SELECT COUNT(*) INTO v_after FROM data_load_runs;
    DBMS_OUTPUT.PUT_LINE('Run rows before/after: ' || v_before || ' / ' || v_after
                         || CASE WHEN v_before = v_after THEN '  OK' ELSE '  WRONG' END);
END;
/

-- =====================================================================================
-- V9. Package still valid (read only)
-- =====================================================================================
SELECT object_name, object_type, status
  FROM user_objects
 WHERE object_name = 'PKG_REM20_LOAD'
 ORDER BY object_type;
