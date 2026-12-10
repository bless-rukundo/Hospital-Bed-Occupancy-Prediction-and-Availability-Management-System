-- Runs the eight proofs one after the other. Proofs 1-7 keep nothing (each ends with ROLLBACK);
-- proof 8 runs the real forecast, which replaces the latest forecast and its alerts.
-- From the database/tests/proofs folder:
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @run_all.sql
@@01_tables_and_keys.sql
@@02_triggers.sql
@@03_roles_and_inactive_user.sql
@@04_audit_log.sql
@@05_business_rule_errors.sql
@@06_room_reminder.sql
@@07_login.sql
@@08_forecast.sql
EXIT
