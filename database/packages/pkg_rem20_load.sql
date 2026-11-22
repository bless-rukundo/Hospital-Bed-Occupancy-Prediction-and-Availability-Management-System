-- pkg_rem20_load: loads the Chile REM-20 hospital bed indicators into the English clean tables.
--
-- Flow of run_full_load (only an ADMINISTRATOR may run it):
--   1. Copy every line of the CSV (external table STG_REM20_EXT) into STG_REM20, unchanged.
--   2. Build the reference tables from staging: HEALTH_SERVICES, HOSPITALS,
--      HOSPITAL_NAME_ALIASES and FUNCTIONAL_AREAS (with English names).
--   3. Read staging in batches with BULK COLLECT, validate each row, then
--      FORALL-insert good rows into BED_MONTHLY_STATS and bad rows into
--      REJECTED_DATA_ROWS with the reason. No row is lost.
--   4. Record the counts in DATA_LOAD_RUNS and write an AUDIT_LOG entry.
--
-- Cleaning decisions (see docs for the reasoning):
--   * codes are kept as text (leading zeros), names are trimmed
--   * hospitals are identified by code; all name spellings go to HOSPITAL_NAME_ALIASES
--   * the most recent name / health service is used when a code has several
--   * rejected: missing or invalid values, negative counts, wards with no available
--     bed-days, deaths > discharges, and ambiguous duplicates
--   * kept but flagged (trigger TRG_BED_STATS_QUALITY): over-capacity, long stay,
--     inconsistent, outlier and suspect rows

CREATE OR REPLACE PACKAGE pkg_rem20_load AS
    c_source_name CONSTANT VARCHAR2(200) :=
        'MINSAL/DEIS REM-20 hospital bed indicators (indicadores_rem20_20260725.csv)';
    -- Chile open-data portal page for the dataset (licence: Creative Commons Non-Commercial).
    c_default_source_url CONSTANT VARCHAR2(1000) :=
        'https://datos.gob.cl/dataset/indicadores-hospitalarios-rem20/resource/657cc933-eac8-4bfc-b004-c4d6dcd988a8';

    -- Custom exceptions callers can catch by name.
    e_already_loaded EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_already_loaded, -20101);
    e_no_source_rows EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_no_source_rows, -20102);
    e_reset_blocked EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_reset_blocked, -20103);
    e_run_not_found EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_run_not_found, -20104);

    PROCEDURE run_full_load (
        p_user_id     IN  app_users.user_id%TYPE,
        p_load_run_id OUT data_load_runs.load_run_id%TYPE,
        p_source_url  IN  VARCHAR2 DEFAULT c_default_source_url
    );

    -- Removes all loaded REM-20 data so the load can be run again.
    -- Load-run history and rejected rows are kept.
    PROCEDURE reset_rem20 (
        p_user_id IN app_users.user_id%TYPE
    );

    -- Prints what was loaded and rejected (DBMS_OUTPUT). NULL = latest run.
    PROCEDURE print_load_report (
        p_user_id     IN app_users.user_id%TYPE,
        p_load_run_id IN data_load_runs.load_run_id%TYPE DEFAULT NULL
    );
END pkg_rem20_load;
/

CREATE OR REPLACE PACKAGE BODY pkg_rem20_load AS

    c_batch_size CONSTANT PLS_INTEGER := 5000;

    -- One staging row, trimmed, plus how many "active" rows share its key
    -- (active = not an all-zero row). Used to detect ambiguous duplicates.
    CURSOR c_stage (p_run_id NUMBER) IS
        SELECT s.source_row_number,
               s.periodo || ';' || s.tipo_pertenencia || ';' || s.cod_sss || ';' || s.glosa_sss || ';' ||
               s.codigo_establecimiento || ';' || s.establecimiento || ';' || s.cod_area_funcional || ';' ||
               s.area_funcional || ';' || s.mes || ';' || s.dias_camas_ocupadas || ';' ||
               s.dias_camas_disponibles || ';' || s.dias_estada || ';' || s.numero_egresos || ';' ||
               s.egresos_fallecidos || ';' || s.traslados || ';' || s.indice_ocupacional || ';' ||
               s.promedio_camas_disponible || ';' || s.promedio_dias_estada || ';' || s.letalidad || ';' ||
               s.indice_rotacion AS raw_record,
               TRIM(s.periodo) AS periodo,
               TRIM(s.cod_sss) AS cod_sss,
               TRIM(s.codigo_establecimiento) AS codigo_establecimiento,
               TRIM(s.cod_area_funcional) AS cod_area_funcional,
               TRIM(s.mes) AS mes,
               TRIM(s.dias_camas_ocupadas) AS dias_camas_ocupadas,
               TRIM(s.dias_camas_disponibles) AS dias_camas_disponibles,
               TRIM(s.dias_estada) AS dias_estada,
               TRIM(s.numero_egresos) AS numero_egresos,
               TRIM(s.egresos_fallecidos) AS egresos_fallecidos,
               TRIM(s.traslados) AS traslados,
               TRIM(s.indice_ocupacional) AS indice_ocupacional,
               COUNT(CASE WHEN NOT (TRIM(s.dias_camas_ocupadas) = '0'
                                AND TRIM(s.dias_camas_disponibles) = '0'
                                AND TRIM(s.numero_egresos) = '0')
                          THEN 1 END)
                   OVER (PARTITION BY TRIM(s.periodo), TRIM(s.mes),
                                      TRIM(s.codigo_establecimiento), TRIM(s.cod_area_funcional))
                   AS active_rows_with_same_key
          FROM stg_rem20 s
         WHERE s.load_run_id = p_run_id
         ORDER BY s.source_row_number;

    TYPE t_stage_tab IS TABLE OF c_stage%ROWTYPE;

    TYPE t_clean_rec IS RECORD (
        source_row_number  NUMBER,
        hospital_code      bed_monthly_stats.hospital_code%TYPE,
        area_code          bed_monthly_stats.area_code%TYPE,
        stat_year          NUMBER,
        stat_month         NUMBER,
        occupied_bed_days  NUMBER,
        available_bed_days NUMBER,
        stay_days          NUMBER,
        discharges         NUMBER,
        deaths             NUMBER,
        transfers          NUMBER,
        avg_available_beds NUMBER,
        source_occ_pct     NUMBER,
        raw_record         VARCHAR2(4000)
    );
    TYPE t_clean_tab IS TABLE OF t_clean_rec INDEX BY PLS_INTEGER;

    TYPE t_reject_rec IS RECORD (
        source_row_number NUMBER,
        raw_record        VARCHAR2(4000),
        reason            VARCHAR2(1000)
    );
    TYPE t_reject_tab IS TABLE OF t_reject_rec INDEX BY PLS_INTEGER;

    ------------------------------------------------------------------
    -- Helpers
    ------------------------------------------------------------------

    -- Converts text like '139' or '74.73' to a number; NULL if it is not a number.
    FUNCTION to_num (p_text IN VARCHAR2) RETURN NUMBER IS
    BEGIN
        IF p_text IS NULL THEN
            RETURN NULL;
        END IF;
        RETURN TO_NUMBER(p_text, '9999999990D9999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    EXCEPTION
        WHEN VALUE_ERROR OR INVALID_NUMBER THEN
            RETURN NULL;
    END to_num;

    -- Reads one numeric field. Sets io_reason (and stops) at the first problem.
    PROCEDURE read_number (
        p_text     IN VARCHAR2,
        p_column   IN VARCHAR2,
        p_whole    IN BOOLEAN,
        o_value    OUT NUMBER,
        io_reason  IN OUT VARCHAR2
    ) IS
    BEGIN
        o_value := NULL;
        IF io_reason IS NOT NULL THEN
            RETURN;
        END IF;

        IF p_text IS NULL THEN
            io_reason := 'Missing value in ' || p_column;
            RETURN;
        END IF;

        o_value := to_num(p_text);
        IF o_value IS NULL THEN
            io_reason := 'Invalid number in ' || p_column || ': "' || SUBSTR(p_text, 1, 40) || '"';
        ELSIF o_value < 0 THEN
            io_reason := 'Negative value in ' || p_column;
        ELSIF p_whole AND o_value <> TRUNC(o_value) THEN
            io_reason := 'Count is not a whole number in ' || p_column;
        END IF;
    END read_number;

    -- Reads one code field (digits only).
    PROCEDURE read_code (
        p_text    IN VARCHAR2,
        p_column  IN VARCHAR2,
        p_max_len IN PLS_INTEGER,
        o_value   OUT VARCHAR2,
        io_reason IN OUT VARCHAR2
    ) IS
    BEGIN
        o_value := NULL;
        IF io_reason IS NOT NULL THEN
            RETURN;
        END IF;

        IF p_text IS NULL THEN
            io_reason := 'Missing value in ' || p_column;
        ELSIF NOT REGEXP_LIKE(p_text, '^[0-9]{1,' || p_max_len || '}$') THEN
            io_reason := 'Invalid code in ' || p_column || ': "' || SUBSTR(p_text, 1, 40) || '"';
        ELSE
            o_value := p_text;
        END IF;
    END read_code;

    -- Validates one staging row. Returns NULL reason when the row is clean.
    PROCEDURE validate_row (
        p_row    IN c_stage%ROWTYPE,
        o_clean  OUT t_clean_rec,
        o_reason OUT VARCHAR2
    ) IS
        v_sss_code  VARCHAR2(30);
        v_index_pct NUMBER;
        v_days      NUMBER;
    BEGIN
        o_reason := NULL;
        o_clean.source_row_number := p_row.source_row_number;
        o_clean.raw_record := SUBSTR(p_row.raw_record, 1, 4000);

        -- Formats, missing values, negatives
        read_number(p_row.periodo, 'PERIODO', TRUE, o_clean.stat_year, o_reason);
        read_number(p_row.mes, 'MES', TRUE, o_clean.stat_month, o_reason);
        read_code(p_row.cod_sss, 'COD_SSS', 3, v_sss_code, o_reason);
        read_code(p_row.codigo_establecimiento, 'CODIGO_ESTABLECIMIENTO', 10, o_clean.hospital_code, o_reason);
        read_code(p_row.cod_area_funcional, 'COD_AREA_FUNCIONAL', 5, o_clean.area_code, o_reason);
        read_number(p_row.dias_camas_ocupadas, 'DIAS_CAMAS_OCUPADAS', TRUE, o_clean.occupied_bed_days, o_reason);
        read_number(p_row.dias_camas_disponibles, 'DIAS_CAMAS_DISPONIBLES', TRUE, o_clean.available_bed_days, o_reason);
        read_number(p_row.dias_estada, 'DIAS_ESTADA', TRUE, o_clean.stay_days, o_reason);
        read_number(p_row.numero_egresos, 'NUMERO_EGRESOS', TRUE, o_clean.discharges, o_reason);
        read_number(p_row.egresos_fallecidos, 'EGRESOS_FALLECIDOS', TRUE, o_clean.deaths, o_reason);
        read_number(p_row.traslados, 'TRASLADOS', TRUE, o_clean.transfers, o_reason);
        read_number(p_row.indice_ocupacional, 'INDICE_OCUPACIONAL', FALSE, v_index_pct, o_reason);
        IF o_reason IS NOT NULL THEN
            RETURN;
        END IF;

        -- Ranges
        IF o_clean.stat_year NOT BETWEEN 2000 AND 2100 THEN
            o_reason := 'Year out of range: ' || o_clean.stat_year;
        ELSIF o_clean.stat_month NOT BETWEEN 1 AND 12 THEN
            o_reason := 'Month out of range: ' || o_clean.stat_month;

        -- Capacity problems
        ELSIF o_clean.available_bed_days = 0 AND o_clean.occupied_bed_days = 0 AND o_clean.discharges = 0 THEN
            o_reason := 'Ward not operating this month (no available beds and no patients)';
        ELSIF o_clean.available_bed_days = 0 AND o_clean.occupied_bed_days > 0 THEN
            o_reason := 'Occupied bed-days reported without any available bed-days';
        ELSIF o_clean.available_bed_days = 0 THEN
            o_reason := 'No available bed-days, so occupancy cannot be calculated';

        -- Logical consistency
        ELSIF o_clean.deaths > o_clean.discharges THEN
            o_reason := 'Deaths are greater than discharges';

        -- Duplicates
        ELSIF p_row.active_rows_with_same_key > 1 THEN
            o_reason := 'Ambiguous duplicate: another row has the same year, month, hospital and area';
        END IF;

        IF o_reason IS NOT NULL THEN
            RETURN;
        END IF;

        -- Derived values: average beds = available bed-days / days in that month
        v_days := TO_NUMBER(TO_CHAR(LAST_DAY(TO_DATE(o_clean.stat_year || '-' || o_clean.stat_month || '-01',
                                                      'YYYY-MM-DD')), 'DD'));
        o_clean.avg_available_beds := ROUND(o_clean.available_bed_days / v_days, 2);
        o_clean.source_occ_pct := v_index_pct;
    END validate_row;

    -- Sets the English name, care level and age range of one functional area.
    PROCEDURE set_area (
        p_code    IN VARCHAR2,
        p_name_en IN VARCHAR2,
        p_level   IN VARCHAR2,
        p_min_age IN NUMBER,
        p_max_age IN NUMBER
    ) IS
    BEGIN
        UPDATE functional_areas
           SET area_name_en = p_name_en,
               care_level   = p_level,
               min_age      = p_min_age,
               max_age      = p_max_age
         WHERE area_code = p_code;
    END set_area;

    ------------------------------------------------------------------
    -- Step 2: reference tables
    ------------------------------------------------------------------
    PROCEDURE load_reference_tables (p_run_id IN NUMBER) IS
    BEGIN
        -- Health services: most recent name for each code.
        INSERT INTO health_services (sss_code, sss_name)
        SELECT sss_code, sss_name
          FROM (SELECT TRIM(cod_sss) AS sss_code,
                       TRIM(glosa_sss) AS sss_name,
                       ROW_NUMBER() OVER (PARTITION BY TRIM(cod_sss)
                                          ORDER BY TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR) DESC NULLS LAST,
                                                   TO_NUMBER(mes DEFAULT NULL ON CONVERSION ERROR) DESC NULLS LAST,
                                                   source_row_number DESC) AS rn
                  FROM stg_rem20
                 WHERE load_run_id = p_run_id
                   AND REGEXP_LIKE(TRIM(cod_sss), '^[0-9]{1,3}$')
                   AND TRIM(glosa_sss) IS NOT NULL)
         WHERE rn = 1;

        -- Hospitals: most recent name, health service and ownership; first/last year seen.
        INSERT INTO hospitals (hospital_code, sss_code, hospital_name, ownership_type, first_year, last_year)
        SELECT hospital_code, sss_code, hospital_name, ownership_type, first_year, last_year
          FROM (SELECT TRIM(codigo_establecimiento) AS hospital_code,
                       TRIM(cod_sss) AS sss_code,
                       TRIM(establecimiento) AS hospital_name,
                       TO_NUMBER(tipo_pertenencia DEFAULT NULL ON CONVERSION ERROR) AS ownership_type,
                       MIN(TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR))
                           OVER (PARTITION BY TRIM(codigo_establecimiento)) AS first_year,
                       MAX(TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR))
                           OVER (PARTITION BY TRIM(codigo_establecimiento)) AS last_year,
                       ROW_NUMBER() OVER (PARTITION BY TRIM(codigo_establecimiento)
                                          ORDER BY TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR) DESC NULLS LAST,
                                                   TO_NUMBER(mes DEFAULT NULL ON CONVERSION ERROR) DESC NULLS LAST,
                                                   source_row_number DESC) AS rn
                  FROM stg_rem20
                 WHERE load_run_id = p_run_id
                   AND REGEXP_LIKE(TRIM(codigo_establecimiento), '^[0-9]{1,10}$')
                   AND REGEXP_LIKE(TRIM(cod_sss), '^[0-9]{1,3}$')
                   AND TRIM(establecimiento) IS NOT NULL
                   AND VALIDATE_CONVERSION(tipo_pertenencia AS NUMBER) = 1)
         WHERE rn = 1;

        -- Every spelling used for each hospital code.
        INSERT INTO hospital_name_aliases (hospital_code, alias_name, first_seen_year, last_seen_year)
        SELECT TRIM(codigo_establecimiento),
               TRIM(establecimiento),
               MIN(TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR)),
               MAX(TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR))
          FROM stg_rem20
         WHERE load_run_id = p_run_id
           AND TRIM(codigo_establecimiento) IN (SELECT hospital_code FROM hospitals)
           AND TRIM(establecimiento) IS NOT NULL
           AND VALIDATE_CONVERSION(periodo AS NUMBER) = 1
         GROUP BY TRIM(codigo_establecimiento), TRIM(establecimiento);

        -- Functional areas: Spanish name from the source; English name defaults to it
        -- and is replaced below for every known code.
        INSERT INTO functional_areas (area_code, area_name, area_name_en, care_level)
        SELECT area_code, area_name, area_name, 'OTHER'
          FROM (SELECT TRIM(cod_area_funcional) AS area_code,
                       TRIM(area_funcional) AS area_name,
                       ROW_NUMBER() OVER (PARTITION BY TRIM(cod_area_funcional)
                                          ORDER BY TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR) DESC NULLS LAST,
                                                   source_row_number DESC) AS rn
                  FROM stg_rem20
                 WHERE load_run_id = p_run_id
                   AND REGEXP_LIKE(TRIM(cod_area_funcional), '^[0-9]{1,5}$')
                   AND TRIM(area_funcional) IS NOT NULL)
         WHERE rn = 1;

        --        code   English name                                                   care level     ages
        set_area('330', 'Private Ward (Pensionado)',                                     'OTHER',        0, 120);
        set_area('401', 'Adult Medical - Basic Care',                                    'ADULT',       15, 120);
        set_area('402', 'Adult Medical - Medium Care',                                   'ADULT',       15, 120);
        set_area('403', 'Adult Medical-Surgical - Basic Care',                           'ADULT',       15, 120);
        set_area('404', 'Adult Medical-Surgical - Medium Care',                          'ADULT',       15, 120);
        set_area('405', 'Adult Intensive Care',                                          'ICU',         15, 120);
        set_area('406', 'Adult Intermediate Care',                                       'ICU',         15, 120);
        set_area('407', 'Paediatric Medical - Basic Care',                               'PEDIATRIC',    0,  14);
        set_area('408', 'Paediatric Medical - Medium Care',                              'PEDIATRIC',    0,  14);
        set_area('409', 'Paediatric Medical-Surgical - Basic Care',                      'PEDIATRIC',    0,  14);
        set_area('410', 'Paediatric Medical-Surgical - Medium Care',                     'PEDIATRIC',    0,  14);
        set_area('411', 'Paediatric Intensive Care',                                     'ICU',          0,  14);
        set_area('412', 'Paediatric Intermediate Care',                                  'ICU',          0,  14);
        set_area('413', 'Neonatal - Basic Care',                                         'NEONATAL',     0,   0);
        set_area('414', 'Neonatal - Intensive Care',                                     'NEONATAL',     0,   0);
        set_area('415', 'Neonatal - Intermediate Care',                                  'NEONATAL',     0,   0);
        set_area('416', 'Obstetrics',                                                    'OBSTETRIC',   10,  60);
        set_area('418', 'Adult Psychiatry - Short Stay',                                 'PSYCHIATRIC', 18, 120);
        set_area('419', 'Adult Psychiatry - Medium Stay',                                'PSYCHIATRIC', 18, 120);
        set_area('420', 'Adult Psychiatry - Long Stay',                                  'PSYCHIATRIC', 18, 120);
        set_area('421', 'Child and Adolescent Psychiatry - Short Stay',                  'PSYCHIATRIC',  0,  17);
        set_area('422', 'Child and Adolescent Psychiatry - Medium Stay',                 'PSYCHIATRIC',  0,  17);
        set_area('423', 'Adult Forensic Psychiatry - Assessment and Initial Treatment',  'PSYCHIATRIC', 18, 120);
        set_area('424', 'Adult Forensic Psychiatry - Treatment',                         'PSYCHIATRIC', 18, 120);
        set_area('425', 'Child and Adolescent Forensic Psychiatry - Assessment and Initial Treatment', 'PSYCHIATRIC', 0, 17);
        set_area('426', 'Child and Adolescent Forensic Psychiatry - Treatment',          'PSYCHIATRIC',  0,  17);
        set_area('427', 'Adult Social and Health Care',                                  'OTHER',       18, 120);
        set_area('428', 'Adult Psychiatric Intensive Care',                              'PSYCHIATRIC', 18, 120);
        set_area('429', 'Child and Adolescent Psychiatric Intensive Care',               'PSYCHIATRIC',  0,  17);
    END load_reference_tables;

    ------------------------------------------------------------------
    -- Step 3: validate and move rows (BULK COLLECT + FORALL)
    ------------------------------------------------------------------
    PROCEDURE save_rejects (p_run_id IN NUMBER, p_rejects IN t_reject_tab) IS
    BEGIN
        FORALL i IN 1 .. p_rejects.COUNT
            INSERT INTO rejected_data_rows (load_run_id, source_row_number, raw_record, rejection_reason)
            VALUES (p_run_id, p_rejects(i).source_row_number, p_rejects(i).raw_record, p_rejects(i).reason);
    END save_rejects;

    PROCEDURE load_monthly_stats (
        p_run_id   IN NUMBER,
        o_loaded   OUT NUMBER,
        o_rejected OUT NUMBER
    ) IS
        e_bulk_errors EXCEPTION;
        PRAGMA EXCEPTION_INIT(e_bulk_errors, -24381);

        l_stage   t_stage_tab;
        l_clean   t_clean_tab;
        l_rejects t_reject_tab;
        v_clean   t_clean_rec;
        v_reason  VARCHAR2(1000);
        v_idx     PLS_INTEGER;
    BEGIN
        o_loaded := 0;
        o_rejected := 0;

        OPEN c_stage(p_run_id);
        LOOP
            FETCH c_stage BULK COLLECT INTO l_stage LIMIT c_batch_size;
            EXIT WHEN l_stage.COUNT = 0;

            l_clean.DELETE;
            l_rejects.DELETE;

            -- Sort each row of the batch into "clean" or "rejected".
            FOR i IN 1 .. l_stage.COUNT LOOP
                validate_row(l_stage(i), v_clean, v_reason);
                IF v_reason IS NULL THEN
                    l_clean(l_clean.COUNT + 1) := v_clean;
                ELSE
                    v_idx := l_rejects.COUNT + 1;
                    l_rejects(v_idx).source_row_number := l_stage(i).source_row_number;
                    l_rejects(v_idx).raw_record := SUBSTR(l_stage(i).raw_record, 1, 4000);
                    l_rejects(v_idx).reason := v_reason;
                END IF;
            END LOOP;

            -- Insert the clean rows in one round trip. SAVE EXCEPTIONS lets the good rows
            -- go in even if a database constraint stops a few; those become rejects.
            BEGIN
                FORALL i IN 1 .. l_clean.COUNT SAVE EXCEPTIONS
                    INSERT INTO bed_monthly_stats (
                        load_run_id, hospital_code, area_code, stat_year, stat_month,
                        occupied_bed_days, available_bed_days, stay_days, discharges, deaths, transfers,
                        avg_available_beds, source_occupancy_pct)
                    VALUES (
                        p_run_id, l_clean(i).hospital_code, l_clean(i).area_code,
                        l_clean(i).stat_year, l_clean(i).stat_month,
                        l_clean(i).occupied_bed_days, l_clean(i).available_bed_days, l_clean(i).stay_days,
                        l_clean(i).discharges, l_clean(i).deaths, l_clean(i).transfers,
                        l_clean(i).avg_available_beds, l_clean(i).source_occ_pct);
                o_loaded := o_loaded + l_clean.COUNT;
            EXCEPTION
                WHEN e_bulk_errors THEN
                    o_loaded := o_loaded + l_clean.COUNT - SQL%BULK_EXCEPTIONS.COUNT;
                    FOR j IN 1 .. SQL%BULK_EXCEPTIONS.COUNT LOOP
                        v_idx := SQL%BULK_EXCEPTIONS(j).ERROR_INDEX;
                        l_rejects(l_rejects.COUNT + 1).source_row_number := l_clean(v_idx).source_row_number;
                        l_rejects(l_rejects.COUNT).raw_record := l_clean(v_idx).raw_record;
                        l_rejects(l_rejects.COUNT).reason :=
                            SUBSTR('Database rule violated: ' || SQLERRM(-SQL%BULK_EXCEPTIONS(j).ERROR_CODE), 1, 1000);
                    END LOOP;
            END;

            save_rejects(p_run_id, l_rejects);
            o_rejected := o_rejected + l_rejects.COUNT;
        END LOOP;
        CLOSE c_stage;
    EXCEPTION
        WHEN OTHERS THEN
            IF c_stage%ISOPEN THEN
                CLOSE c_stage;
            END IF;
            RAISE;
    END load_monthly_stats;

    ------------------------------------------------------------------
    -- Public procedures
    ------------------------------------------------------------------
    PROCEDURE run_full_load (
        p_user_id     IN  app_users.user_id%TYPE,
        p_load_run_id OUT data_load_runs.load_run_id%TYPE,
        p_source_url  IN  VARCHAR2 DEFAULT c_default_source_url
    ) IS
        v_existing NUMBER;
        v_source   NUMBER;
        v_loaded   NUMBER;
        v_rejected NUMBER;
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        SELECT COUNT(*) INTO v_existing FROM bed_monthly_stats;
        IF v_existing > 0 THEN
            RAISE_APPLICATION_ERROR(-20101,
                'REM-20 data is already loaded (' || v_existing || ' monthly rows). '
                || 'Run pkg_rem20_load.reset_rem20 first if you want to reload.');
        END IF;

        -- The run row is committed first so a failed run is still visible in the history.
        INSERT INTO data_load_runs (source_name, source_url)
        VALUES (c_source_name, p_source_url)
        RETURNING load_run_id INTO p_load_run_id;
        COMMIT;

        -- Step 1: raw copy. Line 1 of the file is the header, so data starts at line 2.
        INSERT INTO stg_rem20 (
            load_run_id, source_row_number,
            periodo, tipo_pertenencia, cod_sss, glosa_sss, codigo_establecimiento, establecimiento,
            cod_area_funcional, area_funcional, mes, dias_camas_ocupadas, dias_camas_disponibles,
            dias_estada, numero_egresos, egresos_fallecidos, traslados, indice_ocupacional,
            promedio_camas_disponible, promedio_dias_estada, letalidad, indice_rotacion)
        SELECT p_load_run_id, ROWNUM + 1,
               periodo, tipo_pertenencia, cod_sss, glosa_sss, codigo_establecimiento, establecimiento,
               cod_area_funcional, area_funcional, mes, dias_camas_ocupadas, dias_camas_disponibles,
               dias_estada, numero_egresos, egresos_fallecidos, traslados, indice_ocupacional,
               promedio_camas_disponible, promedio_dias_estada, letalidad, indice_rotacion
          FROM stg_rem20_ext;
        v_source := SQL%ROWCOUNT;

        IF v_source = 0 THEN
            RAISE_APPLICATION_ERROR(-20102,
                'The REM-20 source file returned no rows. Check that the CSV is in the REM20_DIR folder.');
        END IF;

        -- Step 2 and 3
        load_reference_tables(p_load_run_id);
        load_monthly_stats(p_load_run_id, v_loaded, v_rejected);

        -- Step 4
        UPDATE data_load_runs
           SET completed_at       = SYSTIMESTAMP,
               source_row_count   = v_source,
               loaded_row_count   = v_loaded,
               rejected_row_count = v_rejected,
               load_status        = 'COMPLETED'
         WHERE load_run_id = p_load_run_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'DATA_LOAD_RUNS', p_load_run_id, 'REM20_LOAD',
                'User ' || p_user_id || ' loaded REM-20: ' || v_source || ' source rows, '
                || v_loaded || ' loaded, ' || v_rejected || ' rejected.');
        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            IF p_load_run_id IS NOT NULL THEN
                UPDATE data_load_runs
                   SET completed_at = SYSTIMESTAMP,
                       load_status  = 'FAILED'
                 WHERE load_run_id = p_load_run_id;
                COMMIT;
            END IF;
            RAISE;
    END run_full_load;

    PROCEDURE reset_rem20 (
        p_user_id IN app_users.user_id%TYPE
    ) IS
        v_linked NUMBER;
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        SELECT COUNT(*) INTO v_linked FROM departments WHERE hospital_code IS NOT NULL;
        IF v_linked > 0 THEN
            RAISE_APPLICATION_ERROR(-20103,
                'Cannot reset REM-20 data: ' || v_linked
                || ' department(s) are linked to REM-20 hospitals. Unlink them first.');
        END IF;

        DELETE FROM occupancy_forecasts;
        DELETE FROM bed_monthly_stats;
        DELETE FROM hospital_name_aliases;
        DELETE FROM hospitals;
        DELETE FROM health_services;
        DELETE FROM functional_areas;
        DELETE FROM stg_rem20;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'BED_MONTHLY_STATS', 0, 'REM20_RESET',
                'User ' || p_user_id || ' removed all loaded REM-20 data.');
        COMMIT;
    END reset_rem20;

    PROCEDURE print_load_report (
        p_user_id     IN app_users.user_id%TYPE,
        p_load_run_id IN data_load_runs.load_run_id%TYPE DEFAULT NULL
    ) IS
        v_run data_load_runs%ROWTYPE;

        CURSOR c_reasons (p_run_id NUMBER) IS
            SELECT rejection_reason, COUNT(*) AS row_count
              FROM rejected_data_rows
             WHERE load_run_id = p_run_id
             GROUP BY rejection_reason
             ORDER BY row_count DESC;

        CURSOR c_flags (p_run_id NUMBER) IS
            SELECT quality_flag, COUNT(*) AS row_count
              FROM bed_monthly_stats
             WHERE load_run_id = p_run_id
             GROUP BY quality_flag
             ORDER BY row_count DESC;

        v_hospitals NUMBER;
        v_areas     NUMBER;
        v_services  NUMBER;
        v_aliases   NUMBER;
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        BEGIN
            IF p_load_run_id IS NULL THEN
                SELECT * INTO v_run
                  FROM data_load_runs
                 WHERE load_run_id = (SELECT MAX(load_run_id) FROM data_load_runs);
            ELSE
                SELECT * INTO v_run FROM data_load_runs WHERE load_run_id = p_load_run_id;
            END IF;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20104, 'Load run not found.');
        END;

        SELECT COUNT(*) INTO v_services FROM health_services;
        SELECT COUNT(*) INTO v_hospitals FROM hospitals;
        SELECT COUNT(*) INTO v_aliases FROM hospital_name_aliases;
        SELECT COUNT(*) INTO v_areas FROM functional_areas;

        DBMS_OUTPUT.PUT_LINE('================ REM-20 LOAD REPORT ================');
        DBMS_OUTPUT.PUT_LINE('Load run       : ' || v_run.load_run_id || ' (' || v_run.load_status || ')');
        DBMS_OUTPUT.PUT_LINE('Source         : ' || v_run.source_name);
        DBMS_OUTPUT.PUT_LINE('Started        : ' || TO_CHAR(v_run.started_at, 'YYYY-MM-DD HH24:MI:SS'));
        DBMS_OUTPUT.PUT_LINE('Completed      : ' || TO_CHAR(v_run.completed_at, 'YYYY-MM-DD HH24:MI:SS'));
        DBMS_OUTPUT.PUT_LINE('Rows in file   : ' || v_run.source_row_count);
        DBMS_OUTPUT.PUT_LINE('Rows loaded    : ' || v_run.loaded_row_count);
        DBMS_OUTPUT.PUT_LINE('Rows rejected  : ' || v_run.rejected_row_count);
        DBMS_OUTPUT.PUT_LINE('Check          : ' ||
            CASE WHEN v_run.source_row_count = v_run.loaded_row_count + v_run.rejected_row_count
                 THEN 'OK - every source row is either loaded or rejected'
                 ELSE 'MISMATCH - some rows are unaccounted for' END);
        DBMS_OUTPUT.PUT_LINE('');
        DBMS_OUTPUT.PUT_LINE('Reference data : ' || v_services || ' health services, ' || v_hospitals
                             || ' hospitals (' || v_aliases || ' name spellings), ' || v_areas || ' ward types');
        DBMS_OUTPUT.PUT_LINE('');
        DBMS_OUTPUT.PUT_LINE('Rejected rows by reason:');
        FOR r IN c_reasons(v_run.load_run_id) LOOP
            DBMS_OUTPUT.PUT_LINE('  ' || LPAD(r.row_count, 7) || '  ' || r.rejection_reason);
        END LOOP;
        DBMS_OUTPUT.PUT_LINE('');
        DBMS_OUTPUT.PUT_LINE('Loaded rows by quality flag:');
        FOR f IN c_flags(v_run.load_run_id) LOOP
            DBMS_OUTPUT.PUT_LINE('  ' || LPAD(f.row_count, 7) || '  ' || f.quality_flag);
        END LOOP;
        DBMS_OUTPUT.PUT_LINE('====================================================');
    END print_load_report;

END pkg_rem20_load;
/

SHOW ERRORS PACKAGE pkg_rem20_load
SHOW ERRORS PACKAGE BODY pkg_rem20_load
