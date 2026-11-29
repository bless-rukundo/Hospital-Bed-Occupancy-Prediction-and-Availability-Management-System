# Staging

Raw copies of each historical source, before any cleaning. Every column is text so that badly
formatted values can still be loaded, inspected and rejected with a reason in PL/SQL.

| Object | Source | Notes |
|---|---|---|
| `stg_rem20_ext.sql` | Chile REM-20 CSV | External table. Needs the `REM20_DIR` directory object (DBA setup, see `../INSTALLATION.md`); not part of `install.sql`. |
| `stg_rem20.sql` | Chile REM-20 CSV | Staging table filled by `pkg_rem20_load.run_full_load`, with the load run and source line number of every row. |

| `stg_kaggle_ext.sql` | Kaggle hospital-bed CSVs | Four external tables (`stg_kaggle_patients_ext`, `stg_kaggle_services_weekly_ext`, `stg_kaggle_staff_ext`, `stg_kaggle_schedule_ext`). Reads from the same `REM20_DIR` directory object; not part of `install.sql`. |
| `stg_kaggle.sql` | Kaggle hospital-bed CSVs | Four raw staging tables (`stg_kaggle_patients`, `stg_kaggle_services_weekly`, `stg_kaggle_staff`, `stg_kaggle_schedule`), all text, with the load run and source line number of every row. |

Flow for each source: **CSV file → external table (reads the file) → staging table (raw copy, all
text) → PL/SQL cleaning → final tables, or `rejected_data_rows` with a reason.**
