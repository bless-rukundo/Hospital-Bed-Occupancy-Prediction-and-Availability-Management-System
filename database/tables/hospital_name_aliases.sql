-- Every trimmed name spelling seen in the source for a hospital code
-- (e.g. 'Hospital Dr Juan Noé Crevanni (Arica)' and 'Hospital Dr. Juan Noé Crevanni (Arica)').
-- Kept so the cleaning decision "identify hospitals by code, not by name" is traceable.
CREATE TABLE hospital_name_aliases (
    hospital_code VARCHAR2(10) NOT NULL,
    alias_name VARCHAR2(200 CHAR) NOT NULL,
    first_seen_year NUMBER(4) NOT NULL,
    last_seen_year NUMBER(4) NOT NULL
);
