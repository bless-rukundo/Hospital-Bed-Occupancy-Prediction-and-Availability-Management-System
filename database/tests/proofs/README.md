# Proof scripts (for the demo video)

Each script proves one thing the lecturer asks for. Scripts 02-07 create test patients and change
data, then end with `ROLLBACK`, so the database is left exactly as it was and they can be run again.
Script 08 runs the real forecast (an administrator action that commits): it replaces the latest
forecast and its alerts, so it can also be run again.

Run from this folder:

```powershell
cd database\tests\proofs
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @run_all.sql
```

or one script at a time, for example `@02_triggers.sql`.

| Script | What it proves | What you see |
|---|---|---|
| `01_tables_and_keys.sql` | The tables exist, each has a primary key, and they hold data | 30 tables with PK and row count; no table without a PK; 30 PK, 45 FK, 11 unique, 214 check (after the room reminder upgrade) |
| `02_triggers.sql` | The first 5 triggers fire by themselves | a bed history row; three admissions blocked (occupied bed, bed of another department, adult in the children's ward); a HIGH_OCCUPANCY alert; occupancy % and quality flag recalculated; a FORECAST_CAPACITY alert |
| `03_roles_and_inactive_user.sql` | Roles are checked and an inactive user cannot act | ORA-20021 wrong role, ORA-20022 unknown user, ORA-20020 inactive nurse, allowed again after reactivation, ORA-20044 admin cannot deactivate himself |
| `04_audit_log.sql` | Important actions are logged with user and time | register, admit, doctor note, discharge, clean: 5 audit rows with timestamp and username |
| `05_business_rule_errors.sql` | Wrong data stops with a clear error | future birth date, duplicate hospital number, two beds for one patient, full ward, cleaning a clean bed, threshold 150%, invalid bed status; a direct admission cancels the patient's waiting request |
| `06_room_reminder.sql` | The room reminder trigger warns before a room is full | a room fills up: ROOM_ALMOST_FULL at 2 free beds, ROOM_FULL at 0, both RESOLVED when beds are freed; nurse cannot change the reminder (ORA-20021), reminder 0 refused (ORA-20060) |
| `07_login.sql` | Passwords, sessions and account lock | wrong password counted, account locked after 5, locked/inactive/unknown users refused, only the administrator can set a password, short password refused, logout ends the session |
| `08_forecast.sql` | The prediction compares two methods and is used by the system | MAE/RMSE of MOVING_AVG_3 vs SEASONAL_TREND; nurse cannot forecast (ORA-20021); each forecast closes the earlier forecast alerts and the trigger raises new ones (one OPEN alert per department); audit rows |

`_setup.sql` is shared by all scripts: it looks up the demo users (`data.admin`, `aline.nurse`,
`grace.recep`, `eric.doctor`) and the wards (General Medicine, Surgery, Paediatrics) by name.
