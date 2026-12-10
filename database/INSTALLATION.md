# Install HBOPAMS

Tested on Oracle Database 21c XE (pluggable database `XEPDB1`).

## 1. One-time DBA setup (as SYSTEM or `sqlplus / as sysdba`)

Connect to the pluggable database `XEPDB1` (service name, not SID `XE`):

```sql
ALTER SESSION SET CONTAINER = XEPDB1;   -- only needed when connected as sysdba

CREATE USER hbopams IDENTIFIED BY "ChooseAPassword"
  DEFAULT TABLESPACE users QUOTA UNLIMITED ON users;
GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW, CREATE PROCEDURE,
      CREATE TRIGGER, CREATE SEQUENCE TO hbopams;

-- Folder the external table reads the REM-20 CSV from
CREATE OR REPLACE DIRECTORY rem20_dir AS 'C:\hbopams_data';
GRANT READ, WRITE ON DIRECTORY rem20_dir TO hbopams;
```

The Kaggle external tables read from the same `rem20_dir` folder, so no second directory is needed.

Copy `indicadores_rem20_20260725.csv` and the four Kaggle files (`patients.csv`,
`services_weekly.csv`, `staff.csv`, `staff_schedule.csv`) into `C:\hbopams_data`. Use a plain folder, not OneDrive:
the Oracle service may not be able to read OneDrive folders.

## 2. Create the schema objects (as HBOPAMS)

Run from **inside the `database` folder** (SQL*Plus cannot resolve the nested `@@` paths when the
project path contains spaces and the script is started from the project root):

```powershell
cd database
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @install.sql
```

`install.sql` checks that it runs as `HBOPAMS`, stops at the first error, and creates in order:
tables → constraints and indexes → views → packages → triggers. It only works on an empty schema.

Then create the external table:

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @staging/stg_rem20_ext.sql
```

Check: `SELECT COUNT(*) FROM stg_rem20_ext;` must return 169555.

Then create the Kaggle external tables (the script prints the four row counts at the end:
1000, 208, 110 and 6552):

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @staging/stg_kaggle_ext.sql
```

Already installed before the Kaggle staging tables existed? Add them without reinstalling:

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_kaggle_staging.sql
```

Installed before the room reminder existed? Add it, then build the rooms from the Kaggle data:

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_room_capacity_alerts.sql
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @demo_data/build_rooms_from_kaggle.sql
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @demo_data/link_demo_departments.sql
```

Installed before the synchronization metadata existed (`data_load_runs` sync columns and
`bed_monthly_stats_history`)? Add them without reinstalling (or open the file in SQL Developer and press F5):

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_sync_metadata.sql
```

Then add the incremental REM-20 sync (`pkg_rem20_load.sync_incremental`):

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_rem20_incremental_sync.sql
```

Then add the website login (passwords, sessions, lock after 5 wrong passwords) and give the
demo users their passwords:

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_login.sql
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @demo_data/seed_demo_passwords.sql
```

Then fix the forecast alerts (each new forecast now closes the alerts of the earlier one, so new
forecast warnings are no longer blocked):

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/fix_forecast_alerts.sql
```

Then fix two admission rules (a direct admission closes the patient's waiting requests; a bed must
belong to the admission's department) and add the open-alerts view used by the chatbot:

```powershell
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/fix_admission_rules.sql
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @views/v_open_alerts.sql
```

## 3. Load data and run the demo (as HBOPAMS, from the `database` folder)

```sql
@demo_data/seed_admin_user.sql        -- creates data.admin (ADMINISTRATOR)

SET SERVEROUTPUT ON
DECLARE v_run NUMBER; BEGIN
  pkg_rem20_load.run_full_load(1, v_run);     -- about 80 seconds
  pkg_rem20_load.print_load_report(1, v_run);
END;
/

DECLARE v_run NUMBER; BEGIN                 -- needs staging/stg_kaggle_ext.sql first
  pkg_kaggle_load.run_full_load(1, 'https://www.kaggle.com/datasets/jaderz/hospital-beds-management', v_run);
  COMMIT;
  pkg_kaggle_load.print_load_report(1, v_run);
END;
/

@demo_data/seed_demo_data.sql         -- demo nurse, patient and the Paediatrics demo ward
@demo_data/build_rooms_from_kaggle.sql -- rooms and beds from the Kaggle bed counts (166 beds)
@demo_data/link_demo_departments.sql  -- link departments to real REM-20 wards

BEGIN
  pkg_occupancy_forecast.run_backtest(1, 2025);
  pkg_occupancy_forecast.print_method_comparison(1, 2025);
  pkg_occupancy_forecast.forecast_next_month(1);   -- raises forecast alerts
END;
/

@tests/workflow_demo.sql              -- admission → discharge → cleaning lifecycle
@demo_data/seed_demo_passwords.sql    -- website passwords for the four demo users
```

Demo logins (demonstration only; only a salted hash is stored in the database):

| Username | Password | Role |
|---|---|---|
| `data.admin` | `Admin@2026` | ADMINISTRATOR |
| `aline.nurse` | `Nurse@2026` | NURSE |
| `grace.recep` | `Recep@2026` | RECEPTIONIST |
| `eric.doctor` | `Doctor@2026` | DOCTOR |

Five wrong passwords in a row lock an account; an administrator unlocks it by setting a new
password (`pkg_security.set_password`).

User id `1` is `data.admin` when the scripts are run in this order on a fresh schema.

## 4. Verify

```sql
SELECT object_type, status, COUNT(*) FROM user_objects GROUP BY object_type, status ORDER BY 1;
SELECT * FROM data_load_runs;
SELECT * FROM v_forecast_method_comparison;
SELECT * FROM capacity_alerts;
SELECT * FROM v_bed_summary ORDER BY department_name;
SELECT * FROM audit_log ORDER BY action_at;
```

All objects must be `VALID`. The workflow test shows the bed lifecycle
`AVAILABLE → OCCUPIED → CLEANING → AVAILABLE` with history and audit rows.
