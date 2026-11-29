# Data loading

Loading and cleaning logic lives in PL/SQL packages in `../packages/`:

| Package | Source | What it does |
|---|---|---|
| `pkg_rem20_load` | Chile REM-20 | External table → `stg_rem20` → reference tables → `bed_monthly_stats` using `BULK COLLECT` and `FORALL ... SAVE EXCEPTIONS`; rejected rows go to `rejected_data_rows` with a reason; counts go to `data_load_runs`; `print_load_report` prints what was loaded and rejected. |

Every source row ends up either loaded or rejected, never lost. The load report checks this
(`rows in file = loaded + rejected`).

Planned: a loading package for the Kaggle hospital-bed files.
