-- Staff identities found in staff_schedule.csv, one row per schedule staff id.
-- The schedule file uses ids that do not match staff.csv, so each identity carries a match status:
--   CANDIDATE  exactly one staff record has the same name, role and service (suggested match)
--   PENDING    no unique match; waits for an administrator
--   APPROVED / REJECTED  decided by an administrator (who and when are recorded)
CREATE TABLE kaggle_schedule_identities (
    source_staff_id VARCHAR2(20) NOT NULL,
    staff_name VARCHAR2(100 CHAR) NOT NULL,
    staff_role VARCHAR2(30) NOT NULL,
    service VARCHAR2(30) NOT NULL,
    match_status VARCHAR2(10) NOT NULL,
    matched_staff_id VARCHAR2(20),
    reviewed_by_user_id NUMBER,
    reviewed_at TIMESTAMP,
    review_note VARCHAR2(500),
    load_run_id NUMBER NOT NULL
);
