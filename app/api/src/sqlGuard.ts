// Safety checks for the SQL that the chatbot wants to run. The query is refused unless it is
// ONE plain SELECT that reads ONLY the approved reporting views. (Oracle adds a second lock:
// the query runs in a READ ONLY transaction, so even a missed write would be refused.)

// The only objects the chatbot may read: aggregated reporting views, no patient names.
export const APPROVED_VIEWS: Record<string, string> = {
  V_BED_SUMMARY: "Live beds per department: total, available, occupied, cleaning, maintenance, occupancy % and alert threshold %.",
  V_ROOM_SUMMARY: "Live beds per room: room number, department, total, free, occupied, cleaning beds, the reminder threshold (low_beds_threshold) and room_state (OK, ALMOST_FULL, FULL).",
  V_OPEN_ALERTS: "Alerts that are OPEN now, raised by the triggers: department, room (room alerts only), alert_type (HIGH_OCCUPANCY, FORECAST_CAPACITY, ROOM_ALMOST_FULL, ROOM_FULL), occupancy % and the alert message.",
  V_REM20_MONTHLY: "Chile REM-20 data, one row per hospital ward per month (2014-2026): beds, occupancy %, stays, discharges, deaths, mortality %, quality flag.",
  V_NATIONAL_MONTHLY_OCCUPANCY: "National average occupancy % per month and care level.",
  V_Q1_TOP_OCCUPANCY_12M: "Q1: wards ranked by average occupancy over the last 12 months (occupancy_rank 1 = highest).",
  V_Q2_YEARLY_OCCUPANCY: "Q2: occupancy %, discharges and mortality % per year and care level (complete_year = 'Y' when all 12 months exist).",
  V_Q3_OVER_CAPACITY: "Q3: per ward, how many reported months were over 100% occupancy.",
  V_Q4_WARD_TYPE_OUTCOMES: "Q4: per year and ward type: discharges, deaths, mortality %, average length of stay, occupancy %.",
  V_Q5_OCCUPANCY_FORECAST: "Q5: next-month occupancy forecast per ward; predicted_high_occupancy = 'Y' when high.",
  V_FORECAST_METHOD_COMPARISON: "Accuracy of the two forecast methods (MAE, RMSE, % within 5 points) on the backtest year.",
  V_KAGGLE_SERVICE_DEMAND: "Kaggle hospital data per service: weeks, beds, patients requested/admitted/refused, refusal %, satisfaction, staff morale.",
};

const FORBIDDEN = /\b(INSERT|UPDATE|DELETE|MERGE|UPSERT|DROP|ALTER|CREATE|GRANT|REVOKE|TRUNCATE|RENAME|COMMENT|EXEC|EXECUTE|BEGIN|DECLARE|CALL|COMMIT|ROLLBACK|SAVEPOINT|LOCK|FOR\s+UPDATE)\b/i;

export type GuardResult = { ok: true; sql: string } | { ok: false; reason: string };

// otherObjects: names of every table/view in the schema that is NOT approved (e.g. PATIENTS).
// approvedColumns: column names of the approved views. A few are also table names (v_q2 has a
// column "hospitals", and HOSPITALS is a table): such a name is allowed as a column, never as a table.
export function checkSql(raw: string, otherObjects: Set<string>, approvedColumns: Set<string>): GuardResult {
  const sql = raw.trim().replace(/;\s*$/, "");          // one trailing ";" is harmless, remove it

  if (sql.length === 0) return { ok: false, reason: "The query is empty." };
  if (sql.length > 4000) return { ok: false, reason: "The query is too long." };
  if (sql.includes(";")) return { ok: false, reason: "Only one statement is allowed." };
  if (/--|\/\*/.test(sql)) return { ok: false, reason: "Comments are not allowed in the query." };
  if (sql.includes("@")) return { ok: false, reason: "Database links are not allowed." };
  if (!/^(SELECT|WITH)\b/i.test(sql)) return { ok: false, reason: "Only SELECT queries are allowed." };
  if (FORBIDDEN.test(sql)) return { ok: false, reason: "The query contains a command that could change data." };
  if (/\b(DBMS_|UTL_|SYS\.|DUAL\b)/i.test(sql)) return { ok: false, reason: "System packages are not allowed." };

  // Every word that is the name of a non-approved table or view is refused (PATIENTS, APP_USERS, ...).
  const upper = sql.toUpperCase();
  const words = upper.match(/[A-Z_][A-Z0-9_$#]*/g) ?? [];
  const blocked = words.find((w) => otherObjects.has(w) && !approvedColumns.has(w));
  if (blocked) return { ok: false, reason: `The table ${blocked} is not one of the approved views.` };

  // A name that is both a column and a table may not be used as a table:
  // after FROM / JOIN, or in a comma list after FROM ("FROM v_bed_summary, hospitals").
  for (const name of otherObjects) {
    if (!approvedColumns.has(name)) continue;
    const asTable = new RegExp(
      String.raw`\b(FROM|JOIN)\s+${name}\b|\bFROM\s+[\w$#]+(\s+[\w$#]+)?(\s*,\s*[\w$#]+(\s+[\w$#]+)?)*\s*,\s*${name}\b`);
    if (asTable.test(upper)) return { ok: false, reason: `The table ${name} is not one of the approved views.` };
  }

  // The query must read at least one approved view.
  if (!words.some((w) => w in APPROVED_VIEWS)) {
    return { ok: false, reason: "The query does not read any approved view." };
  }
  return { ok: true, sql };
}
