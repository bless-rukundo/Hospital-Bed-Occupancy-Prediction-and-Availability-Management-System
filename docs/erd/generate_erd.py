"""Builds the HBOPAMS ER diagrams from docs/erd/hbopams_erd.csv.

Run from the project root:  python docs/erd/generate_erd.py
Writes one Mermaid file (.mmd) per diagram and docs/erd/ERD.md, which GitHub shows as diagrams.

Notation (crow's foot):
  ||  exactly one      |o  zero or one      o{  zero or many
  A ||--o{ B  means: each B row belongs to exactly one A row; one A row has zero or many B rows.
A foreign key that allows NULL gives |o on the parent side (the link is optional).
"""
import csv
from collections import OrderedDict
from pathlib import Path

HERE = Path(__file__).resolve().parent

# Groups of tables, each drawn as its own diagram. Every table is in exactly one group.
GROUPS = OrderedDict([
    ("operations", {
        "title": "1. Live bed management (operations and security)",
        "tables": ["DEPARTMENTS", "ROOMS", "BEDS", "BED_STATUS_HISTORY", "PATIENTS", "ADMISSION_REQUESTS",
                   "ADMISSIONS", "STAFF", "APP_USERS", "USER_ROLES", "USER_SESSIONS", "AUDIT_LOG", "CAPACITY_ALERTS"],
    }),
    ("rem20", {
        "title": "2. REM-20 history (Chile) and occupancy forecasts",
        "tables": ["DATA_LOAD_RUNS", "REJECTED_DATA_ROWS", "STG_REM20", "HEALTH_SERVICES", "HOSPITALS",
                   "HOSPITAL_NAME_ALIASES", "FUNCTIONAL_AREAS", "BED_MONTHLY_STATS", "BED_MONTHLY_STATS_HISTORY",
                   "OCCUPANCY_FORECASTS"],
    }),
    ("kaggle", {
        "title": "3. Kaggle history (hospital bed management dataset)",
        "tables": ["STG_KAGGLE_PATIENTS", "STG_KAGGLE_SERVICES_WEEKLY", "STG_KAGGLE_STAFF", "STG_KAGGLE_SCHEDULE",
                   "KAGGLE_STAFF", "KAGGLE_PATIENT_STAYS", "KAGGLE_SERVICE_WEEKS",
                   "KAGGLE_SCHEDULE_IDENTITIES", "KAGGLE_STAFF_SCHEDULE"],
    }),
])

# Why each table exists (shown under the diagrams).
PURPOSE = {
    "DEPARTMENTS": "Hospital wards, each with an occupancy alert threshold; optionally linked to a real REM-20 hospital and ward type.",
    "ROOMS": "Rooms inside a department.",
    "BEDS": "Every bed and its current status: AVAILABLE, OCCUPIED, CLEANING or MAINTENANCE.",
    "BED_STATUS_HISTORY": "Every bed status change, written automatically by trigger trg_bed_status_history.",
    "PATIENTS": "Registered patients.",
    "ADMISSION_REQUESTS": "Requests for a bed in a department (ROUTINE, URGENT, EMERGENCY), reviewed by a user.",
    "ADMISSIONS": "A patient assigned to a bed (PENDING, ADMITTED, DISCHARGED, CANCELLED).",
    "STAFF": "Hospital employees: RECEPTIONIST, NURSE, DOCTOR, ADMINISTRATOR.",
    "APP_USERS": "Login accounts; one per staff member at most.",
    "USER_SESSIONS": "One row per website login: only the hash of the session token, when it expires and when it ended.",
    "USER_ROLES": "The roles each user holds; checked by pkg_security before every action.",
    "AUDIT_LOG": "Who did what and when (history log with timestamps).",
    "CAPACITY_ALERTS": "High-occupancy, no-bed and forecast alerts per department (OPEN or RESOLVED).",
    "DATA_LOAD_RUNS": "One row per data load: source, time, rows read, loaded and rejected.",
    "REJECTED_DATA_ROWS": "Source rows that failed cleaning, with the raw record and the reason.",
    "STG_REM20": "Raw copy of the REM-20 CSV, all text, with the source line number.",
    "HEALTH_SERVICES": "Chilean health services (regions) from REM-20.",
    "HOSPITALS": "Public hospitals from REM-20, one per establishment code.",
    "HOSPITAL_NAME_ALIASES": "Every spelling used for a hospital name over the years.",
    "FUNCTIONAL_AREAS": "Ward types (adult, paediatric, ICU, ...) with English name, care level and age range.",
    "BED_MONTHLY_STATS": "Clean monthly bed figures per hospital and ward type; occupancy % set by a trigger.",
    "BED_MONTHLY_STATS_HISTORY": "The previous values of a REM-20 month when a later sync changed them, with both load runs.",
    "OCCUPANCY_FORECASTS": "Predicted occupancy per hospital, ward type and month, with two methods.",
    "STG_KAGGLE_PATIENTS": "Raw copy of patients.csv, all text, with the source line number.",
    "STG_KAGGLE_SERVICES_WEEKLY": "Raw copy of services_weekly.csv.",
    "STG_KAGGLE_STAFF": "Raw copy of staff.csv.",
    "STG_KAGGLE_SCHEDULE": "Raw copy of staff_schedule.csv.",
    "KAGGLE_STAFF": "Clean Kaggle staff list.",
    "KAGGLE_PATIENT_STAYS": "Clean Kaggle patient stays; length of stay is calculated by Oracle.",
    "KAGGLE_SERVICE_WEEKS": "Clean weekly requests, admissions and refusals per service.",
    "KAGGLE_SCHEDULE_IDENTITIES": "Staff ids found in the schedule, matched to the staff list and reviewed by an administrator.",
    "KAGGLE_STAFF_SCHEDULE": "Clean weekly attendance per schedule staff id.",
}


def read_csv():
    tables = OrderedDict()   # table -> OrderedDict(column -> {type, keys})
    fks = []                 # (child, column, parent, nullable)
    single_unique = set()    # (table, column) that is unique on its own
    with open(HERE / "hbopams_erd.csv", newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    key_count = {}
    for r in rows:
        if r["CONSTRAINT_TYPE"] in ("PRIMARY KEY", "UNIQUE"):
            k = r["CONSTRAINT_NAME"]
            key_count[k] = key_count.get(k, 0) + 1
    for r in rows:
        t, c = r["TABLE_NAME"], r["COLUMN_NAME"]
        dtype = r["DATA_TYPE"].replace(" ", "_")
        if r["CHARACTER_MAXIMUM_LENGTH"]:
            dtype += "(" + r["CHARACTER_MAXIMUM_LENGTH"] + ")"
        col = tables.setdefault(t, OrderedDict()).setdefault(c, {"type": dtype, "keys": []})
        kind = {"PRIMARY KEY": "PK", "FOREIGN KEY": "FK", "UNIQUE": "UK"}.get(r["CONSTRAINT_TYPE"])
        if kind and kind not in col["keys"]:
            col["keys"].append(kind)
        if kind == "FK":
            fks.append((t, c, r["REFERENCED_TABLE_NAME"], r["NULLABLE"] == "Y"))
        if kind in ("PK", "UK") and key_count[r["CONSTRAINT_NAME"]] == 1:
            single_unique.add((t, c))
    return tables, fks, single_unique


def relationship(child, column, parent, nullable, single_unique):
    parent_side = "|o" if nullable else "||"
    child_side = "o|" if (child, column) in single_unique else "o{"
    return f'    {parent} {parent_side}--{child_side} {child} : "{column.lower()}"'


def diagram(names, tables, fks, single_unique, with_columns):
    lines = ["erDiagram"]
    if not with_columns:
        lines.append("    direction LR")   # the overview reads better left to right
    shown = set(names)
    # A group shows the foreign keys of its own tables; a parent table from another group
    # appears as a plain box. Child tables from other groups are left to their own diagram.
    rels = [fk for fk in fks if fk[0] in shown]
    for child, column, parent, nullable in rels:
        lines.append(relationship(child, column, parent, nullable, single_unique))
    for t in names:
        if not with_columns:
            lines.append(f"    {t}")
            continue
        lines.append(f"    {t} {{")
        for c, info in tables[t].items():
            keys = ", ".join(info["keys"])
            lines.append(f"        {info['type']} {c.lower()}" + (f" {keys}" if keys else ""))
        lines.append("    }")
    return "\n".join(lines) + "\n"


def main():
    tables, fks, single_unique = read_csv()
    grouped = [t for g in GROUPS.values() for t in g["tables"]]
    missing = sorted(set(tables) - set(grouped))
    assert not missing, f"Tables not placed in any group: {missing}"

    diagrams = [("overview", "Overview: all tables and relationships", grouped, False)]
    diagrams += [(k, g["title"], g["tables"], True) for k, g in GROUPS.items()]

    md = ["# HBOPAMS entity relationship diagram", "",
          f"{len(tables)} tables and {len(fks)} foreign keys, generated from the live HBOPAMS schema "
          "(`hbopams_erd.csv`). External tables (they only read CSV files) and `BK_*` backup tables are not shown.", "",
          "## Main diagram", "",
          "![HBOPAMS entity relationship diagram: four areas, 32 tables](erd_main.png)", "",
          "*Click the image to open it full size and zoom in.* Four coloured areas, read from left to right. "
          "Each box is a table: `PK` = primary key, `FK` = foreign key, then its most important columns. "
          "Lines use crow's foot notation (table below).", "",
          "| Line | Meaning |", "|---|---|",
          "| dark line with a name | a business relationship (foreign key), for example a room *contains* beds |",
          "| light dashed line | a \"who did it\" link (to a user or staff member) or a \"which data load\" link |",
          "| green dotted arrow | not a foreign key: raw staging rows are cleaned by PL/SQL into this table |", "",
          "### The diagram in 30 seconds", "",
          "1. **Live hospital (blue).** A department has rooms, a room contains beds. A patient asks for a bed "
          "(admission request) and gets an admission to one bed. Every bed change is kept in bed status history; "
          "full departments and rooms raise capacity alerts.",
          "2. **Real data and prediction (green).** Each CSV load is a data load run. Raw REM-20 rows "
          "(stg_rem20) are cleaned into bed monthly stats, bad rows go to rejected data rows with their reason, "
          "and the occupancy forecasts are built from the clean months.",
          "3. **Kaggle data (orange).** The second real dataset, loaded the same way: staging tables, "
          "cleaned into stays, service weeks, staff and schedules.",
          "4. **Users and security (purple).** Staff log in as app users with a role; every action is written "
          "to the audit log, every login to user sessions.", "",
          "Source: `erd_main.dot`, made by `python docs/erd/generate_main.py`; also `erd_main.svg`.", "",
          "## Chen notation (one image)", "",
          "![HBOPAMS ER diagram in Chen notation](erd_chen.png)", "",
          "Green rectangle = entity (table). Pink oval = attribute; the underlined one is the primary key. "
          "Blue diamond = relationship (a foreign key); `1` and `n` on its lines give the cardinality, "
          "for example one ROOM *contains* n BEDS. Each entity shows its key and its most important attributes; "
          "every column is in `hbopams_erd.csv` and in the detailed diagrams below. "
          "Source: `erd_chen.dot`, made by `python docs/erd/generate_chen.py`.", "",
          "## Detailed diagrams (crow's foot notation, every column)", "",
          "**How to read it (crow's foot notation):** each box is a table with its columns and data types; "
          "`PK` = primary key, `FK` = foreign key, `UK` = unique key. Each line is a foreign key, labelled with "
          "the foreign-key column.", "",
          "| Symbol | Meaning |", "|---|---|",
          "| `\\|\\|` | exactly one |", "| `\\|o` | zero or one (optional link, the foreign key allows NULL) |",
          "| `o{` | zero or many |", "| `o\\|` | zero or one on the child side (the foreign key is also unique) |", "",
          "In the group diagrams, a parent table from another group appears as a plain box without columns.", "",
          "Images for reports: `erd_overview.png`, `erd_operations.png`, `erd_rem20.png`, `erd_kaggle.png` "
          "(and the same names as `.svg`).", ""]
    for key, title, names, cols in diagrams:
        text = diagram(names, tables, fks, single_unique, cols)
        (HERE / f"erd_{key}.mmd").write_text(text, encoding="utf-8", newline="\n")
        if key == "overview":
            # Shown as an image: "direction LR" needs a recent Mermaid version.
            md += [f"## {title}", "", "![Overview of all HBOPAMS tables](erd_overview.svg)", "",
                   "Source: `erd_overview.mmd`. The three group diagrams below show every column.", ""]
        else:
            md += [f"## {title}", "", "```mermaid", text.rstrip("\n"), "```", ""]
        if key != "overview":
            md += ["| Table | Why it exists |", "|---|---|"]
            md += [f"| `{t.lower()}` | {PURPOSE[t]} |" for t in names]
            md.append("")
    (HERE / "ERD.md").write_text("\n".join(md), encoding="utf-8", newline="\n")
    print(f"{len(tables)} tables, {len(fks)} relationships, {len(diagrams)} diagrams written to {HERE}")


if __name__ == "__main__":
    main()
