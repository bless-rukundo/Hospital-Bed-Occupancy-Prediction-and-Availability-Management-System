# HBOPAMS entity relationship diagram

32 tables and 48 foreign keys, generated from the live HBOPAMS schema (`hbopams_erd.csv`). External tables (they only read CSV files) and `BK_*` backup tables are not shown.

## Main diagram

![HBOPAMS entity relationship diagram: four areas, 32 tables](erd_main.png)

*Click the image to open it full size and zoom in.* Four coloured areas, read from left to right. Each box is a table: `PK` = primary key, `FK` = foreign key, then its most important columns. Lines use crow's foot notation (table below).

| Line | Meaning |
|---|---|
| dark line with a name | a business relationship (foreign key), for example a room *contains* beds |
| light dashed line | a "who did it" link (to a user or staff member) or a "which data load" link |
| green dotted arrow | not a foreign key: raw staging rows are cleaned by PL/SQL into this table |

### The diagram in 30 seconds

1. **Live hospital (blue).** A department has rooms, a room contains beds. A patient asks for a bed (admission request) and gets an admission to one bed. Every bed change is kept in bed status history; full departments and rooms raise capacity alerts.
2. **Real data and prediction (green).** Each CSV load is a data load run. Raw REM-20 rows (stg_rem20) are cleaned into bed monthly stats, bad rows go to rejected data rows with their reason, and the occupancy forecasts are built from the clean months.
3. **Kaggle data (orange).** The second real dataset, loaded the same way: staging tables, cleaned into stays, service weeks, staff and schedules.
4. **Users and security (purple).** Staff log in as app users with a role; every action is written to the audit log, every login to user sessions.

Source: `erd_main.dot`, made by `python docs/erd/generate_main.py`; also `erd_main.svg`.

## Chen notation (one image)

![HBOPAMS ER diagram in Chen notation](erd_chen.png)

Green rectangle = entity (table). Pink oval = attribute; the underlined one is the primary key. Blue diamond = relationship (a foreign key); `1` and `n` on its lines give the cardinality, for example one ROOM *contains* n BEDS. Each entity shows its key and its most important attributes; every column is in `hbopams_erd.csv` and in the detailed diagrams below. Source: `erd_chen.dot`, made by `python docs/erd/generate_chen.py`.

## Detailed diagrams (crow's foot notation, every column)

**How to read it (crow's foot notation):** each box is a table with its columns and data types; `PK` = primary key, `FK` = foreign key, `UK` = unique key. Each line is a foreign key, labelled with the foreign-key column.

| Symbol | Meaning |
|---|---|
| `\|\|` | exactly one |
| `\|o` | zero or one (optional link, the foreign key allows NULL) |
| `o{` | zero or many |
| `o\|` | zero or one on the child side (the foreign key is also unique) |

In the group diagrams, a parent table from another group appears as a plain box without columns.

Images for reports: `erd_overview.png`, `erd_operations.png`, `erd_rem20.png`, `erd_kaggle.png` (and the same names as `.svg`).

## Overview: all tables and relationships

![Overview of all HBOPAMS tables](erd_overview.svg)

Source: `erd_overview.mmd`. The three group diagrams below show every column.

## 1. Live bed management (operations and security)

```mermaid
erDiagram
    PATIENTS ||--o{ ADMISSIONS : "patient_id"
    DEPARTMENTS ||--o{ ADMISSIONS : "department_id"
    BEDS |o--o{ ADMISSIONS : "bed_id"
    STAFF |o--o{ ADMISSIONS : "admitted_by_staff_id"
    STAFF |o--o{ ADMISSIONS : "discharge_recorded_by_id"
    PATIENTS ||--o{ ADMISSION_REQUESTS : "patient_id"
    DEPARTMENTS ||--o{ ADMISSION_REQUESTS : "department_id"
    APP_USERS ||--o{ ADMISSION_REQUESTS : "requested_by_user_id"
    APP_USERS |o--o{ ADMISSION_REQUESTS : "reviewed_by_user_id"
    STAFF ||--o| APP_USERS : "staff_id"
    APP_USERS |o--o{ AUDIT_LOG : "app_user_id"
    ROOMS ||--o{ BEDS : "room_id"
    BEDS ||--o{ BED_STATUS_HISTORY : "bed_id"
    STAFF |o--o{ BED_STATUS_HISTORY : "changed_by_staff_id"
    DEPARTMENTS ||--o{ CAPACITY_ALERTS : "department_id"
    APP_USERS |o--o{ CAPACITY_ALERTS : "resolved_by_id"
    ROOMS |o--o{ CAPACITY_ALERTS : "room_id"
    HOSPITALS |o--o{ DEPARTMENTS : "hospital_code"
    FUNCTIONAL_AREAS |o--o{ DEPARTMENTS : "area_code"
    DEPARTMENTS ||--o{ ROOMS : "department_id"
    DEPARTMENTS |o--o{ STAFF : "department_id"
    APP_USERS ||--o{ USER_ROLES : "user_id"
    APP_USERS |o--o{ USER_ROLES : "assigned_by_id"
    APP_USERS ||--o{ USER_SESSIONS : "user_id"
    DEPARTMENTS {
        NUMBER department_id PK
        VARCHAR2(100) department_name UK
        NUMBER alert_threshold_pct
        VARCHAR2(10) hospital_code FK
        VARCHAR2(5) area_code FK
    }
    ROOMS {
        NUMBER room_id PK
        NUMBER department_id FK, UK
        VARCHAR2(20) room_number UK
        VARCHAR2(30) room_type
        NUMBER low_beds_threshold
    }
    BEDS {
        NUMBER bed_id PK
        NUMBER room_id FK
        VARCHAR2(30) bed_code UK
        VARCHAR2(20) bed_status
        TIMESTAMP(6) last_status_at
    }
    BED_STATUS_HISTORY {
        NUMBER bed_status_history_id PK
        NUMBER bed_id FK
        VARCHAR2(20) old_status
        VARCHAR2(20) new_status
        TIMESTAMP(6) changed_at
        NUMBER changed_by_staff_id FK
        VARCHAR2(300) change_reason
    }
    PATIENTS {
        NUMBER patient_id PK
        VARCHAR2(30) hospital_number UK
        VARCHAR2(80) first_name
        VARCHAR2(80) last_name
        DATE date_of_birth
        VARCHAR2(20) sex
        VARCHAR2(30) phone_number
        TIMESTAMP(6) created_at
    }
    ADMISSION_REQUESTS {
        NUMBER request_id PK
        NUMBER patient_id FK
        NUMBER department_id FK
        NUMBER requested_by_user_id FK
        TIMESTAMP(6) requested_at
        VARCHAR2(15) priority_level
        VARCHAR2(20) request_status
        NUMBER reviewed_by_user_id FK
        TIMESTAMP(6) reviewed_at
        VARCHAR2(500) review_note
    }
    ADMISSIONS {
        NUMBER admission_id PK
        NUMBER patient_id FK
        NUMBER department_id FK
        NUMBER bed_id FK
        NUMBER admitted_by_staff_id FK
        TIMESTAMP(6) admitted_at
        DATE expected_discharge_date
        TIMESTAMP(6) discharged_at
        NUMBER discharge_recorded_by_id FK
        VARCHAR2(20) admission_status
        VARCHAR2(1000) notes
    }
    STAFF {
        NUMBER staff_id PK
        NUMBER department_id FK
        VARCHAR2(30) employee_number UK
        VARCHAR2(80) first_name
        VARCHAR2(80) last_name
        VARCHAR2(30) staff_role
        CHAR(1) active_flag
    }
    APP_USERS {
        NUMBER user_id PK
        NUMBER staff_id FK, UK
        VARCHAR2(60) username UK
        CHAR(1) active_flag
        TIMESTAMP(6) created_at
        VARCHAR2(64) password_hash
        VARCHAR2(32) password_salt
        NUMBER failed_login_count
        CHAR(1) locked_flag
        TIMESTAMP(6) last_login_at
    }
    USER_ROLES {
        NUMBER user_role_id PK
        NUMBER user_id FK, UK
        VARCHAR2(30) role_name UK
        TIMESTAMP(6) assigned_at
        NUMBER assigned_by_id FK
    }
    USER_SESSIONS {
        NUMBER session_id PK
        NUMBER user_id FK
        VARCHAR2(64) token_hash UK
        TIMESTAMP(6) created_at
        TIMESTAMP(6) expires_at
        TIMESTAMP(6) ended_at
    }
    AUDIT_LOG {
        NUMBER audit_id PK
        VARCHAR2(50) entity_name
        NUMBER entity_id
        VARCHAR2(30) action_name
        TIMESTAMP(6) action_at
        VARCHAR2(128) db_user
        VARCHAR2(1000) details
        NUMBER app_user_id FK
    }
    CAPACITY_ALERTS {
        NUMBER alert_id PK
        NUMBER department_id FK
        VARCHAR2(30) alert_type
        NUMBER occupancy_pct
        VARCHAR2(20) alert_status
        TIMESTAMP(6) created_at
        TIMESTAMP(6) resolved_at
        NUMBER resolved_by_id FK
        VARCHAR2(500) alert_message
        NUMBER room_id FK
    }
```

| Table | Why it exists |
|---|---|
| `departments` | Hospital wards, each with an occupancy alert threshold; optionally linked to a real REM-20 hospital and ward type. |
| `rooms` | Rooms inside a department. |
| `beds` | Every bed and its current status: AVAILABLE, OCCUPIED, CLEANING or MAINTENANCE. |
| `bed_status_history` | Every bed status change, written automatically by trigger trg_bed_status_history. |
| `patients` | Registered patients. |
| `admission_requests` | Requests for a bed in a department (ROUTINE, URGENT, EMERGENCY), reviewed by a user. |
| `admissions` | A patient assigned to a bed (PENDING, ADMITTED, DISCHARGED, CANCELLED). |
| `staff` | Hospital employees: RECEPTIONIST, NURSE, DOCTOR, ADMINISTRATOR. |
| `app_users` | Login accounts; one per staff member at most. |
| `user_roles` | The roles each user holds; checked by pkg_security before every action. |
| `user_sessions` | One row per website login: only the hash of the session token, when it expires and when it ended. |
| `audit_log` | Who did what and when (history log with timestamps). |
| `capacity_alerts` | High-occupancy, no-bed and forecast alerts per department (OPEN or RESOLVED). |

## 2. REM-20 history (Chile) and occupancy forecasts

```mermaid
erDiagram
    DATA_LOAD_RUNS ||--o{ BED_MONTHLY_STATS : "load_run_id"
    HOSPITALS ||--o{ BED_MONTHLY_STATS : "hospital_code"
    FUNCTIONAL_AREAS ||--o{ BED_MONTHLY_STATS : "area_code"
    DATA_LOAD_RUNS ||--o{ BED_MONTHLY_STATS_HISTORY : "previous_load_run_id"
    DATA_LOAD_RUNS ||--o{ BED_MONTHLY_STATS_HISTORY : "revised_by_load_run_id"
    HEALTH_SERVICES ||--o{ HOSPITALS : "sss_code"
    HOSPITALS ||--o{ HOSPITAL_NAME_ALIASES : "hospital_code"
    HOSPITALS ||--o{ OCCUPANCY_FORECASTS : "hospital_code"
    FUNCTIONAL_AREAS ||--o{ OCCUPANCY_FORECASTS : "area_code"
    APP_USERS |o--o{ OCCUPANCY_FORECASTS : "created_by_user_id"
    DATA_LOAD_RUNS ||--o{ REJECTED_DATA_ROWS : "load_run_id"
    DATA_LOAD_RUNS ||--o{ STG_REM20 : "load_run_id"
    DATA_LOAD_RUNS {
        NUMBER load_run_id PK
        VARCHAR2(200) source_name
        VARCHAR2(1000) source_url
        TIMESTAMP(6) started_at
        TIMESTAMP(6) completed_at
        NUMBER source_row_count
        NUMBER loaded_row_count
        NUMBER rejected_row_count
        VARCHAR2(20) load_status
        VARCHAR2(128) source_hash
        TIMESTAMP(6) source_modified_at
        NUMBER inserted_row_count
        NUMBER updated_row_count
        NUMBER unchanged_row_count
        VARCHAR2(4000) error_message
    }
    REJECTED_DATA_ROWS {
        NUMBER rejected_row_id PK
        NUMBER load_run_id FK
        NUMBER source_row_number
        CLOB raw_record
        VARCHAR2(1000) rejection_reason
        TIMESTAMP(6) rejected_at
    }
    STG_REM20 {
        NUMBER stg_row_id PK
        NUMBER load_run_id FK
        NUMBER source_row_number
        VARCHAR2(30) periodo
        VARCHAR2(30) tipo_pertenencia
        VARCHAR2(30) cod_sss
        VARCHAR2(200) glosa_sss
        VARCHAR2(30) codigo_establecimiento
        VARCHAR2(300) establecimiento
        VARCHAR2(30) cod_area_funcional
        VARCHAR2(300) area_funcional
        VARCHAR2(30) mes
        VARCHAR2(30) dias_camas_ocupadas
        VARCHAR2(30) dias_camas_disponibles
        VARCHAR2(30) dias_estada
        VARCHAR2(30) numero_egresos
        VARCHAR2(30) egresos_fallecidos
        VARCHAR2(30) traslados
        VARCHAR2(30) indice_ocupacional
        VARCHAR2(30) promedio_camas_disponible
        VARCHAR2(30) promedio_dias_estada
        VARCHAR2(30) letalidad
        VARCHAR2(30) indice_rotacion
        TIMESTAMP(6) loaded_at
    }
    HEALTH_SERVICES {
        VARCHAR2(3) sss_code PK
        VARCHAR2(100) sss_name
    }
    HOSPITALS {
        VARCHAR2(10) hospital_code PK
        VARCHAR2(3) sss_code FK
        VARCHAR2(200) hospital_name
        NUMBER ownership_type
        NUMBER first_year
        NUMBER last_year
    }
    HOSPITAL_NAME_ALIASES {
        VARCHAR2(10) hospital_code PK, FK
        VARCHAR2(200) alias_name PK
        NUMBER first_seen_year
        NUMBER last_seen_year
    }
    FUNCTIONAL_AREAS {
        VARCHAR2(5) area_code PK
        VARCHAR2(150) area_name
        VARCHAR2(20) care_level
        NUMBER min_age
        NUMBER max_age
        VARCHAR2(150) area_name_en
    }
    BED_MONTHLY_STATS {
        NUMBER stat_id PK
        NUMBER load_run_id FK
        VARCHAR2(10) hospital_code FK, UK
        VARCHAR2(5) area_code FK, UK
        NUMBER stat_year UK
        NUMBER stat_month UK
        NUMBER occupied_bed_days
        NUMBER available_bed_days
        NUMBER stay_days
        NUMBER discharges
        NUMBER deaths
        NUMBER transfers
        NUMBER avg_available_beds
        NUMBER source_occupancy_pct
        NUMBER occupancy_pct
        VARCHAR2(20) quality_flag
    }
    BED_MONTHLY_STATS_HISTORY {
        NUMBER history_id PK
        NUMBER stat_id
        VARCHAR2(10) hospital_code
        VARCHAR2(5) area_code
        NUMBER stat_year
        NUMBER stat_month
        NUMBER occupied_bed_days
        NUMBER available_bed_days
        NUMBER stay_days
        NUMBER discharges
        NUMBER deaths
        NUMBER transfers
        NUMBER avg_available_beds
        NUMBER source_occupancy_pct
        NUMBER occupancy_pct
        VARCHAR2(20) quality_flag
        NUMBER previous_load_run_id FK
        NUMBER revised_by_load_run_id FK
        TIMESTAMP(6) revised_at
    }
    OCCUPANCY_FORECASTS {
        NUMBER forecast_id PK
        VARCHAR2(10) hospital_code FK, UK
        VARCHAR2(5) area_code FK, UK
        NUMBER target_year UK
        NUMBER target_month UK
        VARCHAR2(20) forecast_method UK
        NUMBER predicted_occupancy_pct
        NUMBER actual_occupancy_pct
        NUMBER abs_error
        TIMESTAMP(6) created_at
        NUMBER created_by_user_id FK
    }
```

| Table | Why it exists |
|---|---|
| `data_load_runs` | One row per data load: source, time, rows read, loaded and rejected. |
| `rejected_data_rows` | Source rows that failed cleaning, with the raw record and the reason. |
| `stg_rem20` | Raw copy of the REM-20 CSV, all text, with the source line number. |
| `health_services` | Chilean health services (regions) from REM-20. |
| `hospitals` | Public hospitals from REM-20, one per establishment code. |
| `hospital_name_aliases` | Every spelling used for a hospital name over the years. |
| `functional_areas` | Ward types (adult, paediatric, ICU, ...) with English name, care level and age range. |
| `bed_monthly_stats` | Clean monthly bed figures per hospital and ward type; occupancy % set by a trigger. |
| `bed_monthly_stats_history` | The previous values of a REM-20 month when a later sync changed them, with both load runs. |
| `occupancy_forecasts` | Predicted occupancy per hospital, ward type and month, with two methods. |

## 3. Kaggle history (hospital bed management dataset)

```mermaid
erDiagram
    DATA_LOAD_RUNS ||--o{ KAGGLE_PATIENT_STAYS : "load_run_id"
    KAGGLE_STAFF |o--o{ KAGGLE_SCHEDULE_IDENTITIES : "matched_staff_id"
    APP_USERS |o--o{ KAGGLE_SCHEDULE_IDENTITIES : "reviewed_by_user_id"
    DATA_LOAD_RUNS ||--o{ KAGGLE_SCHEDULE_IDENTITIES : "load_run_id"
    DATA_LOAD_RUNS ||--o{ KAGGLE_SERVICE_WEEKS : "load_run_id"
    DATA_LOAD_RUNS ||--o{ KAGGLE_STAFF : "load_run_id"
    KAGGLE_SCHEDULE_IDENTITIES ||--o{ KAGGLE_STAFF_SCHEDULE : "source_staff_id"
    DATA_LOAD_RUNS ||--o{ KAGGLE_STAFF_SCHEDULE : "load_run_id"
    DATA_LOAD_RUNS ||--o{ STG_KAGGLE_PATIENTS : "load_run_id"
    DATA_LOAD_RUNS ||--o{ STG_KAGGLE_SCHEDULE : "load_run_id"
    DATA_LOAD_RUNS ||--o{ STG_KAGGLE_SERVICES_WEEKLY : "load_run_id"
    DATA_LOAD_RUNS ||--o{ STG_KAGGLE_STAFF : "load_run_id"
    STG_KAGGLE_PATIENTS {
        NUMBER stg_row_id PK
        NUMBER load_run_id FK
        NUMBER source_row_number
        VARCHAR2(100) patient_id
        VARCHAR2(200) name
        VARCHAR2(100) age
        VARCHAR2(100) arrival_date
        VARCHAR2(100) departure_date
        VARCHAR2(100) service
        VARCHAR2(100) satisfaction
        TIMESTAMP(6) loaded_at
    }
    STG_KAGGLE_SERVICES_WEEKLY {
        NUMBER stg_row_id PK
        NUMBER load_run_id FK
        NUMBER source_row_number
        VARCHAR2(100) week
        VARCHAR2(100) month
        VARCHAR2(100) service
        VARCHAR2(100) available_beds
        VARCHAR2(100) patients_request
        VARCHAR2(100) patients_admitted
        VARCHAR2(100) patients_refused
        VARCHAR2(100) patient_satisfaction
        VARCHAR2(100) staff_morale
        VARCHAR2(100) event
        TIMESTAMP(6) loaded_at
    }
    STG_KAGGLE_STAFF {
        NUMBER stg_row_id PK
        NUMBER load_run_id FK
        NUMBER source_row_number
        VARCHAR2(100) staff_id
        VARCHAR2(200) staff_name
        VARCHAR2(100) role
        VARCHAR2(100) service
        TIMESTAMP(6) loaded_at
    }
    STG_KAGGLE_SCHEDULE {
        NUMBER stg_row_id PK
        NUMBER load_run_id FK
        NUMBER source_row_number
        VARCHAR2(100) week
        VARCHAR2(100) staff_id
        VARCHAR2(200) staff_name
        VARCHAR2(100) role
        VARCHAR2(100) service
        VARCHAR2(100) present
        TIMESTAMP(6) loaded_at
    }
    KAGGLE_STAFF {
        VARCHAR2(20) source_staff_id PK
        VARCHAR2(100) staff_name
        VARCHAR2(30) staff_role
        VARCHAR2(30) service
        NUMBER load_run_id FK
    }
    KAGGLE_PATIENT_STAYS {
        VARCHAR2(20) source_patient_id PK
        VARCHAR2(100) patient_name
        NUMBER age
        DATE arrival_date
        DATE departure_date
        VARCHAR2(30) service
        NUMBER satisfaction
        NUMBER length_of_stay_days
        NUMBER load_run_id FK
    }
    KAGGLE_SERVICE_WEEKS {
        VARCHAR2(30) service PK
        NUMBER week_no PK
        NUMBER month_no
        NUMBER available_beds
        NUMBER patients_requested
        NUMBER patients_admitted
        NUMBER patients_refused
        NUMBER patient_satisfaction
        NUMBER staff_morale
        VARCHAR2(20) event_name
        NUMBER load_run_id FK
    }
    KAGGLE_SCHEDULE_IDENTITIES {
        VARCHAR2(20) source_staff_id PK
        VARCHAR2(100) staff_name
        VARCHAR2(30) staff_role
        VARCHAR2(30) service
        VARCHAR2(10) match_status
        VARCHAR2(20) matched_staff_id FK
        NUMBER reviewed_by_user_id FK
        TIMESTAMP(6) reviewed_at
        VARCHAR2(500) review_note
        NUMBER load_run_id FK
    }
    KAGGLE_STAFF_SCHEDULE {
        NUMBER schedule_id PK
        VARCHAR2(20) source_staff_id FK, UK
        NUMBER week_no UK
        NUMBER present
        NUMBER load_run_id FK
    }
```

| Table | Why it exists |
|---|---|
| `stg_kaggle_patients` | Raw copy of patients.csv, all text, with the source line number. |
| `stg_kaggle_services_weekly` | Raw copy of services_weekly.csv. |
| `stg_kaggle_staff` | Raw copy of staff.csv. |
| `stg_kaggle_schedule` | Raw copy of staff_schedule.csv. |
| `kaggle_staff` | Clean Kaggle staff list. |
| `kaggle_patient_stays` | Clean Kaggle patient stays; length of stay is calculated by Oracle. |
| `kaggle_service_weeks` | Clean weekly requests, admissions and refusals per service. |
| `kaggle_schedule_identities` | Staff ids found in the schedule, matched to the staff list and reviewed by an administrator. |
| `kaggle_staff_schedule` | Clean weekly attendance per schedule staff id. |
