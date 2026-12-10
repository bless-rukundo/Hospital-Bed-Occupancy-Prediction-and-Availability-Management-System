# Prediction: next month's bed occupancy

The system predicts how full (bed occupancy %) each hospital ward will be next month, using the
real monthly history of Chile's public hospitals (REM-20 data, 2014-2026).
It tries **two methods**, measures which one makes smaller mistakes, and uses the better one.
When a department is predicted to be too full, Oracle raises an **alert** by itself.

All of the prediction runs **inside Oracle** (PL/SQL). This folder explains it and holds a
**Python check** that recalculates everything on its own and draws the charts.

## The two methods

| Method | How it predicts a month | Example: predict April |
|---|---|---|
| `MOVING_AVG_3` | The average of the 3 months before | average of January, February, March |
| `SEASONAL_TREND` | The same month last year, adjusted by the recent trend | April last year + (average of Jan-Mar this year − average of Jan-Mar last year) |

`MOVING_AVG_3` follows the latest months. `SEASONAL_TREND` follows the seasons (e.g. winter is busier).

## How we know which method is better: the test on 2025

We already know the real occupancy of every month of 2025. So we "predict" each month of 2025
using only the months before it, then compare the prediction with the real value.
The difference is the **error**. Both methods are tested on exactly the same 12,685 ward-months.

- **MAE** (mean absolute error) = the average error, in percentage points.
  MAE 7.55 means "on average the prediction is 7.55 points away from the real occupancy".
- **RMSE** = like MAE, but big mistakes count more.
- Rows marked SUSPECT or OUTLIER by the data cleaning are not used.

| Method | Tested | MAE | RMSE | Within 5 points |
|---|---|---|---|---|
| **MOVING_AVG_3** (best) | 12,685 | **7.55** | **11.45** | 52.1% |
| SEASONAL_TREND | 12,685 | 10.34 | 15.41 | 41.4% |

**Finding:** the simple average of the last 3 months is about 2.8 points more accurate, so the
system uses `MOVING_AVG_3` for the real forecast.

![Error of the two methods](charts/method_errors.png)

One ward (the one linked to the General Medicine department), month by month in 2025:

![Real occupancy and the two predictions for one ward](charts/example_ward.png)

## How the prediction is used in the system

1. The administrator runs the forecast: on the website (**Administration → Occupancy forecast →
   Run forecast for next month**) or in SQL with `pkg_occupancy_forecast.forecast_next_month`.
   Only the ADMINISTRATOR role may do it (others get ORA-20021).
2. Oracle predicts next month for every ward with the best method and stores it in
   `occupancy_forecasts`. The alerts of the earlier forecast are closed.
3. The trigger `trg_forecast_capacity_alert` checks each new prediction: if a department is
   predicted to reach its alert threshold (e.g. 85%), it creates a `FORECAST_CAPACITY` alert.
4. The alert appears on the Admin page; the forecast run is written to the audit log.

A forecast is only a warning for planning. It never blocks or delays an admission.

## Where each part is

| Part | File |
|---|---|
| The two methods, the test, the forecast | `database/packages/pkg_occupancy_forecast.sql` |
| The predictions (and their errors) | table `occupancy_forecasts` (`database/tables/occupancy_forecasts.sql`) |
| The comparison (MAE, RMSE) | view `v_forecast_method_comparison` (`database/views/`) |
| The alert | trigger `database/triggers/trg_forecast_capacity_alert.sql` |
| Proof for the video | `database/tests/proofs/08_forecast.sql` |
| On the website | Findings dashboard (method chart, question 5) and the Admin page (Run forecast) |
| Python check and charts | `prediction/compare_methods.py`, `prediction/charts/` |

## Run it

In SQL (as HBOPAMS, user 1 = the administrator `data.admin`):

```sql
SET SERVEROUTPUT ON
EXEC pkg_occupancy_forecast.run_backtest(1, 2025);             -- test both methods on 2025
EXEC pkg_occupancy_forecast.print_method_comparison(1, 2025);  -- MAE / RMSE table
EXEC pkg_occupancy_forecast.forecast_next_month(1);            -- forecast next month, raise alerts
```

The Python check (from the project folder; it reads the database login from `app/api/.env`):

```powershell
python -m pip install oracledb matplotlib
python prediction/compare_methods.py
```

It prints both methods' results next to Oracle's and says whether they are the same, then saves
the two charts above in `prediction/charts/`. Result on our data: **Python and Oracle give the
same result** (same number of predictions, same MAE and RMSE), which shows Oracle's calculation is correct.
