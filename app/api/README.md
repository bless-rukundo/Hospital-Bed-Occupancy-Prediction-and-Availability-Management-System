# HBOPAMS API (Node + Express + TypeScript)

The bridge between the React web app and Oracle. A browser cannot connect to Oracle, so the web
app calls this API, and the API calls the database.

**Rule:** the API never runs `INSERT`, `UPDATE` or `DELETE`. Every change calls a PL/SQL package
procedure, so the role checks, business rules, triggers and audit log in Oracle always apply.
Oracle error messages are sent back unchanged (for example
`ORA-20020: Access denied: this user account is inactive.`), so the web app can show them.

## Run it

```powershell
cd app\api
npm install
copy .env.example .env      # then put your HBOPAMS password in .env
npm run dev                 # http://localhost:4000/api/health
```

On Windows, keep the project in a folder whose path has no `&` (for example not `PL&SQL`):
`npm run` starts programs through `cmd.exe`, which cuts the path at `&`, and `npm run dev` then fails
with "is not recognized as an internal or external command".

Login: `POST /api/login` checks the username and password in Oracle (`pkg_security.login`) and
returns a session token. Every other route except `/api/health`, `/api/departments`, `/api/rooms`
and `/api/findings/*` (totals only, no names) needs `Authorization: Bearer <token>`. The acting
user always comes from that token, never from the browser.

| Route | Who may read it |
|---|---|
| `/departments`, `/rooms`, `/findings/*` | Everyone (totals only) |
| `/beds`, `/me`, `/chat` | Any logged-in user |
| `/patients` | Receptionist, nurse, doctor |
| `/requests` | Receptionist, nurse |
| `/admissions` | Nurse, doctor |
| `/users`, `/alerts`, `/audit` | Administrator |

Every change (POST) is also checked by Oracle itself (role, active account).

## Files

| File | Purpose |
|---|---|
| `src/server.ts` | Starts Express, adds the routes and turns Oracle errors into `{ "error": "ORA-..." }` |
| `src/db.ts` | Connection pool; `query()` for SELECTs, `callPlsql()` for package calls (COMMIT or ROLLBACK) |
| `src/auth.ts` | Login, logout, `/me`; `requireLogin` and `allowRoles` checks |
| `src/reads.ts` | GET routes: public totals, and users, beds, patients, admissions, requests, alerts, audit log by role |
| `src/actions.ts` | POST routes: one per package procedure |

## Routes

| Method and path | Calls | Role |
|---|---|---|
| `POST /api/patients` | `pkg_bed_management.register_patient` | Receptionist |
| `POST /api/requests` | `create_admission_request` | Receptionist |
| `POST /api/requests/:id/approve` | `approve_admission_request` | Nurse |
| `POST /api/requests/:id/reject` | `reject_admission_request` | Nurse |
| `POST /api/admissions` | `admit_patient` | Nurse |
| `POST /api/admissions/:id/recommend` | `recommend_discharge` | Doctor |
| `POST /api/admissions/:id/discharge` | `discharge_patient` | Nurse |
| `POST /api/beds/:id/clean` | `mark_bed_clean` | Nurse |
| `POST /api/departments/:id/threshold` | `set_alert_threshold` | Administrator |
| `POST /api/users/:id/active` | `pkg_security.set_user_active` | Administrator |
| `GET /api/findings/q1` ... `q5`, `national`, `methods`, `kaggle` | the reporting views | anyone |

## Chatbot: `POST /api/chat`

Body: `{ "question": "Which ward is predicted to be the fullest next month?" }`

1. An AI model (a free OpenRouter model by default, see `AI_MODELS` in `.env`) reads the message and the
   last few turns (so follow-ups like "and in 2020?" work) and picks one kind:
   - **chat** ("hi", "thanks", "what can you do?"): a short friendly reply;
   - **system** ("explain the whole system", "what can a nurse do?"): explained only from the fixed
     facts in `src/systemGuide.ts`, so it cannot invent features;
   - **data**: one SQL SELECT on the **approved views only** (`src/sqlGuard.ts`), steps 2-4 below;
   - **off_topic** (sport, jokes, "delete all patients", "show me the users"...): a polite redirect
     that never answers the request itself.
2. `checkSql` checks the SQL: one SELECT, no comments, no `;`, no database links, no system packages,
   and no table except the approved views (no patient names, users or audit log).
3. Oracle runs it inside `SET TRANSACTION READ ONLY` (any write fails with ORA-01456), with a
   10-second limit and at most 50 rows.
4. The model writes a short answer using only those rows. The web app also shows the SQL and the rows.

`src/ai.ts` talks to any service with the "chat completions" format, so OpenRouter and Ollama (on this
PC, no key) both work by changing `.env` only. If a model is busy, the next one in `AI_MODELS` is tried;
every model's SQL goes through the same guard and read-only transaction.

Needs `OPENROUTER_API_KEY` in `.env` (not needed for Ollama). Without it the route answers 503.
Test the SQL guard without a database or AI key: `npm test`.
