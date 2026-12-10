-- PROOF 8: the prediction (pkg_occupancy_forecast) and its alerts (trigger trg_forecast_capacity_alert).
--   1. The two methods, compared on the 2025 backtest (MAE / RMSE).
--   2. A nurse may not run a forecast: only the administrator can (ORA-20021).
--   3. The administrator runs the forecast for the next month TWICE. Each run closes the alerts of
--      the earlier forecast (RESOLVED) and the trigger raises new ones from the new numbers, so a
--      department never keeps an old alert and never has two OPEN forecast alerts.
-- forecast_next_month commits (it is a real administrator action), so this proof is NOT rolled
-- back: it leaves the latest forecast in place. Running it again simply replaces that forecast.
@@_setup.sql
COLUMN department_name FORMAT A18
COLUMN alert_status    FORMAT A9
COLUMN created         FORMAT A19
COLUMN alert_message   FORMAT A100
COLUMN details         FORMAT A110

PROMPT
PROMPT ===== 1. The two prediction methods compared on the 2025 backtest =====
EXEC pkg_occupancy_forecast.print_method_comparison(&admin_id, 2025);

PROMPT
PROMPT ===== 2. Wrong role: the NURSE tries to run a forecast =====
BEGIN
    pkg_occupancy_forecast.forecast_next_month(&nurse_id);
    DBMS_OUTPUT.PUT_LINE('NOT BLOCKED');
EXCEPTION
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('BLOCKED: ' || SQLERRM);
END;
/

PROMPT
PROMPT ===== 3. The forecast alerts open before the test =====
SELECT ca.alert_id, d.department_name, ca.alert_status, TO_CHAR(ca.created_at, 'YYYY-MM-DD HH24:MI:SS') created, ca.alert_message
  FROM capacity_alerts ca JOIN departments d ON d.department_id = ca.department_id
 WHERE ca.alert_type = 'FORECAST_CAPACITY' AND ca.alert_status = 'OPEN'
 ORDER BY ca.alert_id;

PROMPT
PROMPT ===== 4. The administrator runs the forecast (best method of the backtest) =====
EXEC pkg_occupancy_forecast.forecast_next_month(&admin_id);
PROMPT The earlier alerts are now RESOLVED and the trigger raised new ones:
SELECT ca.alert_id, d.department_name, ca.alert_status, TO_CHAR(ca.created_at, 'YYYY-MM-DD HH24:MI:SS') created, ca.alert_message
  FROM capacity_alerts ca JOIN departments d ON d.department_id = ca.department_id
 WHERE ca.alert_type = 'FORECAST_CAPACITY'
   AND (ca.alert_status = 'OPEN' OR ca.resolved_at > SYSTIMESTAMP - INTERVAL '1' MINUTE)
 ORDER BY ca.alert_id;

PROMPT
PROMPT ===== 5. It runs again: the alerts of run 4 are replaced too, never duplicated =====
EXEC pkg_occupancy_forecast.forecast_next_month(&admin_id);
SELECT d.department_name,
       SUM(CASE WHEN ca.alert_status = 'OPEN' THEN 1 ELSE 0 END)     AS open_alerts,
       SUM(CASE WHEN ca.alert_status = 'RESOLVED' THEN 1 ELSE 0 END) AS closed_by_the_two_runs
  FROM capacity_alerts ca JOIN departments d ON d.department_id = ca.department_id
 WHERE ca.alert_type = 'FORECAST_CAPACITY'
   AND (ca.alert_status = 'OPEN' OR ca.resolved_at > SYSTIMESTAMP - INTERVAL '1' MINUTE)
 GROUP BY d.department_name
 ORDER BY d.department_name;

PROMPT
PROMPT ===== 6. The audit log: who ran each forecast, the method and how many alerts were closed =====
SELECT * FROM (
    SELECT TO_CHAR(action_at, 'YYYY-MM-DD HH24:MI:SS') created, details
      FROM audit_log WHERE action_name = 'FORECAST' ORDER BY audit_id DESC
) WHERE ROWNUM <= 2;
