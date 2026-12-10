-- Blocks unsafe bed assignments, whichever program inserts or updates the admission:
--   rules 1-3: the bed must exist and be AVAILABLE (not OCCUPIED, CLEANING or MAINTENANCE);
--   the bed must belong to the department of the admission (a room of that department);
--   rule 5   : the patient's age must fit the ward's age range. The range comes from the
--              REM-20 ward type the department is linked to (functional_areas.min_age/max_age).
--              Departments not linked to a ward type have no age restriction.
-- Rule 4 (one active bed per patient) is enforced by the unique index uq_active_admission_patient.
CREATE OR REPLACE TRIGGER trg_validate_admission_bed
BEFORE INSERT OR UPDATE OF bed_id, admission_status ON admissions
FOR EACH ROW
DECLARE
    v_status    beds.bed_status%TYPE;
    v_bed_dept  departments.department_id%TYPE;
    v_bed_code  beds.bed_code%TYPE;
    v_birth     patients.date_of_birth%TYPE;
    v_min_age   functional_areas.min_age%TYPE;
    v_max_age   functional_areas.max_age%TYPE;
    v_ward_name functional_areas.area_name_en%TYPE;
    v_age       NUMBER;
BEGIN
    IF :NEW.admission_status = 'ADMITTED' THEN
        IF :NEW.bed_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20001, 'An ADMITTED patient must have a bed.');
        END IF;
        SELECT b.bed_status, b.bed_code, r.department_id
          INTO v_status, v_bed_code, v_bed_dept
          FROM beds b JOIN rooms r ON r.room_id = b.room_id
         WHERE b.bed_id = :NEW.bed_id;
        IF v_status <> 'AVAILABLE' THEN
            RAISE_APPLICATION_ERROR(-20002, 'The selected bed is not available.');
        END IF;
        IF v_bed_dept <> :NEW.department_id THEN
            RAISE_APPLICATION_ERROR(-20007, 'Bed ' || v_bed_code
                || ' belongs to another department: choose a bed of this department.');
        END IF;

        -- Rule 5: age compatibility with the ward.
        BEGIN
            SELECT date_of_birth INTO v_birth
              FROM patients
             WHERE patient_id = :NEW.patient_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20005, 'Patient ' || :NEW.patient_id || ' does not exist.');
        END;

        BEGIN
            SELECT f.min_age, f.max_age, f.area_name_en
              INTO v_min_age, v_max_age, v_ward_name
              FROM departments d
              LEFT JOIN functional_areas f ON f.area_code = d.area_code
             WHERE d.department_id = :NEW.department_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20006, 'Department ' || :NEW.department_id || ' does not exist.');
        END;

        IF v_ward_name IS NOT NULL THEN
            IF v_birth IS NULL THEN
                RAISE_APPLICATION_ERROR(-20004,
                    'Date of birth is required: ward "' || v_ward_name || '" accepts ages '
                    || v_min_age || '-' || v_max_age || '.');
            END IF;
            v_age := TRUNC(MONTHS_BETWEEN(SYSDATE, v_birth) / 12);
            IF v_age NOT BETWEEN v_min_age AND v_max_age THEN
                RAISE_APPLICATION_ERROR(-20003,
                    'Bed not compatible: patient is ' || v_age || ' years old, ward "'
                    || v_ward_name || '" accepts ages ' || v_min_age || '-' || v_max_age || '.');
            END IF;
        END IF;
    END IF;
END;
/
