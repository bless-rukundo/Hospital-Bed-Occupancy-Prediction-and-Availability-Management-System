-- External table that reads the REM-20 CSV directly from the server's disk.
-- NOT part of install.sql, because it needs a directory object that only a DBA can create.
--
-- One-time setup, run as SYSTEM (change the path to where the CSV is on the DB server):
--   CREATE OR REPLACE DIRECTORY rem20_dir AS 'C:\hbopams_data';
--   GRANT READ, WRITE ON DIRECTORY rem20_dir TO hbopams;
-- WRITE is needed for the .log and .bad files Oracle writes while reading.
--
-- Then copy indicadores_rem20_20260725.csv into that folder and run this script as HBOPAMS.
--
-- Source format: UTF-8, ';' separated, '.' decimal, 1 header line, 20 columns.
-- All fields are read as text; conversion and validation happen in PL/SQL.
CREATE TABLE stg_rem20_ext (
    periodo VARCHAR2(30),
    tipo_pertenencia VARCHAR2(30),
    cod_sss VARCHAR2(30),
    glosa_sss VARCHAR2(200 CHAR),
    codigo_establecimiento VARCHAR2(30),
    establecimiento VARCHAR2(300 CHAR),
    cod_area_funcional VARCHAR2(30),
    area_funcional VARCHAR2(300 CHAR),
    mes VARCHAR2(30),
    dias_camas_ocupadas VARCHAR2(30),
    dias_camas_disponibles VARCHAR2(30),
    dias_estada VARCHAR2(30),
    numero_egresos VARCHAR2(30),
    egresos_fallecidos VARCHAR2(30),
    traslados VARCHAR2(30),
    indice_ocupacional VARCHAR2(30),
    promedio_camas_disponible VARCHAR2(30),
    promedio_dias_estada VARCHAR2(30),
    letalidad VARCHAR2(30),
    indice_rotacion VARCHAR2(30)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY rem20_dir
    ACCESS PARAMETERS (
        -- The file uses Unix line endings (LF only); NEWLINE on Windows means CRLF.
        RECORDS DELIMITED BY 0x'0A'
        CHARACTERSET AL32UTF8
        SKIP 1
        BADFILE rem20_dir:'stg_rem20_ext.bad'
        LOGFILE rem20_dir:'stg_rem20_ext.log'
        FIELDS TERMINATED BY ';'
        MISSING FIELD VALUES ARE NULL
        (
            periodo CHAR(30),
            tipo_pertenencia CHAR(30),
            cod_sss CHAR(30),
            glosa_sss CHAR(200),
            codigo_establecimiento CHAR(30),
            establecimiento CHAR(300),
            cod_area_funcional CHAR(30),
            area_funcional CHAR(300),
            mes CHAR(30),
            dias_camas_ocupadas CHAR(30),
            dias_camas_disponibles CHAR(30),
            dias_estada CHAR(30),
            numero_egresos CHAR(30),
            egresos_fallecidos CHAR(30),
            traslados CHAR(30),
            indice_ocupacional CHAR(30),
            promedio_camas_disponible CHAR(30),
            promedio_dias_estada CHAR(30),
            letalidad CHAR(30),
            indice_rotacion CHAR(30)
        )
    )
    LOCATION ('indicadores_rem20_20260725.csv')
)
REJECT LIMIT UNLIMITED;
