-- The alerts that are OPEN now (raised by the triggers trg_high_occupancy_alert,
-- trg_forecast_capacity_alert and trg_room_capacity_alert), with the department and room.
-- Used by the chatbot to answer "which alerts are open?"; no patient data.
CREATE OR REPLACE VIEW v_open_alerts AS
SELECT ca.alert_id,
       ca.created_at,
       d.department_name,
       r.room_number,
       ca.alert_type,
       ca.occupancy_pct,
       ca.alert_message
  FROM capacity_alerts ca
  JOIN departments d ON d.department_id = ca.department_id
  LEFT JOIN rooms r ON r.room_id = ca.room_id
 WHERE ca.alert_status = 'OPEN';
