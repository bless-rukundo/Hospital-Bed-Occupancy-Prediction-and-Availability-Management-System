-- PROOF 1: the tables exist, each has a primary key, and they hold data.
-- Read-only: changes nothing.
@@_setup.sql
COLUMN table_name  FORMAT A28
COLUMN primary_key FORMAT A30
COLUMN pk_columns  FORMAT A34

PROMPT
PROMPT ===== 1. Every table, its primary key and its number of rows =====
SELECT t.table_name,
       c.constraint_name AS primary_key,
       (SELECT LISTAGG(cc.column_name, ', ') WITHIN GROUP (ORDER BY cc.position)
          FROM user_cons_columns cc
         WHERE cc.constraint_name = c.constraint_name) AS pk_columns,
       TO_NUMBER(EXTRACTVALUE(XMLTYPE(DBMS_XMLGEN.GETXML(
           'SELECT COUNT(*) c FROM ' || t.table_name)), '/ROWSET/ROW/C')) AS row_count
  FROM user_tables t
  LEFT JOIN user_constraints c ON c.table_name = t.table_name AND c.constraint_type = 'P'
 WHERE t.table_name NOT LIKE 'BK\_%' ESCAPE '\'
   AND t.table_name NOT IN (SELECT table_name FROM user_external_tables)
 ORDER BY t.table_name;

PROMPT
PROMPT ===== 2. Tables WITHOUT a primary key (must be empty) =====
SELECT t.table_name
  FROM user_tables t
 WHERE t.table_name NOT LIKE 'BK\_%' ESCAPE '\'
   AND t.table_name NOT IN (SELECT table_name FROM user_external_tables)
   AND NOT EXISTS (SELECT 1 FROM user_constraints c
                    WHERE c.table_name = t.table_name AND c.constraint_type = 'P');
PROMPT (no rows above = every table has a primary key)

PROMPT
PROMPT ===== 3. Number of constraints of each kind =====
SELECT CASE constraint_type WHEN 'P' THEN 'PRIMARY KEY' WHEN 'R' THEN 'FOREIGN KEY'
                            WHEN 'U' THEN 'UNIQUE'      WHEN 'C' THEN 'CHECK / NOT NULL' END AS constraint_kind,
       COUNT(*) AS how_many
  FROM user_constraints
 WHERE table_name NOT LIKE 'BK\_%' ESCAPE '\'
   AND table_name NOT LIKE 'BIN$%'
 GROUP BY constraint_type
 ORDER BY 1;
