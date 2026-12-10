-- pkg_occupancy_forecast: predicts monthly bed occupancy % for each hospital ward (REM-20 data)
-- and compares two methods.
--
--   MOVING_AVG_3    = average occupancy of the previous 3 months
--   SEASONAL_TREND  = same month last year + (average of the previous 3 months
--                     - average of the same 3 months one year earlier)
--                     i.e. last year's seasonal pattern, shifted by the recent trend
--
-- How it is used:
--   1. run_backtest(user, 2025)   - "predicts" every month of a year we already know,
--                                   stores prediction + actual; abs_error is calculated.
--   2. print_method_comparison    - shows which method had the lower average error.
--   3. forecast_next_month(user)  - predicts the month after the latest data with the
--                                   better method. The alerts of the earlier forecast are
--                                   closed, and the trigger TRG_FORECAST_CAPACITY_ALERT
--                                   then warns every linked department predicted to
--                                   reach its alert threshold.
--
-- Rows flagged SUSPECT or OUTLIER are not used as history or as test targets.
-- Both methods are tested on exactly the same ward-months, so the comparison is fair.

CREATE OR REPLACE PACKAGE pkg_occupancy_forecast AS
    c_moving_avg     CONSTANT VARCHAR2(20) := 'MOVING_AVG_3';
    c_seasonal_trend CONSTANT VARCHAR2(20) := 'SEASONAL_TREND';

    e_no_backtest     EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_no_backtest, -20201);
    e_invalid_method  EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_invalid_method, -20202);
    e_invalid_year    EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_invalid_year, -20203);

    PROCEDURE run_backtest (
        p_user_id IN app_users.user_id%TYPE,
        p_year    IN NUMBER
    );

    -- Method with the lowest mean absolute error in the given backtest year.
    FUNCTION best_method (p_year IN NUMBER) RETURN VARCHAR2;

    PROCEDURE forecast_next_month (
        p_user_id IN app_users.user_id%TYPE,
        p_method  IN VARCHAR2 DEFAULT NULL   -- NULL = best method of the latest backtest
    );

    PROCEDURE print_method_comparison (
        p_user_id IN app_users.user_id%TYPE,
        p_year    IN NUMBER
    );
END pkg_occupancy_forecast;
/

CREATE OR REPLACE PACKAGE BODY pkg_occupancy_forecast AS

    -- Periods are counted as a single number: year * 12 + month - 1,
    -- so "3 months earlier" is simply p - 3.
    FUNCTION last_period RETURN NUMBER IS
        v_p NUMBER;
    BEGIN
        SELECT MAX(stat_year * 12 + stat_month - 1) INTO v_p FROM bed_monthly_stats;
        IF v_p IS NULL THEN
            RAISE_APPLICATION_ERROR(-20201, 'No REM-20 data is loaded, so nothing can be forecast.');
        END IF;
        RETURN v_p;
    END last_period;

    -- Generates forecasts for target periods p_from..p_to.
    -- p_future = 1 adds an empty row for (last month + 1) so the window functions can
    -- calculate a prediction for a month that has no data yet.
    -- p_method NULL = both methods.
    PROCEDURE generate (
        p_user_id IN NUMBER,
        p_from    IN NUMBER,
        p_to      IN NUMBER,
        p_future  IN NUMBER,
        p_method  IN VARCHAR2
    ) IS
        v_last NUMBER := last_period;
    BEGIN
        INSERT INTO occupancy_forecasts (
            hospital_code, area_code, target_year, target_month, forecast_method,
            predicted_occupancy_pct, actual_occupancy_pct, created_by_user_id)
        WITH series AS (
            SELECT hospital_code, area_code, stat_year * 12 + stat_month - 1 AS p, occupancy_pct AS occ
              FROM bed_monthly_stats
             WHERE quality_flag NOT IN ('SUSPECT', 'OUTLIER')
            UNION ALL
            SELECT hospital_code, area_code, v_last + 1, NULL
              FROM bed_monthly_stats
             WHERE p_future = 1
               AND stat_year * 12 + stat_month - 1 = v_last
               AND quality_flag NOT IN ('SUSPECT', 'OUTLIER')
        ),
        windows AS (
            SELECT hospital_code, area_code, p, occ,
                   AVG(occ)   OVER w_prev3    AS avg_prev3,
                   COUNT(occ) OVER w_prev3    AS n_prev3,
                   MAX(occ)   OVER w_last_year AS same_month_last_year,
                   AVG(occ)   OVER w_prev3_ly AS avg_prev3_last_year,
                   COUNT(occ) OVER w_prev3_ly AS n_prev3_last_year
              FROM series
            WINDOW w_prev3    AS (PARTITION BY hospital_code, area_code ORDER BY p
                                  RANGE BETWEEN 3 PRECEDING AND 1 PRECEDING),
                   w_last_year AS (PARTITION BY hospital_code, area_code ORDER BY p
                                  RANGE BETWEEN 12 PRECEDING AND 12 PRECEDING),
                   w_prev3_ly AS (PARTITION BY hospital_code, area_code ORDER BY p
                                  RANGE BETWEEN 15 PRECEDING AND 13 PRECEDING)
        ),
        methods AS (
            SELECT c_moving_avg AS method FROM dual
            UNION ALL
            SELECT c_seasonal_trend FROM dual
        )
        SELECT w.hospital_code,
               w.area_code,
               TRUNC(w.p / 12),
               MOD(w.p, 12) + 1,
               m.method,
               CASE m.method
                   WHEN c_moving_avg THEN ROUND(w.avg_prev3, 2)
                   ELSE ROUND(GREATEST(0, w.same_month_last_year + (w.avg_prev3 - w.avg_prev3_last_year)), 2)
               END,
               w.occ,
               p_user_id
          FROM windows w
         CROSS JOIN methods m
         WHERE w.p BETWEEN p_from AND p_to
           AND (p_method IS NULL OR m.method = p_method)
           -- enough history for BOTH methods, so they are tested on the same ward-months
           AND w.n_prev3 >= 2
           AND w.same_month_last_year IS NOT NULL
           AND w.n_prev3_last_year >= 2;
    END generate;

    PROCEDURE run_backtest (
        p_user_id IN app_users.user_id%TYPE,
        p_year    IN NUMBER
    ) IS
        v_first_year NUMBER;
        v_last_year  NUMBER;
        v_rows       NUMBER;
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        SELECT MIN(stat_year), MAX(stat_year) INTO v_first_year, v_last_year FROM bed_monthly_stats;
        -- The seasonal method needs 15 months of history before the first target month.
        IF p_year IS NULL OR p_year < v_first_year + 2 OR p_year > v_last_year THEN
            RAISE_APPLICATION_ERROR(-20203,
                'Backtest year must be between ' || (v_first_year + 2) || ' and ' || v_last_year || '.');
        END IF;

        -- Re-runnable: replace any earlier backtest for that year.
        DELETE FROM occupancy_forecasts
         WHERE target_year = p_year
           AND actual_occupancy_pct IS NOT NULL;

        generate(p_user_id, p_year * 12, p_year * 12 + 11, 0, NULL);
        v_rows := SQL%ROWCOUNT;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'OCCUPANCY_FORECASTS', p_year, 'BACKTEST',
                'User ' || p_user_id || ' back-tested ' || p_year || ': ' || v_rows || ' predictions stored.');
        COMMIT;
    END run_backtest;

    FUNCTION best_method (p_year IN NUMBER) RETURN VARCHAR2 IS
        v_method occupancy_forecasts.forecast_method%TYPE;
    BEGIN
        SELECT forecast_method
          INTO v_method
          FROM (SELECT forecast_method, AVG(abs_error) AS mae
                  FROM occupancy_forecasts
                 WHERE target_year = p_year
                   AND actual_occupancy_pct IS NOT NULL
                 GROUP BY forecast_method
                 ORDER BY mae)
         WHERE ROWNUM = 1;
        RETURN v_method;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20201,
                'No backtest found for ' || p_year || '. Run pkg_occupancy_forecast.run_backtest first.');
    END best_method;

    PROCEDURE forecast_next_month (
        p_user_id IN app_users.user_id%TYPE,
        p_method  IN VARCHAR2 DEFAULT NULL
    ) IS
        v_last   NUMBER;
        v_method VARCHAR2(20);
        v_year   NUMBER;
        v_rows   NUMBER;
        v_closed NUMBER;
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        IF p_method IS NULL THEN
            SELECT MAX(target_year) INTO v_year
              FROM occupancy_forecasts
             WHERE actual_occupancy_pct IS NOT NULL;
            v_method := best_method(v_year);   -- raises -20201 if no backtest exists
        ELSIF p_method IN (c_moving_avg, c_seasonal_trend) THEN
            v_method := p_method;
        ELSE
            RAISE_APPLICATION_ERROR(-20202,
                'Unknown forecast method "' || p_method || '". Use MOVING_AVG_3 or SEASONAL_TREND.');
        END IF;

        v_last := last_period;

        -- Replace any earlier forecast for the same future month.
        DELETE FROM occupancy_forecasts
         WHERE target_year * 12 + target_month - 1 = v_last + 1
           AND actual_occupancy_pct IS NULL;

        -- The new forecast replaces the earlier one, so the alerts of the earlier forecast are
        -- closed first. Otherwise an old OPEN alert would block the new one (the trigger allows
        -- one OPEN forecast alert per department) and stay open even if the new forecast is low.
        UPDATE capacity_alerts
           SET alert_status   = 'RESOLVED',
               resolved_at    = SYSTIMESTAMP,
               resolved_by_id = p_user_id
         WHERE alert_type = 'FORECAST_CAPACITY'
           AND alert_status = 'OPEN';
        v_closed := SQL%ROWCOUNT;

        -- TRG_FORECAST_CAPACITY_ALERT raises the new alerts while these rows are inserted.
        generate(p_user_id, v_last + 1, v_last + 1, 1, v_method);
        v_rows := SQL%ROWCOUNT;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'OCCUPANCY_FORECASTS', v_last + 1, 'FORECAST',
                'User ' || p_user_id || ' forecast ' || TRUNC((v_last + 1) / 12) || '-'
                || LPAD(MOD(v_last + 1, 12) + 1, 2, '0') || ' with ' || v_method
                || ': ' || v_rows || ' ward predictions, ' || v_closed
                || ' earlier forecast alert(s) closed.');
        COMMIT;
    END forecast_next_month;

    PROCEDURE print_method_comparison (
        p_user_id IN app_users.user_id%TYPE,
        p_year    IN NUMBER
    ) IS
        CURSOR c_methods IS
            SELECT forecast_method, forecasts_tested, mae_pct_points, rmse_pct_points, pct_within_5_points
              FROM v_forecast_method_comparison
             WHERE target_year = p_year
             ORDER BY mae_pct_points;
        v_found BOOLEAN := FALSE;
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        DBMS_OUTPUT.PUT_LINE('====== Forecast method comparison, backtest ' || p_year || ' ======');
        DBMS_OUTPUT.PUT_LINE(RPAD('Method', 16) || LPAD('Tested', 8) || LPAD('MAE', 8)
                             || LPAD('RMSE', 8) || LPAD('Within 5pt', 12));
        FOR r IN c_methods LOOP
            v_found := TRUE;
            DBMS_OUTPUT.PUT_LINE(RPAD(r.forecast_method, 16) || LPAD(r.forecasts_tested, 8)
                                 || LPAD(TO_CHAR(r.mae_pct_points, 'FM990.00'), 8)
                                 || LPAD(TO_CHAR(r.rmse_pct_points, 'FM990.00'), 8)
                                 || LPAD(TO_CHAR(r.pct_within_5_points, 'FM990.0') || '%', 12));
        END LOOP;

        IF NOT v_found THEN
            RAISE_APPLICATION_ERROR(-20201,
                'No backtest found for ' || p_year || '. Run pkg_occupancy_forecast.run_backtest first.');
        END IF;

        DBMS_OUTPUT.PUT_LINE('Best method (lowest MAE): ' || best_method(p_year));
        DBMS_OUTPUT.PUT_LINE('MAE = average error in occupancy percentage points.');
    END print_method_comparison;

END pkg_occupancy_forecast;
/

SHOW ERRORS PACKAGE pkg_occupancy_forecast
SHOW ERRORS PACKAGE BODY pkg_occupancy_forecast
