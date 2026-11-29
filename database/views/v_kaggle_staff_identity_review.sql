-- Staff identity review list: each schedule identity, its suggested or approved match,
-- how many weeks it appears in the schedule, and who reviewed it.
CREATE OR REPLACE VIEW v_kaggle_staff_identity_review AS
SELECT i.source_staff_id,
       i.staff_name,
       i.staff_role,
       i.service,
       i.match_status,
       i.matched_staff_id,
       st.staff_name           AS matched_staff_name,
       (SELECT COUNT(*) FROM kaggle_staff_schedule s WHERE s.source_staff_id = i.source_staff_id) AS schedule_weeks,
       (SELECT SUM(present) FROM kaggle_staff_schedule s WHERE s.source_staff_id = i.source_staff_id) AS weeks_present,
       u.username              AS reviewed_by,
       i.reviewed_at,
       i.review_note
  FROM kaggle_schedule_identities i
  LEFT JOIN kaggle_staff st ON st.source_staff_id = i.matched_staff_id
  LEFT JOIN app_users u ON u.user_id = i.reviewed_by_user_id;
