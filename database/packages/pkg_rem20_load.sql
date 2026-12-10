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
--
-- Flow of sync_incremental (for a NEWER version of the same file; nothing is deleted):
--   1. Same as above: raw copy into STG_REM20 under a new load run.
--   2. Reference tables are MERGEd: new codes inserted, changed names updated,
--      first/last years widened. Our English ward names and age ranges are kept.
--   3. The same validate_row decides clean / rejected. Each clean row is MERGEd into
--      BED_MONTHLY_STATS on its natural key (hospital, area, year, month):
--        new key          -> inserted
--        values changed   -> old values copied to BED_MONTHLY_STATS_HISTORY, then updated
--        values the same  -> left alone (counted as unchanged)
--      Months that are no longer in the file are kept, never deleted.
--   4. DATA_LOAD_RUNS gets inserted/updated/unchanged/rejected counts (or FAILED + error).
--   If the caller passes a file hash that an earlier COMPLETED sync already had,
--   nothing is read: a SKIPPED run is recorded instead.

CREATE OR REPLACE PACKAGE pkg_rem20_load AS
    c_source_name CONSTANT VARCHAR2(200) :=
        'MINSAL/DEIS REM-20 hospital bed indicators (indicadores_rem20_20260725.csv)';
    -- Source name of incremental runs (the file name changes with every new release).
    c_sync_source_name CONSTANT VARCHAR2(200) :=
        'MINSAL/DEIS REM-20 hospital bed indicators (incremental sync)';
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
    e_sync_count_mismatch EXCEPTION;   -- internal safety check of sync_incremental
    PRAGMA EXCEPTION_INIT(e_sync_count_mismatch, -20105);

    PROCEDURE run_full_load (
        p_user_id     IN  app_users.user_id%TYPE,
        p_load_run_id OUT data_load_runs.load_run_id%TYPE,
        p_source_url  IN  VARCHAR2 DEFAULT c_default_source_url
    );

    -- Brings already-loaded REM-20 data up to date with the file now in REM20_DIR
    -- without deleting anything (see the flow at the top). Also works on an empty schema.
    -- p_source_hash / p_source_modified_at describe the file version (e.g. from the
    -- open-data portal); both are optional and only stored, except that a hash already
    -- seen in a COMPLETED sync makes the run SKIPPED.
    PROCEDURE sync_incremental (
        p_user_id            IN  app_users.user_id%TYPE,
        p_load_run_id        OUT data_load_runs.load_run_id%TYPE,
        p_source_url         IN  VARCHAR2  DEFAULT c_default_source_url,
        p_source_hash        IN  VARCHAR2  DEFAULT NULL,
        p_source_modified_at IN  TIMESTAMP DEFAULT NULL
    );

    -- Removes all loaded REM-20 data so the load can be run again.
    -- Load-run history, rejected rows and BED_MONTHLY_STATS_HISTORY are kept.
    PROCEDURE reset_rem20 (
        p_user_id IN app_users.user_id%TYPE
    );

    -- Prints what was loaded and rejected (DBMS_OUTPUT). NULL = latest REM-20 run.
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

    -- One number per clean row of a batch (used by the incremental sync).
    TYPE t_number_tab IS TABLE OF NUMBER INDEX BY PLS_INTEGER;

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

    -- Our English names, care levels and age ranges for the known ward codes.
    -- Used by both the full load and the incremental sync.
    PROCEDURE apply_area_names IS
    BEGIN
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
    END apply_area_names;

    ------------------------------------------------------------------
    -- Step 1: raw copy of the file into staging (full load and sync)
    ------------------------------------------------------------------
    -- Returns the number of source rows. Line 1 of the file is the header,
    -- so data starts at line 2.
    FUNCTION copy_to_staging (p_run_id IN NUMBER) RETURN NUMBER IS
        v_source NUMBER;
    BEGIN
        INSERT INTO stg_rem20 (
            load_run_id, source_row_number,
            periodo, tipo_pertenencia, cod_sss, glosa_sss, codigo_establecimiento, establecimiento,
            cod_area_funcional, area_funcional, mes, dias_camas_ocupadas, dias_camas_disponibles,
            dias_estada, numero_egresos, egresos_fallecidos, traslados, indice_ocupacional,
            promedio_camas_disponible, promedio_dias_estada, letalidad, indice_rotacion)
        SELECT p_run_id, ROWNUM + 1,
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
        RETURN v_source;
    END copy_to_staging;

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

        apply_area_names;
    END load_reference_tables;

    -- Incremental version of load_reference_tables: same source queries, but MERGE on
    -- each table's key, so nothing is duplicated and nothing is deleted.
    PROCEDURE merge_reference_tables (p_run_id IN NUMBER) IS
    BEGIN
        -- Health services (key SSS_CODE): new codes added, renamed services updated.
        MERGE INTO health_services h
        USING (SELECT sss_code, sss_name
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
                WHERE rn = 1) s
           ON (h.sss_code = s.sss_code)
         WHEN MATCHED THEN UPDATE SET h.sss_name = s.sss_name
                           WHERE h.sss_name <> s.sss_name
         WHEN NOT MATCHED THEN INSERT (sss_code, sss_name) VALUES (s.sss_code, s.sss_name);

        -- Hospitals (key HOSPITAL_CODE): latest name / service / ownership;
        -- first and last year are only ever widened, never narrowed.
        MERGE INTO hospitals h
        USING (SELECT hospital_code, sss_code, hospital_name, ownership_type, first_year, last_year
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
                WHERE rn = 1) s
           ON (h.hospital_code = s.hospital_code)
         WHEN MATCHED THEN UPDATE SET
                h.sss_code       = s.sss_code,
                h.hospital_name  = s.hospital_name,
                h.ownership_type = s.ownership_type,
                h.first_year     = LEAST(NVL(h.first_year, s.first_year), NVL(s.first_year, h.first_year)),
                h.last_year      = GREATEST(NVL(h.last_year, s.last_year), NVL(s.last_year, h.last_year))
              WHERE h.sss_code <> s.sss_code
                 OR h.hospital_name <> s.hospital_name
                 OR h.ownership_type <> s.ownership_type
                 OR s.first_year < h.first_year OR (h.first_year IS NULL AND s.first_year IS NOT NULL)
                 OR s.last_year > h.last_year OR (h.last_year IS NULL AND s.last_year IS NOT NULL)
         WHEN NOT MATCHED THEN
              INSERT (hospital_code, sss_code, hospital_name, ownership_type, first_year, last_year)
              VALUES (s.hospital_code, s.sss_code, s.hospital_name, s.ownership_type, s.first_year, s.last_year);

        -- Name spellings (key HOSPITAL_CODE + ALIAS_NAME): new spellings added,
        -- the years a spelling was seen only ever widened.
        MERGE INTO hospital_name_aliases a
        USING (SELECT TRIM(codigo_establecimiento) AS hospital_code,
                      TRIM(establecimiento) AS alias_name,
                      MIN(TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR)) AS first_seen_year,
                      MAX(TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR)) AS last_seen_year
                 FROM stg_rem20
                WHERE load_run_id = p_run_id
                  AND TRIM(codigo_establecimiento) IN (SELECT hospital_code FROM hospitals)
                  AND TRIM(establecimiento) IS NOT NULL
                  AND VALIDATE_CONVERSION(periodo AS NUMBER) = 1
                GROUP BY TRIM(codigo_establecimiento), TRIM(establecimiento)) s
           ON (a.hospital_code = s.hospital_code AND a.alias_name = s.alias_name)
         WHEN MATCHED THEN UPDATE SET
                a.first_seen_year = LEAST(a.first_seen_year, s.first_seen_year),
                a.last_seen_year  = GREATEST(a.last_seen_year, s.last_seen_year)
              WHERE s.first_seen_year < a.first_seen_year OR s.last_seen_year > a.last_seen_year
         WHEN NOT MATCHED THEN
              INSERT (hospital_code, alias_name, first_seen_year, last_seen_year)
              VALUES (s.hospital_code, s.alias_name, s.first_seen_year, s.last_seen_year);

        -- Functional areas (key AREA_CODE): new codes added; only the Spanish source name
        -- is updated. Our English name, care level and age range are never overwritten.
        MERGE INTO functional_areas f
        USING (SELECT area_code, area_name
                 FROM (SELECT TRIM(cod_area_funcional) AS area_code,
                              TRIM(area_funcional) AS area_name,
                              ROW_NUMBER() OVER (PARTITION BY TRIM(cod_area_funcional)
                                                 ORDER BY TO_NUMBER(periodo DEFAULT NULL ON CONVERSION ERROR) DESC NULLS LAST,
                                                          source_row_number DESC) AS rn
                         FROM stg_rem20
                        WHERE load_run_id = p_run_id
                          AND REGEXP_LIKE(TRIM(cod_area_funcional), '^[0-9]{1,5}$')
                          AND TRIM(area_funcional) IS NOT NULL)
                WHERE rn = 1) s
           ON (f.area_code = s.area_code)
         WHEN MATCHED THEN UPDATE SET f.area_name = s.area_name
                           WHERE f.area_name <> s.area_name
         WHEN NOT MATCHED THEN
              INSERT (area_code, area_name, area_name_en, care_level)
              VALUES (s.area_code, s.area_name, s.area_name, 'OTHER');

        -- A brand-new code that we know gets its English name, like in the full load.
        apply_area_names;
    END merge_reference_tables;

    ------------------------------------------------------------------
    -- Step 3: validate and move rows (BULK COLLECT + FORALL)
    ------------------------------------------------------------------
    PROCEDURE save_rejects (p_run_id IN NUMBER, p_rejects IN t_reject_tab) IS
    BEGIN
        FORALL i IN 1 .. p_rejects.COUNT
            INSERT INTO rejected_data_rows (load_run_id, source_row_number, raw_record, rejection_reason)
            VALUES (p_run_id, p_rejects(i).source_row_number, p_rejects(i).raw_record, p_rejects(i).reason);
    END save_rejects;

    -- Sorts one batch of staging rows into "clean" or "rejected" (validate_row decides).
    -- Used by both the full load and the incremental sync, so both clean the same way.
    PROCEDURE sort_batch (
        p_stage   IN  t_stage_tab,
        o_clean   OUT t_clean_tab,
        o_rejects OUT t_reject_tab
    ) IS
        v_clean  t_clean_rec;
        v_reason VARCHAR2(1000);
        v_idx    PLS_INTEGER;
    BEGIN
        o_clean.DELETE;
        o_rejects.DELETE;
        FOR i IN 1 .. p_stage.COUNT LOOP
            validate_row(p_stage(i), v_clean, v_reason);
            IF v_reason IS NULL THEN
                o_clean(o_clean.COUNT + 1) := v_clean;
            ELSE
                v_idx := o_rejects.COUNT + 1;
                o_rejects(v_idx).source_row_number := p_stage(i).source_row_number;
                o_rejects(v_idx).raw_record := SUBSTR(p_stage(i).raw_record, 1, 4000);
                o_rejects(v_idx).reason := v_reason;
            END IF;
        END LOOP;
    END sort_batch;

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
        v_idx     PLS_INTEGER;
    BEGIN
        o_loaded := 0;
        o_rejected := 0;

        OPEN c_stage(p_run_id);
        LOOP
            FETCH c_stage BULK COLLECT INTO l_stage LIMIT c_batch_size;
            EXIT WHEN l_stage.COUNT = 0;

            -- Sort each row of the batch into "clean" or "rejected".
            sort_batch(l_stage, l_clean, l_rejects);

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

    -- Incremental version of load_monthly_stats: the same cursor, validation and rejects,
    -- but each clean row is MERGEd on the natural key (hospital, area, year, month).
    --   inserted  = the key was new
    --   updated   = the key existed with different source values (old values -> history)
    --   unchanged = the key existed with exactly the same source values (row not touched)
    -- OCCUPANCY_PCT and QUALITY_FLAG are not compared: trigger TRG_BED_STATS_QUALITY
    -- recalculates them from the counts whenever a row is inserted or updated.
    --
    -- How the counts are made (per batch), without relying on SQL%BULK_ROWCOUNT of the MERGE:
    --   updated  = rows copied to history in (a) whose MERGE did not fail
    --   written  = rows carrying this run's LOAD_RUN_ID after the MERGE minus before it
    --              (the MERGE stamps p_run_id on every row it inserts or updates, and a key
    --              occurs at most once per run because validate_row rejects duplicates)
    --   inserted = written - updated
    --   unchanged = clean rows - failed rows - written
    -- If these numbers ever disagree, the whole sync stops with -20105 (and is rolled back).
    PROCEDURE merge_monthly_stats (
        p_run_id    IN  NUMBER,
        o_inserted  OUT NUMBER,
        o_updated   OUT NUMBER,
        o_unchanged OUT NUMBER,
        o_rejected  OUT NUMBER
    ) IS
        e_bulk_errors EXCEPTION;
        PRAGMA EXCEPTION_INIT(e_bulk_errors, -24381);

        l_stage   t_stage_tab;
        l_clean   t_clean_tab;
        l_rejects t_reject_tab;
        l_revised t_number_tab;   -- 1 = existing row differs: its old values were copied to history
        l_error   t_number_tab;   -- Oracle error code if a database rule stopped the row, else 0
        v_idx     PLS_INTEGER;
        v_before  NUMBER;         -- rows stamped with this run before the batch's MERGE
        v_after   NUMBER;         -- ... and after it
        v_written NUMBER;         -- inserted + updated in this batch
        v_failed  NUMBER;         -- clean rows a database rule stopped in this batch
        v_upd     NUMBER;         -- updated in this batch
    BEGIN
        o_inserted  := 0;
        o_updated   := 0;
        o_unchanged := 0;
        o_rejected  := 0;

        OPEN c_stage(p_run_id);
        LOOP
            FETCH c_stage BULK COLLECT INTO l_stage LIMIT c_batch_size;
            EXIT WHEN l_stage.COUNT = 0;

            -- Same cleaning as the full load.
            sort_batch(l_stage, l_clean, l_rejects);
            l_revised.DELETE;
            l_error.DELETE;

            -- (a) BEFORE anything changes: copy the current values of every existing row whose
            --     source values differ into the history table. Values are rounded the same way
            --     the table stores them, so an unchanged row never looks changed.
            FORALL i IN 1 .. l_clean.COUNT
                INSERT INTO bed_monthly_stats_history (
                    stat_id, hospital_code, area_code, stat_year, stat_month,
                    occupied_bed_days, available_bed_days, stay_days, discharges, deaths, transfers,
                    avg_available_beds, source_occupancy_pct, occupancy_pct, quality_flag,
                    previous_load_run_id, revised_by_load_run_id)
                SELECT b.stat_id, b.hospital_code, b.area_code, b.stat_year, b.stat_month,
                       b.occupied_bed_days, b.available_bed_days, b.stay_days, b.discharges, b.deaths, b.transfers,
                       b.avg_available_beds, b.source_occupancy_pct, b.occupancy_pct, b.quality_flag,
                       b.load_run_id, p_run_id
                  FROM bed_monthly_stats b
                 WHERE b.hospital_code = l_clean(i).hospital_code
                   AND b.area_code     = l_clean(i).area_code
                   AND b.stat_year     = l_clean(i).stat_year
                   AND b.stat_month    = l_clean(i).stat_month
                   AND (   b.occupied_bed_days  <> l_clean(i).occupied_bed_days
                        OR b.available_bed_days <> l_clean(i).available_bed_days
                        OR b.stay_days          <> l_clean(i).stay_days
                        OR b.discharges         <> l_clean(i).discharges
                        OR b.deaths             <> l_clean(i).deaths
                        OR b.transfers          <> l_clean(i).transfers
                        -- DECODE treats two NULLs as equal
                        OR DECODE(b.avg_available_beds,   ROUND(l_clean(i).avg_available_beds, 2), 0, 1) = 1
                        OR DECODE(b.source_occupancy_pct, ROUND(l_clean(i).source_occ_pct, 2),     0, 1) = 1);
            -- This FORALL has no SAVE EXCEPTIONS, so SQL%BULK_ROWCOUNT is reliable here
            -- (an error would stop the whole sync and roll it back).
            FOR i IN 1 .. l_clean.COUNT LOOP
                l_revised(i) := SQL%BULK_ROWCOUNT(i);
                l_error(i)   := 0;
            END LOOP;

            SELECT COUNT(*) INTO v_before FROM bed_monthly_stats WHERE load_run_id = p_run_id;

            -- (b) MERGE on the natural key: insert new keys, update only rows that differ
            --     (same test as in (a)). SAVE EXCEPTIONS: a row stopped by a database rule
            --     becomes a reject, like in the full load.
            BEGIN
                FORALL i IN 1 .. l_clean.COUNT SAVE EXCEPTIONS
                    MERGE INTO bed_monthly_stats b
                    USING (SELECT l_clean(i).hospital_code               AS hospital_code,
                                  l_clean(i).area_code                   AS area_code,
                                  l_clean(i).stat_year                   AS stat_year,
                                  l_clean(i).stat_month                  AS stat_month,
                                  l_clean(i).occupied_bed_days           AS occupied_bed_days,
                                  l_clean(i).available_bed_days          AS available_bed_days,
                                  l_clean(i).stay_days                   AS stay_days,
                                  l_clean(i).discharges                  AS discharges,
                                  l_clean(i).deaths                      AS deaths,
                                  l_clean(i).transfers                   AS transfers,
                                  ROUND(l_clean(i).avg_available_beds, 2) AS avg_available_beds,
                                  ROUND(l_clean(i).source_occ_pct, 2)     AS source_occupancy_pct
                             FROM dual) s
                       ON (    b.hospital_code = s.hospital_code
                           AND b.area_code     = s.area_code
                           AND b.stat_year     = s.stat_year
                           AND b.stat_month    = s.stat_month)
                     WHEN MATCHED THEN UPDATE SET
                            b.load_run_id          = p_run_id,
                            b.occupied_bed_days    = s.occupied_bed_days,
                            b.available_bed_days   = s.available_bed_days,
                            b.stay_days            = s.stay_days,
                            b.discharges           = s.discharges,
                            b.deaths               = s.deaths,
                            b.transfers            = s.transfers,
                            b.avg_available_beds   = s.avg_available_beds,
                            b.source_occupancy_pct = s.source_occupancy_pct
                          WHERE b.occupied_bed_days  <> s.occupied_bed_days
                             OR b.available_bed_days <> s.available_bed_days
                             OR b.stay_days          <> s.stay_days
                             OR b.discharges         <> s.discharges
                             OR b.deaths             <> s.deaths
                             OR b.transfers          <> s.transfers
                             OR DECODE(b.avg_available_beds,   s.avg_available_beds,   0, 1) = 1
                             OR DECODE(b.source_occupancy_pct, s.source_occupancy_pct, 0, 1) = 1
                     WHEN NOT MATCHED THEN INSERT (
                            load_run_id, hospital_code, area_code, stat_year, stat_month,
                            occupied_bed_days, available_bed_days, stay_days, discharges, deaths, transfers,
                            avg_available_beds, source_occupancy_pct)
                          VALUES (
                            p_run_id, s.hospital_code, s.area_code, s.stat_year, s.stat_month,
                            s.occupied_bed_days, s.available_bed_days, s.stay_days, s.discharges, s.deaths, s.transfers,
                            s.avg_available_beds, s.source_occupancy_pct);
            EXCEPTION
                WHEN e_bulk_errors THEN
                    -- Which rows failed (read straight away, before any other SQL runs).
                    -- A failed row was rolled back by Oracle on its own; the others stay.
                    FOR j IN 1 .. SQL%BULK_EXCEPTIONS.COUNT LOOP
                        l_error(SQL%BULK_EXCEPTIONS(j).ERROR_INDEX) := SQL%BULK_EXCEPTIONS(j).ERROR_CODE;
                    END LOOP;
            END;

            SELECT COUNT(*) INTO v_after FROM bed_monthly_stats WHERE load_run_id = p_run_id;

            -- (c) Rows a database rule stopped become rejects (and lose their history copy).
            v_failed := 0;
            v_upd    := 0;
            FOR i IN 1 .. l_clean.COUNT LOOP
                IF l_error(i) <> 0 THEN
                    v_failed := v_failed + 1;
                    IF l_revised(i) = 1 THEN
                        -- The row was not changed after all, so its history copy is removed.
                        DELETE FROM bed_monthly_stats_history
                         WHERE revised_by_load_run_id = p_run_id
                           AND hospital_code = l_clean(i).hospital_code
                           AND area_code     = l_clean(i).area_code
                           AND stat_year     = l_clean(i).stat_year
                           AND stat_month    = l_clean(i).stat_month;
                    END IF;
                    v_idx := l_rejects.COUNT + 1;
                    l_rejects(v_idx).source_row_number := l_clean(i).source_row_number;
                    l_rejects(v_idx).raw_record := l_clean(i).raw_record;
                    l_rejects(v_idx).reason :=
                        SUBSTR('Database rule violated: ' || SQLERRM(-l_error(i)), 1, 1000);
                ELSIF l_revised(i) = 1 THEN
                    v_upd := v_upd + 1;
                END IF;
            END LOOP;

            -- (d) Counts for this batch (see the comment above the procedure).
            v_written := v_after - v_before;
            IF v_upd > v_written OR v_written > l_clean.COUNT - v_failed THEN
                RAISE_APPLICATION_ERROR(-20105,
                    'Sync count check failed in a batch: ' || l_clean.COUNT || ' clean, '
                    || v_failed || ' failed, ' || v_upd || ' updated, ' || v_written || ' written.');
            END IF;
            o_updated   := o_updated   + v_upd;
            o_inserted  := o_inserted  + (v_written - v_upd);
            o_unchanged := o_unchanged + (l_clean.COUNT - v_failed - v_written);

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
    END merge_monthly_stats;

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

        -- Step 1: raw copy (raises -20102 if the file is empty or missing).
        v_source := copy_to_staging(p_load_run_id);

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

    PROCEDURE sync_incremental (
        p_user_id            IN  app_users.user_id%TYPE,
        p_load_run_id        OUT data_load_runs.load_run_id%TYPE,
        p_source_url         IN  VARCHAR2  DEFAULT c_default_source_url,
        p_source_hash        IN  VARCHAR2  DEFAULT NULL,
        p_source_modified_at IN  TIMESTAMP DEFAULT NULL
    ) IS
        v_hash      data_load_runs.source_hash%TYPE := TRIM(p_source_hash);
        v_seen      NUMBER;
        v_source    NUMBER;
        v_inserted  NUMBER;
        v_updated   NUMBER;
        v_unchanged NUMBER;
        v_rejected  NUMBER;
        v_error     VARCHAR2(4000);
    BEGIN
        pkg_security.assert_role(p_user_id, 'ADMINISTRATOR');

        -- Same file version already synchronised? Record a SKIPPED run and read nothing.
        IF v_hash IS NOT NULL THEN
            SELECT COUNT(*) INTO v_seen
              FROM data_load_runs
             WHERE source_name = c_sync_source_name
               AND source_hash = v_hash
               AND load_status = 'COMPLETED';

            IF v_seen > 0 THEN
                INSERT INTO data_load_runs (source_name, source_url, source_hash, source_modified_at,
                                            completed_at, load_status)
                VALUES (c_sync_source_name, p_source_url, v_hash, p_source_modified_at,
                        SYSTIMESTAMP, 'SKIPPED')
                RETURNING load_run_id INTO p_load_run_id;

                INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
                VALUES (p_user_id, 'DATA_LOAD_RUNS', p_load_run_id, 'REM20_SYNC_SKIPPED',
                        'User ' || p_user_id || ' ran the REM-20 sync: source unchanged (hash '
                        || SUBSTR(v_hash, 1, 64) || '), nothing loaded.');
                COMMIT;
                RETURN;
            END IF;
        END IF;

        -- The run row is committed first so a failed run is still visible in the history.
        INSERT INTO data_load_runs (source_name, source_url, source_hash, source_modified_at)
        VALUES (c_sync_source_name, p_source_url, v_hash, p_source_modified_at)
        RETURNING load_run_id INTO p_load_run_id;
        COMMIT;

        -- Step 1: raw copy, Step 2: reference tables, Step 3: monthly rows.
        v_source := copy_to_staging(p_load_run_id);
        merge_reference_tables(p_load_run_id);
        merge_monthly_stats(p_load_run_id, v_inserted, v_updated, v_unchanged, v_rejected);

        -- Step 4: "loaded" = every clean row (inserted + updated + unchanged), so the usual
        -- check "rows in file = loaded + rejected" still holds.
        UPDATE data_load_runs
           SET completed_at        = SYSTIMESTAMP,
               source_row_count    = v_source,
               loaded_row_count    = v_inserted + v_updated + v_unchanged,
               rejected_row_count  = v_rejected,
               inserted_row_count  = v_inserted,
               updated_row_count   = v_updated,
               unchanged_row_count = v_unchanged,
               load_status         = 'COMPLETED'
         WHERE load_run_id = p_load_run_id;

        INSERT INTO audit_log (app_user_id, entity_name, entity_id, action_name, details)
        VALUES (p_user_id, 'DATA_LOAD_RUNS', p_load_run_id, 'REM20_SYNC',
                'User ' || p_user_id || ' synchronised REM-20: ' || v_source || ' source rows, '
                || v_inserted || ' inserted, ' || v_updated || ' updated, '
                || v_unchanged || ' unchanged, ' || v_rejected || ' rejected.');
        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN
            v_error := SUBSTR(SQLERRM || ' | ' || DBMS_UTILITY.FORMAT_ERROR_BACKTRACE, 1, 4000);
            ROLLBACK;   -- nothing half-synchronised is kept
            IF p_load_run_id IS NOT NULL THEN
                UPDATE data_load_runs
                   SET completed_at  = SYSTIMESTAMP,
                       load_status   = 'FAILED',
                       error_message = v_error
                 WHERE load_run_id = p_load_run_id
                   AND load_status = 'RUNNING';
                COMMIT;
            END IF;
            RAISE;
    END sync_incremental;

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
                -- Latest REM-20 run (full load or sync), not a Kaggle run.
                SELECT * INTO v_run
                  FROM data_load_runs
                 WHERE load_run_id = (SELECT MAX(load_run_id) FROM data_load_runs
                                       WHERE source_name IN (c_source_name, c_sync_source_name));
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
        IF v_run.source_name = c_sync_source_name THEN
            DBMS_OUTPUT.PUT_LINE('  inserted     : ' || v_run.inserted_row_count);
            DBMS_OUTPUT.PUT_LINE('  updated      : ' || v_run.updated_row_count
                                 || ' (previous values kept in BED_MONTHLY_STATS_HISTORY)');
            DBMS_OUTPUT.PUT_LINE('  unchanged    : ' || v_run.unchanged_row_count);
            DBMS_OUTPUT.PUT_LINE('Source hash    : ' || NVL(v_run.source_hash, '(not given)'));
            DBMS_OUTPUT.PUT_LINE('Source modified: '
                                 || NVL(TO_CHAR(v_run.source_modified_at, 'YYYY-MM-DD HH24:MI:SS'), '(not given)'));
        END IF;
        IF v_run.error_message IS NOT NULL THEN
            DBMS_OUTPUT.PUT_LINE('Error          : ' || SUBSTR(v_run.error_message, 1, 1000));
        END IF;
        DBMS_OUTPUT.PUT_LINE('Check          : ' ||
            CASE WHEN v_run.load_status = 'FAILED'
                 THEN 'FAILED - the run was rolled back, nothing from it was kept'
                      || CASE WHEN v_run.error_message IS NOT NULL THEN ' (see Error above)' END
                 WHEN v_run.load_status = 'RUNNING'
                 THEN 'RUNNING - not finished yet (or the session was interrupted)'
                 WHEN v_run.load_status = 'SKIPPED'
                 THEN 'SKIPPED - same file version as an earlier sync, nothing was read'
                 WHEN v_run.source_row_count = v_run.loaded_row_count + v_run.rejected_row_count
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
        DBMS_OUTPUT.PUT_LINE(CASE WHEN v_run.source_name = c_sync_source_name
                                  THEN 'Rows inserted or updated by this sync, by quality flag:'
                                  ELSE 'Loaded rows by quality flag:' END);
        FOR f IN c_flags(v_run.load_run_id) LOOP
            DBMS_OUTPUT.PUT_LINE('  ' || LPAD(f.row_count, 7) || '  ' || f.quality_flag);
        END LOOP;
        DBMS_OUTPUT.PUT_LINE('====================================================');
    END print_load_report;

END pkg_rem20_load;
/

SHOW ERRORS PACKAGE pkg_rem20_load
SHOW ERRORS PACKAGE BODY pkg_rem20_load
