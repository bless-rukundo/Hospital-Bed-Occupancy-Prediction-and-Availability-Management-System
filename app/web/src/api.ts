// Calls to the HBOPAMS API (app/api).
// After login the API gives a session token; it is kept for this browser tab (sessionStorage,
// so closing the tab logs out) and sent with every call as "Authorization: Bearer <token>".
// When Oracle refuses an action, the API answers { error: "ORA-2xxxx: ..." } and we throw it,
// so the page can show the exact rule that stopped the action.

export type Row = Record<string, string | number | null>;
export type Me = { user_id: number; username: string; full_name: string; roles: string };

const TOKEN_KEY = "hbopams-token";
let token: string | null = (() => {
  try {
    return sessionStorage.getItem(TOKEN_KEY);
  } catch {
    return null;
  }
})();

function saveToken(value: string | null) {
  token = value;
  try {
    if (value) sessionStorage.setItem(TOKEN_KEY, value);
    else sessionStorage.removeItem(TOKEN_KEY);
  } catch {
    // storage blocked: the login lasts until the page is reloaded
  }
}

export const hasToken = () => token !== null;

// Called when the API says the session is no longer valid (logged out, expired, deactivated, locked).
let onSessionEnded: (message: string) => void = () => {};
export function whenSessionEnds(callback: (message: string) => void) {
  onSessionEnded = callback;
}

function headers(json = false): Record<string, string> {
  const h: Record<string, string> = {};
  if (json) h["content-type"] = "application/json";
  if (token) h.authorization = `Bearer ${token}`;
  return h;
}

async function handle<T>(response: Response): Promise<T> {
  const body = await response.json();
  if (response.status === 401 && token) {
    saveToken(null);
    onSessionEnded(body.error ?? "Please log in again.");
  }
  if (!response.ok) throw new Error(body.error ?? `HTTP ${response.status}`);
  return body as T;
}

export async function getData(path: string): Promise<Row[]> {
  return handle<Row[]>(await fetch(`/api/${path}`, { headers: headers() }));
}

// The answer to an action: Oracle's message, the new row's id, and sometimes more (e.g. the forecast).
export type ActionAnswer = { message: string; id?: number } & Row;

export async function postAction(path: string, body: object = {}): Promise<ActionAnswer> {
  const response = await fetch(`/api/${path}`, { method: "POST", headers: headers(true), body: JSON.stringify(body) });
  return handle<ActionAnswer>(response);
}

export async function postJson<T>(path: string, body: object): Promise<T> {
  const response = await fetch(`/api/${path}`, { method: "POST", headers: headers(true), body: JSON.stringify(body) });
  return handle<T>(response);
}

export async function login(username: string, password: string): Promise<Me> {
  const response = await fetch("/api/login", {
    method: "POST", headers: headers(true), body: JSON.stringify({ username, password }),
  });
  const body = await response.json();
  if (!response.ok) throw new Error(body.error ?? `HTTP ${response.status}`);
  saveToken(body.token);
  return body.user as Me;
}

export async function logout(): Promise<void> {
  try {
    await fetch("/api/logout", { method: "POST", headers: headers() });
  } finally {
    saveToken(null);
  }
}

export async function currentUser(): Promise<Me> {
  return handle<Me>(await fetch("/api/me", { headers: headers() }));
}

// Which pages and which work each role gets. Oracle still checks every action itself;
// this only decides what is shown, so nobody sees buttons they are not allowed to use.
export type Role = "RECEPTIONIST" | "NURSE" | "DOCTOR" | "ADMINISTRATOR";
export const hasRole = (me: Me | null, ...roles: Role[]) =>
  !!me && me.roles.split(",").map((r) => r.trim()).some((r) => roles.includes(r as Role));
