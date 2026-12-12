# Hospital Bed Occupancy Prediction and Availability Management System (HBOPAMS)

INSY 8311 Database Development with PL/SQL — final project prototype.

HBOPAMS helps hospital staff manage bed availability and admission workflows, and uses
real historical hospital data and predictions to plan capacity. Oracle Database is the
source of truth; every business rule and permission check is enforced in PL/SQL.

> Prototype only, not a live hospital deployment. Operational records (patients, admissions,
> beds) are demonstration data. Predictions are estimates and must never delay an emergency admission.

## Demo video

**[Watch the demo video on Google Drive](https://drive.google.com/file/d/1b3VTzvdlxQYn8srng4a1etlkR2uKf6dd/view?usp=sharing)**:
the 14 demo steps, from the problem and the ER diagram to the triggers, the prediction, the
website and a live rule change. The commands used are in [docs/VIDEO_SCRIPT.md](docs/VIDEO_SCRIPT.md)
and [database/tests/demo_video.sql](database/tests/demo_video.sql).

## Components

| Component | What it does | Status |
|---|---|---|
| Operational bed management | Departments, rooms, beds, patients, staff, users, roles, admission requests, admissions; bed lifecycle `AVAILABLE → OCCUPIED → CLEANING → AVAILABLE`; capacity alerts; audit trail | Built |
| Historical data — Chile REM-20 | Monthly occupied/available bed-days, discharges, deaths and transfers for every public hospital ward in Chile (2014–2026) | Loaded and cleaned |
| Historical data — Kaggle hospital beds | Patient stays, weekly requests/admissions/refusals, staff and staff schedules (with staff identity matching) | Loaded in Oracle (`pkg_kaggle_load`) |
| Prediction | Monthly ward occupancy forecast with two methods (MOVING_AVG_3, SEASONAL_TREND) compared with MAE/RMSE on 2025; the better one forecasts next month and the forecasts raise capacity alerts. See [prediction/README.md](prediction/README.md) | Built (PL/SQL, checked in Python) |
| Analytics | Reporting views answering the 5 project questions; charts and 3 findings on the website's Findings dashboard | Built |
| AI assistant | "Ask the system": answers questions in plain words using only approved views, in a read-only transaction. See [chatbot/README.md](chatbot/README.md) | Built |
| User interface | Website (Option A): login per role, bed board, admissions, administration, dashboard, chatbot; shows Oracle's error messages | Built (`app/`) |

## Data sources

| Source | Content | Rows | Link |
|---|---|---|---|
| Chile Ministry of Health (MINSAL/DEIS), REM-20 hospitalisation indicators | Monthly bed-days and outcomes per hospital ward, 2014-01 to 2026-09 | 169,555 | [datos.gob.cl](https://datos.gob.cl/dataset/indicadores-hospitalarios-rem20/resource/657cc933-eac8-4bfc-b004-c4d6dcd988a8) (Creative Commons Non-Commercial) |
| Kaggle "Hospital bed management" | Patients, weekly service statistics, staff, staff schedules (synthetic) | ~7,870 | Kaggle |

Each source keeps its own structure and origin. Historical data is stored separately from the
operational tables; the two are connected only through reporting dimensions (for example, a
department can be linked to a REM-20 hospital and ward type). Aggregate occupancy figures are never
treated as individual bed or patient records.

## Roles

| Role | Can do |
|---|---|
| Administrator | Manage users, departments and settings; run data loads and forecasts; view audit and reports |
| Receptionist | Register patients, check availability, create admission requests |
| Nurse | Assign beds, discharge patients, update bed status, confirm cleaning |
| Doctor | View patient and admission information, give discharge recommendations |

## Main database objects

- **Operational tables:** `departments`, `rooms`, `beds`, `patients`, `staff`, `app_users`, `user_roles`,
  `user_sessions`, `admission_requests`, `admissions`, `bed_status_history`, `capacity_alerts`, `audit_log`
- **Data loading:** `stg_rem20_ext` (external table), `stg_rem20` (staging), `data_load_runs`, `rejected_data_rows`
- **REM-20 history:** `health_services`, `hospitals`, `hospital_name_aliases`, `functional_areas`,
  `bed_monthly_stats`, `occupancy_forecasts`
- **Packages:** `pkg_security`, `pkg_bed_management`, `pkg_rem20_load`, `pkg_kaggle_load`, `pkg_occupancy_forecast`
- **Triggers:** `trg_bed_status_history`, `trg_validate_admission_bed`, `trg_high_occupancy_alert`,
  `trg_room_capacity_alert`, `trg_bed_stats_quality`, `trg_forecast_capacity_alert`
- **Reporting views:** `v_bed_summary`, `v_room_summary`, `v_capacity_alerts`, `v_open_alerts`, `v_rem20_monthly`, `v_national_monthly_occupancy`,
  `v_q1_top_occupancy_12m`, `v_q2_yearly_occupancy`, `v_q3_over_capacity`, `v_q4_ward_type_outcomes`,
  `v_q5_occupancy_forecast`, `v_forecast_method_comparison`, `v_kaggle_service_demand`, `v_kaggle_staff_identity_review`

## Install

See [database/INSTALLATION.md](database/INSTALLATION.md). In short: create the `HBOPAMS` schema and the
`REM20_DIR` directory as a DBA, run `database/install.sql` as `HBOPAMS` from inside the `database`
folder, then load the data and run the demo scripts.

[database/LEARNING_GUIDE.md](database/LEARNING_GUIDE.md) explains the operational tables and constraints in plain language.
[docs/DATA_PIPELINE.md](docs/DATA_PIPELINE.md) describes the Python cleaning of the Kaggle files.
[docs/erd/ERD.md](docs/erd/ERD.md) shows the entity relationship diagrams (32 tables, 48 foreign keys) and why each table exists.

## Folder map

```text
database/       Oracle DDL, PL/SQL packages, triggers, views, staging, demo data
data/raw/       Source files (not committed): REM-20 CSV and Kaggle files
src/, tests/    Python cleaning pipeline for the Kaggle files and its tests
prediction/     How the prediction works, a Python check of Oracle's results and its charts
chatbot/        Where the AI assistant lives and how it stays read-only
app/            Website: api/ (Node + Express, calls the PL/SQL packages) and web/ (React)
docs/           Pipeline notes, rubric plan, report material
```
