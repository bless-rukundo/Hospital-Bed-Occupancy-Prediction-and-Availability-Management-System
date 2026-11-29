# Rubric build plan

Each marking item, the evidence for it, and its status. Every item is demonstrated live.

| Marks | Evidence | Status |
|---:|---|---|
| 2 Proposal | Approved HBOPAMS proposal | Approved |
| 5 Database design | 20+ related tables with PK/FK/check/unique constraints, ERD | Tables and constraints done; ERD to draw |
| 12 PL/SQL, rules, access | Packages, procedures, functions, explicit cursors, custom exceptions, `BULK COLLECT`/`FORALL`, role checks in every action, 4+ automatic triggers, audit history | Mostly done; business rules 4–5 and Receptionist/Doctor procedures to add |
| 5 Real data | Source link, external + staging tables, PL/SQL cleaning, rejected-row table, load report | Done for REM-20; Kaggle load to add |
| 4 Answers/prediction | Question views, charts, three findings, two forecast methods with MAE/RMSE, forecast used for alerts | Views and PL/SQL forecast done; Python ML model, charts and findings to add |
| 3 Ask your system | AI reads only approved views; cannot change data or invent answers | To build |
| 3 Easy use | Interface calling only PL/SQL packages and showing Oracle errors | To build |
| 6 Demo | Demo script; explanation of each rule; a prepared live rule change | To prepare |

## Automatic actions (triggers)

| Trigger | Event | Action | Status |
|---|---|---|---|
| `trg_bed_status_history` | Bed status changes | Stores a history row | Done |
| `trg_validate_admission_bed` | Admission inserted/updated | Blocks an admission without an available bed | Done |
| `trg_bed_stats_quality` | REM-20 monthly row inserted/updated | Calculates occupancy % and assigns a quality flag | Done |
| `trg_forecast_capacity_alert` | Future forecast stored | Creates a capacity alert for linked departments at/above threshold | Done |
| High-occupancy alert | Bed becomes occupied | Alert when a department reaches its threshold | Planned |

## Business rules (from the approved proposal)

| # | Rule | Enforced by | Status |
|---|---|---|---|
| 1 | An occupied bed cannot be assigned again | `trg_validate_admission_bed`, unique index on active admission per bed | Done |
| 2 | A bed under cleaning cannot be assigned | `trg_validate_admission_bed` (only `AVAILABLE` beds) | Done |
| 3 | A bed under maintenance cannot be assigned | `trg_validate_admission_bed` (only `AVAILABLE` beds) | Done |
| 4 | A patient cannot have two active bed assignments | — | Planned |
| 5 | Only compatible beds can be assigned | — (ward age range available in `functional_areas`) | Planned |
| 6 | Discharge closes the assignment and sends the bed to `CLEANING` | `pkg_bed_management.discharge_patient` | Done |
| 7 | Only authorised users confirm cleaning | `pkg_bed_management.mark_bed_clean` + `pkg_security` | Done |
| 8 | Inactive users cannot act | `pkg_security.assert_role` | Done |
| 9 | Unauthorised actions stop with a clear error | `pkg_security.assert_role` (ORA-20020/21/22) | Done |
| 10 | Important changes are audited | `audit_log` inserts in every package | Done |
