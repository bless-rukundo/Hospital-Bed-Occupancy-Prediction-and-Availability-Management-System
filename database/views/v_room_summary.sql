-- One row per room: how many beds it has, how many are free, occupied or being cleaned,
-- and its state for the room reminder:
--   FULL         no free bed left
--   ALMOST_FULL  free beds <= the room's low_beds_threshold (and at least one bed is in use)
--   OK           enough free beds
--   NO_BEDS      the room has no beds
-- "Free" means AVAILABLE: a bed being cleaned cannot take a patient yet.
CREATE OR REPLACE VIEW v_room_summary AS
SELECT room_id, room_number, room_type, department_id, department_name,
       total_beds, free_beds, occupied_beds, cleaning_beds, maintenance_beds, low_beds_threshold,
       CASE
           WHEN total_beds = 0 THEN 'NO_BEDS'
           WHEN free_beds = 0 THEN 'FULL'
           WHEN free_beds <= low_beds_threshold AND free_beds < total_beds THEN 'ALMOST_FULL'
           ELSE 'OK'
       END AS room_state
  FROM (SELECT r.room_id, r.room_number, r.room_type, d.department_id, d.department_name,
               r.low_beds_threshold,
               COUNT(b.bed_id) AS total_beds,
               SUM(CASE WHEN b.bed_status = 'AVAILABLE' THEN 1 ELSE 0 END) AS free_beds,
               SUM(CASE WHEN b.bed_status = 'OCCUPIED' THEN 1 ELSE 0 END) AS occupied_beds,
               SUM(CASE WHEN b.bed_status = 'CLEANING' THEN 1 ELSE 0 END) AS cleaning_beds,
               SUM(CASE WHEN b.bed_status = 'MAINTENANCE' THEN 1 ELSE 0 END) AS maintenance_beds
          FROM rooms r
          JOIN departments d ON d.department_id = r.department_id
          LEFT JOIN beds b ON b.room_id = r.room_id
         GROUP BY r.room_id, r.room_number, r.room_type, d.department_id, d.department_name, r.low_beds_threshold);
