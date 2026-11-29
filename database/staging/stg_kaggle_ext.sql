-- External tables that read the four Kaggle "Hospital bed management" CSV files
-- directly from the server's disk. They hold no data themselves: every SELECT reads the file.
-- NOT part of install.sql, because they need a directory object that only a DBA can create.
--
-- They use the same REM20_DIR directory as the REM-20 file (see stg_rem20_ext.sql for the
-- one-time DBA setup). Copy patients.csv, services_weekly.csv, staff.csv and staff_schedule.csv
-- into that folder and run this script as HBOPAMS.
--
-- Source format: ASCII, ',' separated, no quotes, Unix line endings (LF), 1 header line.
-- All fields are read as text; conversion and validation happen in pkg_kaggle_load.

-- patients.csv: 1000 patient stays, 7 columns.
CREATE TABLE stg_kaggle_patients_ext (
    patient_id VARCHAR2(100),
    name VARCHAR2(200),
    age VARCHAR2(100),
    arrival_date VARCHAR2(100),
    departure_date VARCHAR2(100),
    service VARCHAR2(100),
    satisfaction VARCHAR2(100)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY rem20_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE rem20_dir:'stg_kaggle_patients_ext.bad'
        LOGFILE rem20_dir:'stg_kaggle_patients_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        (patient_id CHAR(100), name CHAR(200), age CHAR(100), arrival_date CHAR(100),
         departure_date CHAR(100), service CHAR(100), satisfaction CHAR(100))
    )
    LOCATION ('patients.csv')
)
REJECT LIMIT UNLIMITED;

-- services_weekly.csv: 208 rows, one per week and service, 10 columns.
CREATE TABLE stg_kaggle_services_weekly_ext (
    week VARCHAR2(100),
    month VARCHAR2(100),
    service VARCHAR2(100),
    available_beds VARCHAR2(100),
    patients_request VARCHAR2(100),
    patients_admitted VARCHAR2(100),
    patients_refused VARCHAR2(100),
    patient_satisfaction VARCHAR2(100),
    staff_morale VARCHAR2(100),
    event VARCHAR2(100)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY rem20_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE rem20_dir:'stg_kaggle_services_weekly_ext.bad'
        LOGFILE rem20_dir:'stg_kaggle_services_weekly_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        -- "MONTH" is quoted because MONTH is a reserved word in the loader syntax.
        (week CHAR(100), "MONTH" CHAR(100), service CHAR(100), available_beds CHAR(100),
         patients_request CHAR(100), patients_admitted CHAR(100), patients_refused CHAR(100),
         patient_satisfaction CHAR(100), staff_morale CHAR(100), event CHAR(100))
    )
    LOCATION ('services_weekly.csv')
)
REJECT LIMIT UNLIMITED;

-- staff.csv: 110 staff members, 4 columns.
CREATE TABLE stg_kaggle_staff_ext (
    staff_id VARCHAR2(100),
    staff_name VARCHAR2(200),
    role VARCHAR2(100),
    service VARCHAR2(100)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY rem20_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE rem20_dir:'stg_kaggle_staff_ext.bad'
        LOGFILE rem20_dir:'stg_kaggle_staff_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        (staff_id CHAR(100), staff_name CHAR(200), role CHAR(100), service CHAR(100))
    )
    LOCATION ('staff.csv')
)
REJECT LIMIT UNLIMITED;

-- staff_schedule.csv: 6552 rows, one per week and staff member, 6 columns.
CREATE TABLE stg_kaggle_schedule_ext (
    week VARCHAR2(100),
    staff_id VARCHAR2(100),
    staff_name VARCHAR2(200),
    role VARCHAR2(100),
    service VARCHAR2(100),
    present VARCHAR2(100)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY rem20_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE rem20_dir:'stg_kaggle_schedule_ext.bad'
        LOGFILE rem20_dir:'stg_kaggle_schedule_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        (week CHAR(100), staff_id CHAR(100), staff_name CHAR(200), role CHAR(100),
         service CHAR(100), present CHAR(100))
    )
    LOCATION ('staff_schedule.csv')
)
REJECT LIMIT UNLIMITED;

-- Check: the counts must be 1000, 208, 110 and 6552.
SELECT 'patients' AS source_file, COUNT(*) AS row_count FROM stg_kaggle_patients_ext
UNION ALL SELECT 'services_weekly', COUNT(*) FROM stg_kaggle_services_weekly_ext
UNION ALL SELECT 'staff', COUNT(*) FROM stg_kaggle_staff_ext
UNION ALL SELECT 'staff_schedule', COUNT(*) FROM stg_kaggle_schedule_ext;
