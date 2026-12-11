# HBOPAMS web app (React + TypeScript + Tailwind)

The screens of HBOPAMS. The web app talks only to the API (`app/api`), and the API only calls the
PL/SQL packages. When Oracle refuses an action, the exact Oracle message is shown in a red box,
for example `ORA-20021: Access denied: NURSE role is required for this action.`

## Run it

Start the API first (see `app/api/README.md`), then in a second terminal:

```powershell
cd app\web
npm install
npm run dev          # open http://localhost:5173
```

On Windows, keep the project in a folder whose path has no `&` (for example not `PL&SQL`):
`npm run` starts programs through `cmd.exe`, which cuts the path at `&`, and `npm run dev` then fails
with "is not recognized as an internal or external command".

Log in with a username and password (the demo accounts are listed on the start page and in
`database/INSTALLATION.md`). Each user has one role and sees only that role's pages and buttons;
Oracle checks the role again for every action. Five wrong passwords lock an account.

## Pages

| Page | What it shows | Who acts |
|---|---|---|
| Beds & patients | Bed board coloured by status, register a patient, ask for a bed, admit, approve or reject requests, recommend discharge, discharge, mark a bed clean | Receptionist, nurse, doctor |
| Findings dashboard | The three findings, one chart per project question (Q1–Q5), the two forecast methods compared (MAE / RMSE) and Kaggle refusals per service | Anyone |
| Administration | Activate or deactivate users, change alert thresholds, capacity alerts and the audit log | Administrator |

## Files

| File | Purpose |
|---|---|
| `src/App.tsx` | Page frame: login state and the tabs each role may open |
| `src/api.ts` | `login()`, `logout()`, `getData()`, `postAction()`; sends the session token with every call |
| `src/ui.tsx` | Shared pieces: cards, buttons, tables, the green/red result box |
| `src/pages/BedsPage.tsx` | Daily work on beds and patients |
| `src/pages/DashboardPage.tsx` | Findings and charts (Recharts) |
| `src/pages/AdminPage.tsx` | Users, thresholds, alerts, audit log |
| `vite.config.ts` | Forwards `/api` to the API on port 4000 |

## A demo for the video

1. Log in as **grace.recep** (receptionist): register a patient, then try to **Admit** → red box, ORA-20021 (wrong role).
2. Log in as **aline.nurse**: admit the patient → the bed turns OCCUPIED on the bed board.
3. Log in as **data.admin**: on Administration, **Deactivate** aline.nurse.
4. Log in as **aline.nurse** again and try to discharge → red box, ORA-20020 (inactive user).
5. Reactivate the nurse, discharge, then **Mark clean**; the audit log shows every step with its time.
