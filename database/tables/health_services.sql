-- Chilean public health services (Servicios de Salud, "SSS") from REM-20.
-- Codes keep their leading zero ('01'), so they are stored as text.
-- Three services were renamed over time (e.g. 01 Arica -> Arica y Parinacota);
-- we store the name used in the most recent period.
CREATE TABLE health_services (
    sss_code VARCHAR2(3) NOT NULL,
    sss_name VARCHAR2(100 CHAR) NOT NULL
);
