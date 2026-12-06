// Calls to the HBOPAMS API (app/api). The acting user is sent in the x-user-id header.
// When Oracle refuses an action, the API answers { error: "ORA-2xxxx: ..." } and we throw it,
// so the page can show the exact rule that stopped the action.

export type Row = Record<string, string | number | null>;

let currentUserId: number | null = null;
export function setCurrentUser(id: number | null) {
  currentUserId = id;
}

async function handle<T>(response: Response): Promise<T> {
  const body = await response.json();
  if (!response.ok) throw new Error(body.error ?? `HTTP ${response.status}`);
  return body as T;
}

export async function getData(path: string): Promise<Row[]> {
  return handle<Row[]>(await fetch(`/api/${path}`));
}

export async function postAction(path: string, body: object = {}): Promise<{ message: string; id?: number }> {
  const response = await fetch(`/api/${path}`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      "x-user-id": String(currentUserId ?? ""),
    },
    body: JSON.stringify(body),
  });
  return handle<{ message: string; id?: number }>(response);
}
