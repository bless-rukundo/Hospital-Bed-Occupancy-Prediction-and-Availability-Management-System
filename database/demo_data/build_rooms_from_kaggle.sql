-- Builds the live departments, rooms and beds from the cleaned Kaggle data.
--
-- WHERE THE NUMBERS COME FROM
--   The number of beds of each department is read from KAGGLE_SERVICE_WEEKS (column
--   available_beds) for the latest week loaded. Nothing is typed in by hand:
--     Kaggle service     ->  department         room prefix  room type
--     ICU                ->  ICU                ICU          ICU
--     emergency          ->  Emergency          EM           GENERAL
--     general_medicine   ->  General Medicine   GM           GENERAL
--     surgery            ->  Surgery            SU           GENERAL
--   With the current data (week 52): ICU 22, Emergency 26, General Medicine 65, Surgery 53 = 166 beds.
--
-- WHAT IS ADDED BY US (the datasets have no rooms)
--   The Kaggle data gives only a number of beds per service, never rooms. The beds are therefore
--   grouped into rooms of at most 10 beds, spread as evenly as possible
--   (e.g. 22 beds -> 3 rooms of 8, 7 and 7). Room numbers (GM-01 ...) and bed codes (GM01-01 ...)
--   are generated.
--
-- Paediatrics is NOT a Kaggle service. It stays as the small demo department from
-- seed_demo_data.sql (room P-301, 2 beds), so the age rule (adults refused) can still be shown.
--
-- On a database that already has the old demo departments, "Medical" becomes "General Medicine"
-- and "Surgical" becomes "Surgery". Their existing rooms are renamed and filled up, so every bed
-- keeps its id, status, patient and history.
--
-- Safe to run more than once: a department whose rooms are already built is skipped.
-- Run after the Kaggle load and seed_demo_data.sql, then run link_demo_departments.sql.

SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

-- The room reminder trigger is switched off while the rooms are built, so half-built rooms
-- do not raise alerts. It is switched on again below, and the rooms are checked once.
-- (If the script stops with an error, nothing is kept: fix the cause and run it again,
-- it switches the trigger on at the end.)
ALTER TRIGGER trg_room_capacity_alert DISABLE;

DECLARE
    c_max_beds_per_room CONSTANT PLS_INTEGER := 10;
    v_week    kaggle_service_weeks.week_no%TYPE;
    v_total   PLS_INTEGER := 0;

    -- Returns the department id, renaming an old demo department or creating it if needed.
    FUNCTION find_department (p_name VARCHAR2, p_old_name VARCHAR2, p_threshold NUMBER) RETURN NUMBER IS
        v_id departments.department_id%TYPE;
    BEGIN
        IF p_old_name IS NOT NULL THEN
            UPDATE departments SET department_name = p_name
             WHERE department_name = p_old_name
               AND NOT EXISTS (SELECT 1 FROM departments WHERE department_name = p_name);
            IF SQL%ROWCOUNT > 0 THEN
                DBMS_OUTPUT.PUT_LINE('Renamed department ' || p_old_name || ' -> ' || p_name);
            END IF;
        END IF;
        BEGIN
            SELECT department_id INTO v_id FROM departments WHERE department_name = p_name;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                INSERT INTO departments (department_name, alert_threshold_pct)
                VALUES (p_name, p_threshold)
                RETURNING department_id INTO v_id;
                DBMS_OUTPUT.PUT_LINE('Created department ' || p_name);
        END;
        RETURN v_id;
    END find_department;

    PROCEDURE build (p_service VARCHAR2, p_name VARCHAR2, p_old_name VARCHAR2,
                     p_prefix VARCHAR2, p_room_type VARCHAR2, p_threshold NUMBER) IS
        v_dept    departments.department_id%TYPE;
        v_beds    PLS_INTEGER;
        v_rooms   PLS_INTEGER;
        v_size    PLS_INTEGER;
        v_room_id rooms.room_id%TYPE;
        v_room_no rooms.room_number%TYPE;
        v_have    PLS_INTEGER;
        v_seat    PLS_INTEGER;
        v_built   PLS_INTEGER;
        TYPE t_ids IS TABLE OF NUMBER;
        v_old_rooms t_ids;
    BEGIN
        BEGIN
            SELECT available_beds INTO v_beds
              FROM kaggle_service_weeks
             WHERE service = p_service AND week_no = v_week;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20998, 'Kaggle service ' || p_service || ' has no row for week ' || v_week || '.');
        END;

        v_dept := find_department(p_name, p_old_name, p_threshold);

        SELECT COUNT(*) INTO v_built FROM rooms
         WHERE department_id = v_dept AND room_number LIKE p_prefix || '-%';
        IF v_built > 0 THEN
            DBMS_OUTPUT.PUT_LINE(RPAD(p_name, 18) || 'already built, skipped');
            RETURN;
        END IF;

        v_rooms := CEIL(v_beds / c_max_beds_per_room);

        -- Old demo rooms of this department are reused first (renamed), in room id order.
        SELECT room_id BULK COLLECT INTO v_old_rooms
          FROM rooms WHERE department_id = v_dept ORDER BY room_id;
        IF v_old_rooms.COUNT > v_rooms THEN
            RAISE_APPLICATION_ERROR(-20998, p_name || ' already has more rooms than the data needs.');
        END IF;

        FOR i IN 1 .. v_rooms LOOP
            -- Even spread: the first (beds MOD rooms) rooms get one bed more.
            v_size := FLOOR(v_beds / v_rooms) + CASE WHEN i <= MOD(v_beds, v_rooms) THEN 1 ELSE 0 END;
            v_room_no := p_prefix || '-' || LPAD(i, 2, '0');

            IF i <= v_old_rooms.COUNT THEN
                v_room_id := v_old_rooms(i);
                UPDATE rooms SET room_number = v_room_no, room_type = p_room_type WHERE room_id = v_room_id;
            ELSE
                INSERT INTO rooms (department_id, room_number, room_type)
                VALUES (v_dept, v_room_no, p_room_type)
                RETURNING room_id INTO v_room_id;
            END IF;

            -- Beds already in the room keep their id and status; only the code follows the new room.
            v_seat := 0;
            FOR b IN (SELECT bed_id FROM beds WHERE room_id = v_room_id ORDER BY bed_id) LOOP
                v_seat := v_seat + 1;
                UPDATE beds SET bed_code = REPLACE(v_room_no, '-') || '-' || LPAD(v_seat, 2, '0')
                 WHERE bed_id = b.bed_id;
            END LOOP;
            IF v_seat > v_size THEN
                RAISE_APPLICATION_ERROR(-20998, 'Room ' || v_room_no || ' already has more beds than planned.');
            END IF;

            -- New beds start AVAILABLE (the column default).
            FOR s IN v_seat + 1 .. v_size LOOP
                INSERT INTO beds (room_id, bed_code)
                VALUES (v_room_id, REPLACE(v_room_no, '-') || '-' || LPAD(s, 2, '0'));
            END LOOP;
        END LOOP;

        SELECT COUNT(*) INTO v_have FROM beds b JOIN rooms r ON r.room_id = b.room_id WHERE r.department_id = v_dept;
        v_total := v_total + v_have;
        DBMS_OUTPUT.PUT_LINE(RPAD(p_name, 18) || v_beds || ' beds in the Kaggle data -> '
                             || v_rooms || ' rooms, ' || v_have || ' beds now');

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (NULL, 'DEPARTMENTS', v_dept, 'BUILD_ROOMS',
                p_name || ': ' || v_rooms || ' rooms, ' || v_beds || ' beds from kaggle_service_weeks (service '
                || p_service || ', week ' || v_week || ')');
    END build;
BEGIN
    SELECT MAX(week_no) INTO v_week FROM kaggle_service_weeks;
    IF v_week IS NULL THEN
        RAISE_APPLICATION_ERROR(-20998, 'KAGGLE_SERVICE_WEEKS is empty: run the Kaggle load first.');
    END IF;
    DBMS_OUTPUT.PUT_LINE('Bed counts taken from kaggle_service_weeks, week ' || v_week || ':');

    build('ICU',              'ICU',              NULL,       'ICU', 'ICU',     80);
    build('emergency',        'Emergency',        NULL,       'EM',  'GENERAL', 85);
    build('general_medicine', 'General Medicine', 'Medical',  'GM',  'GENERAL', 85);
    build('surgery',          'Surgery',          'Surgical', 'SU',  'GENERAL', 80);

    -- Department occupancy changed (more beds): refresh the department alerts too.
    pkg_bed_management.check_high_occupancy;
    COMMIT;
END;
/

ALTER TRIGGER trg_room_capacity_alert ENABLE;
EXEC pkg_bed_management.check_room_capacity
COMMIT;

PROMPT
PROMPT Rooms per department:
COLUMN department_name FORMAT A18
SELECT department_name, COUNT(*) AS rooms, SUM(total_beds) AS beds, SUM(free_beds) AS free,
       SUM(occupied_beds) AS occupied
  FROM v_room_summary
 GROUP BY department_name
 ORDER BY department_name;
