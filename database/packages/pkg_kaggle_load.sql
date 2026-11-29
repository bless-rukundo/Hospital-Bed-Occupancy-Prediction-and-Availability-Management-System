-- pkg_kaggle_load: loads the four Kaggle "Hospital bed management" files into the KAGGLE_* tables.
--
-- Flow of run_full_load (only an ADMINISTRATOR may run it):
--   0. copy_to_staging: copy every line of the four files (external tables STG_KAGGLE_*_EXT)
--      into the raw staging tables STG_KAGGLE_*, unchanged, with the load run and line number.
--      This is the raw ("data lake") copy kept inside the database.
--   1. load_staff:         STG_KAGGLE_STAFF           -> KAGGLE_STAFF (first: schedule matching needs it)
--   2. load_patient_stays: STG_KAGGLE_PATIENTS        -> KAGGLE_PATIENT_STAYS
--   3. load_service_weeks: STG_KAGGLE_SERVICES_WEEKLY -> KAGGLE_SERVICE_WEEKS
--   4. load_schedule:      STG_KAGGLE_SCHEDULE        -> KAGGLE_SCHEDULE_IDENTITIES + KAGGLE_STAFF_SCHEDULE
--   Each procedure reads its staging rows with BULK COLLECT, checks every row, FORALL-inserts the
--   good rows and writes bad rows to REJECTED_DATA_ROWS with every reason found. No row is lost.
--   5. Record the counts in DATA_LOAD_RUNS and write an AUDIT_LOG entry.
--
-- Staff identity review: the schedule file uses staff ids that do not match staff.csv.
-- A match is suggested (CANDIDATE) only when exactly one staff record has the same name, role
-- and service; otherwise the identity stays PENDING. An administrator confirms or rejects each
-- one with approve_staff_match / reject_staff_match (rows locked with SELECT ... FOR UPDATE).
--
-- Errors: -20301 already loaded, -20302 no source rows, -20303 missing source URL,
--         -20304 no load run, -20305..-20309 staff identity review.
--
-- The external tables (staging/stg_kaggle_ext.sql) are created after install.sql, so this package
-- body compiles once they exist (Oracle recompiles it automatically on first use).

CREATE OR REPLACE PACKAGE pkg_kaggle_load AS
    c_source_name CONSTANT VARCHAR2(200) :=
        'Kaggle "Hospital bed management" (synthetic): patients, services_weekly, staff, staff_schedule';

    e_already_loaded EXCEPTION;  PRAGMA EXCEPTION_INIT(e_already_loaded, -20301);
    e_no_source_rows EXCEPTION;  PRAGMA EXCEPTION_INIT(e_no_source_rows, -20302);
    e_missing_url    EXCEPTION;  PRAGMA EXCEPTION_INIT(e_missing_url, -20303);

    -- p_source_url: the Kaggle page the files were downloaded from (required, stored with the run).
    PROCEDURE run_full_load (
        p_user_id     IN app_users.user_id%TYPE,
        p_source_url  IN data_load_runs.source_url%TYPE,
        p_load_run_id OUT data_load_runs.load_run_id%TYPE
    );

    -- Removes the loaded Kaggle history so the load can be repeated (load runs and rejects are kept).
    PROCEDURE reset_kaggle (p_user_id IN app_users.user_id%TYPE);

    PROCEDURE print_load_report (
        p_user_id     IN app_users.user_id%TYPE,
        p_load_run_id IN data_load_runs.load_run_id%TYPE DEFAULT NULL
    );

    -- Staff identity review. Approve uses the suggested CANDIDATE unless p_staff_id is given.
    PROCEDURE approve_staff_match (
        p_user_id         IN app_users.user_id%TYPE,
        p_source_staff_id IN kaggle_schedule_identities.source_staff_id%TYPE,
        p_staff_id        IN kaggle_staff.source_staff_id%TYPE DEFAULT NULL,
        p_note            IN kaggle_schedule_identities.review_note%TYPE DEFAULT NULL
    );

    PROCEDURE reject_staff_match (
        p_user_id         IN app_users.user_id%TYPE,
        p_source_staff_id IN kaggle_schedule_identities.source_staff_id%TYPE,
        p_reason          IN kaggle_schedule_identities.review_note%TYPE
    );
END pkg_kaggle_load;
/

CREATE OR REPLACE PACKAGE BODY pkg_kaggle_load AS

    TYPE t_reasons IS TABLE OF VARCHAR2(1000) INDEX BY PLS_INTEGER;

    -- Rows read and rejected in the current load, across all four files.
    g_read     PLS_INTEGER;
    g_rejected PLS_INTEGER;

    -- ---------- small helpers ----------

    -- A whole number in the text, or NULL when the text is not a whole number.
    FUNCTION to_int (p_text IN VARCHAR2) RETURN NUMBER IS
        v NUMBER := TO_NUMBER(TRIM(p_text) DEFAULT NULL ON CONVERSION ERROR);
    BEGIN
        RETURN CASE WHEN v = TRUNC(v) THEN v END;
    END to_int;

    FUNCTION to_day (p_text IN VARCHAR2) RETURN DATE IS
    BEGIN
        RETURN TO_DATE(TRIM(p_text) DEFAULT NULL ON CONVERSION ERROR, 'YYYY-MM-DD');
    END to_day;

    FUNCTION known_service (p_text IN VARCHAR2) RETURN BOOLEAN IS
    BEGIN
        RETURN TRIM(p_text) IN ('ICU', 'emergency', 'general_medicine', 'surgery');
    END known_service;

    FUNCTION known_role (p_text IN VARCHAR2) RETURN BOOLEAN IS
    BEGIN
        RETURN TRIM(p_text) IN ('doctor', 'nurse', 'nursing_assistant');
    END known_role;

    -- Adds a reason to the list for one row (several problems are reported together).
    PROCEDURE add_reason (p_list IN OUT VARCHAR2, p_reason IN VARCHAR2) IS
    BEGIN
        p_list := SUBSTR(p_list || CASE WHEN p_list IS NOT NULL THEN '; ' END || p_reason, 1, 900);
    END add_reason;

    PROCEDURE reject (p_run IN NUMBER, p_file IN VARCHAR2, p_line IN NUMBER,
                      p_raw IN VARCHAR2, p_reason IN VARCHAR2) IS
    BEGIN
        INSERT INTO rejected_data_rows (load_run_id, source_row_number, raw_record, rejection_reason)
        VALUES (p_run, p_line, p_raw, p_file || ': ' || p_reason);
        g_rejected := g_rejected + 1;
    END reject;

    -- ---------- step 0: raw copy ----------

    -- Copies every line of the four files into the staging tables, unchanged.
    -- Line 1 of each file is the header, so data starts at line 2. Returns the rows copied.
    FUNCTION copy_to_staging (p_run IN NUMBER) RETURN NUMBER IS
        v_total NUMBER := 0;
    BEGIN
        INSERT INTO stg_kaggle_staff (load_run_id, source_row_number, staff_id, staff_name, role, service)
        SELECT p_run, ROWNUM + 1, staff_id, staff_name, role, service
          FROM stg_kaggle_staff_ext;
        v_total := v_total + SQL%ROWCOUNT;

        INSERT INTO stg_kaggle_patients (load_run_id, source_row_number, patient_id, name, age,
                                         arrival_date, departure_date, service, satisfaction)
        SELECT p_run, ROWNUM + 1, patient_id, name, age, arrival_date, departure_date, service, satisfaction
          FROM stg_kaggle_patients_ext;
        v_total := v_total + SQL%ROWCOUNT;

        INSERT INTO stg_kaggle_services_weekly (load_run_id, source_row_number, week, month, service,
                                                available_beds, patients_request, patients_admitted,
                                                patients_refused, patient_satisfaction, staff_morale, event)
        SELECT p_run, ROWNUM + 1, week, month, service, available_beds, patients_request, patients_admitted,
               patients_refused, patient_satisfaction, staff_morale, event
          FROM stg_kaggle_services_weekly_ext;
        v_total := v_total + SQL%ROWCOUNT;

        INSERT INTO stg_kaggle_schedule (load_run_id, source_row_number, week, staff_id, staff_name,
                                         role, service, present)
        SELECT p_run, ROWNUM + 1, week, staff_id, staff_name, role, service, present
          FROM stg_kaggle_schedule_ext;
        v_total := v_total + SQL%ROWCOUNT;

        RETURN v_total;
    END copy_to_staging;

    -- ---------- one procedure per file ----------

    PROCEDURE load_staff (p_run IN NUMBER) IS
        -- Line numbers follow the file (line 1 is the header). dup_count finds repeated ids.
        CURSOR c_rows IS
            SELECT x.*, COUNT(*) OVER (PARTITION BY TRIM(x.staff_id)) AS dup_count
              FROM (SELECT s.source_row_number AS line_no, s.staff_id, s.staff_name, s.role, s.service
                      FROM stg_kaggle_staff s WHERE s.load_run_id = p_run) x
             ORDER BY x.line_no;
        TYPE t_rows IS TABLE OF c_rows%ROWTYPE;
        v_rows t_rows;
        TYPE t_ids IS TABLE OF kaggle_staff.source_staff_id%TYPE;
        TYPE t_names IS TABLE OF kaggle_staff.staff_name%TYPE;
        TYPE t_codes IS TABLE OF VARCHAR2(30);
        v_id t_ids := t_ids(); v_name t_names := t_names(); v_role t_codes := t_codes(); v_svc t_codes := t_codes();
        v_reason VARCHAR2(1000);
    BEGIN
        OPEN c_rows;
        FETCH c_rows BULK COLLECT INTO v_rows;
        CLOSE c_rows;
        FOR i IN 1 .. v_rows.COUNT LOOP
            g_read := g_read + 1;
            v_reason := NULL;
            IF TRIM(v_rows(i).staff_id) IS NULL THEN add_reason(v_reason, 'Missing staff id');
            ELSIF v_rows(i).dup_count > 1 THEN add_reason(v_reason, 'Duplicate staff id ' || TRIM(v_rows(i).staff_id)); END IF;
            IF TRIM(v_rows(i).staff_name) IS NULL THEN add_reason(v_reason, 'Missing staff name'); END IF;
            IF NOT NVL(known_role(v_rows(i).role), FALSE) THEN add_reason(v_reason, 'Unknown role "' || v_rows(i).role || '"'); END IF;
            IF NOT NVL(known_service(v_rows(i).service), FALSE) THEN add_reason(v_reason, 'Unknown service "' || v_rows(i).service || '"'); END IF;

            IF v_reason IS NULL THEN
                v_id.EXTEND; v_name.EXTEND; v_role.EXTEND; v_svc.EXTEND;
                v_id(v_id.LAST) := TRIM(v_rows(i).staff_id);   v_name(v_name.LAST) := TRIM(v_rows(i).staff_name);
                v_role(v_role.LAST) := TRIM(v_rows(i).role);   v_svc(v_svc.LAST) := TRIM(v_rows(i).service);
            ELSE
                reject(p_run, 'staff.csv', v_rows(i).line_no,
                       v_rows(i).staff_id || ',' || v_rows(i).staff_name || ',' || v_rows(i).role || ',' || v_rows(i).service,
                       v_reason);
            END IF;
        END LOOP;

        FORALL i IN 1 .. v_id.COUNT
            INSERT INTO kaggle_staff (source_staff_id, staff_name, staff_role, service, load_run_id)
            VALUES (v_id(i), v_name(i), v_role(i), v_svc(i), p_run);
    END load_staff;

    PROCEDURE load_patient_stays (p_run IN NUMBER) IS
        CURSOR c_rows IS
            SELECT x.*, COUNT(*) OVER (PARTITION BY TRIM(x.patient_id)) AS dup_count
              FROM (SELECT s.source_row_number AS line_no, s.patient_id, s.name, s.age, s.arrival_date,
                           s.departure_date, s.service, s.satisfaction
                      FROM stg_kaggle_patients s WHERE s.load_run_id = p_run) x
             ORDER BY x.line_no;
        TYPE t_rows IS TABLE OF c_rows%ROWTYPE;
        v_rows t_rows;
        TYPE t_stays IS TABLE OF kaggle_patient_stays%ROWTYPE;
        v_ok t_stays := t_stays();
        v_reason VARCHAR2(1000);
        v_age NUMBER; v_sat NUMBER; v_arr DATE; v_dep DATE;
    BEGIN
        OPEN c_rows;
        FETCH c_rows BULK COLLECT INTO v_rows;
        CLOSE c_rows;
        FOR i IN 1 .. v_rows.COUNT LOOP
            g_read := g_read + 1;
            v_reason := NULL;
            v_age := to_int(v_rows(i).age);
            v_sat := to_int(v_rows(i).satisfaction);
            v_arr := to_day(v_rows(i).arrival_date);
            v_dep := to_day(v_rows(i).departure_date);

            IF TRIM(v_rows(i).patient_id) IS NULL THEN add_reason(v_reason, 'Missing patient id');
            ELSIF v_rows(i).dup_count > 1 THEN add_reason(v_reason, 'Duplicate patient id ' || TRIM(v_rows(i).patient_id)); END IF;
            IF TRIM(v_rows(i).name) IS NULL THEN add_reason(v_reason, 'Missing patient name'); END IF;
            IF v_age IS NULL OR v_age NOT BETWEEN 0 AND 120 THEN add_reason(v_reason, 'Invalid age "' || v_rows(i).age || '" (whole number 0-120)'); END IF;
            IF v_arr IS NULL OR v_dep IS NULL THEN add_reason(v_reason, 'Invalid arrival or departure date (YYYY-MM-DD)');
            ELSIF v_dep < v_arr THEN add_reason(v_reason, 'Departure date is before arrival date'); END IF;
            IF v_sat IS NULL OR v_sat NOT BETWEEN 0 AND 100 THEN add_reason(v_reason, 'Invalid satisfaction "' || v_rows(i).satisfaction || '" (0-100)'); END IF;
            IF NOT NVL(known_service(v_rows(i).service), FALSE) THEN add_reason(v_reason, 'Unknown service "' || v_rows(i).service || '"'); END IF;

            IF v_reason IS NULL THEN
                v_ok.EXTEND;
                v_ok(v_ok.LAST).source_patient_id := TRIM(v_rows(i).patient_id);
                v_ok(v_ok.LAST).patient_name      := TRIM(v_rows(i).name);
                v_ok(v_ok.LAST).age               := v_age;
                v_ok(v_ok.LAST).arrival_date      := v_arr;
                v_ok(v_ok.LAST).departure_date    := v_dep;
                v_ok(v_ok.LAST).service           := TRIM(v_rows(i).service);
                v_ok(v_ok.LAST).satisfaction      := v_sat;
            ELSE
                reject(p_run, 'patients.csv', v_rows(i).line_no,
                       v_rows(i).patient_id || ',' || v_rows(i).name || ',' || v_rows(i).age || ',' || v_rows(i).arrival_date
                       || ',' || v_rows(i).departure_date || ',' || v_rows(i).service || ',' || v_rows(i).satisfaction,
                       v_reason);
            END IF;
        END LOOP;

        -- length_of_stay_days is a virtual column, so the columns are listed explicitly.
        FORALL i IN 1 .. v_ok.COUNT
            INSERT INTO kaggle_patient_stays (source_patient_id, patient_name, age, arrival_date,
                                              departure_date, service, satisfaction, load_run_id)
            VALUES (v_ok(i).source_patient_id, v_ok(i).patient_name, v_ok(i).age, v_ok(i).arrival_date,
                    v_ok(i).departure_date, v_ok(i).service, v_ok(i).satisfaction, p_run);
    END load_patient_stays;

    PROCEDURE load_service_weeks (p_run IN NUMBER) IS
        CURSOR c_rows IS
            SELECT x.*, COUNT(*) OVER (PARTITION BY TRIM(x.service), TRIM(x.week)) AS dup_count
              FROM (SELECT s.source_row_number AS line_no, s.week, s.month, s.service, s.available_beds,
                           s.patients_request, s.patients_admitted, s.patients_refused,
                           s.patient_satisfaction, s.staff_morale, s.event
                      FROM stg_kaggle_services_weekly s WHERE s.load_run_id = p_run) x
             ORDER BY x.line_no;
        TYPE t_rows IS TABLE OF c_rows%ROWTYPE;
        v_rows t_rows;
        TYPE t_weeks IS TABLE OF kaggle_service_weeks%ROWTYPE;
        v_ok t_weeks := t_weeks();
        v_reason VARCHAR2(1000);
        v_week NUMBER; v_month NUMBER; v_beds NUMBER; v_req NUMBER; v_adm NUMBER; v_ref NUMBER; v_sat NUMBER; v_mor NUMBER;
    BEGIN
        OPEN c_rows;
        FETCH c_rows BULK COLLECT INTO v_rows;
        CLOSE c_rows;
        FOR i IN 1 .. v_rows.COUNT LOOP
            g_read := g_read + 1;
            v_reason := NULL;
            v_week := to_int(v_rows(i).week);                  v_month := to_int(v_rows(i).month);
            v_beds := to_int(v_rows(i).available_beds);        v_req   := to_int(v_rows(i).patients_request);
            v_adm  := to_int(v_rows(i).patients_admitted);     v_ref   := to_int(v_rows(i).patients_refused);
            v_sat  := to_int(v_rows(i).patient_satisfaction);  v_mor   := to_int(v_rows(i).staff_morale);

            IF v_week IS NULL OR v_week NOT BETWEEN 1 AND 53 THEN add_reason(v_reason, 'Invalid week "' || v_rows(i).week || '" (1-53)'); END IF;
            IF v_month IS NULL OR v_month NOT BETWEEN 1 AND 12 THEN add_reason(v_reason, 'Invalid month "' || v_rows(i).month || '" (1-12)'); END IF;
            IF NOT NVL(known_service(v_rows(i).service), FALSE) THEN add_reason(v_reason, 'Unknown service "' || v_rows(i).service || '"'); END IF;
            IF v_beds IS NULL OR v_req IS NULL OR v_adm IS NULL OR v_ref IS NULL
               OR LEAST(v_beds, v_req, v_adm, v_ref) < 0 THEN
                add_reason(v_reason, 'Bed, request, admission or refusal count missing or negative');
            ELSIF v_req <> v_adm + v_ref THEN
                add_reason(v_reason, 'Requests (' || v_req || ') do not equal admitted (' || v_adm || ') + refused (' || v_ref || ')');
            END IF;
            IF v_sat IS NULL OR v_sat NOT BETWEEN 0 AND 100 OR v_mor IS NULL OR v_mor NOT BETWEEN 0 AND 100 THEN
                add_reason(v_reason, 'Satisfaction or staff morale is not 0-100');
            END IF;
            IF v_rows(i).dup_count > 1 THEN add_reason(v_reason, 'Duplicate week and service'); END IF;

            IF v_reason IS NULL THEN
                v_ok.EXTEND;
                v_ok(v_ok.LAST).service              := TRIM(v_rows(i).service);
                v_ok(v_ok.LAST).week_no              := v_week;
                v_ok(v_ok.LAST).month_no             := v_month;
                v_ok(v_ok.LAST).available_beds       := v_beds;
                v_ok(v_ok.LAST).patients_requested   := v_req;
                v_ok(v_ok.LAST).patients_admitted    := v_adm;
                v_ok(v_ok.LAST).patients_refused     := v_ref;
                v_ok(v_ok.LAST).patient_satisfaction := v_sat;
                v_ok(v_ok.LAST).staff_morale         := v_mor;
                v_ok(v_ok.LAST).event_name           := NVL(TRIM(v_rows(i).event), 'none');
                v_ok(v_ok.LAST).load_run_id          := p_run;
            ELSE
                reject(p_run, 'services_weekly.csv', v_rows(i).line_no,
                       v_rows(i).week || ',' || v_rows(i).month || ',' || v_rows(i).service || ',' || v_rows(i).available_beds
                       || ',' || v_rows(i).patients_request || ',' || v_rows(i).patients_admitted || ',' || v_rows(i).patients_refused
                       || ',' || v_rows(i).patient_satisfaction || ',' || v_rows(i).staff_morale || ',' || v_rows(i).event,
                       v_reason);
            END IF;
        END LOOP;

        FORALL i IN 1 .. v_ok.COUNT
            INSERT INTO kaggle_service_weeks VALUES v_ok(i);
    END load_service_weeks;

    -- Schedule rows. Each schedule identity is stored once in KAGGLE_SCHEDULE_IDENTITIES with a
    -- suggested match; unmatched identities are kept as PENDING (never discarded).
    PROCEDURE load_schedule (p_run IN NUMBER) IS
        CURSOR c_rows IS
            SELECT x.*,
                   COUNT(*) OVER (PARTITION BY TRIM(x.staff_id), TRIM(x.week)) AS dup_count,
                   -- the same schedule id must always carry the same name, role and service
                   COUNT(DISTINCT TRIM(x.staff_name) || '|' || TRIM(x.role) || '|' || TRIM(x.service))
                       OVER (PARTITION BY TRIM(x.staff_id)) AS detail_versions
              FROM (SELECT s.source_row_number AS line_no, s.week, s.staff_id, s.staff_name, s.role,
                           s.service, s.present
                      FROM stg_kaggle_schedule s WHERE s.load_run_id = p_run) x
             ORDER BY x.line_no;
        TYPE t_rows IS TABLE OF c_rows%ROWTYPE;
        v_rows t_rows;
        TYPE t_ids IS TABLE OF kaggle_staff_schedule.source_staff_id%TYPE;
        TYPE t_nums IS TABLE OF NUMBER;
        v_id t_ids := t_ids(); v_week t_nums := t_nums(); v_present t_nums := t_nums();
        -- distinct identities, collected while reading (v_seen remembers ids already added)
        TYPE t_names IS TABLE OF kaggle_schedule_identities.staff_name%TYPE;
        TYPE t_codes IS TABLE OF VARCHAR2(30);
        TYPE t_seen IS TABLE OF BOOLEAN INDEX BY VARCHAR2(20);
        v_ident_id t_ids := t_ids(); v_ident_name t_names := t_names();
        v_ident_role t_codes := t_codes(); v_ident_svc t_codes := t_codes();
        v_seen t_seen;
        v_reason VARCHAR2(1000);
        v_w NUMBER; v_p NUMBER;
    BEGIN
        OPEN c_rows;
        FETCH c_rows BULK COLLECT INTO v_rows;
        CLOSE c_rows;
        FOR i IN 1 .. v_rows.COUNT LOOP
            g_read := g_read + 1;
            v_reason := NULL;
            v_w := to_int(v_rows(i).week);
            v_p := to_int(v_rows(i).present);
            IF TRIM(v_rows(i).staff_id) IS NULL THEN add_reason(v_reason, 'Missing staff id');
            ELSIF v_rows(i).detail_versions > 1 THEN
                add_reason(v_reason, 'Staff id ' || TRIM(v_rows(i).staff_id) || ' appears with different name, role or service');
            END IF;
            IF TRIM(v_rows(i).staff_name) IS NULL THEN add_reason(v_reason, 'Missing staff name'); END IF;
            IF NOT NVL(known_role(v_rows(i).role), FALSE) THEN add_reason(v_reason, 'Unknown role "' || v_rows(i).role || '"'); END IF;
            IF NOT NVL(known_service(v_rows(i).service), FALSE) THEN add_reason(v_reason, 'Unknown service "' || v_rows(i).service || '"'); END IF;
            IF v_w IS NULL OR v_w NOT BETWEEN 1 AND 53 THEN add_reason(v_reason, 'Invalid week "' || v_rows(i).week || '" (1-53)'); END IF;
            IF v_p IS NULL OR v_p NOT IN (0, 1) THEN add_reason(v_reason, 'Present must be 0 or 1, found "' || v_rows(i).present || '"'); END IF;
            IF v_rows(i).dup_count > 1 THEN add_reason(v_reason, 'Duplicate week for the same staff id'); END IF;

            IF v_reason IS NULL THEN
                v_id.EXTEND; v_week.EXTEND; v_present.EXTEND;
                v_id(v_id.LAST) := TRIM(v_rows(i).staff_id);
                v_week(v_week.LAST) := v_w;
                v_present(v_present.LAST) := v_p;
                IF NOT v_seen.EXISTS(TRIM(v_rows(i).staff_id)) THEN
                    v_seen(TRIM(v_rows(i).staff_id)) := TRUE;
                    v_ident_id.EXTEND; v_ident_name.EXTEND; v_ident_role.EXTEND; v_ident_svc.EXTEND;
                    v_ident_id(v_ident_id.LAST)     := TRIM(v_rows(i).staff_id);
                    v_ident_name(v_ident_name.LAST) := TRIM(v_rows(i).staff_name);
                    v_ident_role(v_ident_role.LAST) := TRIM(v_rows(i).role);
                    v_ident_svc(v_ident_svc.LAST)   := TRIM(v_rows(i).service);
                END IF;
            ELSE
                reject(p_run, 'staff_schedule.csv', v_rows(i).line_no,
                       v_rows(i).week || ',' || v_rows(i).staff_id || ',' || v_rows(i).staff_name || ','
                       || v_rows(i).role || ',' || v_rows(i).service || ',' || v_rows(i).present,
                       v_reason);
            END IF;
        END LOOP;

        -- One identity per valid schedule staff id (rows of one id all share the same details).
        -- Suggest a match only when exactly one staff record has the same name, role and service;
        -- otherwise leave it PENDING for an administrator to review.
        FORALL i IN 1 .. v_ident_id.COUNT
            INSERT INTO kaggle_schedule_identities (source_staff_id, staff_name, staff_role, service,
                                                    match_status, matched_staff_id, load_run_id)
            SELECT v_ident_id(i), v_ident_name(i), v_ident_role(i), v_ident_svc(i),
                   CASE WHEN COUNT(*) = 1 THEN 'CANDIDATE' ELSE 'PENDING' END,
                   CASE WHEN COUNT(*) = 1 THEN MAX(s.source_staff_id) END,
                   p_run
              FROM kaggle_staff s
             WHERE UPPER(s.staff_name) = UPPER(v_ident_name(i))
               AND s.staff_role = v_ident_role(i)
               AND s.service = v_ident_svc(i);

        FORALL i IN 1 .. v_id.COUNT
            INSERT INTO kaggle_staff_schedule (source_staff_id, week_no, present, load_run_id)
            VALUES (v_id(i), v_week(i), v_present(i), p_run);
    END load_schedule;

    -- ---------- public procedures ----------

    PROCEDURE run_full_load (
        p_user_id     IN app_users.user_id%TYPE,
        p_source_url  IN data_load_runs.source_url%TYPE,
        p_load_run_id OUT data_load_runs.load_run_id%TYPE
    ) IS
        v_existing NUMBER;
        v_loaded   NUMBER;
        v_staged   NUMBER;
    BEGIN
        SAVEPOINT before_kaggle_load;
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        IF TRIM(p_source_url) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20303, 'The Kaggle source URL is required for the load record.');
        END IF;
        SELECT (SELECT COUNT(*) FROM kaggle_staff) + (SELECT COUNT(*) FROM kaggle_patient_stays)
             + (SELECT COUNT(*) FROM kaggle_service_weeks) + (SELECT COUNT(*) FROM kaggle_staff_schedule)
          INTO v_existing FROM dual;
        IF v_existing > 0 THEN
            RAISE_APPLICATION_ERROR(-20301, 'Kaggle data is already loaded. Run reset_kaggle first.');
        END IF;

        INSERT INTO data_load_runs (source_name, source_url)
        VALUES (c_source_name, TRIM(p_source_url))
        RETURNING load_run_id INTO p_load_run_id;

        g_read := 0;
        g_rejected := 0;
        v_staged := copy_to_staging(p_load_run_id);   -- step 0: raw copy of the four files
        IF v_staged = 0 THEN
            RAISE_APPLICATION_ERROR(-20302, 'No rows were read from the Kaggle files. Check the files in REM20_DIR.');
        END IF;
        load_staff(p_load_run_id);          -- the staff master first: schedule matching needs it
        load_patient_stays(p_load_run_id);
        load_service_weeks(p_load_run_id);
        load_schedule(p_load_run_id);

        IF g_read = 0 THEN
            RAISE_APPLICATION_ERROR(-20302, 'No rows were read from the Kaggle files. Check the files in REM20_DIR.');
        END IF;

        SELECT (SELECT COUNT(*) FROM kaggle_staff WHERE load_run_id = p_load_run_id)
             + (SELECT COUNT(*) FROM kaggle_patient_stays WHERE load_run_id = p_load_run_id)
             + (SELECT COUNT(*) FROM kaggle_service_weeks WHERE load_run_id = p_load_run_id)
             + (SELECT COUNT(*) FROM kaggle_staff_schedule WHERE load_run_id = p_load_run_id)
          INTO v_loaded FROM dual;

        UPDATE data_load_runs
           SET completed_at = SYSTIMESTAMP,
               source_row_count = g_read,
               loaded_row_count = v_loaded,
               rejected_row_count = g_rejected,
               load_status = 'COMPLETED'
         WHERE load_run_id = p_load_run_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'DATA_LOAD_RUNS', p_load_run_id, 'KAGGLE_LOAD',
                'User ' || p_user_id || ' loaded Kaggle: ' || g_read || ' source rows, '
                || v_loaded || ' loaded, ' || g_rejected || ' rejected.');
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_kaggle_load;   -- nothing half-loaded is left behind
            p_load_run_id := NULL;
            RAISE;
    END run_full_load;

    PROCEDURE reset_kaggle (p_user_id IN app_users.user_id%TYPE) IS
    BEGIN
        SAVEPOINT before_kaggle_reset;
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');
        DELETE FROM kaggle_staff_schedule;
        DELETE FROM kaggle_schedule_identities;
        DELETE FROM kaggle_staff;
        DELETE FROM kaggle_patient_stays;
        DELETE FROM kaggle_service_weeks;
        DELETE FROM stg_kaggle_schedule;
        DELETE FROM stg_kaggle_services_weekly;
        DELETE FROM stg_kaggle_patients;
        DELETE FROM stg_kaggle_staff;
        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'KAGGLE_STAFF', 0, 'KAGGLE_RESET', 'User ' || p_user_id || ' removed the loaded Kaggle data.');
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_kaggle_reset;
            RAISE;
    END reset_kaggle;

    PROCEDURE print_load_report (
        p_user_id     IN app_users.user_id%TYPE,
        p_load_run_id IN data_load_runs.load_run_id%TYPE DEFAULT NULL
    ) IS
        v_run data_load_runs%ROWTYPE;
        PROCEDURE line (p_text IN VARCHAR2) IS BEGIN DBMS_OUTPUT.PUT_LINE(p_text); END line;
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');
        SELECT * INTO v_run FROM data_load_runs
         WHERE load_run_id = NVL(p_load_run_id,
               (SELECT MAX(load_run_id) FROM data_load_runs WHERE source_name = c_source_name));

        line('Kaggle load run ' || v_run.load_run_id || ' - ' || v_run.load_status);
        line('Source: ' || v_run.source_url);
        FOR r IN (SELECT (SELECT COUNT(*) FROM stg_kaggle_patients WHERE load_run_id = v_run.load_run_id)
                       + (SELECT COUNT(*) FROM stg_kaggle_services_weekly WHERE load_run_id = v_run.load_run_id)
                       + (SELECT COUNT(*) FROM stg_kaggle_staff WHERE load_run_id = v_run.load_run_id)
                       + (SELECT COUNT(*) FROM stg_kaggle_schedule WHERE load_run_id = v_run.load_run_id) AS n
                    FROM dual)
        LOOP
            line('Raw rows saved in staging (STG_KAGGLE_*): ' || r.n);
        END LOOP;
        line('Rows read ' || v_run.source_row_count || ' = loaded ' || v_run.loaded_row_count
             || ' + rejected ' || v_run.rejected_row_count
             || CASE WHEN v_run.source_row_count = v_run.loaded_row_count + v_run.rejected_row_count
                     THEN '  (every row accounted for)' ELSE '  (MISMATCH)' END);
        FOR r IN (SELECT 'patients.csv        ' AS f, COUNT(*) AS n FROM kaggle_patient_stays WHERE load_run_id = v_run.load_run_id
                  UNION ALL SELECT 'services_weekly.csv ', COUNT(*) FROM kaggle_service_weeks WHERE load_run_id = v_run.load_run_id
                  UNION ALL SELECT 'staff.csv           ', COUNT(*) FROM kaggle_staff WHERE load_run_id = v_run.load_run_id
                  UNION ALL SELECT 'staff_schedule.csv  ', COUNT(*) FROM kaggle_staff_schedule WHERE load_run_id = v_run.load_run_id)
        LOOP
            line('  loaded ' || r.f || LPAD(r.n, 6));
        END LOOP;
        FOR r IN (SELECT rejection_reason, COUNT(*) AS n FROM rejected_data_rows
                   WHERE load_run_id = v_run.load_run_id GROUP BY rejection_reason ORDER BY 2 DESC)
        LOOP
            line('  rejected ' || LPAD(r.n, 5) || '  ' || r.rejection_reason);
        END LOOP;
        line('Staff identities in the schedule:');
        FOR r IN (SELECT match_status, COUNT(*) AS identities,
                         (SELECT COUNT(*) FROM kaggle_staff_schedule s
                           WHERE s.source_staff_id IN (SELECT source_staff_id FROM kaggle_schedule_identities x
                                                        WHERE x.match_status = i.match_status)) AS schedule_rows
                    FROM kaggle_schedule_identities i GROUP BY match_status ORDER BY match_status)
        LOOP
            line('  ' || RPAD(r.match_status, 10) || LPAD(r.identities, 5) || ' identities, '
                 || LPAD(r.schedule_rows, 5) || ' schedule rows (all kept)');
        END LOOP;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20304, 'No Kaggle load run found.');
    END print_load_report;

    -- Locks an identity that still waits for review and returns its suggested staff id.
    PROCEDURE lock_reviewable (
        p_source_staff_id IN  kaggle_schedule_identities.source_staff_id%TYPE,
        p_candidate       OUT kaggle_schedule_identities.matched_staff_id%TYPE
    ) IS
        v_status kaggle_schedule_identities.match_status%TYPE;
    BEGIN
        SELECT match_status, matched_staff_id INTO v_status, p_candidate
          FROM kaggle_schedule_identities
         WHERE source_staff_id = p_source_staff_id
           FOR UPDATE;
        IF v_status NOT IN ('CANDIDATE', 'PENDING') THEN
            RAISE_APPLICATION_ERROR(-20306, 'Schedule identity ' || p_source_staff_id || ' was already ' || v_status || '.');
        END IF;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20305, 'Schedule identity ' || p_source_staff_id || ' does not exist.');
    END lock_reviewable;

    PROCEDURE approve_staff_match (
        p_user_id         IN app_users.user_id%TYPE,
        p_source_staff_id IN kaggle_schedule_identities.source_staff_id%TYPE,
        p_staff_id        IN kaggle_staff.source_staff_id%TYPE DEFAULT NULL,
        p_note            IN kaggle_schedule_identities.review_note%TYPE DEFAULT NULL
    ) IS
        v_candidate kaggle_schedule_identities.matched_staff_id%TYPE;
        v_staff     kaggle_staff.source_staff_id%TYPE;
        v_count     PLS_INTEGER;
    BEGIN
        SAVEPOINT before_approve_match;
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');
        lock_reviewable(p_source_staff_id, v_candidate);

        v_staff := NVL(p_staff_id, v_candidate);
        IF v_staff IS NULL THEN
            RAISE_APPLICATION_ERROR(-20307,
                'Identity ' || p_source_staff_id || ' has no suggested match: give the staff id to match it to.');
        END IF;
        SELECT COUNT(*) INTO v_count FROM kaggle_staff WHERE source_staff_id = v_staff;
        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20308, 'Staff ' || v_staff || ' does not exist in the staff list.');
        END IF;

        UPDATE kaggle_schedule_identities
           SET match_status = 'APPROVED', matched_staff_id = v_staff,
               reviewed_by_user_id = p_user_id, reviewed_at = SYSTIMESTAMP, review_note = p_note
         WHERE source_staff_id = p_source_staff_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'KAGGLE_SCHEDULE_IDENTITIES', 0, 'APPROVE_STAFF_MATCH',
                p_source_staff_id || ' -> ' || v_staff || NVL2(p_note, ': ' || p_note, NULL));
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_approve_match;
            RAISE;
    END approve_staff_match;

    PROCEDURE reject_staff_match (
        p_user_id         IN app_users.user_id%TYPE,
        p_source_staff_id IN kaggle_schedule_identities.source_staff_id%TYPE,
        p_reason          IN kaggle_schedule_identities.review_note%TYPE
    ) IS
        v_candidate kaggle_schedule_identities.matched_staff_id%TYPE;
    BEGIN
        SAVEPOINT before_reject_match;
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');
        IF TRIM(p_reason) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20309, 'A reason is required to reject a staff match.');
        END IF;
        lock_reviewable(p_source_staff_id, v_candidate);

        UPDATE kaggle_schedule_identities
           SET match_status = 'REJECTED', matched_staff_id = NULL,
               reviewed_by_user_id = p_user_id, reviewed_at = SYSTIMESTAMP, review_note = p_reason
         WHERE source_staff_id = p_source_staff_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'KAGGLE_SCHEDULE_IDENTITIES', 0, 'REJECT_STAFF_MATCH',
                p_source_staff_id || ': ' || p_reason);
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_reject_match;
            RAISE;
    END reject_staff_match;
END pkg_kaggle_load;
/
