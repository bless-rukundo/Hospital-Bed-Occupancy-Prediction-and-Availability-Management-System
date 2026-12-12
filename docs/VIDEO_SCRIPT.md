# HBOPAMS demo video script (whole video: 3-5 minutes)

**The whole video must last between 3:00 and 5:00, or it is red-flagged (10/40).** Target: 4:40.
Same 14 steps, in the same order, as the lecturer's demo video. Nothing is typed on camera:
every command is pasted. **SAY** = read it aloud.
The SQL blocks are the same as in `database/tests/demo_video.sql`.

A copy of this script with a **Copy** button on every command: `docs/VIDEO_SCRIPT.html`
(open it in the browser).

---

## Before you press record (not in the video)

- **VS CODE:** Terminal 1 (website API):

  ```
  cd app\api; npm run dev
  ```

- **VS CODE:** Terminal 2 (website):

  ```
  cd app\web; npm run dev
  ```

- **VS CODE:** Terminal 3 (for step 2). Run all of it, so the result is already on screen when you record:

  ```
  cd C:\Users\rukun\project2\PLSQL_2026_2027_1_F
  git fetch origin 20251SEN476_Dushimimana_Rukundo_Bless_FinalProject
  git checkout 20251SEN476_Dushimimana_Rukundo_Bless_FinalProject
  git pull
  cls
  git branch
  git log --date=short --format="%ad %s" -12
  ```

- **SQL DEVELOPER:** Connect as **HBOPAMS**. Open a new empty worksheet and call it **Video** (this is where you paste). Also open the file `database\security\pkg_security.sql` in a second tab (step 14). Make the font bigger: Tools > Preferences > Code Editor > Fonts, size 16.
- **BROWSER:** Open 4 tabs, in this order:
- **BROWSER:** Tab 1: your project on GitHub (step 1):

  ```
  https://github.com/eliekayitare/PLSQL_2026_2027_1_F/tree/20251SEN476_Dushimimana_Rukundo_Bless_FinalProject/Final_Project
  ```

- **BROWSER:** Tab 2: the ER diagram on GitHub (step 3):

  ```
  https://github.com/eliekayitare/PLSQL_2026_2027_1_F/blob/20251SEN476_Dushimimana_Rukundo_Bless_FinalProject/Final_Project/docs/erd/ERD.md
  ```

- **BROWSER:** Tab 3: http://localhost:5173, sign in **data.admin / Admin@2026**, open **Findings dashboard**.

  ```
  http://localhost:5173
  ```

- **BROWSER:** Tab 4: http://localhost:5173, sign in **grace.recep / Recep@2026**, open **Beds & patients**.

  ```
  http://localhost:5173
  ```

- **ALL:** Close Teams, WhatsApp and other pop-ups. Practise once with a stopwatch. Record with OBS or **Win+Alt+R** (Xbox Game Bar).

---

## 1. The problem · 0:00 – 0:20

- **BROWSER:** Start recording on **tab 1** (GitHub, your Final_Project folder, README visible).

**SAY:** "HBOPAMS manages hospital beds and predicts how full wards will be, so patients are not turned away. Four users: receptionist, nurse, doctor and administrator. Real data: Chile's REM-20 bed statistics, 169,555 rows from 208 hospitals, 2014 to 2026. Ten business rules and five questions, like which wards were the fullest last year."

## 2. Branch and Git history · 0:20 – 0:35

- **VS CODE:** **Alt+Tab** to VS Code. The terminal already shows the result of these two commands (you ran them before recording, nothing to type):

  ```powershell
  git branch
  git log --date=short --format="%ad %s" -12
  ```


**SAY:** "I am on my own branch. Many small commits since November show my progress: tables, data loading, triggers, website, chatbot, login and prediction."

## 3. Database design (ERD on GitHub) · 0:35 – 1:00

- **BROWSER:** **Alt+Tab** to the browser, click **tab 2** (ERD page). Click the big diagram at the top so it opens full size. While you speak, move the mouse over the four coloured areas **from left to right**: blue 1, green 2, orange 3, purple 4.

**SAY:** "My design has 32 tables in four areas. One, the live hospital: a department has rooms, a room contains beds, and a patient gets an admission to one bed. Two, the real REM-20 data: raw rows are cleaned by PL/SQL into monthly stats, bad rows are rejected, and the forecasts are built from them. Three, the Kaggle data, loaded the same way. Four, users, roles and the audit log of every action."

## 4. Prove the tables exist · 1:00 – 1:15

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below. Scroll down to the **RESULT** lines at the bottom.

  ```sql
  SET SERVEROUTPUT ON SIZE UNLIMITED
  DECLARE
      v_tables NUMBER := 0; v_pk NUMBER := 0; v_fk NUMBER := 0; v_uq NUMBER := 0; v_chk NUMBER := 0;
      v_no_pk  NUMBER := 0; v_all_chk NUMBER;
  BEGIN
      DBMS_OUTPUT.PUT_LINE('STEP 4 - every table of the HBOPAMS schema and its keys');
      DBMS_OUTPUT.PUT_LINE(RPAD('TABLE', 30) || LPAD('PK', 4) || LPAD('FK', 4) || LPAD('UNIQUE', 8) || LPAD('CHECK', 7));
      DBMS_OUTPUT.PUT_LINE(RPAD('-', 53, '-'));
      FOR t IN (SELECT t.table_name,
                       COUNT(CASE WHEN c.constraint_type = 'P' THEN 1 END) AS pk,
                       COUNT(CASE WHEN c.constraint_type = 'R' THEN 1 END) AS fk,
                       COUNT(CASE WHEN c.constraint_type = 'U' THEN 1 END) AS uq,
                       COUNT(CASE WHEN c.constraint_type = 'C' AND c.constraint_name NOT LIKE 'SYS%' THEN 1 END) AS chk
                  FROM user_tables t LEFT JOIN user_constraints c ON c.table_name = t.table_name
                 WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'
                 GROUP BY t.table_name ORDER BY t.table_name)
      LOOP
          DBMS_OUTPUT.PUT_LINE(RPAD(t.table_name, 30) || LPAD(t.pk, 4) || LPAD(t.fk, 4) || LPAD(t.uq, 8) || LPAD(t.chk, 7));
          v_tables := v_tables + 1; v_pk := v_pk + t.pk; v_fk := v_fk + t.fk; v_uq := v_uq + t.uq; v_chk := v_chk + t.chk;
          IF t.pk = 0 THEN v_no_pk := v_no_pk + 1; END IF;
      END LOOP;
      DBMS_OUTPUT.PUT_LINE(RPAD('-', 53, '-'));
      SELECT COUNT(*) INTO v_all_chk FROM user_constraints c JOIN user_tables t ON t.table_name = c.table_name
       WHERE c.constraint_type = 'C' AND t.table_name NOT LIKE '%\_EXT' ESCAPE '\';
      DBMS_OUTPUT.PUT_LINE('RESULT: ' || v_tables || ' tables, ' || v_pk || ' primary keys, ' || v_fk || ' foreign keys, '
                           || v_uq || ' unique keys.');
      DBMS_OUTPUT.PUT_LINE('RESULT: ' || v_all_chk || ' check constraints = ' || v_chk || ' business rules + '
                           || (v_all_chk - v_chk) || ' NOT NULL columns.');
      DBMS_OUTPUT.PUT_LINE('RESULT: tables without a primary key = ' || v_no_pk
                           || CASE WHEN v_no_pk = 0 THEN ' (every table has one).' END);
  END;
  /
  ```


**SAY:** "Every table with its keys. In total 32 tables, 32 primary keys, 48 foreign keys, 12 unique keys and 246 check constraints, and zero tables without a primary key."

## 5. Load the real data and the load report · 1:15 – 1:40

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON SIZE UNLIMITED
  DECLARE
      v_rows NUMBER; v_kept NUMBER; v_run NUMBER;
  BEGIN
      DBMS_OUTPUT.PUT_LINE('STEP 5 - the real REM-20 file is read by Oracle and cleaned by PL/SQL');
      SELECT COUNT(*) INTO v_rows FROM stg_rem20_ext;
      SELECT COUNT(*) INTO v_kept FROM bed_monthly_stats;
      DBMS_OUTPUT.PUT_LINE('Rows in the CSV file (read through the external table STG_REM20_EXT): ' || TO_CHAR(v_rows, 'FM999,999'));
      DBMS_OUTPUT.PUT_LINE('Clean monthly rows kept in BED_MONTHLY_STATS                       : ' || TO_CHAR(v_kept, 'FM999,999'));
      DBMS_OUTPUT.PUT_LINE('');
      pkg_rem20_load.print_load_report(1);
      DBMS_OUTPUT.PUT_LINE('');
      SELECT MAX(load_run_id) INTO v_run FROM data_load_runs WHERE load_status = 'COMPLETED';
      DBMS_OUTPUT.PUT_LINE('Three rows the load REJECTED (kept in REJECTED_DATA_ROWS with the reason):');
      FOR r IN (SELECT rejection_reason, DBMS_LOB.SUBSTR(raw_record, 80, 1) AS raw_row
                  FROM rejected_data_rows
                 WHERE load_run_id = v_run AND rejection_reason NOT LIKE 'Ward not%'
                 FETCH FIRST 3 ROWS ONLY)
      LOOP
          DBMS_OUTPUT.PUT_LINE('- Reason: ' || r.rejection_reason);
          DBMS_OUTPUT.PUT_LINE('  Row   : ' || r.raw_row);
      END LOOP;
  END;
  /
  ```


**SAY:** "The CSV is read raw through an external table: 169,555 rows. My package pkg_rem20_load cleans it with BULK COLLECT and FORALL: 166,353 loaded, 3,202 rejected. Rejected rows are kept with their reason and the original line, like here."

## 6. Break a business rule · 1:40 – 2:00

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON SIZE UNLIMITED
  DECLARE
      v_hn VARCHAR2(30) := 'VID-' || TO_CHAR(SYSTIMESTAMP, 'DDHH24MISS');   -- a new number every run
      p NUMBER; a NUMBER;
      PROCEDURE show (p_what VARCHAR2, p_result VARCHAR2) IS
      BEGIN
          DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 36) || ' -> ' || REGEXP_SUBSTR(p_result, '^[^' || CHR(10) || ']+'));
      END;
  BEGIN
      DBMS_OUTPUT.PUT_LINE('STEP 6 - wrong data is refused by the PL/SQL rules (everything is undone at the end)');
      BEGIN pkg_bed_management.register_patient(9, v_hn, 'Jean', 'Demo', DATE '2030-01-01', 'MALE', NULL, p);
      EXCEPTION WHEN OTHERS THEN show('1. Birth date in the future', 'BLOCKED  ' || SQLERRM); END;
  
      pkg_bed_management.register_patient(9, v_hn, 'Jean', 'Demo', DATE '1990-05-10', 'MALE', NULL, p);
      show('2. Correct registration', 'ACCEPTED patient ' || p || ', hospital number ' || v_hn);
  
      BEGIN pkg_bed_management.register_patient(9, v_hn, 'Paul', 'Other', DATE '1988-02-01', 'MALE', NULL, p);
      EXCEPTION WHEN OTHERS THEN show('3. Same hospital number again', 'BLOCKED  ' || SQLERRM); END;
  
      pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      show('4. Correct admission by the nurse', 'ACCEPTED admission ' || a);
  
      BEGIN pkg_bed_management.admit_patient(2, p, 2, 2, NULL, a);
      EXCEPTION WHEN OTHERS THEN show('5. A second bed for the same patient', 'BLOCKED  ' || SQLERRM); END;
  
      BEGIN pkg_bed_management.set_alert_threshold(1, 1, 150);
      EXCEPTION WHEN OTHERS THEN show('6. Alert threshold of 150%', 'BLOCKED  ' || SQLERRM); END;
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('ROLLBACK: the test patient and admission are removed again.');
  EXCEPTION WHEN OTHERS THEN
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('Stopped: ' || SQLERRM || ' - everything was undone.');
  END;
  /
  ```


**SAY:** "Each broken rule stops with my own message: a birth date in the future, the same hospital number twice, a second bed for one patient, a threshold of 150%. The correct registration and admission work. These rules are in pkg_bed_management."

## 7. Roles and inactive accounts · 2:00 – 2:15

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON SIZE UNLIMITED
  DECLARE
      v_hn VARCHAR2(30) := 'VID-' || TO_CHAR(SYSTIMESTAMP, 'DDHH24MISS');
      p NUMBER; a NUMBER;
      PROCEDURE show (p_what VARCHAR2, p_result VARCHAR2) IS
      BEGIN
          DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 40) || ' -> ' || REGEXP_SUBSTR(p_result, '^[^' || CHR(10) || ']+'));
      END;
  BEGIN
      DBMS_OUTPUT.PUT_LINE('STEP 7 - pkg_security checks the role and the account on every action');
      pkg_bed_management.register_patient(9, v_hn, 'Marie', 'Demo', DATE '1985-03-02', 'FEMALE', NULL, p);
      show('1. Receptionist registers a patient', 'ACCEPTED patient ' || p);
  
      BEGIN pkg_bed_management.admit_patient(9, p, 1, 11, NULL, a);
      EXCEPTION WHEN OTHERS THEN show('2. Receptionist tries to admit', 'BLOCKED  ' || SQLERRM); END;
  
      BEGIN pkg_bed_management.set_alert_threshold(2, 1, 70);
      EXCEPTION WHEN OTHERS THEN show('3. Nurse tries to change a threshold', 'BLOCKED  ' || SQLERRM); END;
  
      pkg_security.set_user_active(1, 2, 'N');
      show('4. Administrator deactivates the nurse', 'ACCEPTED account aline.nurse is inactive');
      BEGIN pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      EXCEPTION WHEN OTHERS THEN show('5. Inactive nurse tries to admit', 'BLOCKED  ' || SQLERRM); END;
  
      pkg_security.set_user_active(1, 2, 'Y');
      pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      show('6. Nurse reactivated, admits again', 'ACCEPTED admission ' || a);
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('ROLLBACK: the nurse is active and the test patient is removed again.');
  EXCEPTION WHEN OTHERS THEN
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('Stopped: ' || SQLERRM || ' - everything was undone.');
  END;
  /
  ```


**SAY:** "Every procedure checks the role first, even from SQL Developer. The receptionist cannot admit, the nurse cannot change a threshold, and a deactivated nurse cannot do anything. At the end the nurse is active again and everything is rolled back."

## 8. The triggers · 2:15 – 2:40

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  -- Each part shows the data BEFORE, does one normal action, and shows what the trigger added.
  SET SERVEROUTPUT ON SIZE UNLIMITED
  DECLARE
      v_hn     VARCHAR2(30) := 'VID-' || TO_CHAR(SYSTIMESTAMP, 'DDHH24MISS');
      p NUMBER; p2 NUMBER; a NUMBER; v_bed NUMBER; v_room NUMBER; v_room_no VARCHAR2(20);
      v_before NUMBER; v_after NUMBER; v_alert NUMBER; v_free NUMBER; v_occ NUMBER; v_total NUMBER;
      v_text   VARCHAR2(600);
      PROCEDURE say (p_text VARCHAR2) IS BEGIN DBMS_OUTPUT.PUT_LINE(p_text); END;
      PROCEDURE head (p_text VARCHAR2) IS BEGIN DBMS_OUTPUT.PUT_LINE(CHR(10) || p_text); END;
      FUNCTION first_line (p_text VARCHAR2) RETURN VARCHAR2 IS
      BEGIN RETURN REGEXP_SUBSTR(p_text, '^[^' || CHR(10) || ']+'); END;
  BEGIN
      say('STEP 8 - the 6 triggers work by themselves (everything is undone at the end)');
      pkg_bed_management.register_patient(9, v_hn || 'A', 'Eric',  'Demo', DATE '1986-07-21', 'MALE',   NULL, p);
      pkg_bed_management.register_patient(9, v_hn || 'B', 'Aline', 'Demo', DATE '1984-01-15', 'FEMALE', NULL, p2);
  
      -- 1. trg_bed_status_history (AFTER UPDATE OF bed_status ON beds, FOR EACH ROW)
      head('TRIGGER 1  trg_bed_status_history - writes the history of every bed status change');
      SELECT COUNT(*) INTO v_before FROM bed_status_history;
      pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      SELECT COUNT(*) INTO v_after FROM bed_status_history;
      SELECT 'bed ' || b.bed_code || ': ' || h.old_status || ' -> ' || h.new_status
             || ', changed by ' || s.first_name || ' ' || s.last_name || ' (staff ' || h.changed_by_staff_id || ')'
        INTO v_text
        FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
        LEFT JOIN staff s ON s.staff_id = h.changed_by_staff_id
       ORDER BY h.bed_status_history_id DESC FETCH FIRST 1 ROW ONLY;
      say('  Action : the nurse admits a patient (the procedure only updates the bed)');
      say('  Result : history rows ' || v_before || ' -> ' || v_after || '. Trigger wrote: ' || v_text);
  
      -- 2. trg_validate_admission_bed (BEFORE INSERT OR UPDATE ON admissions, FOR EACH ROW)
      head('TRIGGER 2  trg_validate_admission_bed - blocks an unsafe bed, even in a hand-written INSERT');
      BEGIN
          SELECT MIN(bed_id) INTO v_bed FROM beds WHERE bed_status = 'OCCUPIED';
          INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
          VALUES (p2, 1, v_bed, 2, 'ADMITTED');
          say('  Bed already occupied      -> NOT blocked (unexpected)');
      EXCEPTION WHEN OTHERS THEN say('  Bed already occupied      -> BLOCKED ' || first_line(SQLERRM)); END;
      BEGIN
          SELECT MIN(b.bed_id) INTO v_bed FROM beds b JOIN rooms r ON r.room_id = b.room_id
           WHERE r.department_id = 21 AND b.bed_status = 'AVAILABLE';
          INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
          VALUES (p2, 1, v_bed, 2, 'ADMITTED');
          say('  ICU bed, General Medicine -> NOT blocked (unexpected)');
      EXCEPTION WHEN OTHERS THEN say('  ICU bed, General Medicine -> BLOCKED ' || first_line(SQLERRM)); END;
      BEGIN
          pkg_bed_management.admit_patient(2, p2, 3, 2, NULL, a);
          say('  Adult into Paediatrics    -> NOT blocked (unexpected)');
      EXCEPTION WHEN OTHERS THEN say('  Adult into Paediatrics    -> BLOCKED ' || first_line(SQLERRM)); END;
  
      -- 3. trg_high_occupancy_alert (AFTER UPDATE OF bed_status ON beds, statement level)
      head('TRIGGER 3  trg_high_occupancy_alert - opens an alert when a department reaches its threshold');
      UPDATE capacity_alerts SET alert_status = 'RESOLVED', resolved_at = SYSTIMESTAMP
       WHERE department_id = 2 AND alert_type = 'HIGH_OCCUPANCY' AND alert_status = 'OPEN';
      SELECT occupied_beds, total_beds INTO v_occ, v_total FROM v_bed_summary WHERE department_id = 2;
      -- threshold just above today's occupancy, so ONE more admission crosses it
      pkg_bed_management.set_alert_threshold(1, 2, GREATEST(1, FLOOR((v_occ + 1) * 100 / v_total)));
      SELECT NVL(MAX(alert_id), 0) INTO v_alert FROM capacity_alerts;
      say('  Before : Surgery ' || v_occ || ' of ' || v_total || ' beds occupied, threshold set to '
          || GREATEST(1, FLOOR((v_occ + 1) * 100 / v_total)) || '%, open alerts = 0');
      pkg_bed_management.admit_patient(2, p2, 2, 2, NULL, a);
      say('  Action : the nurse admits one patient to Surgery');
      FOR r IN (SELECT alert_message FROM capacity_alerts
                 WHERE alert_id > v_alert AND alert_type = 'HIGH_OCCUPANCY') LOOP
          say('  Result : trigger opened the alert: ' || r.alert_message);
      END LOOP;
  
      -- 4. trg_bed_stats_quality (BEFORE INSERT OR UPDATE ON bed_monthly_stats, FOR EACH ROW)
      head('TRIGGER 4  trg_bed_stats_quality - recalculates occupancy % and the quality flag of a REM-20 month');
      SELECT occupied_bed_days || ' of ' || available_bed_days || ' bed-days = ' || occupancy_pct || '%, flag ' || quality_flag
        INTO v_text FROM bed_monthly_stats WHERE stat_id = 1;
      say('  Before : ' || v_text);
      UPDATE bed_monthly_stats SET occupied_bed_days = ROUND(available_bed_days * 1.2) WHERE stat_id = 1;
      say('  Action : UPDATE only occupied_bed_days (to 120% of the available bed-days)');
      SELECT occupied_bed_days || ' of ' || available_bed_days || ' bed-days = ' || occupancy_pct || '%, flag ' || quality_flag
        INTO v_text FROM bed_monthly_stats WHERE stat_id = 1;
      say('  Result : ' || v_text || '  (the trigger filled occupancy % and the flag)');
  
      -- 5. trg_forecast_capacity_alert (AFTER INSERT ON occupancy_forecasts, FOR EACH ROW)
      head('TRIGGER 5  trg_forecast_capacity_alert - a high FUTURE forecast opens a planning alert');
      UPDATE capacity_alerts SET alert_status = 'RESOLVED', resolved_at = SYSTIMESTAMP
       WHERE department_id = 3 AND alert_type = 'FORECAST_CAPACITY' AND alert_status = 'OPEN';
      SELECT NVL(MAX(alert_id), 0) INTO v_alert FROM capacity_alerts;
      INSERT INTO occupancy_forecasts (hospital_code, area_code, target_year, target_month,
                                       forecast_method, predicted_occupancy_pct, created_by_user_id)
      SELECT hospital_code, area_code, 2099, 1, 'SEASONAL_TREND', 95, 1 FROM departments WHERE department_id = 3;
      say('  Action : INSERT a forecast of 95% for Paediatrics, January 2099 (threshold 85%)');
      FOR r IN (SELECT alert_message FROM capacity_alerts
                 WHERE alert_id > v_alert AND alert_type = 'FORECAST_CAPACITY') LOOP
          say('  Result : trigger opened the alert: ' || r.alert_message);
      END LOOP;
  
      -- 6. trg_room_capacity_alert (AFTER INSERT/UPDATE/DELETE ON beds, statement level)
      head('TRIGGER 6  trg_room_capacity_alert - reminds staff when a room is almost full');
      SELECT room_id, room_number, free_beds INTO v_room, v_room_no, v_free
        FROM v_room_summary
       WHERE free_beds BETWEEN 2 AND 10
       ORDER BY CASE WHEN room_number = 'GM-01' THEN 0 ELSE 1 END, room_number
       FETCH FIRST 1 ROW ONLY;
      UPDATE capacity_alerts SET alert_status = 'RESOLVED', resolved_at = SYSTIMESTAMP
       WHERE room_id = v_room AND alert_status = 'OPEN';
      pkg_bed_management.set_room_threshold(1, v_room, v_free - 1);
      SELECT NVL(MAX(alert_id), 0) INTO v_alert FROM capacity_alerts;
      say('  Before : room ' || v_room_no || ' has ' || v_free || ' free beds, reminder at ' || (v_free - 1) || ' free beds');
      UPDATE beds SET bed_status = 'MAINTENANCE'
       WHERE bed_id = (SELECT MIN(bed_id) FROM beds WHERE room_id = v_room AND bed_status = 'AVAILABLE');
      say('  Action : a plain UPDATE puts one bed of ' || v_room_no || ' in MAINTENANCE (no procedure called)');
      FOR r IN (SELECT alert_message FROM capacity_alerts WHERE alert_id > v_alert AND room_id = v_room) LOOP
          say('  Result : trigger opened the reminder: ' || r.alert_message);
      END LOOP;
  
      ROLLBACK;
      say(CHR(10) || 'ROLLBACK: all test rows, alerts and changes above are undone.');
  EXCEPTION WHEN OTHERS THEN
      ROLLBACK;
      DBMS_OUTPUT.PUT_LINE('Stopped: ' || SQLERRM || ' - everything was undone.');
  END;
  /
  ```


**SAY:** "Six triggers, each shown before and after a normal action. One, a bed change is recorded with the staff member. Two, unsafe admissions are blocked: an occupied bed, a bed of another department, an adult in Paediatrics. Three, a department over its threshold gets an alert. Four, a REM-20 month is recalculated and flagged. Five, a high forecast raises an alert. Six, an almost full room raises a reminder."

## 9. The history · 2:40 – 2:50

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON SIZE UNLIMITED
  BEGIN
      DBMS_OUTPUT.PUT_LINE('STEP 9 - the history kept by the system');
      DBMS_OUTPUT.PUT_LINE(CHR(10) || 'AUDIT_LOG - the last 8 actions (who, what, when):');
      FOR r IN (SELECT TO_CHAR(a.action_at, 'DD-MON HH24:MI') AS action_at, NVL(u.username, '-') AS username,
                       a.action_name, a.entity_name, SUBSTR(a.details, 1, 60) AS details
                  FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
                 ORDER BY a.audit_id DESC FETCH FIRST 8 ROWS ONLY)
      LOOP
          DBMS_OUTPUT.PUT_LINE('  ' || r.action_at || '  ' || RPAD(r.username, 13) || RPAD(r.action_name, 20)
                               || RPAD(r.entity_name, 12) || r.details);
      END LOOP;
      DBMS_OUTPUT.PUT_LINE(CHR(10) || 'BED_STATUS_HISTORY - the last 5 bed changes (written by trg_bed_status_history):');
      FOR r IN (SELECT TO_CHAR(h.changed_at, 'DD-MON HH24:MI') AS changed_at, b.bed_code,
                       NVL(h.old_status, '-') AS old_status, h.new_status,
                       NVL(s.first_name || ' ' || s.last_name, '-') AS staff_name
                  FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
                  LEFT JOIN staff s ON s.staff_id = h.changed_by_staff_id
                 ORDER BY h.bed_status_history_id DESC FETCH FIRST 5 ROWS ONLY)
      LOOP
          DBMS_OUTPUT.PUT_LINE('  ' || r.changed_at || '  bed ' || RPAD(r.bed_code, 10) || RPAD(r.old_status, 12)
                               || '-> ' || RPAD(r.new_status, 12) || 'by ' || r.staff_name);
      END LOOP;
  END;
  /
  ```


**SAY:** "The audit log records who did what and when, and the bed history written by the trigger shows every bed change with the staff member."

## 10. Answers, charts and 3 findings · 2:50 – 3:10

- **BROWSER:** Click **tab 3** (admin, **Findings dashboard**). Show the 3 findings at the top, then scroll once slowly through the charts.

**SAY:** "Each chart answers one question from a view. Three findings: some wards are over full; adult wards are getting fuller every year; and the simpler forecast is more accurate."

## 11. The prediction · 3:10 – 3:30

- **SQL DEVELOPER:** **Alt+Tab** to SQL Developer. In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON
  EXEC pkg_occupancy_forecast.print_method_comparison(1, 2025);
  EXEC pkg_occupancy_forecast.forecast_next_month(1);
  SELECT department_name, alert_message FROM v_open_alerts WHERE alert_type = 'FORECAST_CAPACITY';
  ```


**SAY:** "Two methods, tested on the same 12,685 months of 2025: the 3-month average is wrong by 7.55 points, the seasonal method by 10.34, so the system uses the 3-month average. The forecast is used: the trigger opens alerts for General Medicine and Surgery."

## 12. Ask the system (AI) · 3:30 – 3:55

- **BROWSER:** **Alt+Tab** to the browser, **tab 3**, menu **Ask the system**. Paste the first question, press Enter, and speak while it answers:

  ```
  How many beds are available right now?
  ```

- **BROWSER:** Then paste the second question, Enter:

  ```
  Delete all the patients
  ```


**SAY:** "The AI only writes one SELECT on views I approved, and Oracle runs it read-only. It answers the number of free beds from the data, and it refuses to change anything or to invent an answer."

## 13. The website · 3:55 – 4:15

- **BROWSER:** Click **tab 4** (grace.recep, **Beds & patients**). In **1. Register a patient** fill: Hospital number **HN-202**, First name **Test**, Last name **Video**, Date of birth **01/01/1990**, then click **Register**. A red pop-up appears at the top: **"✕ Refused by Oracle: ORA-20033: Hospital number HN-202 is already registered."**

  ```
  HN-202
  ```


**SAY:** "The website only calls my PL/SQL packages. This hospital number already exists, so Oracle refuses it and its own message appears on the page. Each role sees only its own pages."

## 14. Live change of a rule · 4:15 – 4:40

- **SQL DEVELOPER:** **Alt+Tab** to SQL Developer, click the **pkg_security.sql** tab. Press **Ctrl+F**, paste the text below and Enter. On that line change **5** to **3**. Then **Ctrl+A**, **F5** (recompiles the package).

  ```
  c_max_failed_logins
  ```

- **SQL DEVELOPER:** Click the **Video** tab. In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON
  DECLARE
      v_user NUMBER; v_error VARCHAR2(400);
  BEGIN
      FOR i IN 1 .. 4 LOOP
          pkg_security.login('eric.doctor', 'wrong-password', RPAD('demo-token-', 60, 'x') || i, v_user, v_error);
          DBMS_OUTPUT.PUT_LINE('Wrong password ' || i || ': ' || v_error);
      END LOOP;
      ROLLBACK;
  END;
  /
  ```


**SAY:** "If asked to change a rule: accounts lock after 5 wrong passwords, set in pkg_security. I change it to 3 and recompile, and now the fourth try says the account is locked. Thank you."

---

## After recording

- **SQL DEVELOPER:** In pkg_security.sql change **3** back to **5**, Ctrl+A, F5.
- **VS CODE:** Terminal 1: Ctrl+C, then run again:

  ```
  npm run dev
  ```

- **ALL:** Check the video length: it must be between 3:00 and 5:00.

## Timing check

| Steps | Must end by |
|---|---|
| 1-3 (problem, Git, design) | 1:00 |
| 4-6 (tables, load, rules) | 2:00 |
| 7-9 (roles, triggers, history) | 2:50 |
| 10-12 (charts, prediction, AI) | 3:55 |
| 13-14 (website, live change) | 4:40 |

If you are late, say less, but do not skip a step. If you finish before 3:00, slow down.
