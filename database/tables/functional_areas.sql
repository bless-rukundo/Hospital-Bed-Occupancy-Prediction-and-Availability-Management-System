-- REM-20 functional areas (ward types), e.g. 405 = adult intensive care.
-- AREA_NAME keeps the original Spanish name from the source (traceability);
-- AREA_NAME_EN is our English translation used in reports, the app and the AI feature.
-- CARE_LEVEL groups the 29 areas for reporting.
-- MIN_AGE / MAX_AGE support the business rule "a patient must fit the ward's age range".
-- The age limits are our own assumption based on Chilean practice
-- (paediatric general wards < 15 years, child/adolescent psychiatry < 18, neonatal < 1).
CREATE TABLE functional_areas (
    area_code VARCHAR2(5) NOT NULL,
    area_name VARCHAR2(150 CHAR) NOT NULL,
    area_name_en VARCHAR2(150 CHAR) NOT NULL,
    care_level VARCHAR2(20) NOT NULL,
    min_age NUMBER(3) DEFAULT 0 NOT NULL,
    max_age NUMBER(3) DEFAULT 120 NOT NULL
);
