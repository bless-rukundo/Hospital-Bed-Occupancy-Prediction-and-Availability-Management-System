# Staging

Raw copies of each historical source, before any cleaning. Every column is text so that badly
formatted values can still be loaded, inspected and rejected with a reason in PL/SQL.

| Object | Source | Notes |
|---|---|---|
| `stg_rem20_ext.sql` | Chile REM-20 CSV | External table. Needs the `REM20_DIR` directory object (DBA setup, see `../INSTALLATION.md`); not part of `install.sql`. |
| `stg_rem20.sql` | Chile REM-20 CSV | Staging table filled by `pkg_rem20_load.run_full_load`, with the load run and source line number of every row. |

Planned: staging tables for the Kaggle hospital-bed files (patients, weekly services, staff,
staff schedules), following the mapping in `../../docs/DATA_PIPELINE.md`.
