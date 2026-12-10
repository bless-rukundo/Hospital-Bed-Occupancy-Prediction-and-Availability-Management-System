-- Runs the seven proofs one after the other. Nothing is kept: each script ends with ROLLBACK.
-- From the database/tests/proofs folder:
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @run_all.sql
@@01_tables_and_keys.sql
@@02_triggers.sql
@@03_roles_and_inactive_user.sql
@@04_audit_log.sql
@@05_business_rule_errors.sql
@@06_room_reminder.sql
@@07_login.sql
EXIT
