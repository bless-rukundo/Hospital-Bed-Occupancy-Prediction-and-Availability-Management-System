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

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below. Scroll to the last result (the one-line summary).

  ```sql
  SELECT t.table_name,
         COUNT(CASE WHEN c.constraint_type = 'P' THEN 1 END) AS pk,
         COUNT(CASE WHEN c.constraint_type = 'R' THEN 1 END) AS fk,
         COUNT(CASE WHEN c.constraint_type = 'C' AND c.constraint_name NOT LIKE 'SYS%' THEN 1 END) AS chk
    FROM user_tables t LEFT JOIN user_constraints c ON c.table_name = t.table_name
   WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'
   GROUP BY t.table_name ORDER BY t.table_name;
  
  SELECT (SELECT COUNT(*) FROM user_tables WHERE table_name NOT LIKE '%\_EXT' ESCAPE '\') AS tables,
         (SELECT COUNT(*) FROM user_constraints WHERE constraint_type = 'P') AS primary_keys,
         (SELECT COUNT(*) FROM user_constraints WHERE constraint_type = 'R') AS foreign_keys,
         (SELECT COUNT(*) FROM user_tables t WHERE t.table_name NOT LIKE '%\_EXT' ESCAPE '\'
             AND NOT EXISTS (SELECT 1 FROM user_constraints c
                              WHERE c.table_name = t.table_name AND c.constraint_type = 'P')) AS tables_without_pk
    FROM dual;
  ```


**SAY:** "32 tables, 32 primary keys, 48 foreign keys, and zero tables without a primary key. The constraints are named pk, fk and ck."

## 5. Load the real data and the load report · 1:15 – 1:40

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON
  SELECT COUNT(*) AS rows_in_csv_file FROM stg_rem20_ext;
  EXEC pkg_rem20_load.print_load_report(1);
  SELECT rejection_reason, DBMS_LOB.SUBSTR(raw_record, 90, 1) AS raw_row_from_the_file
    FROM rejected_data_rows
   WHERE load_run_id = (SELECT MAX(load_run_id) FROM data_load_runs WHERE load_status = 'COMPLETED')
     AND rejection_reason NOT LIKE 'Ward not%'
   FETCH FIRST 3 ROWS ONLY;
  ```


**SAY:** "The CSV is read raw through an external table: 169,555 rows. My package pkg_rem20_load cleans it with BULK COLLECT and FORALL: 166,353 loaded, 3,202 rejected. Rejected rows are kept with their reason and the original line, like here."

## 6. Break a business rule · 1:40 – 2:00

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON
  DECLARE
      p NUMBER; a NUMBER;
      PROCEDURE show (p_what VARCHAR2, p_error VARCHAR2) IS
      BEGIN
          DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 34) || ' -> ' || REGEXP_SUBSTR(p_error, '^[^' || CHR(10) || ']+'));
      END;
  BEGIN
      BEGIN pkg_bed_management.register_patient(9, 'VID-001', 'Jean', 'Demo', DATE '2030-01-01', 'MALE', NULL, p);
      EXCEPTION WHEN OTHERS THEN show('Birth date in the future', SQLERRM); END;
  
      pkg_bed_management.register_patient(9, 'VID-001', 'Jean', 'Demo', DATE '1990-05-10', 'MALE', NULL, p);
      show('Correct registration', 'OK, patient ' || p);
  
      BEGIN pkg_bed_management.register_patient(9, 'VID-001', 'Paul', 'Other', DATE '1988-02-01', 'MALE', NULL, p);
      EXCEPTION WHEN OTHERS THEN show('Same hospital number again', SQLERRM); END;
  
      pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      show('Correct admission by the nurse', 'OK, admission ' || a);
  
      BEGIN pkg_bed_management.admit_patient(2, p, 2, 2, NULL, a);
      EXCEPTION WHEN OTHERS THEN show('A second bed for the same patient', SQLERRM); END;
  
      BEGIN pkg_bed_management.set_alert_threshold(1, 1, 150);
      EXCEPTION WHEN OTHERS THEN show('Alert threshold of 150%', SQLERRM); END;
      ROLLBACK;
  END;
  /
  ```


**SAY:** "Each broken rule stops with my own message: a birth date in the future, the same hospital number twice, a second bed for one patient, a threshold of 150%. The correct registration and admission work. These rules are in pkg_bed_management."

## 7. Roles and inactive accounts · 2:00 – 2:15

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON
  DECLARE
      p NUMBER; a NUMBER;
      PROCEDURE show (p_what VARCHAR2, p_error VARCHAR2) IS
      BEGIN
          DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 38) || ' -> ' || REGEXP_SUBSTR(p_error, '^[^' || CHR(10) || ']+'));
      END;
  BEGIN
      pkg_bed_management.register_patient(9, 'VID-002', 'Marie', 'Demo', DATE '1985-03-02', 'FEMALE', NULL, p);
  
      BEGIN pkg_bed_management.admit_patient(9, p, 1, 11, NULL, a);
      EXCEPTION WHEN OTHERS THEN show('Receptionist tries to admit', SQLERRM); END;
  
      BEGIN pkg_bed_management.set_alert_threshold(2, 1, 70);
      EXCEPTION WHEN OTHERS THEN show('Nurse tries to change a threshold', SQLERRM); END;
  
      pkg_security.set_user_active(1, 2, 'N');
      show('Administrator deactivates the nurse', 'OK');
      BEGIN pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      EXCEPTION WHEN OTHERS THEN show('Inactive nurse tries to admit', SQLERRM); END;
  
      pkg_security.set_user_active(1, 2, 'Y');
      pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      show('Nurse reactivated, admits again', 'OK, admission ' || a);
      ROLLBACK;
  END;
  /
  ```


**SAY:** "Every procedure checks the role first, even from SQL Developer. The receptionist cannot admit, the nurse cannot change a threshold, and a deactivated nurse cannot do anything."

## 8. The triggers · 2:15 – 2:40

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SET SERVEROUTPUT ON
  DECLARE
      p NUMBER; p2 NUMBER; a NUMBER; v_bed NUMBER; v_room NUMBER; v_text VARCHAR2(400);
      PROCEDURE show (p_what VARCHAR2, p_text VARCHAR2) IS
      BEGIN
          DBMS_OUTPUT.PUT_LINE(RPAD(p_what, 30) || ' -> ' || REGEXP_SUBSTR(p_text, '^[^' || CHR(10) || ']+'));
      END;
  BEGIN
      pkg_bed_management.register_patient(9, 'VID-003', 'Eric', 'Demo', DATE '1986-07-21', 'MALE', NULL, p);
      pkg_bed_management.register_patient(9, 'VID-004', 'Aline', 'Demo', DATE '1984-01-15', 'FEMALE', NULL, p2);
  
      -- 1. trg_bed_status_history: a bed changes status -> a history row with the staff member
      pkg_bed_management.admit_patient(2, p, 1, 2, NULL, a);
      SELECT 'bed ' || b.bed_code || ' ' || h.old_status || ' -> ' || h.new_status || ', staff ' || h.changed_by_staff_id
        INTO v_text FROM bed_status_history h JOIN beds b ON b.bed_id = h.bed_id
       ORDER BY h.bed_status_history_id DESC FETCH FIRST 1 ROW ONLY;
      show('1 history row written', v_text);
  
      -- 2. trg_validate_admission_bed: unsafe admissions are blocked, even a hand-written INSERT
      BEGIN
          SELECT MIN(bed_id) INTO v_bed FROM beds WHERE bed_status = 'OCCUPIED';
          INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
          VALUES (p2, 1, v_bed, 2, 'ADMITTED');
      EXCEPTION WHEN OTHERS THEN show('2 occupied bed', SQLERRM); END;
      BEGIN
          SELECT MIN(b.bed_id) INTO v_bed FROM beds b JOIN rooms r ON r.room_id = b.room_id
           WHERE r.department_id = 21 AND b.bed_status = 'AVAILABLE';
          INSERT INTO admissions (patient_id, department_id, bed_id, admitted_by_staff_id, admission_status)
          VALUES (p2, 1, v_bed, 2, 'ADMITTED');
      EXCEPTION WHEN OTHERS THEN show('2 ICU bed for General Medicine', SQLERRM); END;
      BEGIN pkg_bed_management.admit_patient(2, p2, 3, 2, NULL, a);
      EXCEPTION WHEN OTHERS THEN show('2 adult into Paediatrics', SQLERRM); END;
  
      -- 3. trg_high_occupancy_alert: Surgery's alert at 1%, one admission crosses it
      pkg_bed_management.set_alert_threshold(1, 2, 1);
      pkg_bed_management.admit_patient(2, p2, 2, 2, NULL, a);
      SELECT alert_message INTO v_text FROM capacity_alerts
       WHERE department_id = 2 AND alert_type = 'HIGH_OCCUPANCY' AND alert_status = 'OPEN';
      show('3 high occupancy alert', v_text);
  
      -- 4. trg_bed_stats_quality: a REM-20 month changes to 120% -> recalculated and flagged
      UPDATE bed_monthly_stats SET occupied_bed_days = ROUND(available_bed_days * 1.2) WHERE stat_id = 1;
      SELECT occupancy_pct || '% -> flag ' || quality_flag INTO v_text FROM bed_monthly_stats WHERE stat_id = 1;
      show('4 REM-20 month recalculated', v_text);
  
      -- 5. trg_forecast_capacity_alert: a forecast of 95% for Paediatrics -> forecast alert
      INSERT INTO occupancy_forecasts (hospital_code, area_code, target_year, target_month,
                                       forecast_method, predicted_occupancy_pct, created_by_user_id)
      SELECT hospital_code, area_code, 2099, 1, 'SEASONAL_TREND', 95, 1 FROM departments WHERE department_id = 3;
      SELECT alert_message INTO v_text FROM capacity_alerts
       WHERE department_id = 3 AND alert_type = 'FORECAST_CAPACITY' AND alert_status = 'OPEN';
      show('5 forecast alert', v_text);
  
      -- 6. trg_room_capacity_alert: room GM-01's reminder set to 9 free beds -> almost full
      SELECT room_id INTO v_room FROM rooms WHERE room_number = 'GM-01';
      pkg_bed_management.set_room_threshold(1, v_room, 9);
      SELECT alert_message INTO v_text FROM capacity_alerts WHERE room_id = v_room AND alert_status = 'OPEN';
      show('6 room reminder', v_text);
      ROLLBACK;
  END;
  /
  ```


**SAY:** "Six triggers. One, a bed change is recorded with the staff member. Two, unsafe admissions are blocked: an occupied bed, a bed of another department, an adult in Paediatrics. Three, a department over its threshold gets an alert. Four, a REM-20 month is recalculated and flagged. Five, a high forecast raises an alert. Six, an almost full room raises a reminder."

## 9. The history · 2:40 – 2:50

- **SQL DEVELOPER:** In the **Video** worksheet: click inside it, **Ctrl+A**, **Ctrl+V** (paste), **F5**. The result appears in **Script Output** below.

  ```sql
  SELECT TO_CHAR(a.action_at, 'DD-MON HH24:MI') AS action_at, u.username, a.action_name,
         a.entity_name, SUBSTR(a.details, 1, 70) AS details
    FROM audit_log a LEFT JOIN app_users u ON u.user_id = a.app_user_id
   ORDER BY a.audit_id DESC FETCH FIRST 8 ROWS ONLY;
  ```


**SAY:** "The audit log records who did what and when, with the application user."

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
