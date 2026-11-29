-- Public hospitals (establecimientos) from REM-20, one row per establishment code.
-- The code is the real identity: the same code appears with several name spellings,
-- which are kept in HOSPITAL_NAME_ALIASES. HOSPITAL_NAME is the most recent spelling.
CREATE TABLE hospitals (
    hospital_code VARCHAR2(10) NOT NULL,
    sss_code VARCHAR2(3) NOT NULL,
    hospital_name VARCHAR2(200 CHAR) NOT NULL,
    ownership_type NUMBER(1) NOT NULL,
    first_year NUMBER(4),
    last_year NUMBER(4)
);
