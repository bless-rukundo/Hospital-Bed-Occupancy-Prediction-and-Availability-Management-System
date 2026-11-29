# Data loading

Loading and cleaning logic lives in PL/SQL packages in `../packages/`:

| Package | Source | What it does |
|---|---|---|
| `pkg_rem20_load` | Chile REM-20 | External table → `stg_rem20` → reference tables → `bed_monthly_stats` using `BULK COLLECT` and `FORALL ... SAVE EXCEPTIONS`; rejected rows go to `rejected_data_rows` with a reason; counts go to `data_load_runs`; `print_load_report` prints what was loaded and rejected. |
| `pkg_kaggle_load` | Kaggle hospital beds | Four external tables → raw copy in `stg_kaggle_*` (unchanged, with line numbers) → `kaggle_staff`, `kaggle_patient_stays`, `kaggle_service_weeks`, `kaggle_schedule_identities` and `kaggle_staff_schedule` using `BULK COLLECT` and `FORALL`; rejected rows go to `rejected_data_rows` with every reason found; counts go to `data_load_runs`; `print_load_report` prints what was loaded and rejected; `approve_staff_match` / `reject_staff_match` review schedule staff identities. |

Every source row ends up either loaded or rejected, never lost. The load report checks this
(`rows in file = loaded + rejected`).
