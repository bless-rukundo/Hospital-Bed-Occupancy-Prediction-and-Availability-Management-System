-- Kaggle staff master (staff.csv), one row per staff member. Filled by pkg_kaggle_load.
CREATE TABLE kaggle_staff (
    source_staff_id VARCHAR2(20) NOT NULL,
    staff_name VARCHAR2(100 CHAR) NOT NULL,
    staff_role VARCHAR2(30) NOT NULL,
    service VARCHAR2(30) NOT NULL,
    load_run_id NUMBER NOT NULL
);
