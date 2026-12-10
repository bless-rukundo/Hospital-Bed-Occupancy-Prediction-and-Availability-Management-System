-- HBOPAMS operational workflow.
-- Application code should call this package instead of directly changing BEDS or ADMISSIONS.

CREATE OR REPLACE PACKAGE pkg_bed_management AS
    PROCEDURE admit_patient (
        p_user_id                 IN app_users.user_id%TYPE,
        p_patient_id              IN patients.patient_id%TYPE,
        p_department_id           IN departments.department_id%TYPE,
        p_admitted_by_staff_id    IN staff.staff_id%TYPE,
        p_expected_discharge_date IN DATE DEFAULT NULL,
        p_admission_id            OUT admissions.admission_id%TYPE
    );

    PROCEDURE discharge_patient (
        p_user_id                  IN app_users.user_id%TYPE,
        p_admission_id             IN admissions.admission_id%TYPE,
        p_recorded_by_staff_id     IN staff.staff_id%TYPE
    );

    PROCEDURE mark_bed_clean (
        p_user_id                  IN app_users.user_id%TYPE,
        p_bed_id                   IN beds.bed_id%TYPE,
        p_confirmed_by_staff_id    IN staff.staff_id%TYPE
    );

    FUNCTION department_occupancy_pct (
        p_department_id IN departments.department_id%TYPE
    ) RETURN NUMBER;

    -- ===== RECEPTIONIST =====
    PROCEDURE register_patient (
        p_user_id         IN app_users.user_id%TYPE,
        p_hospital_number IN patients.hospital_number%TYPE,
        p_first_name      IN patients.first_name%TYPE,
        p_last_name       IN patients.last_name%TYPE,
        p_date_of_birth   IN patients.date_of_birth%TYPE,
        p_sex             IN patients.sex%TYPE DEFAULT 'UNKNOWN',
        p_phone_number    IN patients.phone_number%TYPE DEFAULT NULL,
        p_patient_id      OUT patients.patient_id%TYPE
    );

    PROCEDURE create_admission_request (
        p_user_id       IN app_users.user_id%TYPE,
        p_patient_id    IN patients.patient_id%TYPE,
        p_department_id IN departments.department_id%TYPE,
        p_priority      IN admission_requests.priority_level%TYPE DEFAULT 'ROUTINE',
        p_request_id    OUT admission_requests.request_id%TYPE
    );

    -- ===== NURSE (also admit_patient, discharge_patient, mark_bed_clean above) =====
    -- Approves a PENDING request and admits the patient to an available bed (reuses admit_patient).
    PROCEDURE approve_admission_request (
        p_user_id                 IN app_users.user_id%TYPE,
        p_request_id              IN admission_requests.request_id%TYPE,
        p_expected_discharge_date IN DATE DEFAULT NULL,
        p_admission_id            OUT admissions.admission_id%TYPE
    );

    PROCEDURE reject_admission_request (
        p_user_id    IN app_users.user_id%TYPE,
        p_request_id IN admission_requests.request_id%TYPE,
        p_reason     IN admission_requests.review_note%TYPE
    );

    -- ===== DOCTOR =====
    -- Records a discharge recommendation in the admission notes. The nurse then discharges.
    PROCEDURE recommend_discharge (
        p_user_id      IN app_users.user_id%TYPE,
        p_admission_id IN admissions.admission_id%TYPE,
        p_note         IN VARCHAR2
    );

    -- ===== ADMINISTRATOR (user management is in pkg_security) =====
    PROCEDURE set_alert_threshold (
        p_user_id       IN app_users.user_id%TYPE,
        p_department_id IN departments.department_id%TYPE,
        p_threshold_pct IN departments.alert_threshold_pct%TYPE
    );

    -- Creates a HIGH_OCCUPANCY alert for every department at/above its threshold that has no
    -- OPEN one yet, and resolves OPEN ones for departments back below their threshold.
    -- Called by trg_high_occupancy_alert and by set_alert_threshold.
    PROCEDURE check_high_occupancy;

    -- Room reminder: the alert is raised when a room has this many free beds or fewer (1-9).
    PROCEDURE set_room_threshold (
        p_user_id   IN app_users.user_id%TYPE,
        p_room_id   IN rooms.room_id%TYPE,
        p_free_beds IN rooms.low_beds_threshold%TYPE
    );

    -- Creates a ROOM_ALMOST_FULL or ROOM_FULL alert for every room in that state that has no
    -- OPEN one yet, and resolves OPEN room alerts that no longer match the room's state.
    -- Called by trg_room_capacity_alert and by set_room_threshold.
    PROCEDURE check_room_capacity;
END pkg_bed_management;
/

CREATE OR REPLACE PACKAGE BODY pkg_bed_management AS

    PROCEDURE admit_patient (
        p_user_id                 IN app_users.user_id%TYPE,
        p_patient_id              IN patients.patient_id%TYPE,
        p_department_id           IN departments.department_id%TYPE,
        p_admitted_by_staff_id    IN staff.staff_id%TYPE,
        p_expected_discharge_date IN DATE DEFAULT NULL,
        p_admission_id            OUT admissions.admission_id%TYPE
    ) AS
        v_bed_id     beds.bed_id%TYPE;
        v_bed_status beds.bed_status%TYPE;
        v_active     PLS_INTEGER;
        v_dept_count PLS_INTEGER;
    BEGIN
        -- Everything this procedure changes is undone if any later step fails.
        SAVEPOINT before_admit;
        pkg_security.assert_role(p_user_id, 'NURSE');

        -- Without this check an unknown department would be reported as "no available bed".
        SELECT COUNT(*) INTO v_dept_count FROM departments WHERE department_id = p_department_id;
        IF v_dept_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20006, 'Department ' || p_department_id || ' does not exist.');
        END IF;

        -- Business rule 4 (clear message; the unique index uq_active_admission_patient
        -- is the final guarantee, even for concurrent sessions).
        SELECT COUNT(*) INTO v_active
          FROM admissions
         WHERE patient_id = p_patient_id
           AND admission_status = 'ADMITTED';
        IF v_active > 0 THEN
            RAISE_APPLICATION_ERROR(-20015, 'This patient already has an active bed assignment.');
        END IF;

        -- Find a candidate. The next SELECT locks it, so two sessions cannot claim it.
        BEGIN
            SELECT bed_id
              INTO v_bed_id
              FROM (
                  SELECT b.bed_id
                    FROM beds b
                    JOIN rooms r ON r.room_id = b.room_id
                   WHERE r.department_id = p_department_id
                     AND b.bed_status = 'AVAILABLE'
                   ORDER BY b.bed_id
              )
             WHERE ROWNUM = 1;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20010, 'No available bed exists in this department.');
        END;

        SELECT bed_status
          INTO v_bed_status
          FROM beds
         WHERE bed_id = v_bed_id
           FOR UPDATE;

        IF v_bed_status <> 'AVAILABLE' THEN
            RAISE_APPLICATION_ERROR(-20011, 'The selected bed was just assigned. Please try again.');
        END IF;

        -- The validation trigger confirms the bed is available at insert time.
        INSERT INTO admissions (
            patient_id, department_id, bed_id, admitted_by_staff_id,
            expected_discharge_date, admission_status
        ) VALUES (
            p_patient_id, p_department_id, v_bed_id, p_admitted_by_staff_id,
            p_expected_discharge_date, 'ADMITTED'
        ) RETURNING admission_id INTO p_admission_id;

        UPDATE beds
           SET bed_status = 'OCCUPIED', last_status_at = SYSTIMESTAMP
         WHERE bed_id = v_bed_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'ADMISSIONS', p_admission_id, 'ADMIT', 'Assigned bed ' || v_bed_id);

        -- The patient now has a bed, so any request still waiting for this patient is no longer
        -- needed: it is CANCELLED (otherwise the nurse would see it and approving it would fail).
        FOR r IN (SELECT request_id
                    FROM admission_requests
                   WHERE patient_id = p_patient_id
                     AND request_status = 'PENDING'
                     FOR UPDATE)
        LOOP
            UPDATE admission_requests
               SET request_status = 'CANCELLED',
                   reviewed_by_user_id = p_user_id,
                   reviewed_at = SYSTIMESTAMP,
                   review_note = 'Patient admitted directly (admission ' || p_admission_id || ')'
             WHERE request_id = r.request_id;

            INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
            VALUES (p_user_id, 'ADMISSION_REQUESTS', r.request_id, 'CANCEL',
                    'Cancelled: patient admitted directly (admission ' || p_admission_id || ')');
        END LOOP;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_admit;   -- no half-finished admission, bed change or audit row
            RAISE;
    END admit_patient;

    PROCEDURE discharge_patient (
        p_user_id              IN app_users.user_id%TYPE,
        p_admission_id         IN admissions.admission_id%TYPE,
        p_recorded_by_staff_id IN staff.staff_id%TYPE
    ) AS
        v_bed_id beds.bed_id%TYPE;
    BEGIN
        pkg_security.assert_role(p_user_id, 'NURSE');
        SELECT bed_id
          INTO v_bed_id
          FROM admissions
         WHERE admission_id = p_admission_id
           AND admission_status = 'ADMITTED'
           FOR UPDATE;

        UPDATE admissions
           SET admission_status = 'DISCHARGED',
               discharged_at = SYSTIMESTAMP,
               discharge_recorded_by_id = p_recorded_by_staff_id
         WHERE admission_id = p_admission_id;

        -- Deliberately not AVAILABLE: cleaning confirmation is a separate safety step.
        UPDATE beds
           SET bed_status = 'CLEANING', last_status_at = SYSTIMESTAMP
         WHERE bed_id = v_bed_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'ADMISSIONS', p_admission_id, 'DISCHARGE', 'Bed ' || v_bed_id || ' moved to CLEANING');
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20012, 'Active admission not found.');
    END discharge_patient;

    PROCEDURE mark_bed_clean (
        p_user_id               IN app_users.user_id%TYPE,
        p_bed_id                IN beds.bed_id%TYPE,
        p_confirmed_by_staff_id IN staff.staff_id%TYPE
    ) AS
    BEGIN
        pkg_security.assert_role(p_user_id, 'NURSE');
        UPDATE beds
           SET bed_status = 'AVAILABLE', last_status_at = SYSTIMESTAMP
         WHERE bed_id = p_bed_id
           AND bed_status = 'CLEANING';

        IF SQL%ROWCOUNT = 0 THEN
            RAISE_APPLICATION_ERROR(-20013, 'Only a CLEANING bed can be marked AVAILABLE.');
        END IF;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'BEDS', p_bed_id, 'CLEAN_CONFIRMED', 'Confirmed by staff ' || p_confirmed_by_staff_id);
    END mark_bed_clean;

    FUNCTION department_occupancy_pct (
        p_department_id IN departments.department_id%TYPE
    ) RETURN NUMBER IS
        v_pct NUMBER;
    BEGIN
        SELECT NVL(occupancy_pct, 0)
          INTO v_pct
          FROM v_bed_summary
         WHERE department_id = p_department_id;
        RETURN v_pct;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20014, 'Department not found.');
    END department_occupancy_pct;

    -- ===================== RECEPTIONIST =====================

    PROCEDURE register_patient (
        p_user_id         IN app_users.user_id%TYPE,
        p_hospital_number IN patients.hospital_number%TYPE,
        p_first_name      IN patients.first_name%TYPE,
        p_last_name       IN patients.last_name%TYPE,
        p_date_of_birth   IN patients.date_of_birth%TYPE,
        p_sex             IN patients.sex%TYPE DEFAULT 'UNKNOWN',
        p_phone_number    IN patients.phone_number%TYPE DEFAULT NULL,
        p_patient_id      OUT patients.patient_id%TYPE
    ) AS
        v_sex patients.sex%TYPE := UPPER(NVL(p_sex, 'UNKNOWN'));
    BEGIN
        SAVEPOINT before_register;
        pkg_security.assert_role(p_user_id, 'RECEPTIONIST');

        IF TRIM(p_hospital_number) IS NULL OR TRIM(p_first_name) IS NULL OR TRIM(p_last_name) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20030, 'Hospital number, first name and last name are required.');
        END IF;
        IF p_date_of_birth > SYSDATE THEN
            RAISE_APPLICATION_ERROR(-20031, 'Date of birth cannot be in the future.');
        END IF;
        IF v_sex NOT IN ('FEMALE', 'MALE', 'OTHER', 'UNKNOWN') THEN
            RAISE_APPLICATION_ERROR(-20032, 'Sex must be FEMALE, MALE, OTHER or UNKNOWN.');
        END IF;

        INSERT INTO patients (hospital_number, first_name, last_name, date_of_birth, sex, phone_number)
        VALUES (TRIM(p_hospital_number), TRIM(p_first_name), TRIM(p_last_name), p_date_of_birth, v_sex, p_phone_number)
        RETURNING patient_id INTO p_patient_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'PATIENTS', p_patient_id, 'REGISTER', 'Registered ' || TRIM(p_hospital_number));
    EXCEPTION
        WHEN DUP_VAL_ON_INDEX THEN
            ROLLBACK TO before_register;
            RAISE_APPLICATION_ERROR(-20033, 'Hospital number ' || p_hospital_number || ' is already registered.');
        WHEN OTHERS THEN
            ROLLBACK TO before_register;
            RAISE;
    END register_patient;

    PROCEDURE create_admission_request (
        p_user_id       IN app_users.user_id%TYPE,
        p_patient_id    IN patients.patient_id%TYPE,
        p_department_id IN departments.department_id%TYPE,
        p_priority      IN admission_requests.priority_level%TYPE DEFAULT 'ROUTINE',
        p_request_id    OUT admission_requests.request_id%TYPE
    ) AS
        v_priority admission_requests.priority_level%TYPE := UPPER(NVL(p_priority, 'ROUTINE'));
        v_count    PLS_INTEGER;
    BEGIN
        SAVEPOINT before_request;
        pkg_security.assert_role(p_user_id, 'RECEPTIONIST');

        SELECT COUNT(*) INTO v_count FROM patients WHERE patient_id = p_patient_id;
        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20005, 'Patient ' || p_patient_id || ' does not exist.');
        END IF;
        SELECT COUNT(*) INTO v_count FROM departments WHERE department_id = p_department_id;
        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20006, 'Department ' || p_department_id || ' does not exist.');
        END IF;
        IF v_priority NOT IN ('ROUTINE', 'URGENT', 'EMERGENCY') THEN
            RAISE_APPLICATION_ERROR(-20034, 'Priority must be ROUTINE, URGENT or EMERGENCY.');
        END IF;

        SELECT COUNT(*) INTO v_count
          FROM (SELECT 1 FROM admission_requests
                 WHERE patient_id = p_patient_id AND request_status = 'PENDING'
                UNION ALL
                SELECT 1 FROM admissions
                 WHERE patient_id = p_patient_id AND admission_status = 'ADMITTED');
        IF v_count > 0 THEN
            RAISE_APPLICATION_ERROR(-20035,
                'Patient ' || p_patient_id || ' already has a pending request or an active admission.');
        END IF;

        INSERT INTO admission_requests (patient_id, department_id, requested_by_user_id, priority_level)
        VALUES (p_patient_id, p_department_id, p_user_id, v_priority)
        RETURNING request_id INTO p_request_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'ADMISSION_REQUESTS', p_request_id, 'REQUEST',
                v_priority || ' request for patient ' || p_patient_id || ' to department ' || p_department_id);
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_request;
            RAISE;
    END create_admission_request;

    -- ===================== NURSE =====================

    -- Locks a request and checks that it is still PENDING. Returns its patient and department.
    PROCEDURE lock_pending_request (
        p_request_id    IN  admission_requests.request_id%TYPE,
        p_patient_id    OUT patients.patient_id%TYPE,
        p_department_id OUT departments.department_id%TYPE
    ) AS
        v_status admission_requests.request_status%TYPE;
    BEGIN
        SELECT patient_id, department_id, request_status
          INTO p_patient_id, p_department_id, v_status
          FROM admission_requests
         WHERE request_id = p_request_id
           FOR UPDATE;
        IF v_status <> 'PENDING' THEN
            RAISE_APPLICATION_ERROR(-20037,
                'Admission request ' || p_request_id || ' is already ' || v_status || '.');
        END IF;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20036, 'Admission request ' || p_request_id || ' does not exist.');
    END lock_pending_request;

    PROCEDURE approve_admission_request (
        p_user_id                 IN app_users.user_id%TYPE,
        p_request_id              IN admission_requests.request_id%TYPE,
        p_expected_discharge_date IN DATE DEFAULT NULL,
        p_admission_id            OUT admissions.admission_id%TYPE
    ) AS
        v_patient_id    patients.patient_id%TYPE;
        v_department_id departments.department_id%TYPE;
    BEGIN
        SAVEPOINT before_approve;
        pkg_security.assert_role(p_user_id, 'NURSE');
        lock_pending_request(p_request_id, v_patient_id, v_department_id);

        -- Marked APPROVED first, so admit_patient does not cancel this request
        -- (it cancels the patient's requests that are still PENDING).
        UPDATE admission_requests
           SET request_status = 'APPROVED',
               reviewed_by_user_id = p_user_id,
               reviewed_at = SYSTIMESTAMP
         WHERE request_id = p_request_id;

        -- Reuse the existing admission workflow: bed choice, rules 1-5, history, alerts, audit.
        admit_patient(p_user_id, v_patient_id, v_department_id, pkg_security.current_staff_id,
                      p_expected_discharge_date, p_admission_id);

        UPDATE admission_requests
           SET review_note = 'Admitted as admission ' || p_admission_id
         WHERE request_id = p_request_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'ADMISSION_REQUESTS', p_request_id, 'APPROVE',
                'Approved; admission ' || p_admission_id);
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_approve;   -- request stays PENDING, nothing admitted
            RAISE;
    END approve_admission_request;

    PROCEDURE reject_admission_request (
        p_user_id    IN app_users.user_id%TYPE,
        p_request_id IN admission_requests.request_id%TYPE,
        p_reason     IN admission_requests.review_note%TYPE
    ) AS
        v_patient_id    patients.patient_id%TYPE;
        v_department_id departments.department_id%TYPE;
    BEGIN
        SAVEPOINT before_reject;
        pkg_security.assert_role(p_user_id, 'NURSE');
        IF TRIM(p_reason) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20038, 'A reason is required to reject a request.');
        END IF;
        lock_pending_request(p_request_id, v_patient_id, v_department_id);

        UPDATE admission_requests
           SET request_status = 'REJECTED',
               reviewed_by_user_id = p_user_id,
               reviewed_at = SYSTIMESTAMP,
               review_note = p_reason
         WHERE request_id = p_request_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'ADMISSION_REQUESTS', p_request_id, 'REJECT', SUBSTR(p_reason, 1, 900));
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_reject;
            RAISE;
    END reject_admission_request;

    -- ===================== DOCTOR =====================

    PROCEDURE recommend_discharge (
        p_user_id      IN app_users.user_id%TYPE,
        p_admission_id IN admissions.admission_id%TYPE,
        p_note         IN VARCHAR2
    ) AS
        v_notes VARCHAR2(2100);   -- room for old notes (1000) + new entry (1000) before trimming
        v_entry VARCHAR2(1000);
    BEGIN
        SAVEPOINT before_recommend;
        pkg_security.assert_role(p_user_id, 'DOCTOR');

        BEGIN
            SELECT notes INTO v_notes
              FROM admissions
             WHERE admission_id = p_admission_id
               AND admission_status = 'ADMITTED'
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20012, 'Active admission not found.');
        END;

        v_entry := SUBSTR('[' || TO_CHAR(SYSTIMESTAMP, 'YYYY-MM-DD HH24:MI') || '] Discharge recommended by user '
                          || p_user_id || NVL2(TRIM(p_note), ': ' || TRIM(p_note), '.'), 1, 1000);

        -- Append the entry. If the 1000-character notes column would overflow, the oldest text is dropped.
        v_notes := CASE WHEN v_notes IS NULL THEN v_entry ELSE v_notes || CHR(10) || v_entry END;
        IF LENGTH(v_notes) > 1000 THEN
            v_notes := SUBSTR(v_notes, -1000);
        END IF;

        UPDATE admissions
           SET notes = v_notes
         WHERE admission_id = p_admission_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'ADMISSIONS', p_admission_id, 'DISCHARGE_RECOMMENDED', SUBSTR(TRIM(p_note), 1, 900));
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_recommend;
            RAISE;
    END recommend_discharge;

    -- ===================== ADMINISTRATOR =====================

    PROCEDURE set_alert_threshold (
        p_user_id       IN app_users.user_id%TYPE,
        p_department_id IN departments.department_id%TYPE,
        p_threshold_pct IN departments.alert_threshold_pct%TYPE
    ) AS
        v_old departments.alert_threshold_pct%TYPE;
    BEGIN
        SAVEPOINT before_threshold;
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        IF p_threshold_pct IS NULL OR p_threshold_pct NOT BETWEEN 1 AND 100 THEN
            RAISE_APPLICATION_ERROR(-20039, 'Alert threshold must be between 1 and 100 percent.');
        END IF;

        BEGIN
            SELECT alert_threshold_pct INTO v_old
              FROM departments
             WHERE department_id = p_department_id
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20006, 'Department ' || p_department_id || ' does not exist.');
        END;

        UPDATE departments
           SET alert_threshold_pct = p_threshold_pct
         WHERE department_id = p_department_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'DEPARTMENTS', p_department_id, 'SET_THRESHOLD',
                'Alert threshold ' || v_old || '% -> ' || p_threshold_pct || '%');

        -- The new threshold applies immediately: alert now if occupancy already reaches it.
        check_high_occupancy;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_threshold;
            RAISE;
    END set_alert_threshold;

    PROCEDURE check_high_occupancy IS
    BEGIN
        -- Close alerts whose department is back below its threshold. Otherwise a stale OPEN
        -- alert would block the next real one (only one OPEN alert per department is allowed).
        UPDATE capacity_alerts ca
           SET alert_status   = 'RESOLVED',
               resolved_at    = SYSTIMESTAMP,
               resolved_by_id = pkg_security.current_user_id
         WHERE ca.alert_type = 'HIGH_OCCUPANCY'
           AND ca.alert_status = 'OPEN'
           AND EXISTS (SELECT 1
                         FROM v_bed_summary s
                        WHERE s.department_id = ca.department_id
                          AND NVL(s.occupancy_pct, 0) < s.alert_threshold_pct);

        FOR d IN (SELECT s.department_id, s.department_name, s.occupancy_pct,
                         s.occupied_beds, s.total_beds, s.alert_threshold_pct
                    FROM v_bed_summary s
                   WHERE s.occupancy_pct >= s.alert_threshold_pct
                     AND NOT EXISTS (SELECT 1
                                       FROM capacity_alerts ca
                                      WHERE ca.department_id = s.department_id
                                        AND ca.alert_type = 'HIGH_OCCUPANCY'
                                        AND ca.alert_status = 'OPEN'))
        LOOP
            INSERT INTO capacity_alerts (department_id, alert_type, occupancy_pct, alert_message)
            VALUES (d.department_id, 'HIGH_OCCUPANCY', d.occupancy_pct,
                    d.department_name || ' is at ' || TO_CHAR(d.occupancy_pct, 'FM990.0') || '% occupancy ('
                    || d.occupied_beds || ' of ' || d.total_beds || ' beds occupied, threshold '
                    || TO_CHAR(d.alert_threshold_pct, 'FM990') || '%).');
        END LOOP;
    END check_high_occupancy;

    PROCEDURE set_room_threshold (
        p_user_id   IN app_users.user_id%TYPE,
        p_room_id   IN rooms.room_id%TYPE,
        p_free_beds IN rooms.low_beds_threshold%TYPE
    ) AS
        v_old  rooms.low_beds_threshold%TYPE;
        v_room rooms.room_number%TYPE;
    BEGIN
        SAVEPOINT before_room_threshold;
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        IF p_free_beds IS NULL OR p_free_beds NOT BETWEEN 1 AND 9 OR p_free_beds <> TRUNC(p_free_beds) THEN
            RAISE_APPLICATION_ERROR(-20060, 'The room reminder must be a whole number of free beds between 1 and 9.');
        END IF;

        BEGIN
            SELECT low_beds_threshold, room_number INTO v_old, v_room
              FROM rooms
             WHERE room_id = p_room_id
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20061, 'Room ' || p_room_id || ' does not exist.');
        END;

        UPDATE rooms
           SET low_beds_threshold = p_free_beds
         WHERE room_id = p_room_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'ROOMS', p_room_id, 'SET_ROOM_THRESHOLD',
                'Room ' || v_room || ' reminder: ' || v_old || ' -> ' || p_free_beds || ' free beds');

        -- The new threshold applies immediately.
        check_room_capacity;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO before_room_threshold;
            RAISE;
    END set_room_threshold;

    PROCEDURE check_room_capacity IS
    BEGIN
        -- Close room alerts whose room is no longer in that state (for example a bed was freed,
        -- or an almost-full room became full and now has a ROOM_FULL alert instead).
        UPDATE capacity_alerts ca
           SET alert_status   = 'RESOLVED',
               resolved_at    = SYSTIMESTAMP,
               resolved_by_id = pkg_security.current_user_id
         WHERE ca.alert_type IN ('ROOM_ALMOST_FULL', 'ROOM_FULL')
           AND ca.alert_status = 'OPEN'
           AND NOT EXISTS (SELECT 1
                             FROM v_room_summary s
                            WHERE s.room_id = ca.room_id
                              AND 'ROOM_' || s.room_state = ca.alert_type);

        FOR r IN (SELECT s.*
                    FROM v_room_summary s
                   WHERE s.room_state IN ('ALMOST_FULL', 'FULL')
                     AND NOT EXISTS (SELECT 1
                                       FROM capacity_alerts ca
                                      WHERE ca.room_id = s.room_id
                                        AND ca.alert_type = 'ROOM_' || s.room_state
                                        AND ca.alert_status = 'OPEN'))
        LOOP
            INSERT INTO capacity_alerts (department_id, room_id, alert_type, occupancy_pct, alert_message)
            VALUES (r.department_id, r.room_id, 'ROOM_' || r.room_state,
                    ROUND(100 * r.occupied_beds / r.total_beds, 2),
                    CASE r.room_state
                        WHEN 'FULL' THEN
                            'Room ' || r.room_number || ' (' || r.department_name || ') is full: no free bed left ('
                            || r.occupied_beds || ' of ' || r.total_beds || ' beds occupied'
                            || CASE WHEN r.cleaning_beds > 0 THEN ', ' || r.cleaning_beds || ' being cleaned' END
                            || '). Admit new patients to another room.'
                        ELSE
                            'Room ' || r.room_number || ' (' || r.department_name || ') is almost full: only '
                            || r.free_beds || ' of ' || r.total_beds || ' beds free (' || r.occupied_beds
                            || ' occupied). Plan where the next patients will go.'
                    END);
        END LOOP;
    END check_room_capacity;
END pkg_bed_management;
/

SHOW ERRORS PACKAGE pkg_bed_management
SHOW ERRORS PACKAGE BODY pkg_bed_management
