// Checks for the chatbot SQL guard. Run: npm test   (no database or AI key needed)
import assert from "node:assert/strict";
import { checkSql } from "./sqlGuard.js";

// Tables that are not approved, and the column names of the approved views. HOSPITALS is both a
// table and a column of v_q2: allowed as a column, refused as a table.
const others = new Set(["PATIENTS", "APP_USERS", "AUDIT_LOG", "ADMISSIONS", "HOSPITALS", "STG_REM20"]);
const columns = new Set(["STAT_YEAR", "HOSPITALS", "OCCUPANCY_PCT", "DEPARTMENT_NAME", "AVAILABLE_BEDS"]);

const allowed = [
  "SELECT department_name, available_beds FROM v_bed_summary",
  "select * from V_Q1_TOP_OCCUPANCY_12M where occupancy_rank <= 5;",
  "WITH t AS (SELECT stat_year, occupancy_pct FROM v_q2_yearly_occupancy) SELECT * FROM t",
  "SELECT stat_year, hospitals FROM v_q2_yearly_occupancy",   // "hospitals" here is a column of the view
];
const refused: [string, string][] = [
  ["DELETE FROM v_bed_summary", "Only SELECT"],
  ["SELECT * FROM v_bed_summary; DROP TABLE patients", "one statement"],
  ["SELECT * FROM patients", "approved views"],
  ["SELECT * FROM v_bed_summary, app_users", "APP_USERS"],
  ["SELECT * FROM v_bed_summary FOR UPDATE", "change data"],
  ["SELECT * FROM v_bed_summary -- hi", "Comments"],
  ["SELECT * FROM v_bed_summary@otherdb", "Database links"],
  ["SELECT dbms_random.value FROM v_bed_summary", "System packages"],
  ["SELECT 1 FROM dual", "System packages"],
  ["SELECT * FROM user_tables", "approved view"],
  ["SELECT * FROM hospitals JOIN v_bed_summary ON 1 = 1", "HOSPITALS"],
  ["SELECT * FROM v_bed_summary b, hospitals h", "HOSPITALS"],
];

for (const sql of allowed) {
  const result = checkSql(sql, others, columns);
  assert.equal(result.ok, true, `should be allowed: ${sql}`);
}
for (const [sql, why] of refused) {
  const result = checkSql(sql, others, columns);
  assert.equal(result.ok, false, `should be refused: ${sql}`);
  if (!result.ok) assert.match(result.reason, new RegExp(why, "i"), `wrong reason for: ${sql}`);
}
console.log(`SQL guard: ${allowed.length} allowed and ${refused.length} refused queries behave correctly.`);
