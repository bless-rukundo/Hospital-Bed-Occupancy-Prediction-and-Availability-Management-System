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

The acting user is sent in the `x-user-id` header (the user chosen in the web app).

## Files

| File | Purpose |
|---|---|
| `src/server.ts` | Starts Express, adds the routes and turns Oracle errors into `{ "error": "ORA-..." }` |
| `src/db.ts` | Connection pool; `query()` for SELECTs, `callPlsql()` for package calls (COMMIT or ROLLBACK) |
| `src/reads.ts` | GET routes: users, departments, beds, patients, admissions, requests, alerts, audit log, findings |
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
