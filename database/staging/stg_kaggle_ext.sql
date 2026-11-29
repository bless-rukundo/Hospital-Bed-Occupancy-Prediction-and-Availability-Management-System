-- External tables that read the four Kaggle "Hospital bed management" CSV files
-- directly from the server's disk. They hold no data themselves: every SELECT reads the file.
-- NOT part of install.sql, because they need a directory object that only a DBA can create.
--
-- One-time setup, run as SYSTEM (same folder as the REM-20 file is fine):
--   CREATE OR REPLACE DIRECTORY kaggle_dir AS 'C:\hbopams_data';
--   GRANT READ, WRITE ON DIRECTORY kaggle_dir TO hbopams;
-- WRITE is needed for the .log and .bad files Oracle writes while reading.
--
-- Then copy patients.csv, services_weekly.csv, staff.csv and staff_schedule.csv into that
-- folder and run this script as HBOPAMS.
--
-- Source format: ASCII, ',' separated, no quotes, Unix line endings (LF), 1 header line.
-- All fields are read as text; conversion and validation happen in PL/SQL.

-- Drop old copies first so the script can be re-run. External tables hold no data,
-- so dropping them loses nothing.
BEGIN
    FOR t IN (SELECT table_name FROM user_tables
               WHERE table_name IN ('STG_KAGGLE_PATIENTS_EXT', 'STG_KAGGLE_SERVICES_WEEKLY_EXT',
                                    'STG_KAGGLE_STAFF_EXT', 'STG_KAGGLE_SCHEDULE_EXT')) LOOP
        EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name;
    END LOOP;
END;
/

-- patients.csv: 1000 patient stays, 7 columns.
CREATE TABLE stg_kaggle_patients_ext (
    patient_id VARCHAR2(50),
    name VARCHAR2(200),
    age VARCHAR2(30),
    arrival_date VARCHAR2(30),
    departure_date VARCHAR2(30),
    service VARCHAR2(100),
    satisfaction VARCHAR2(30)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY kaggle_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE kaggle_dir:'stg_kaggle_patients_ext.bad'
        LOGFILE kaggle_dir:'stg_kaggle_patients_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        (patient_id CHAR(50), name CHAR(200), age CHAR(30), arrival_date CHAR(30),
         departure_date CHAR(30), service CHAR(100), satisfaction CHAR(30))
    )
    LOCATION ('patients.csv')
)
REJECT LIMIT UNLIMITED;

-- services_weekly.csv: 208 rows, one per week and service, 10 columns.
CREATE TABLE stg_kaggle_services_weekly_ext (
    week VARCHAR2(30),
    month VARCHAR2(30),
    service VARCHAR2(100),
    available_beds VARCHAR2(30),
    patients_request VARCHAR2(30),
    patients_admitted VARCHAR2(30),
    patients_refused VARCHAR2(30),
    patient_satisfaction VARCHAR2(30),
    staff_morale VARCHAR2(30),
    event VARCHAR2(100)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY kaggle_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE kaggle_dir:'stg_kaggle_services_weekly_ext.bad'
        LOGFILE kaggle_dir:'stg_kaggle_services_weekly_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        (week CHAR(30), month CHAR(30), service CHAR(100), available_beds CHAR(30),
         patients_request CHAR(30), patients_admitted CHAR(30), patients_refused CHAR(30),
         patient_satisfaction CHAR(30), staff_morale CHAR(30), event CHAR(100))
    )
    LOCATION ('services_weekly.csv')
)
REJECT LIMIT UNLIMITED;

-- staff.csv: 110 staff members, 4 columns.
CREATE TABLE stg_kaggle_staff_ext (
    staff_id VARCHAR2(50),
    staff_name VARCHAR2(200),
    role VARCHAR2(100),
    service VARCHAR2(100)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY kaggle_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE kaggle_dir:'stg_kaggle_staff_ext.bad'
        LOGFILE kaggle_dir:'stg_kaggle_staff_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        (staff_id CHAR(50), staff_name CHAR(200), role CHAR(100), service CHAR(100))
    )
    LOCATION ('staff.csv')
)
REJECT LIMIT UNLIMITED;

-- staff_schedule.csv: 6552 rows, one per week and staff member, 6 columns.
CREATE TABLE stg_kaggle_schedule_ext (
    week VARCHAR2(30),
    staff_id VARCHAR2(50),
    staff_name VARCHAR2(200),
    role VARCHAR2(100),
    service VARCHAR2(100),
    present VARCHAR2(30)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY kaggle_dir
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY 0x'0A'
        SKIP 1
        BADFILE kaggle_dir:'stg_kaggle_schedule_ext.bad'
        LOGFILE kaggle_dir:'stg_kaggle_schedule_ext.log'
        FIELDS TERMINATED BY ','
        MISSING FIELD VALUES ARE NULL
        (week CHAR(30), staff_id CHAR(50), staff_name CHAR(200), role CHAR(100),
         service CHAR(100), present CHAR(30))
    )
    LOCATION ('staff_schedule.csv')
)
REJECT LIMIT UNLIMITED;

-- Check: the counts must be 1000, 208, 110 and 6552.
SELECT 'patients' AS source_file, COUNT(*) AS row_count FROM stg_kaggle_patients_ext
UNION ALL SELECT 'services_weekly', COUNT(*) FROM stg_kaggle_services_weekly_ext
UNION ALL SELECT 'staff', COUNT(*) FROM stg_kaggle_staff_ext
UNION ALL SELECT 'staff_schedule', COUNT(*) FROM stg_kaggle_schedule_ext;
