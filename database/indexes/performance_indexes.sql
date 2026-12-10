CREATE INDEX ix_admissions_patient ON admissions(patient_id);
CREATE INDEX ix_admissions_bed_status ON admissions(bed_id, admission_status);
CREATE INDEX ix_beds_room_status ON beds(room_id, bed_status);
CREATE INDEX ix_history_bed_date ON bed_status_history(bed_id, changed_at);
CREATE INDEX ix_request_status ON admission_requests(department_id, request_status);
CREATE INDEX ix_alert_open ON capacity_alerts(department_id, alert_status);
CREATE INDEX ix_alert_room ON capacity_alerts(room_id, alert_status);
CREATE UNIQUE INDEX uq_active_admission_bed
    ON admissions (CASE WHEN admission_status = 'ADMITTED' THEN bed_id END);
-- Business rule 4: a patient can have only one active (ADMITTED) bed assignment.
CREATE UNIQUE INDEX uq_active_admission_patient
    ON admissions (CASE WHEN admission_status = 'ADMITTED' THEN patient_id END);

-- REM-20 history: foreign-key lookups and time-series queries.
CREATE INDEX ix_hospitals_sss ON hospitals(sss_code);
CREATE INDEX ix_sessions_user ON user_sessions(user_id);
CREATE INDEX ix_stats_area_period ON bed_monthly_stats(area_code, stat_year, stat_month);
CREATE INDEX ix_stats_load ON bed_monthly_stats(load_run_id);
CREATE INDEX ix_load_source_hash ON data_load_runs(source_name, source_hash);
CREATE INDEX ix_stats_hist_period ON bed_monthly_stats_history(hospital_code, area_code, stat_year, stat_month, revised_at);
CREATE INDEX ix_stats_hist_prev_load ON bed_monthly_stats_history(previous_load_run_id);
CREATE INDEX ix_stats_hist_revised_load ON bed_monthly_stats_history(revised_by_load_run_id);
CREATE INDEX ix_stg_rem20_load ON stg_rem20(load_run_id, source_row_number);
CREATE INDEX ix_stg_kaggle_patients_load ON stg_kaggle_patients(load_run_id, source_row_number);
CREATE INDEX ix_stg_kaggle_services_load ON stg_kaggle_services_weekly(load_run_id, source_row_number);
CREATE INDEX ix_stg_kaggle_staff_load ON stg_kaggle_staff(load_run_id, source_row_number);
CREATE INDEX ix_stg_kaggle_schedule_load ON stg_kaggle_schedule(load_run_id, source_row_number);
CREATE INDEX ix_forecast_area ON occupancy_forecasts(area_code);
CREATE INDEX ix_department_rem20 ON departments(hospital_code, area_code);

-- Kaggle history: per-service queries and the staff identity review.
CREATE INDEX ix_kaggle_stay_service ON kaggle_patient_stays(service);
CREATE INDEX ix_kaggle_identity_status ON kaggle_schedule_identities(match_status);
CREATE INDEX ix_kaggle_identity_staff ON kaggle_schedule_identities(matched_staff_id);
