"""Builds the main HBOPAMS ER diagram for presentations: docs/erd/erd_main.dot (Graphviz).

All 32 tables from hbopams_erd.csv, grouped in four coloured areas. Each box shows the
primary key (PK), the foreign keys (FK) and a few important columns. Lines use crow's foot
notation. Business relationships are dark lines with a name; the "who did it" links
(to APP_USERS / STAFF) and the "which load" links (to DATA_LOAD_RUNS) are light dashed lines,
so the main story is easy to follow.

Run:  python docs/erd/generate_main.py
Then turn the .dot into an image with Graphviz (dot -Tsvg erd_main.dot -o erd_main.svg)
or paste it into https://dreampuf.github.io/GraphvizOnline
"""
import csv
from html import escape
from pathlib import Path

from generate_chen import ATTRIBUTES, VERBS

HERE = Path(__file__).resolve().parent

# Area: (title, header colour, background colour, tables in display order)
AREAS = [
    ("1  LIVE HOSPITAL: beds, patients, admissions", "#1d4ed8", "#eff6ff",
     ["DEPARTMENTS", "ROOMS", "BEDS", "BED_STATUS_HISTORY", "PATIENTS", "ADMISSION_REQUESTS",
      "ADMISSIONS", "CAPACITY_ALERTS"]),
    ("4  USERS AND SECURITY: who may do what, and who did it", "#7c3aed", "#f5f3ff",
     ["STAFF", "APP_USERS", "USER_ROLES", "USER_SESSIONS", "AUDIT_LOG"]),
    ("2  REAL DATA (Chile REM-20) AND PREDICTION", "#047857", "#ecfdf5",
     ["DATA_LOAD_RUNS", "STG_REM20", "REJECTED_DATA_ROWS", "HEALTH_SERVICES", "HOSPITALS",
      "HOSPITAL_NAME_ALIASES", "FUNCTIONAL_AREAS", "BED_MONTHLY_STATS", "BED_MONTHLY_STATS_HISTORY",
      "OCCUPANCY_FORECASTS"]),
    ("3  KAGGLE HOSPITAL DATA (second real dataset)", "#c2410c", "#fff7ed",
     ["STG_KAGGLE_PATIENTS", "STG_KAGGLE_SERVICES_WEEKLY", "STG_KAGGLE_STAFF", "STG_KAGGLE_SCHEDULE",
      "KAGGLE_STAFF", "KAGGLE_PATIENT_STAYS", "KAGGLE_SERVICE_WEEKS", "KAGGLE_SCHEDULE_IDENTITIES",
      "KAGGLE_STAFF_SCHEDULE"]),
]
# Links that only record "who did it" or "which load": drawn light and dashed.
SUPPORT_PARENTS = {"APP_USERS", "STAFF", "DATA_LOAD_RUNS"}
# Data flow (not a foreign key): raw staging rows are cleaned by PL/SQL into these tables.
CLEANED_INTO = [("STG_REM20", "BED_MONTHLY_STATS"), ("STG_KAGGLE_PATIENTS", "KAGGLE_PATIENT_STAYS"),
                ("STG_KAGGLE_SERVICES_WEEKLY", "KAGGLE_SERVICE_WEEKS"), ("STG_KAGGLE_STAFF", "KAGGLE_STAFF"),
                ("STG_KAGGLE_SCHEDULE", "KAGGLE_STAFF_SCHEDULE")]
SUPPORT_KEEP = {("APP_USERS", "STAFF_ID"), ("USER_ROLES", "USER_ID"), ("USER_SESSIONS", "USER_ID"),
                ("AUDIT_LOG", "APP_USER_ID"), ("STG_REM20", "LOAD_RUN_ID"),
                ("REJECTED_DATA_ROWS", "LOAD_RUN_ID"), ("BED_MONTHLY_STATS", "LOAD_RUN_ID")}


def read_csv():
    cols, pks, fks, uniq_single = {}, {}, [], set()
    uq_cols = {}
    with open(HERE / "hbopams_erd.csv", newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            t, c = r["TABLE_NAME"], r["COLUMN_NAME"]
            cols.setdefault(t, {})
            cols[t].setdefault(c, (int(r["ORDINAL_POSITION"]), r["DATA_TYPE"], r["NULLABLE"]))
            kind = r["CONSTRAINT_TYPE"]
            if kind == "PRIMARY KEY":
                pks.setdefault(t, []).append(c)
            elif kind == "FOREIGN KEY":
                fks.append((t, c, r["REFERENCED_TABLE_NAME"], r["NULLABLE"] == "Y"))
            elif kind == "UNIQUE":
                uq_cols.setdefault(r["CONSTRAINT_NAME"], []).append((t, c))
    for members in uq_cols.values():
        if len(members) == 1:
            uniq_single.add(members[0])
    return cols, pks, sorted(set(fks)), uniq_single


def node(table, colour, cols, pks, fk_cols):
    shown = [c.upper() for c in ATTRIBUTES.get(table, [])]
    rows = []
    for c in sorted(cols[table], key=lambda c: cols[table][c][0]):
        if c in pks.get(table, []):
            tag = "PK"
        elif c in fk_cols:
            tag = "FK"
        elif c in shown:
            tag = ""
        else:
            continue
        rows.append((tag, c.lower(), cols[table][c][1]))
    total = len(cols[table])
    hidden = total - len(rows)
    out = [f'<<TABLE BORDER="1" COLOR="{colour}" CELLBORDER="0" CELLSPACING="0" CELLPADDING="3" BGCOLOR="white">',
           f'<TR><TD COLSPAN="4" BGCOLOR="{colour}"><FONT COLOR="white" POINT-SIZE="13"><B>{table}</B></FONT></TD></TR>']
    for tag, name, dtype in rows:
        tag_cell = (f'<FONT COLOR="#b45309"><B>{tag}</B></FONT>' if tag == "PK"
                    else f'<FONT COLOR="#2563eb"><B>{tag}</B></FONT>' if tag else "")
        name_cell = f"<U>{escape(name)}</U>" if tag == "PK" else escape(name)
        out.append(f'<TR><TD ALIGN="LEFT" WIDTH="22">{tag_cell}</TD><TD ALIGN="LEFT">{name_cell}</TD>'
                   f'<TD WIDTH="12"></TD><TD ALIGN="RIGHT"><FONT COLOR="#6b7280" POINT-SIZE="9">{escape(dtype.lower())}</FONT></TD></TR>')
    if hidden > 0:
        out.append(f'<TR><TD COLSPAN="4" ALIGN="LEFT"><FONT COLOR="#9ca3af" POINT-SIZE="9">'
                   f'+ {hidden} more columns</FONT></TD></TR>')
    out.append("</TABLE>>")
    return "".join(out)


def main():
    cols, pks, fks, uniq_single = read_csv()
    placed = [t for a in AREAS for t in a[3]]
    assert sorted(placed) == sorted(cols), set(placed) ^ set(cols)
    area_of = {t: i for i, a in enumerate(AREAS) for t in a[3]}
    fk_cols = {}
    for child, col, parent, _ in fks:
        fk_cols.setdefault(child, set()).add(col)

    lines = ["// Generated by generate_main.py from hbopams_erd.csv. Do not edit by hand.",
             "digraph HBOPAMS {",
             '  graph [rankdir=TB, newrank=true, splines=spline, nodesep=0.3, ranksep=0.7, pad=0.4, bgcolor="white",',
             '         fontname="Helvetica", fontsize=26, labelloc=t,',
             f'         label=<<B>HBOPAMS: entity relationship diagram</B><BR/><FONT POINT-SIZE="15" COLOR="#4b5563">'
             f'{len(cols)} tables, {len(fks)} foreign keys, Oracle 21c. '
             'PK = primary key, FK = foreign key. Dark line = business relationship, light dashed line = '
             '"who did it" or "which data load", green dotted arrow = raw rows cleaned by PL/SQL (data flow).</FONT>>];',
             '  node [shape=plain, fontname="Helvetica", fontsize=11];',
             '  edge [fontname="Helvetica", fontsize=10, color="#374151", penwidth=1.4, dir=both];']
    for i, (title, colour, bg, tables) in enumerate(AREAS):
        lines.append(f"  subgraph cluster_{i} {{")
        lines.append(f'    label=<<B>{escape(title)}</B>>; fontsize=16; fontcolor="{colour}"; style="rounded,filled"; '
                     f'fillcolor="{bg}"; color="{colour}"; penwidth=2; margin=16;')
        for t in tables:
            lines.append(f"    {t} [label={node(t, colour, cols, pks, fk_cols.get(t, set()))}];")
        lines.append("  }")

    for child, col, parent, nullable in fks:
        one_side = "teeodot" if nullable else "teetee"           # parent side: zero-or-one / exactly one
        many_side = "teeodot" if (child, col) in uniq_single else "crowodot"  # child side
        support = parent in SUPPORT_PARENTS and (child, col) not in SUPPORT_KEEP
        verb = VERBS.get((child, col), "")
        if support:
            attrs = ('color="#c4c4c4", style=dashed, penwidth=0.9, constraint=false, '
                     f'arrowtail={one_side}, arrowhead={many_side}')
        else:
            attrs = (f'label="{verb}", fontcolor="#111827", arrowtail={one_side}, arrowhead={many_side}')
            if area_of[child] != area_of[parent]:   # a line between two areas does not move the areas
                attrs += ", constraint=false"
        lines.append(f"  {parent} -> {child} [{attrs}];")
    # The four areas start on the same row (Graphviz places them left to right as numbered).
    lines.append('  { rank=same; DEPARTMENTS; STAFF; DATA_LOAD_RUNS; STG_KAGGLE_PATIENTS; }')
    for raw, clean in CLEANED_INTO:
        lines.append(f'  {raw} -> {clean} [dir=forward, arrowhead=vee, style=dotted, color="#059669", penwidth=2, '
                     f'label="cleaned by PL/SQL", fontcolor="#059669"];')
    lines.append("}")
    (HERE / "erd_main.dot").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"{len(cols)} tables, {len(fks)} foreign keys -> erd_main.dot")


if __name__ == "__main__":
    main()
