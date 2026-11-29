-- Exports the HBOPAMS schema structure to docs/erd/hbopams_erd.csv (one row per column and key).
-- The first 11 columns follow the Lucidchart "Entity Relationship" import layout; NULLABLE and
-- CONSTRAINT_NAME are added for generate_erd.py (delete them if you import the file into Lucidchart).
--
-- Run as HBOPAMS from the project root (read-only, changes nothing):
--   sqlplus hbopams/your_password@localhost:1521/XEPDB1 @docs/erd/erd_export.sql
-- Then rebuild the diagrams:  python docs/erd/generate_erd.py
--
-- Left out on purpose: external tables (they only read CSV files and hold no data)
-- and BK_* backup tables.
SET PAGESIZE 0 LINESIZE 32767 FEEDBACK OFF HEADING OFF TRIMSPOOL ON TAB OFF TERMOUT OFF VERIFY OFF
SPOOL docs/erd/hbopams_erd.csv
SELECT 'dbms,TABLE_SCHEMA,TABLE_NAME,COLUMN_NAME,ORDINAL_POSITION,DATA_TYPE,CHARACTER_MAXIMUM_LENGTH,'
       || 'CONSTRAINT_TYPE,REFERENCED_TABLE_SCHEMA,REFERENCED_TABLE_NAME,REFERENCED_COLUMN_NAME,NULLABLE,CONSTRAINT_NAME'
  FROM dual;
WITH tabs AS (
    SELECT table_name FROM user_tables
     WHERE table_name NOT LIKE 'BK\_%' ESCAPE '\'
       AND table_name NOT IN (SELECT table_name FROM user_external_tables)
),
keys AS (
    -- primary keys (P), foreign keys (R) and unique keys (U), one row per key column
    SELECT cc.table_name, cc.column_name, c.constraint_type, c.constraint_name,
           rc.table_name AS ref_table, rcc.column_name AS ref_column
      FROM user_constraints c
      JOIN user_cons_columns cc ON cc.constraint_name = c.constraint_name
      LEFT JOIN user_constraints rc ON rc.constraint_name = c.r_constraint_name
      LEFT JOIN user_cons_columns rcc ON rcc.constraint_name = rc.constraint_name
                                     AND rcc.position = cc.position
     WHERE c.constraint_type IN ('P', 'R', 'U')
)
SELECT 'oracle,' || USER || ',' || col.table_name || ',' || col.column_name || ',' || col.column_id || ','
       || col.data_type || ','
       || CASE WHEN col.data_type IN ('VARCHAR2', 'CHAR') THEN TO_CHAR(col.char_length) END || ','
       || CASE k.constraint_type WHEN 'P' THEN 'PRIMARY KEY' WHEN 'R' THEN 'FOREIGN KEY' WHEN 'U' THEN 'UNIQUE' END || ','
       || CASE WHEN k.ref_table IS NOT NULL THEN USER END || ',' || k.ref_table || ',' || k.ref_column || ','
       || col.nullable || ',' || k.constraint_name
  FROM user_tab_columns col
  JOIN tabs t ON t.table_name = col.table_name
  LEFT JOIN keys k ON k.table_name = col.table_name AND k.column_name = col.column_name
 ORDER BY col.table_name, col.column_id,
          CASE k.constraint_type WHEN 'P' THEN 1 WHEN 'R' THEN 2 WHEN 'U' THEN 3 ELSE 4 END;
SPOOL OFF
EXIT
