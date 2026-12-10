# Ask the system (the AI assistant)

A user types a question in plain words ("How many beds are free right now?") on the website page
**Ask the system**, and the AI answers using only this project's data. The code is in the website
API, because the website calls it:

| File | What it does |
|---|---|
| `app/api/src/chat.ts` | The 4 steps: understand the question, write one SELECT, run it in Oracle, write the answer from the rows |
| `app/api/src/sqlGuard.ts` | The list of approved views and the checks on the SELECT |
| `app/api/src/systemGuide.ts` | What the AI is told about the system (roles, rules, data) |
| `app/api/src/ai.ts` | The call to the free AI model (OpenRouter free tier) |
| `app/api/src/sqlGuard.test.ts` | Tests: which queries are allowed and which are refused (`npm test` in `app/api`) |

## Why it can never change or invent data

1. **Only approved views.** The AI may only read reporting views made for it (no patient names):
   `v_bed_summary`, `v_room_summary`, `v_open_alerts`, `v_rem20_monthly`, `v_national_monthly_occupancy`,
   `v_q1_...` to `v_q5_...`, `v_forecast_method_comparison`, `v_kaggle_service_demand`.
   A query naming any other table (for example `patients` or `app_users`) is refused.
2. **Only one SELECT.** INSERT, UPDATE, DELETE, DROP, PL/SQL blocks, comments, several statements,
   database links and system packages are refused before anything reaches Oracle.
3. **Read-only in Oracle too.** The query runs inside `SET TRANSACTION READ ONLY`, so even a missed
   write would be refused by Oracle, and it is rolled back afterwards.
4. **No invented answers.** The answer is written only from the rows Oracle returned. With no
   rows, it says the data does not have the answer. Questions outside the project ("Who will win
   the match?") or asking to change data ("Delete all the patients") are refused politely.

Under each answer, "How this answer was found" shows the exact SQL that ran and the rows.

## Questions to try

- How many beds are available right now?
- How many free beds are in each department?
- Which 5 wards had the highest occupancy in the last 12 months?
- Which wards are predicted to be highly occupied next month?
- Which forecast method is more accurate?
- Show the open capacity alerts
