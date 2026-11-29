// Small shared building blocks used by every page.
import { useCallback, useEffect, useState, type ReactNode } from "react";
import { getData, postAction, type Row } from "./api";

export function Card({ title, children, note }: { title: string; children: ReactNode; note?: string }) {
  return (
    <section className="rounded-lg border border-black/10 bg-white p-4">
      <h2 className="text-base font-semibold">{title}</h2>
      {note && <p className="mb-3 text-sm text-[#666666]">{note}</p>}
      <div className={note ? "" : "mt-3"}>{children}</div>
    </section>
  );
}

// Green box when an action worked, red box with the Oracle message when it was refused.
export type Result = { ok: boolean; text: string } | null;

export function ResultBox({ result }: { result: Result }) {
  if (!result) return null;
  return (
    <div
      role="status"
      className={`mb-4 rounded-md border px-4 py-3 text-sm ${
        result.ok ? "border-green-300 bg-green-50 text-[#006c10]" : "border-red-300 bg-red-50 text-red-800"
      }`}
    >
      <strong>{result.ok ? "✓ Done: " : "✕ Refused by Oracle: "}</strong>
      {result.text}
    </div>
  );
}

// Runs a POST action and reports the result. onDone reloads the page data.
export function useAction(onDone: () => void) {
  const [result, setResult] = useState<Result>(null);
  const run = async (path: string, body: object = {}) => {
    try {
      const answer = await postAction(path, body);
      setResult({ ok: true, text: answer.message });
    } catch (error) {
      setResult({ ok: false, text: (error as Error).message });
    }
    onDone();
  };
  return { result, run };
}

// Loads one or more GET routes; reload() fetches them again.
export function useData(paths: string[]) {
  const [data, setData] = useState<Record<string, Row[]>>({});
  const [error, setError] = useState<string | null>(null);
  const key = paths.join("|");
  const reload = useCallback(() => {
    Promise.all(paths.map((p) => getData(p)))
      .then((lists) => {
        setData(Object.fromEntries(paths.map((p, i) => [p, lists[i]])));
        setError(null);
      })
      .catch((e: Error) => setError(e.message));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);
  useEffect(reload, [reload]);
  return { data, error, reload };
}

export function Button({ children, onClick, kind = "primary", type = "button" }: {
  children: ReactNode; onClick?: () => void; kind?: "primary" | "plain"; type?: "button" | "submit";
}) {
  const style = kind === "primary"
    ? "bg-[#1757ac] text-white hover:bg-[#0f4a96]"
    : "border border-black/15 bg-white hover:bg-black/5";
  return (
    <button type={type} onClick={onClick} className={`rounded-md px-3 py-1.5 text-sm font-medium ${style}`}>
      {children}
    </button>
  );
}

export const inputStyle = "w-full rounded-md border border-black/15 px-2 py-1.5 text-sm";

export function Field({ label, children }: { label: string; children: ReactNode }) {
  return (
    <label className="block text-sm">
      <span className="mb-1 block text-[#666666]">{label}</span>
      {children}
    </label>
  );
}

// A simple table: columns = [key, heading].
export function Table({ rows, columns }: { rows: Row[]; columns: [string, string][] }) {
  if (rows.length === 0) return <p className="text-sm text-[#666666]">Nothing to show.</p>;
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-left text-sm">
        <thead>
          <tr className="border-b border-black/10 text-[#666666]">
            {columns.map(([key, heading]) => <th key={key} className="py-1.5 pr-3 font-medium">{heading}</th>)}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, i) => (
            <tr key={i} className="border-b border-black/5 tabular-nums">
              {columns.map(([key]) => (
                <td key={key} className={`py-1.5 pr-3 ${isDate(row[key]) ? "whitespace-nowrap" : ""}`}>{format(row[key])}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

const isDate = (value: unknown) => typeof value === "string" && /^\d{4}-\d{2}-\d{2}T/.test(value);

// Dates from Oracle arrive as ISO text; show them as "2026-11-29 16:41".
export function format(value: string | number | null): string {
  if (value === null || value === undefined) return "—";
  if (typeof value === "string" && /^\d{4}-\d{2}-\d{2}T/.test(value)) {
    return new Date(value).toLocaleString("sv-SE").slice(0, 16);
  }
  return String(value);
}
