-- Fixes the forecast alerts in a database installed BEFORE this fix.
-- A fresh install does not need this: install.sql already loads the fixed package.
--
-- The problem: trg_forecast_capacity_alert allows one OPEN forecast alert per department, but
-- nothing ever closed a forecast alert. After the first forecast, a department could never get a
-- new forecast warning, and an old one stayed open even when the new forecast was low.
-- The fix: pkg_occupancy_forecast.forecast_next_month now closes the alerts of the earlier
-- forecast (RESOLVED, with the administrator and time) before it stores the new one; the trigger
-- then raises new alerts from the new numbers.
-- The two old alerts are closed the next time the administrator runs the forecast
-- (website: Admin page, "Run forecast"; or proofs/08_forecast.sql).
--
-- Safe to run more than once. Run as HBOPAMS from the database folder:
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/fix_forecast_alerts.sql

@packages/pkg_occupancy_forecast.sql

-- Recompile anything that depends on the package.
EXEC DBMS_UTILITY.COMPILE_SCHEMA(schema => USER, compile_all => FALSE);

SELECT object_name, object_type, status
  FROM user_objects
 WHERE status <> 'VALID'
 ORDER BY object_type, object_name;
PROMPT (no rows above = every object is valid)
