-- Kaggle weekly service statistics (services_weekly.csv), one row per service and week.
-- Filled by pkg_kaggle_load.
CREATE TABLE kaggle_service_weeks (
    service VARCHAR2(30) NOT NULL,
    week_no NUMBER(2) NOT NULL,
    month_no NUMBER(2) NOT NULL,
    available_beds NUMBER(5) NOT NULL,
    patients_requested NUMBER(6) NOT NULL,
    patients_admitted NUMBER(6) NOT NULL,
    patients_refused NUMBER(6) NOT NULL,
    patient_satisfaction NUMBER(3) NOT NULL,
    staff_morale NUMBER(3) NOT NULL,
    event_name VARCHAR2(20) NOT NULL,
    load_run_id NUMBER NOT NULL
);
