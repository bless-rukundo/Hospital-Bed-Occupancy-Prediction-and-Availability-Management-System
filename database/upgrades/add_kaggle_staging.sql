-- Adds the Kaggle raw staging tables to a database that was installed BEFORE they existed.
-- A fresh install does not need this: install.sql already creates them.
-- Run as HBOPAMS from inside the database folder (the @ paths below are relative to it):
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @upgrades/add_kaggle_staging.sql

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF

@00_schema_guard.sql
@staging/stg_kaggle.sql

-- Same constraints and indexes as in constraints/table_constraints.sql and indexes/performance_indexes.sql.
ALTER TABLE stg_kaggle_patients ADD CONSTRAINT pk_stg_kaggle_patients PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_patients ADD CONSTRAINT fk_stg_kaggle_patients_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE stg_kaggle_services_weekly ADD CONSTRAINT pk_stg_kaggle_services PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_services_weekly ADD CONSTRAINT fk_stg_kaggle_services_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE stg_kaggle_staff ADD CONSTRAINT pk_stg_kaggle_staff PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_staff ADD CONSTRAINT fk_stg_kaggle_staff_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE stg_kaggle_schedule ADD CONSTRAINT pk_stg_kaggle_schedule PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_schedule ADD CONSTRAINT fk_stg_kaggle_schedule_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

CREATE INDEX ix_stg_kaggle_patients_load ON stg_kaggle_patients(load_run_id, source_row_number);
CREATE INDEX ix_stg_kaggle_services_load ON stg_kaggle_services_weekly(load_run_id, source_row_number);
CREATE INDEX ix_stg_kaggle_staff_load ON stg_kaggle_staff(load_run_id, source_row_number);
CREATE INDEX ix_stg_kaggle_schedule_load ON stg_kaggle_schedule(load_run_id, source_row_number);

PROMPT [HBOPAMS] Kaggle staging tables added.
EXIT SUCCESS
