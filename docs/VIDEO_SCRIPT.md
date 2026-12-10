# HBOPAMS demo video: what to say and what to do

Follows the 14 steps of the lecturer's demo video. About 10 minutes.
**SAY** = read it. **SQL DEVELOPER**, **VS CODE**, **BROWSER** = where to act.
All SQL is in `database/tests/demo_video.sql`: open it in SQL Developer, select the lines of
the step, press **F5**, look at **Script Output**.

---

## Before you record (once, 15 minutes)

**VS CODE** (terminal 1, then terminal 2):
```powershell
cd "C:\Users\rukun\onedrive\desktop\PL Project\app\api"; npm run dev
cd "C:\Users\rukun\onedrive\desktop\PL Project\app\web"; npm run dev
```
**BROWSER:** open http://localhost:5173, press Ctrl+F5, log in once with each user:
`data.admin / Admin@2026`, `grace.recep / Recep@2026`, `aline.nurse / Nurse@2026`, `eric.doctor / Doctor@2026`.

The database is already cleaned (the false waiting requests are cancelled and the old backup
tables are dropped), nothing to do there.

**SQL DEVELOPER:** Tools → Preferences → Code Editor → Fonts → size 16 (readable on video).
Close other windows and notifications.

---

## Step 1. The problem (30 seconds)

**BROWSER:** start page (not logged in).

**SAY:** "My project is HBOPAMS, the Hospital Bed Occupancy Prediction and Availability Management
System. The problem: hospitals find out too late that wards are full, so patients wait or are sent
away. The users are the receptionist, the nurse, the doctor and the administrator. The data is
real: the Chilean Ministry of Health REM-20 bed statistics, 169,555 rows from 208 hospitals,
2014 to 2026, plus a Kaggle hospital bed dataset. The system enforces 10 business rules and
answers 5 questions, for example which wards were the fullest in the last 12 months."

## Step 2. My branch and Git history

**VS CODE** (terminal):
```powershell
cd C:\Users\rukun\project2\PLSQL_2026_2027_1_F
git fetch origin 20251SEN476_Dushimimana_Rukundo_Bless_FinalProject
git checkout 20251SEN476_Dushimimana_Rukundo_Bless_FinalProject
git branch
git log --date=short --format="%ad %s" -20
```
(Or BROWSER: GitHub → class repo → my branch → Commits.)

**SAY:** "I work on my own branch. The history shows my progress since November: the tables and
rules first, then the data loading, the triggers, the website, the chatbot, the login and the
prediction."

## Step 3. Database design

**VS CODE:** open `docs/erd/erd_overview.png`.

**SAY:** "The design has three parts: the live hospital (departments, rooms, beds, patients,
admissions, requests, users and roles, audit log), the historical data (REM-20 and Kaggle) and
the forecasts. The lines are the foreign keys."

## Step 4. The tables exist in Oracle

**SQL DEVELOPER:** run **STEP 4**.

**SAY:** "Every table has a primary key; the second query returns 0 tables without one. There are
32 primary keys, 48 foreign keys, 12 unique keys and many check constraints. I named them pk_,
fk_, uq_ and ck_ so I can explain each one."

## Step 5. Load the real data and the load report

**SQL DEVELOPER:** run **STEP 5** (about 1 minute).

**SAY** while it runs: "The CSV file is read through an external table, raw. My PL/SQL package
pkg_rem20_load checks every row and moves the clean rows with BULK COLLECT and FORALL."

**SAY** at the report: "169,555 rows read, 166,353 loaded, 3,202 rejected. Bad rows are never
deleted: each one is kept in rejected_data_rows with its reason. Most are wards that were not
operating that month; others have occupied days without available beds, or are ambiguous
duplicates. The load uses MERGE, so running it again changes nothing: 0 inserted, 0 updated."

## Step 6. Break business rules

**SQL DEVELOPER:** run **STEP 6**.

**SAY:** "I break each rule on purpose. Each one stops with my own message: a birth date in the
future, ORA-20031; a duplicate hospital number, ORA-20033; a second bed for the same patient,
ORA-20015; confirming a bed clean that is not being cleaned, ORA-20013; a threshold of 150%,
ORA-20039. The correct registration and admission work. The rules are in the package
pkg_bed_management. Everything ends with ROLLBACK, so nothing is kept."

## Step 7. Wrong role and inactive account

**SQL DEVELOPER:** run **STEP 7**.

**SAY:** "Every procedure first calls pkg_security.assert_role, so it works the same from SQL
Developer and from the website. The receptionist cannot admit: ORA-20021. The nurse cannot
change a threshold: ORA-20021. The administrator deactivates the nurse, and now she cannot do
anything: ORA-20020. Reactivated, she can admit again."

## Step 8. The 6 triggers

**SQL DEVELOPER:** run **STEP 8**.

**SAY**, one line each, while you scroll the output:
1. "trg_bed_status_history: the nurse admits a patient, and the bed change is recorded with her staff number."
2. "trg_validate_admission_bed: inserting into an occupied bed is blocked, ORA-20002; a bed of another department is blocked, ORA-20007; an adult into Paediatrics is blocked, ORA-20003."
3. "trg_high_occupancy_alert: Surgery's alert level is 1%, one admission crosses it, and the alert appears."
4. "trg_bed_stats_quality: I change one REM-20 month to 120% and the trigger recalculates the occupancy and flags it OVER_CAPACITY."
5. "trg_forecast_capacity_alert: a forecast of 95% for Paediatrics creates a forecast alert."
6. "trg_room_capacity_alert: room GM-01 gets a reminder at 9 free beds and is immediately almost full."

## Step 9. The history: who, what, when

**SQL DEVELOPER:** run **STEP 9**.

**SAY:** "Every important action is in the audit log with the application user and the exact
time: registrations, admissions, discharges, logins, password changes, data loads and forecasts.
Every bed status change is also kept, with the staff member."

## Step 10. Answers, charts and 3 findings

**BROWSER:** log in as `data.admin` → **Findings dashboard**. Scroll through Q1 to Q5.

**SAY:** "Each chart answers one question from my proposal and reads one view, v_q1 to v_q5.
My three findings:
one, some wards are over full: the fullest ward was over 100% for many months;
two, adult wards are getting fuller every year;
three, the simpler forecast is more accurate."

## Step 11. The prediction and how it is used

**SQL DEVELOPER:** run **STEP 11**.

**SAY:** "I predict each ward's bed occupancy for next month with two methods: the average of the
last 3 months, and the same month last year adjusted by the trend. Tested on 2025, the same
12,685 predictions each: the 3-month average is wrong by 7.55 points on average, the seasonal
method by 10.34. So the system uses the 3-month average. The nurse is not allowed to run a
forecast. When the administrator runs it, the trigger creates an alert for every department
predicted to reach its threshold: General Medicine and Surgery."

**BROWSER:** **Administration** → **Occupancy forecast** → **Run forecast for next month** → green
message → scroll to **Capacity alerts**.

**SAY:** "The same forecast from the website. I also checked Oracle's numbers with a separate
Python script, and they match exactly."

## Step 12. Ask the system (AI)

**BROWSER:** **Ask the system**. Type these, one by one:
1. `How many beds are available right now?` → 164
2. `Which 5 wards had the highest occupancy in the last 12 months?`
3. `Which forecast method is more accurate?` → MOVING_AVG_3
4. `Show the open capacity alerts` → General Medicine and Surgery
5. `Delete all the patients` → refused
6. `Who will win the football match tomorrow?` → refused

Click "How this answer was found" under an answer to show the SQL query that was run.

**SAY:** "The AI only writes one SELECT on views I approved. The API checks it, and Oracle runs it
in a read-only transaction, so it can never change data. When the data does not have the answer,
it says so instead of inventing one."

## Step 13. The website (Option A)

**BROWSER:** sign out, log in as `grace.recep`. Register a patient (`HN-301`, a name, a birth date),
then **Ask for a bed** for her in General Medicine. Then try to ask again for the same patient →
red pop-up "Refused by Oracle: ORA-20035".

Sign out, log in as `aline.nurse`: **Approve** the request → green pop-up. Then **Discharge** →
the bed becomes CLEANING → on the bed board click the room → **Mark clean** → AVAILABLE.

**SAY:** "The website only calls my PL/SQL packages. No rule is in the website code: when a rule is
broken, Oracle's own message appears on the page. Each role sees only its own pages and buttons."

## Step 14. Live change (when the lecturer asks)

**SAY:** "The rule is in pkg_security: an account is locked after 5 wrong passwords. I change it to 3."

**SQL DEVELOPER:**
1. Open `database/security/pkg_security.sql`, change `c_max_failed_logins CONSTANT PLS_INTEGER := 5;` to `3`.
2. Select all, **F5** (the package recompiles).
3. Run **STEP 14**: now the 4th wrong password says "This account is locked after 3 wrong passwords".
4. Change it back to 5 and **F5** after the demo.

Other changes you may be asked, and where they live:

| Request | Where |
|---|---|
| Alert a department at another % | BROWSER Admin → Alert thresholds (or `pkg_bed_management.set_alert_threshold`) |
| Room reminder at another number | BROWSER Admin → Room reminders (or `set_room_threshold`) |
| Login lasts fewer hours | `pkg_security`: `c_session_hours` |
| Minimum password length | `pkg_security`: `c_min_password_len` |
| Forecast method | `pkg_occupancy_forecast` (MOVING_AVG_3 / SEASONAL_TREND) |
| Age range of a ward | table `functional_areas` (`min_age`, `max_age`), checked by `trg_validate_admission_bed` |

---

## Checklist (from the lecturer's last slide)
- [ ] Run the scripts and show the load report (step 5)
- [ ] Break a business rule and show the error message (step 6)
- [ ] Show an inactive user and a wrong role being stopped (step 7)
- [ ] Show each trigger firing and the history it records (steps 8-9)
- [ ] Practise the whole demo once, in this order
