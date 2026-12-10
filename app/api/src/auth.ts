// Login and access control for the API.
//
// POST /api/login   username + password -> Oracle (pkg_security.login) checks them.
//                   The API makes a random token; Oracle keeps only its hash.
// POST /api/logout  ends the session in Oracle.
// GET  /api/me      who is logged in (used when the page is reloaded).
//
// requireLogin       every route after it needs "Authorization: Bearer <token>".
//                    Oracle (pkg_security.session_user_id) says whose token it is, or refuses it
//                    (ended, expired, user inactive or locked) -> 401.
// allowRoles(...)    only these roles may read the route -> 403 for anyone else.
//
// Every CHANGE is still checked again by Oracle itself (pkg_security.assert_role), so the
// business rules never depend on this file alone.
import { randomBytes } from "node:crypto";
import { Router, type NextFunction, type Request, type Response } from "express";
import { callPlsql, query } from "./db.js";
import oracledb from "oracledb";

export type Role = "RECEPTIONIST" | "NURSE" | "DOCTOR" | "ADMINISTRATOR";

// The logged-in user, put on the request by requireLogin.
export type SessionUser = { userId: number; staffId: number | null; username: string; roles: Role[] };
declare module "express-serve-static-core" {
  interface Request {
    user?: SessionUser;
  }
}

export const auth = Router();

function tokenOf(req: Request): string | null {
  const header = req.header("authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(header);
  return match ? match[1] : null;
}

async function loadUser(userId: number): Promise<SessionUser & { fullName: string }> {
  const rows = await query(`
    SELECT u.user_id, u.staff_id, u.username, s.first_name || ' ' || s.last_name AS full_name,
           (SELECT LISTAGG(r.role_name, ',') WITHIN GROUP (ORDER BY r.role_name)
              FROM user_roles r WHERE r.user_id = u.user_id) AS roles
      FROM app_users u LEFT JOIN staff s ON s.staff_id = u.staff_id
     WHERE u.user_id = :id`, { id: userId });
  const r = rows[0];
  return {
    userId,
    staffId: (r?.staff_id as number | null) ?? null,
    username: String(r?.username ?? ""),
    fullName: String(r?.full_name ?? ""),
    roles: String(r?.roles ?? "").split(",").filter(Boolean) as Role[],
  };
}

// What the web app gets about the logged-in user (never the password hash).
const publicUser = (u: SessionUser & { fullName: string }) => ({
  user_id: u.userId, username: u.username, full_name: u.fullName, roles: u.roles.join(", "),
});

auth.post("/login", async (req, res) => {
  const username = String(req.body?.username ?? "").trim();
  const password = String(req.body?.password ?? "");
  if (!username || !password) {
    res.status(400).json({ error: "Please enter your username and password." });
    return;
  }
  const token = randomBytes(32).toString("hex");   // 64 random hex characters
  // login never raises for a wrong password: it records the failure (counter, lock, audit)
  // and returns the reason, and callPlsql COMMITs so the failure is kept.
  const out = await callPlsql(
    `BEGIN pkg_security.login(:username, :password, :token, :userId, :error); END;`,
    { username, password, token,
      userId: { dir: oracledb.BIND_OUT, type: oracledb.NUMBER },
      error: { dir: oracledb.BIND_OUT, type: oracledb.STRING, maxSize: 400 } });
  if (out.userId == null) {
    res.status(401).json({ error: String(out.error ?? "Login refused.") });
    return;
  }
  res.json({ token, user: publicUser(await loadUser(Number(out.userId))) });
});

auth.post("/logout", async (req, res) => {
  const token = tokenOf(req);
  if (token) await callPlsql(`BEGIN pkg_security.logout(:token); END;`, { token });
  res.json({ message: "Logged out" });
});

export async function requireLogin(req: Request, res: Response, next: NextFunction) {
  const token = tokenOf(req);
  if (!token) {
    res.status(401).json({ error: "Please log in first." });
    return;
  }
  try {
    const rows = await query(`SELECT pkg_security.session_user_id(:token) AS user_id FROM dual`, { token });
    req.user = await loadUser(Number(rows[0].user_id));
    next();
  } catch (error) {
    // ORA-20026 (session ended / expired) or ORA-20028 (bad token): the user must log in again.
    const message = (error as Error).message.split("\n")[0];
    res.status(401).json({ error: message });
  }
}

export function allowRoles(...roles: Role[]) {
  return (req: Request, res: Response, next: NextFunction) => {
    if (req.user?.roles.some((r) => roles.includes(r))) {
      next();
      return;
    }
    res.status(403).json({ error: `Access denied: this page needs the role ${roles.join(" or ")}.` });
  };
}

// Registered after requireLogin in server.ts.
export const me = Router();
me.get("/me", async (req, res) => {
  res.json(publicUser(await loadUser(req.user!.userId)));
});
