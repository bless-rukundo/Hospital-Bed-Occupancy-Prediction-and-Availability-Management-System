-- How accurate was each forecasting method when tested on months we already know?
-- MAE = mean absolute error in occupancy percentage points (lower is better).
CREATE OR REPLACE VIEW v_forecast_method_comparison AS
SELECT target_year,
       forecast_method,
       COUNT(*) AS forecasts_tested,
       ROUND(AVG(abs_error), 2) AS mae_pct_points,
       ROUND(SQRT(AVG(abs_error * abs_error)), 2) AS rmse_pct_points,
       ROUND(AVG(CASE WHEN abs_error <= 5 THEN 100 ELSE 0 END), 1) AS pct_within_5_points
  FROM occupancy_forecasts
 WHERE actual_occupancy_pct IS NOT NULL
 GROUP BY target_year, forecast_method;
