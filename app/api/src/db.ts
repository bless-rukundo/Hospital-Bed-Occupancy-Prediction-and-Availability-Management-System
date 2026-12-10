// Oracle connection helpers.
// query()  : runs a SELECT and returns rows with lower-case keys.
// callPlsql(): runs a PL/SQL block (a package call), COMMITs if it works, ROLLBACKs if Oracle raises an error.
import "dotenv/config";
import oracledb from "oracledb";

oracledb.outFormat = oracledb.OUT_FORMAT_OBJECT;
oracledb.fetchAsString = [oracledb.CLOB];

let pool: oracledb.Pool | undefined;

export async function openPool(): Promise<void> {
  pool = await oracledb.createPool({
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    connectString: process.env.DB_CONNECT,
    poolMin: 1,
    poolMax: 8,   // the dashboard loads 7 charts at once
  });
}

function getPool(): oracledb.Pool {
  if (!pool) throw new Error("Database pool is not open");
  return pool;
}

type Row = Record<string, unknown>;

function lowerKeys(row: Row): Row {
  const out: Row = {};
  for (const [key, value] of Object.entries(row)) out[key.toLowerCase()] = value;
  return out;
}

export async function query(sql: string, binds: oracledb.BindParameters = {}): Promise<Row[]> {
  const connection = await getPool().getConnection();
  try {
    const result = await connection.execute<Row>(sql, binds);
    return (result.rows ?? []).map(lowerKeys);
  } finally {
    await connection.close();
  }
}

// For the chatbot: the SELECT runs inside a READ ONLY transaction, so Oracle refuses any change,
// and it is stopped after 10 seconds.
export async function queryReadOnly(sql: string): Promise<Row[]> {
  const connection = await getPool().getConnection();
  try {
    connection.callTimeout = 10_000;
    await connection.execute("SET TRANSACTION READ ONLY");
    const result = await connection.execute<Row>(sql);
    return (result.rows ?? []).map(lowerKeys);
  } finally {
    await connection.rollback();   // ends the read-only transaction
    await connection.close();
  }
}

export async function callPlsql(block: string, binds: oracledb.BindParameters = {}): Promise<Row> {
  const connection = await getPool().getConnection();
  try {
    const result = await connection.execute(block, binds);
    await connection.commit();
    return (result.outBinds ?? {}) as Row;
  } catch (error) {
    await connection.rollback();
    throw error;
  } finally {
    await connection.close();
  }
}

// Number OUT parameter, e.g. the id of a new patient.
export const OUT_NUMBER = { dir: oracledb.BIND_OUT, type: oracledb.NUMBER };
