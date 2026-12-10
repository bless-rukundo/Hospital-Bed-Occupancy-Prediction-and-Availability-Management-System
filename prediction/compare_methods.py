"""Check the prediction made in Oracle, with a second program (Python).

Oracle (pkg_occupancy_forecast) predicts every ward's monthly bed occupancy with two methods
and compares them on 2025, a year whose real values are known. This script:
  1. reads the same cleaned monthly data from Oracle (table bed_monthly_stats),
  2. predicts every month of 2025 again, with the same two methods, in Python,
  3. calculates the errors (MAE, RMSE) and checks that they equal Oracle's numbers,
  4. saves two charts in prediction/charts/ for the README and the report.

Run from the project folder:   python prediction/compare_methods.py
Needs:                         python -m pip install oracledb matplotlib
The database login is read from app/api/.env (the same file the website API uses).
"""
import math
from pathlib import Path

import matplotlib
matplotlib.use("Agg")            # draw the charts into files, no window
import matplotlib.pyplot as plt
import oracledb

YEAR = 2025                      # the test year (same as Oracle's backtest)
PROJECT = Path(__file__).resolve().parent.parent
CHARTS = PROJECT / "prediction" / "charts"


def read_login():
    """Read DB_USER, DB_PASSWORD and DB_CONNECT from app/api/.env."""
    settings = {}
    for line in (PROJECT / "app" / "api" / ".env").read_text().splitlines():
        if "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            settings[key.strip()] = value.strip()
    return settings["DB_USER"], settings["DB_PASSWORD"], settings["DB_CONNECT"]


def average(values):
    return sum(values) / len(values)


# ---- 1. Read the data from Oracle -------------------------------------------------------
user, password, connect = read_login()
with oracledb.connect(user=user, password=password, dsn=connect) as connection:
    cursor = connection.cursor()

    # Monthly occupancy of every ward. SUSPECT and OUTLIER rows are left out, as in Oracle.
    cursor.execute("""
        SELECT hospital_code, area_code, stat_year, stat_month, occupancy_pct
          FROM bed_monthly_stats
         WHERE quality_flag NOT IN ('SUSPECT', 'OUTLIER')""")
    # history[ward][month number] = occupancy %.  Month number = year * 12 + month - 1,
    # so "3 months earlier" is simply month - 3 (the same trick as in the package).
    history = {}
    for hospital, area, year, month, occupancy in cursor:
        history.setdefault((hospital, area), {})[year * 12 + month - 1] = float(occupancy)

    # Oracle's own result, to compare with ours at the end.
    cursor.execute("""
        SELECT forecast_method, forecasts_tested, mae_pct_points, rmse_pct_points
          FROM v_forecast_method_comparison WHERE target_year = :year""", year=YEAR)
    oracle = {method: (tested, float(mae), float(rmse)) for method, tested, mae, rmse in cursor}

    # The ward linked to the live General Medicine department, for the second chart.
    cursor.execute("SELECT hospital_code, area_code FROM departments WHERE department_name = 'General Medicine'")
    example_ward = cursor.fetchone()

# ---- 2. Predict every month of the test year with both methods --------------------------
errors = {"MOVING_AVG_3": [], "SEASONAL_TREND": []}
example = {"month": [], "actual": [], "MOVING_AVG_3": [], "SEASONAL_TREND": []}

for ward, months in history.items():
    for target in range(YEAR * 12, YEAR * 12 + 12):
        if target not in months:
            continue                                     # no real value to compare with
        previous_3 = [months[m] for m in (target - 1, target - 2, target - 3) if m in months]
        same_month_last_year = months.get(target - 12)
        previous_3_last_year = [months[m] for m in (target - 13, target - 14, target - 15) if m in months]
        # Same rule as Oracle: both methods need enough history, so they are tested on the same months.
        if len(previous_3) < 2 or same_month_last_year is None or len(previous_3_last_year) < 2:
            continue

        # Method 1: the average of the previous 3 months.
        moving_avg = round(average(previous_3), 2)
        # Method 2: the same month last year, shifted by how much the last 3 months changed
        # compared with the same 3 months one year earlier (never below 0).
        trend = average(previous_3) - average(previous_3_last_year)
        seasonal = round(max(0, same_month_last_year + trend), 2)

        actual = months[target]
        errors["MOVING_AVG_3"].append(abs(moving_avg - actual))
        errors["SEASONAL_TREND"].append(abs(seasonal - actual))
        if ward == example_ward:
            example["month"].append(target % 12 + 1)
            example["actual"].append(actual)
            example["MOVING_AVG_3"].append(moving_avg)
            example["SEASONAL_TREND"].append(seasonal)

# ---- 3. Errors, and the check against Oracle --------------------------------------------
# MAE  = the average error, in percentage points.
# RMSE = like MAE, but big mistakes count more (errors are squared before averaging).
print(f"Test year {YEAR}: both methods predicted the same ward-months.\n")
print(f"{'Method':16}{'Tested':>8}{'MAE':>8}{'RMSE':>8}   Oracle (tested / MAE / RMSE)   Same?")
results = {}
all_same = True
for method, method_errors in errors.items():
    mae = round(average(method_errors), 2)
    rmse = round(math.sqrt(average([e * e for e in method_errors])), 2)
    results[method] = (mae, rmse)
    o_tested, o_mae, o_rmse = oracle[method]
    same = len(method_errors) == o_tested and abs(mae - o_mae) <= 0.01 and abs(rmse - o_rmse) <= 0.01
    all_same = all_same and same
    print(f"{method:16}{len(method_errors):>8}{mae:>8.2f}{rmse:>8.2f}   "
          f"{o_tested:>6} / {o_mae:5.2f} / {o_rmse:5.2f}            {'yes' if same else 'NO'}")

best = min(results, key=lambda m: results[m][0])
print(f"\nBest method (lowest MAE): {best}")
print("Python and Oracle give the same result." if all_same else "WARNING: Python and Oracle differ.")

# ---- 4. Charts ---------------------------------------------------------------------------
CHARTS.mkdir(exist_ok=True)
methods = list(results)
colors = ["#2563eb", "#f59e0b"]

# Chart 1: the error of each method (lower is better).
figure, axis = plt.subplots(figsize=(7, 4))
x = range(len(methods))
axis.bar([i - 0.2 for i in x], [results[m][0] for m in methods], width=0.4, label="MAE", color=colors[0])
axis.bar([i + 0.2 for i in x], [results[m][1] for m in methods], width=0.4, label="RMSE", color=colors[1])
for i, m in enumerate(methods):
    axis.text(i - 0.2, results[m][0], f"{results[m][0]:.2f}", ha="center", va="bottom")
    axis.text(i + 0.2, results[m][1], f"{results[m][1]:.2f}", ha="center", va="bottom")
axis.set_xticks(list(x), methods)
axis.set_ylabel("Error (occupancy percentage points)")
axis.set_title(f"Prediction error of the two methods, test year {YEAR} (lower is better)")
axis.legend()
figure.tight_layout()
figure.savefig(CHARTS / "method_errors.png", dpi=120)

# Chart 2: one ward, real occupancy against the two predictions, month by month.
if example["month"]:
    figure, axis = plt.subplots(figsize=(8, 4))
    axis.plot(example["month"], example["actual"], "k-o", label="Real occupancy")
    axis.plot(example["month"], example["MOVING_AVG_3"], "--o", color=colors[0], label="MOVING_AVG_3")
    axis.plot(example["month"], example["SEASONAL_TREND"], "--o", color=colors[1], label="SEASONAL_TREND")
    axis.set_xticks(range(1, 13))
    axis.set_xlabel(f"Month of {YEAR}")
    axis.set_ylabel("Bed occupancy (%)")
    axis.set_title(f"Ward {example_ward[0]} / {example_ward[1]} (linked to General Medicine)")
    axis.legend()
    figure.tight_layout()
    figure.savefig(CHARTS / "example_ward.png", dpi=120)

print(f"\nCharts saved in {CHARTS}")
