# Proof scripts (for the demo video)

Each script proves one thing the lecturer asks for. Scripts 02-05 create test patients and change
data, then end with `ROLLBACK`, so the database is left exactly as it was and they can be run again.

Run from this folder:

```powershell
cd database\tests\proofs
sqlplus hbopams/your_password@localhost:1521/XEPDB1 @run_all.sql
```

or one script at a time, for example `@02_triggers.sql`.

| Script | What it proves | What you see |
|---|---|---|
| `01_tables_and_keys.sql` | The tables exist, each has a primary key, and they hold data | 30 tables with PK and row count; no table without a PK; 30 PK, 44 FK, 11 unique, 211 check |
| `02_triggers.sql` | Each of the 5 triggers fires by itself | a bed history row; two admissions blocked (occupied bed, adult in the children's ward); a HIGH_OCCUPANCY alert; occupancy % and quality flag recalculated; a FORECAST_CAPACITY alert |
| `03_roles_and_inactive_user.sql` | Roles are checked and an inactive user cannot act | ORA-20021 wrong role, ORA-20022 unknown user, ORA-20020 inactive nurse, allowed again after reactivation, ORA-20044 admin cannot deactivate himself |
| `04_audit_log.sql` | Important actions are logged with user and time | register, admit, doctor note, discharge, clean: 5 audit rows with timestamp and username |
| `05_business_rule_errors.sql` | Wrong data stops with a clear error | future birth date, duplicate hospital number, two beds for one patient, full ward, cleaning a clean bed, threshold 150%, invalid bed status |

`_setup.sql` is shared by all scripts: it looks up the demo users (`data.admin`, `aline.nurse`,
`grace.recep`, `eric.doctor`) and the wards (Medical, Surgical, Paediatrics) by name.
