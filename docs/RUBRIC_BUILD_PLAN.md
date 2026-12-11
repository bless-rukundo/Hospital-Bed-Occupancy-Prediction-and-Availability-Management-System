# Rubric build plan

Each marking item, the evidence for it, and its status. Every item is demonstrated live.

| Marks | Evidence | Status |
|---:|---|---|
| 2 Proposal | Approved HBOPAMS proposal | Approved |
| 5 Database design | 20+ related tables with PK/FK/check/unique constraints, ERD | Done: 32 tables, 48 foreign keys; ERD in `docs/erd/ERD.md` (images and CSV in `docs/erd/`) |
| 12 PL/SQL, rules, access | Packages, procedures, functions, explicit cursors, custom exceptions, `BULK COLLECT`/`FORALL`, role checks in every action, 4+ automatic triggers, audit history | Done: procedures for all 4 roles (Receptionist, Nurse, Doctor, Administrator), each protected by `pkg_security` |
| 5 Real data | Source link, external + staging tables, PL/SQL cleaning, rejected-row table, load report | Done: REM-20 (169,555 read, 3,202 rejected) and Kaggle (7,870 read, 0 rejected) |
| 4 Answers/prediction | Question views, charts, three findings, two forecast methods with MAE/RMSE, forecast used for alerts | Done: findings dashboard in the web app (three findings, charts for Q1-Q5, MAE/RMSE method comparison) |
| 3 Ask your system | AI reads only approved views; cannot change data or invent answers | To build |
| 3 Easy use | Interface calling only PL/SQL packages and showing Oracle errors | Done: React + TypeScript + Tailwind web app (`app/web`) over the API (`app/api`); Oracle errors shown in a red box |
| 6 Demo | Demo script; explanation of each rule; a prepared live rule change | Proof scripts ready in `database/tests/proofs` (tables and keys, triggers, roles and inactive user, audit log, errors); demo script to write |

## Automatic actions (triggers)

| Trigger | Event | Action | Status |
|---|---|---|---|
| `trg_bed_status_history` | Bed status changes | Stores a history row with the staff member who made the change | Done |
| `trg_validate_admission_bed` | Admission inserted/updated | Blocks an admission without an available bed, or into a ward that does not fit the patient's age | Done |
| `trg_bed_stats_quality` | REM-20 monthly row inserted/updated | Calculates occupancy % and assigns a quality flag | Done |
| `trg_forecast_capacity_alert` | Future forecast stored | Creates a capacity alert for linked departments at/above threshold | Done |
| `trg_high_occupancy_alert` | Bed statuses change | Creates a HIGH_OCCUPANCY alert when a department reaches its threshold (no duplicate while one is open) | Done |

## Business rules (from the approved proposal)

| # | Rule | Enforced by | Status |
|---|---|---|---|
| 1 | An occupied bed cannot be assigned again | `trg_validate_admission_bed`, unique index on active admission per bed | Done |
| 2 | A bed under cleaning cannot be assigned | `trg_validate_admission_bed` (only `AVAILABLE` beds) | Done |
| 3 | A bed under maintenance cannot be assigned | `trg_validate_admission_bed` (only `AVAILABLE` beds) | Done |
| 4 | A patient cannot have two active bed assignments | `pkg_bed_management.admit_patient` (ORA-20015) + unique index `uq_active_admission_patient` | Done |
| 5 | Only compatible beds can be assigned | `trg_validate_admission_bed`: patient age vs the linked ward's `min_age`/`max_age` (ORA-20003, ORA-20004) | Done |
| 6 | Discharge closes the assignment and sends the bed to `CLEANING` | `pkg_bed_management.discharge_patient` | Done |
| 7 | Only authorised users confirm cleaning | `pkg_bed_management.mark_bed_clean` + `pkg_security` | Done |
| 8 | Inactive users cannot act | `pkg_security.assert_role` | Done |
| 9 | Unauthorised actions stop with a clear error | `pkg_security.assert_role` (ORA-20020/21/22) | Done |
| 10 | Important changes are audited | `audit_log` inserts in every package, with the acting user (`app_user_id`) | Done |
