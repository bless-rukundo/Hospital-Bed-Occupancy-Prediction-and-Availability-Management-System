-- HBOPAMS clean schema installer for SQL*Plus.
-- Run from the project root while connected as HBOPAMS.
-- Example: sqlplus HBOPAMS/your_password@localhost:1521/XEPDB1 @database/install.sql
-- This script creates schema objects only. It does not load demo data or execute tests.

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET DEFINE OFF
SET ECHO ON

PROMPT [HBOPAMS] Verifying schema identity...
@@00_schema_guard.sql

PROMPT [HBOPAMS] Creating tables...
@@tables/departments.sql
@@tables/patients.sql
@@tables/staff.sql
@@tables/app_users.sql
@@tables/user_sessions.sql
@@tables/user_roles.sql
@@tables/rooms.sql
@@tables/beds.sql
@@tables/admissions.sql
@@tables/admission_requests.sql
@@tables/bed_status_history.sql
@@tables/audit_log.sql
@@tables/capacity_alerts.sql
@@tables/data_load_runs.sql
@@tables/rejected_data_rows.sql
@@tables/health_services.sql
@@tables/hospitals.sql
@@tables/hospital_name_aliases.sql
@@tables/functional_areas.sql
@@tables/bed_monthly_stats.sql
@@tables/bed_monthly_stats_history.sql
@@tables/occupancy_forecasts.sql
@@tables/kaggle_staff.sql
@@tables/kaggle_patient_stays.sql
@@tables/kaggle_service_weeks.sql
@@tables/kaggle_schedule_identities.sql
@@tables/kaggle_staff_schedule.sql
@@staging/stg_rem20.sql
@@staging/stg_kaggle.sql

PROMPT [HBOPAMS] Creating constraints and indexes...
@@constraints/table_constraints.sql
@@indexes/performance_indexes.sql

PROMPT [HBOPAMS] Creating reporting views...
@@views/v_bed_summary.sql
@@views/v_room_summary.sql
@@views/v_capacity_alerts.sql
@@views/v_open_alerts.sql
@@views/v_rem20_monthly.sql
@@views/v_national_monthly_occupancy.sql
@@views/v_q1_top_occupancy_12m.sql
@@views/v_q2_yearly_occupancy.sql
@@views/v_q3_over_capacity.sql
@@views/v_q4_ward_type_outcomes.sql
@@views/v_forecast_method_comparison.sql
@@views/v_q5_occupancy_forecast.sql
@@views/v_kaggle_service_demand.sql
@@views/v_kaggle_staff_identity_review.sql

PROMPT [HBOPAMS] Creating security and business packages...
@@security/pkg_security.sql
@@packages/pkg_bed_management.sql
@@packages/pkg_rem20_load.sql
@@packages/pkg_occupancy_forecast.sql
@@packages/pkg_kaggle_load.sql

PROMPT [HBOPAMS] Creating triggers...
@@triggers/trg_bed_status_history.sql
@@triggers/trg_validate_admission_bed.sql
@@triggers/trg_bed_stats_quality.sql
@@triggers/trg_forecast_capacity_alert.sql
@@triggers/trg_high_occupancy_alert.sql
@@triggers/trg_room_capacity_alert.sql

PROMPT [HBOPAMS] Schema installation completed successfully.
PROMPT [HBOPAMS] Next: @@demo_data/seed_admin_user.sql, run pkg_rem20_load.run_full_load, @@staging/stg_kaggle_ext.sql and pkg_kaggle_load.run_full_load, then the demo scripts (see INSTALLATION.md)
EXIT SUCCESS
