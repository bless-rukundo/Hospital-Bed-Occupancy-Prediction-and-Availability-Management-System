"""Builds one Chen-notation ER diagram of HBOPAMS from docs/erd/hbopams_erd.csv.

Run from the project root:  python docs/erd/generate_chen.py
Writes docs/erd/erd_chen.dot (Graphviz). Turn it into an image with Graphviz
(neato -Tpng erd_chen.dot -o erd_chen.png) or paste it into https://dreampuf.github.io/GraphvizOnline

Chen notation:
  green rectangle = entity (table)
  pink oval       = attribute (the primary key is underlined)
  blue diamond    = relationship; "1" and "n" on its lines give the cardinality
Foreign keys are not drawn as ovals: in Chen notation they are the relationships (diamonds).
"""
import csv
from pathlib import Path

HERE = Path(__file__).resolve().parent

# Attributes shown for each entity: primary key first (underlined), then the most important ones.
ATTRIBUTES = {
    "DEPARTMENTS": ["department_id", "department_name", "alert_threshold_pct"],
    "ROOMS": ["room_id", "room_number", "room_type"],
    "BEDS": ["bed_id", "bed_code", "bed_status"],
    "BED_STATUS_HISTORY": ["bed_status_history_id", "new_status", "changed_at"],
    "PATIENTS": ["patient_id", "hospital_number", "last_name"],
    "ADMISSION_REQUESTS": ["request_id", "priority_level", "request_status"],
    "ADMISSIONS": ["admission_id", "admission_status", "admitted_at"],
    "STAFF": ["staff_id", "employee_number", "staff_role"],
    "APP_USERS": ["user_id", "username", "active_flag"],
    "USER_ROLES": ["user_role_id", "role_name"],
    "USER_SESSIONS": ["session_id", "expires_at", "ended_at"],
    "AUDIT_LOG": ["audit_id", "action_name", "action_at"],
    "CAPACITY_ALERTS": ["alert_id", "alert_type", "alert_status"],
    "DATA_LOAD_RUNS": ["load_run_id", "source_name", "load_status"],
    "REJECTED_DATA_ROWS": ["rejected_row_id", "rejection_reason"],
    "STG_REM20": ["stg_row_id", "source_row_number"],
    "HEALTH_SERVICES": ["sss_code", "sss_name"],
    "HOSPITALS": ["hospital_code", "hospital_name"],
    "HOSPITAL_NAME_ALIASES": ["alias_name", "first_seen_year"],
    "FUNCTIONAL_AREAS": ["area_code", "area_name_en", "care_level"],
    "BED_MONTHLY_STATS": ["stat_id", "stat_year", "occupancy_pct"],
    "BED_MONTHLY_STATS_HISTORY": ["history_id", "occupancy_pct", "revised_at"],
    "OCCUPANCY_FORECASTS": ["forecast_id", "forecast_method", "predicted_occupancy_pct"],
    "STG_KAGGLE_PATIENTS": ["stg_row_id", "source_row_number"],
    "STG_KAGGLE_SERVICES_WEEKLY": ["stg_row_id", "source_row_number"],
    "STG_KAGGLE_STAFF": ["stg_row_id", "source_row_number"],
    "STG_KAGGLE_SCHEDULE": ["stg_row_id", "source_row_number"],
    "KAGGLE_STAFF": ["source_staff_id", "staff_role"],
    "KAGGLE_PATIENT_STAYS": ["source_patient_id", "age", "length_of_stay_days"],
    "KAGGLE_SERVICE_WEEKS": ["service", "week_no", "patients_refused"],
    "KAGGLE_SCHEDULE_IDENTITIES": ["source_staff_id", "match_status"],
    "KAGGLE_STAFF_SCHEDULE": ["schedule_id", "week_no", "present"],
}

# Relationship name for each foreign key: (child table, foreign-key column) -> verb, read parent -> child.
VERBS = {
    ("ROOMS", "DEPARTMENT_ID"): "has",
    ("BEDS", "ROOM_ID"): "contains",
    ("STAFF", "DEPARTMENT_ID"): "employs",
    ("APP_USERS", "STAFF_ID"): "logs in as",
    ("USER_SESSIONS", "USER_ID"): "opens",
    ("CAPACITY_ALERTS", "ROOM_ID"): "warns about",
    ("BED_MONTHLY_STATS_HISTORY", "PREVIOUS_LOAD_RUN_ID"): "loaded",
    ("BED_MONTHLY_STATS_HISTORY", "REVISED_BY_LOAD_RUN_ID"): "revises",
    ("USER_ROLES", "USER_ID"): "holds",
    ("USER_ROLES", "ASSIGNED_BY_ID"): "assigns",
    ("BED_STATUS_HISTORY", "BED_ID"): "records",
    ("BED_STATUS_HISTORY", "CHANGED_BY_STAFF_ID"): "changes",
    ("ADMISSIONS", "PATIENT_ID"): "has",
    ("ADMISSIONS", "DEPARTMENT_ID"): "receives",
    ("ADMISSIONS", "BED_ID"): "assigned to",
    ("ADMISSIONS", "ADMITTED_BY_STAFF_ID"): "admits",
    ("ADMISSIONS", "DISCHARGE_RECORDED_BY_ID"): "discharges",
    ("ADMISSION_REQUESTS", "PATIENT_ID"): "requests",
    ("ADMISSION_REQUESTS", "DEPARTMENT_ID"): "is asked for",
    ("ADMISSION_REQUESTS", "REQUESTED_BY_USER_ID"): "submits",
    ("ADMISSION_REQUESTS", "REVIEWED_BY_USER_ID"): "reviews",
    ("AUDIT_LOG", "APP_USER_ID"): "performs",
    ("CAPACITY_ALERTS", "DEPARTMENT_ID"): "raises",
    ("CAPACITY_ALERTS", "RESOLVED_BY_ID"): "resolves",
    ("DEPARTMENTS", "HOSPITAL_CODE"): "linked to",
    ("DEPARTMENTS", "AREA_CODE"): "classifies",
    ("HOSPITALS", "SSS_CODE"): "manages",
    ("HOSPITAL_NAME_ALIASES", "HOSPITAL_CODE"): "known as",
    ("BED_MONTHLY_STATS", "LOAD_RUN_ID"): "loads",
    ("BED_MONTHLY_STATS", "HOSPITAL_CODE"): "reports",
    ("BED_MONTHLY_STATS", "AREA_CODE"): "describes",
    ("OCCUPANCY_FORECASTS", "HOSPITAL_CODE"): "forecast for",
    ("OCCUPANCY_FORECASTS", "AREA_CODE"): "forecast for",
    ("OCCUPANCY_FORECASTS", "CREATED_BY_USER_ID"): "creates",
    ("REJECTED_DATA_ROWS", "LOAD_RUN_ID"): "rejects",
    ("STG_REM20", "LOAD_RUN_ID"): "copies",
    ("STG_KAGGLE_PATIENTS", "LOAD_RUN_ID"): "copies",
    ("STG_KAGGLE_SERVICES_WEEKLY", "LOAD_RUN_ID"): "copies",
    ("STG_KAGGLE_STAFF", "LOAD_RUN_ID"): "copies",
    ("STG_KAGGLE_SCHEDULE", "LOAD_RUN_ID"): "copies",
    ("KAGGLE_STAFF", "LOAD_RUN_ID"): "loads",
    ("KAGGLE_PATIENT_STAYS", "LOAD_RUN_ID"): "loads",
    ("KAGGLE_SERVICE_WEEKS", "LOAD_RUN_ID"): "loads",
    ("KAGGLE_SCHEDULE_IDENTITIES", "LOAD_RUN_ID"): "loads",
    ("KAGGLE_STAFF_SCHEDULE", "LOAD_RUN_ID"): "loads",
    ("KAGGLE_SCHEDULE_IDENTITIES", "MATCHED_STAFF_ID"): "matches",
    ("KAGGLE_SCHEDULE_IDENTITIES", "REVIEWED_BY_USER_ID"): "reviews",
    ("KAGGLE_STAFF_SCHEDULE", "SOURCE_STAFF_ID"): "works",
}


def read_csv():
    columns, pk, fks, key_count, single_unique = {}, {}, [], {}, set()
    with open(HERE / "hbopams_erd.csv", newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        if r["CONSTRAINT_TYPE"] in ("PRIMARY KEY", "UNIQUE"):
            key_count[r["CONSTRAINT_NAME"]] = key_count.get(r["CONSTRAINT_NAME"], 0) + 1
    for r in rows:
        t, c = r["TABLE_NAME"], r["COLUMN_NAME"]
        columns.setdefault(t, set()).add(c.lower())
        if r["CONSTRAINT_TYPE"] == "PRIMARY KEY":
            pk.setdefault(t, set()).add(c.lower())
        if r["CONSTRAINT_TYPE"] == "FOREIGN KEY":
            fks.append((t, c, r["REFERENCED_TABLE_NAME"]))
        if r["CONSTRAINT_TYPE"] in ("PRIMARY KEY", "UNIQUE") and key_count[r["CONSTRAINT_NAME"]] == 1:
            single_unique.add((t, c))
    return columns, pk, fks, single_unique


def main():
    columns, pk, fks, single_unique = read_csv()
    assert set(ATTRIBUTES) == set(columns), set(ATTRIBUTES) ^ set(columns)
    assert {(c, k) for c, k, _ in fks} == set(VERBS), {(c, k) for c, k, _ in fks} ^ set(VERBS)

    out = ["graph HBOPAMS {",
           '    layout=neato; overlap=vpsc; sep="+6"; splines=true; outputorder=edgesfirst;',
           '    label="HBOPAMS entity relationship diagram (Chen notation)"; labelloc=t; fontsize=28; fontname="Arial";',
           '    node [fontname="Arial"]; edge [color="#555555", fontname="Arial", fontsize=14];',
           '    node [shape=box, style="filled,bold", fillcolor="#b7e1a1", color="#4a7f3a", fontsize=15];']
    for t in ATTRIBUTES:
        out.append(f"    {t};")
    out.append('    node [shape=ellipse, style=filled, fillcolor="#f4c6cf", color="#b0546a", fontsize=11, '
               'margin="0.04,0.02", height=0.3];')
    for t, attrs in ATTRIBUTES.items():
        for a in attrs:
            assert a in columns[t], f"{t}.{a} is not a column"
            label = f"<<u>{a}</u>>" if a in pk.get(t, set()) else f'"{a}"'
            out.append(f"    {t}__{a} [label={label}]; {t} -- {t}__{a} [len=0.7, weight=4];")
    out.append('    node [shape=diamond, style=filled, fillcolor="#aab8e8", color="#4a5aa8", fontsize=11, '
               'margin="0.02,0.02", height=0.5];')
    for i, (child, col, parent) in enumerate(fks, start=1):
        child_card = "1" if (child, col) in single_unique else "n"
        out.append(f'    R{i} [label="{VERBS[(child, col)]}"];')
        out.append(f'    {parent} -- R{i} [label="1", len=2.0]; R{i} -- {child} [label="{child_card}", len=2.0];')
    out.append("}")
    (HERE / "erd_chen.dot").write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")
    n_attr = sum(len(a) for a in ATTRIBUTES.values())
    print(f"{len(ATTRIBUTES)} entities, {n_attr} attributes, {len(fks)} relationships -> erd_chen.dot")


if __name__ == "__main__":
    main()
