ALTER TABLE departments ADD PRIMARY KEY (department_id);
ALTER TABLE departments ADD CONSTRAINT uq_department_name UNIQUE (department_name);
ALTER TABLE departments ADD CONSTRAINT ck_dept_threshold CHECK (alert_threshold_pct BETWEEN 1 AND 100);

ALTER TABLE patients ADD PRIMARY KEY (patient_id);
ALTER TABLE patients ADD CONSTRAINT uq_patient_hospital_number UNIQUE (hospital_number);
ALTER TABLE patients ADD CONSTRAINT ck_patient_sex CHECK (sex IN ('FEMALE', 'MALE', 'OTHER', 'UNKNOWN'));

ALTER TABLE staff ADD PRIMARY KEY (staff_id);
ALTER TABLE staff ADD CONSTRAINT uq_staff_employee_number UNIQUE (employee_number);
ALTER TABLE staff ADD CONSTRAINT fk_staff_department FOREIGN KEY (department_id) REFERENCES departments(department_id);
ALTER TABLE staff ADD CONSTRAINT ck_staff_role CHECK (staff_role IN ('RECEPTIONIST', 'NURSE', 'DOCTOR', 'ADMINISTRATOR'));
ALTER TABLE staff ADD CONSTRAINT ck_staff_active CHECK (active_flag IN ('Y', 'N'));

ALTER TABLE app_users ADD PRIMARY KEY (user_id);
ALTER TABLE app_users ADD CONSTRAINT uq_app_user_staff UNIQUE (staff_id);
ALTER TABLE app_users ADD CONSTRAINT uq_app_user_username UNIQUE (username);
ALTER TABLE app_users ADD CONSTRAINT fk_app_user_staff FOREIGN KEY (staff_id) REFERENCES staff(staff_id);
ALTER TABLE app_users ADD CONSTRAINT ck_app_user_active CHECK (active_flag IN ('Y', 'N'));
ALTER TABLE app_users ADD CONSTRAINT ck_app_user_locked CHECK (locked_flag IN ('Y', 'N'));
ALTER TABLE app_users ADD CONSTRAINT ck_app_user_failed CHECK (failed_login_count >= 0);
ALTER TABLE app_users ADD CONSTRAINT ck_app_user_password CHECK ((password_hash IS NULL AND password_salt IS NULL) OR (password_hash IS NOT NULL AND password_salt IS NOT NULL));

ALTER TABLE user_sessions ADD CONSTRAINT pk_user_sessions PRIMARY KEY (session_id);
ALTER TABLE user_sessions ADD CONSTRAINT uq_session_token UNIQUE (token_hash);
ALTER TABLE user_sessions ADD CONSTRAINT fk_session_user FOREIGN KEY (user_id) REFERENCES app_users(user_id);
ALTER TABLE user_sessions ADD CONSTRAINT ck_session_expiry CHECK (expires_at > created_at);

ALTER TABLE user_roles ADD PRIMARY KEY (user_role_id);
ALTER TABLE user_roles ADD CONSTRAINT uq_user_role UNIQUE (user_id, role_name);
ALTER TABLE user_roles ADD CONSTRAINT fk_user_role_user FOREIGN KEY (user_id) REFERENCES app_users(user_id);
ALTER TABLE user_roles ADD CONSTRAINT fk_user_role_assigner FOREIGN KEY (assigned_by_id) REFERENCES app_users(user_id);
ALTER TABLE user_roles ADD CONSTRAINT ck_user_role_name CHECK (role_name IN ('RECEPTIONIST', 'NURSE', 'DOCTOR', 'ADMINISTRATOR'));

ALTER TABLE rooms ADD PRIMARY KEY (room_id);
ALTER TABLE rooms ADD CONSTRAINT uq_room_department_number UNIQUE (department_id, room_number);
ALTER TABLE rooms ADD CONSTRAINT fk_room_department FOREIGN KEY (department_id) REFERENCES departments(department_id);
ALTER TABLE rooms ADD CONSTRAINT ck_room_type CHECK (room_type IN ('GENERAL', 'PRIVATE', 'ICU', 'ISOLATION'));
ALTER TABLE rooms ADD CONSTRAINT ck_room_low_beds CHECK (low_beds_threshold BETWEEN 1 AND 9);

ALTER TABLE beds ADD PRIMARY KEY (bed_id);
ALTER TABLE beds ADD CONSTRAINT uq_bed_code UNIQUE (bed_code);
ALTER TABLE beds ADD CONSTRAINT fk_bed_room FOREIGN KEY (room_id) REFERENCES rooms(room_id);
ALTER TABLE beds ADD CONSTRAINT ck_bed_status CHECK (bed_status IN ('AVAILABLE', 'OCCUPIED', 'CLEANING', 'MAINTENANCE'));

ALTER TABLE admissions ADD PRIMARY KEY (admission_id);
ALTER TABLE admissions ADD CONSTRAINT fk_admission_patient FOREIGN KEY (patient_id) REFERENCES patients(patient_id);
ALTER TABLE admissions ADD CONSTRAINT fk_admission_department FOREIGN KEY (department_id) REFERENCES departments(department_id);
ALTER TABLE admissions ADD CONSTRAINT fk_admission_bed FOREIGN KEY (bed_id) REFERENCES beds(bed_id);
ALTER TABLE admissions ADD CONSTRAINT fk_admitted_by FOREIGN KEY (admitted_by_staff_id) REFERENCES staff(staff_id);
ALTER TABLE admissions ADD CONSTRAINT fk_discharged_by FOREIGN KEY (discharge_recorded_by_id) REFERENCES staff(staff_id);
ALTER TABLE admissions ADD CONSTRAINT ck_admission_status CHECK (admission_status IN ('PENDING', 'ADMITTED', 'DISCHARGED', 'CANCELLED'));
ALTER TABLE admissions ADD CONSTRAINT ck_discharge_after_admission CHECK (discharged_at IS NULL OR discharged_at >= admitted_at);

ALTER TABLE admission_requests ADD PRIMARY KEY (request_id);
ALTER TABLE admission_requests ADD CONSTRAINT fk_request_patient FOREIGN KEY (patient_id) REFERENCES patients(patient_id);
ALTER TABLE admission_requests ADD CONSTRAINT fk_request_department FOREIGN KEY (department_id) REFERENCES departments(department_id);
ALTER TABLE admission_requests ADD CONSTRAINT fk_request_requester FOREIGN KEY (requested_by_user_id) REFERENCES app_users(user_id);
ALTER TABLE admission_requests ADD CONSTRAINT fk_request_reviewer FOREIGN KEY (reviewed_by_user_id) REFERENCES app_users(user_id);
ALTER TABLE admission_requests ADD CONSTRAINT ck_request_priority CHECK (priority_level IN ('ROUTINE', 'URGENT', 'EMERGENCY'));
ALTER TABLE admission_requests ADD CONSTRAINT ck_request_status CHECK (request_status IN ('PENDING', 'APPROVED', 'REJECTED', 'CANCELLED'));

ALTER TABLE bed_status_history ADD PRIMARY KEY (bed_status_history_id);
ALTER TABLE bed_status_history ADD CONSTRAINT fk_bed_history_bed FOREIGN KEY (bed_id) REFERENCES beds(bed_id);
ALTER TABLE bed_status_history ADD CONSTRAINT fk_bed_history_staff FOREIGN KEY (changed_by_staff_id) REFERENCES staff(staff_id);
ALTER TABLE bed_status_history ADD CONSTRAINT ck_history_old_status CHECK (old_status IS NULL OR old_status IN ('AVAILABLE', 'OCCUPIED', 'CLEANING', 'MAINTENANCE'));
ALTER TABLE bed_status_history ADD CONSTRAINT ck_history_new_status CHECK (new_status IN ('AVAILABLE', 'OCCUPIED', 'CLEANING', 'MAINTENANCE'));

ALTER TABLE audit_log ADD PRIMARY KEY (audit_id);
ALTER TABLE audit_log ADD CONSTRAINT fk_audit_user FOREIGN KEY (app_user_id) REFERENCES app_users(user_id);

ALTER TABLE capacity_alerts ADD PRIMARY KEY (alert_id);
ALTER TABLE capacity_alerts ADD CONSTRAINT fk_alert_department FOREIGN KEY (department_id) REFERENCES departments(department_id);
ALTER TABLE capacity_alerts ADD CONSTRAINT fk_alert_resolver FOREIGN KEY (resolved_by_id) REFERENCES app_users(user_id);
ALTER TABLE capacity_alerts ADD CONSTRAINT fk_alert_room FOREIGN KEY (room_id) REFERENCES rooms(room_id);
ALTER TABLE capacity_alerts ADD CONSTRAINT ck_alert_type CHECK (alert_type IN ('HIGH_OCCUPANCY', 'NO_AVAILABLE_BEDS', 'FORECAST_CAPACITY', 'ROOM_ALMOST_FULL', 'ROOM_FULL'));
ALTER TABLE capacity_alerts ADD CONSTRAINT ck_alert_room CHECK (alert_type NOT IN ('ROOM_ALMOST_FULL', 'ROOM_FULL') OR room_id IS NOT NULL);
ALTER TABLE capacity_alerts ADD CONSTRAINT ck_alert_status CHECK (alert_status IN ('OPEN', 'RESOLVED'));

ALTER TABLE data_load_runs ADD PRIMARY KEY (load_run_id);
ALTER TABLE data_load_runs ADD CONSTRAINT ck_load_status CHECK (load_status IN ('RUNNING', 'COMPLETED', 'FAILED', 'SKIPPED'));
ALTER TABLE data_load_runs ADD CONSTRAINT ck_load_sync_counts CHECK (inserted_row_count >= 0 AND updated_row_count >= 0 AND unchanged_row_count >= 0);
ALTER TABLE rejected_data_rows ADD PRIMARY KEY (rejected_row_id);
ALTER TABLE rejected_data_rows ADD CONSTRAINT fk_rejected_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

-- ===== REM-20 historical data (Chile MINSAL/DEIS) =====
ALTER TABLE health_services ADD CONSTRAINT pk_health_services PRIMARY KEY (sss_code);

ALTER TABLE hospitals ADD CONSTRAINT pk_hospitals PRIMARY KEY (hospital_code);
ALTER TABLE hospitals ADD CONSTRAINT fk_hospital_sss FOREIGN KEY (sss_code) REFERENCES health_services(sss_code);
ALTER TABLE hospitals ADD CONSTRAINT ck_hospital_years CHECK (first_year IS NULL OR last_year IS NULL OR first_year <= last_year);

ALTER TABLE hospital_name_aliases ADD CONSTRAINT pk_hospital_name_aliases PRIMARY KEY (hospital_code, alias_name);
ALTER TABLE hospital_name_aliases ADD CONSTRAINT fk_alias_hospital FOREIGN KEY (hospital_code) REFERENCES hospitals(hospital_code);
ALTER TABLE hospital_name_aliases ADD CONSTRAINT ck_alias_years CHECK (first_seen_year <= last_seen_year);

ALTER TABLE functional_areas ADD CONSTRAINT pk_functional_areas PRIMARY KEY (area_code);
ALTER TABLE functional_areas ADD CONSTRAINT ck_area_care_level CHECK (care_level IN ('ADULT', 'PEDIATRIC', 'NEONATAL', 'OBSTETRIC', 'ICU', 'PSYCHIATRIC', 'OTHER'));
ALTER TABLE functional_areas ADD CONSTRAINT ck_area_age_range CHECK (min_age >= 0 AND max_age <= 120 AND min_age <= max_age);

ALTER TABLE stg_rem20 ADD CONSTRAINT pk_stg_rem20 PRIMARY KEY (stg_row_id);
ALTER TABLE stg_rem20 ADD CONSTRAINT fk_stg_rem20_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

-- ===== Kaggle raw staging (one row per source line, linked to its load run) =====
ALTER TABLE stg_kaggle_patients ADD CONSTRAINT pk_stg_kaggle_patients PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_patients ADD CONSTRAINT fk_stg_kaggle_patients_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE stg_kaggle_services_weekly ADD CONSTRAINT pk_stg_kaggle_services PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_services_weekly ADD CONSTRAINT fk_stg_kaggle_services_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE stg_kaggle_staff ADD CONSTRAINT pk_stg_kaggle_staff PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_staff ADD CONSTRAINT fk_stg_kaggle_staff_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE stg_kaggle_schedule ADD CONSTRAINT pk_stg_kaggle_schedule PRIMARY KEY (stg_row_id);
ALTER TABLE stg_kaggle_schedule ADD CONSTRAINT fk_stg_kaggle_schedule_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

ALTER TABLE bed_monthly_stats ADD CONSTRAINT pk_bed_monthly_stats PRIMARY KEY (stat_id);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT uq_bed_monthly_stats UNIQUE (hospital_code, area_code, stat_year, stat_month);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT fk_stats_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT fk_stats_hospital FOREIGN KEY (hospital_code) REFERENCES hospitals(hospital_code);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT fk_stats_area FOREIGN KEY (area_code) REFERENCES functional_areas(area_code);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT ck_stats_month CHECK (stat_month BETWEEN 1 AND 12);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT ck_stats_year CHECK (stat_year BETWEEN 2000 AND 2100);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT ck_stats_non_negative CHECK (
    occupied_bed_days >= 0 AND available_bed_days > 0 AND stay_days >= 0
    AND discharges >= 0 AND deaths >= 0 AND transfers >= 0);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT ck_stats_deaths CHECK (deaths <= discharges);
ALTER TABLE bed_monthly_stats ADD CONSTRAINT ck_stats_quality_flag CHECK (quality_flag IN ('OK', 'LONG_STAY', 'OVER_CAPACITY', 'INCONSISTENT', 'OUTLIER', 'SUSPECT'));

-- Previous values of revised REM-20 rows (no FK to bed_monthly_stats on purpose, see the table file).
ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT pk_bed_stats_history PRIMARY KEY (history_id);
ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT fk_stats_hist_prev_load FOREIGN KEY (previous_load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT fk_stats_hist_revised_load FOREIGN KEY (revised_by_load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE bed_monthly_stats_history ADD CONSTRAINT ck_stats_hist_month CHECK (stat_month BETWEEN 1 AND 12);

ALTER TABLE occupancy_forecasts ADD CONSTRAINT pk_occupancy_forecasts PRIMARY KEY (forecast_id);
ALTER TABLE occupancy_forecasts ADD CONSTRAINT uq_occupancy_forecast UNIQUE (hospital_code, area_code, target_year, target_month, forecast_method);
ALTER TABLE occupancy_forecasts ADD CONSTRAINT fk_forecast_hospital FOREIGN KEY (hospital_code) REFERENCES hospitals(hospital_code);
ALTER TABLE occupancy_forecasts ADD CONSTRAINT fk_forecast_area FOREIGN KEY (area_code) REFERENCES functional_areas(area_code);
ALTER TABLE occupancy_forecasts ADD CONSTRAINT fk_forecast_user FOREIGN KEY (created_by_user_id) REFERENCES app_users(user_id);
ALTER TABLE occupancy_forecasts ADD CONSTRAINT ck_forecast_method CHECK (forecast_method IN ('MOVING_AVG_3', 'SEASONAL_TREND'));
ALTER TABLE occupancy_forecasts ADD CONSTRAINT ck_forecast_month CHECK (target_month BETWEEN 1 AND 12);
ALTER TABLE occupancy_forecasts ADD CONSTRAINT ck_forecast_values CHECK (predicted_occupancy_pct >= 0 AND (actual_occupancy_pct IS NULL OR actual_occupancy_pct >= 0));

-- ===== Kaggle historical data (hospital bed management, synthetic) =====
-- Primary keys first, because the foreign keys below point at them.
ALTER TABLE kaggle_staff ADD CONSTRAINT pk_kaggle_staff PRIMARY KEY (source_staff_id);
ALTER TABLE kaggle_staff ADD CONSTRAINT ck_kaggle_staff_role CHECK (staff_role IN ('doctor', 'nurse', 'nursing_assistant'));
ALTER TABLE kaggle_staff ADD CONSTRAINT ck_kaggle_staff_service CHECK (service IN ('ICU', 'emergency', 'general_medicine', 'surgery'));
ALTER TABLE kaggle_staff ADD CONSTRAINT fk_kaggle_staff_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

ALTER TABLE kaggle_patient_stays ADD CONSTRAINT pk_kaggle_patient_stays PRIMARY KEY (source_patient_id);
ALTER TABLE kaggle_patient_stays ADD CONSTRAINT ck_kaggle_stay_age CHECK (age BETWEEN 0 AND 120);
ALTER TABLE kaggle_patient_stays ADD CONSTRAINT ck_kaggle_stay_dates CHECK (departure_date >= arrival_date);
ALTER TABLE kaggle_patient_stays ADD CONSTRAINT ck_kaggle_stay_satisfaction CHECK (satisfaction BETWEEN 0 AND 100);
ALTER TABLE kaggle_patient_stays ADD CONSTRAINT ck_kaggle_stay_service CHECK (service IN ('ICU', 'emergency', 'general_medicine', 'surgery'));
ALTER TABLE kaggle_patient_stays ADD CONSTRAINT fk_kaggle_stay_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

ALTER TABLE kaggle_service_weeks ADD CONSTRAINT pk_kaggle_service_weeks PRIMARY KEY (service, week_no);
ALTER TABLE kaggle_service_weeks ADD CONSTRAINT ck_kaggle_week_service CHECK (service IN ('ICU', 'emergency', 'general_medicine', 'surgery'));
ALTER TABLE kaggle_service_weeks ADD CONSTRAINT ck_kaggle_week_period CHECK (week_no BETWEEN 1 AND 53 AND month_no BETWEEN 1 AND 12);
ALTER TABLE kaggle_service_weeks ADD CONSTRAINT ck_kaggle_week_counts CHECK (
    available_beds >= 0 AND patients_admitted >= 0 AND patients_refused >= 0
    AND patients_requested = patients_admitted + patients_refused);
ALTER TABLE kaggle_service_weeks ADD CONSTRAINT ck_kaggle_week_scores CHECK (
    patient_satisfaction BETWEEN 0 AND 100 AND staff_morale BETWEEN 0 AND 100);
ALTER TABLE kaggle_service_weeks ADD CONSTRAINT fk_kaggle_week_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT pk_kaggle_schedule_identities PRIMARY KEY (source_staff_id);
ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT ck_kaggle_identity_role CHECK (staff_role IN ('doctor', 'nurse', 'nursing_assistant'));
ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT ck_kaggle_identity_service CHECK (service IN ('ICU', 'emergency', 'general_medicine', 'surgery'));
ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT ck_kaggle_identity_match CHECK (
    (match_status IN ('CANDIDATE', 'APPROVED') AND matched_staff_id IS NOT NULL)
    OR (match_status IN ('PENDING', 'REJECTED') AND matched_staff_id IS NULL));
ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT ck_kaggle_identity_review CHECK (
    match_status IN ('CANDIDATE', 'PENDING') OR (reviewed_by_user_id IS NOT NULL AND reviewed_at IS NOT NULL));
ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT fk_kaggle_identity_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);
ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT fk_kaggle_identity_staff FOREIGN KEY (matched_staff_id) REFERENCES kaggle_staff(source_staff_id);
ALTER TABLE kaggle_schedule_identities ADD CONSTRAINT fk_kaggle_identity_reviewer FOREIGN KEY (reviewed_by_user_id) REFERENCES app_users(user_id);

ALTER TABLE kaggle_staff_schedule ADD CONSTRAINT pk_kaggle_staff_schedule PRIMARY KEY (schedule_id);
ALTER TABLE kaggle_staff_schedule ADD CONSTRAINT uq_kaggle_schedule_week UNIQUE (source_staff_id, week_no);
ALTER TABLE kaggle_staff_schedule ADD CONSTRAINT ck_kaggle_schedule_week CHECK (week_no BETWEEN 1 AND 53);
ALTER TABLE kaggle_staff_schedule ADD CONSTRAINT ck_kaggle_schedule_present CHECK (present IN (0, 1));
ALTER TABLE kaggle_staff_schedule ADD CONSTRAINT fk_kaggle_schedule_identity FOREIGN KEY (source_staff_id) REFERENCES kaggle_schedule_identities(source_staff_id);
ALTER TABLE kaggle_staff_schedule ADD CONSTRAINT fk_kaggle_schedule_load FOREIGN KEY (load_run_id) REFERENCES data_load_runs(load_run_id);

-- Live wards linked to their real REM-20 hospital and ward type.
ALTER TABLE departments ADD CONSTRAINT fk_department_hospital FOREIGN KEY (hospital_code) REFERENCES hospitals(hospital_code);
ALTER TABLE departments ADD CONSTRAINT fk_department_area FOREIGN KEY (area_code) REFERENCES functional_areas(area_code);
ALTER TABLE departments ADD CONSTRAINT ck_department_rem20_link CHECK ((hospital_code IS NULL AND area_code IS NULL) OR (hospital_code IS NOT NULL AND area_code IS NOT NULL));
