-- Kaggle patient stays (patients.csv), one row per patient. Filled by pkg_kaggle_load.
-- length_of_stay_days is calculated by Oracle (virtual column), so it is never inserted.
CREATE TABLE kaggle_patient_stays (
    source_patient_id VARCHAR2(20) NOT NULL,
    patient_name VARCHAR2(100 CHAR) NOT NULL,
    age NUMBER(3) NOT NULL,
    arrival_date DATE NOT NULL,
    departure_date DATE NOT NULL,
    service VARCHAR2(30) NOT NULL,
    satisfaction NUMBER(3) NOT NULL,
    length_of_stay_days NUMBER GENERATED ALWAYS AS (departure_date - arrival_date) VIRTUAL,
    load_run_id NUMBER NOT NULL
);
