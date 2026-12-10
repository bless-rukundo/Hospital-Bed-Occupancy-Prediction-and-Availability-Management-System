// Small shared building blocks used by every page. Colours are the tokens from index.css
// (bg-surface, text-muted, ...), so everything follows the light / dark switch.
import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import { getData, postAction, type ActionAnswer, type Row } from "./api";
import { useT } from "./i18n";

export function Card({ title, children, note, role, right }: {
  title: string; children: ReactNode; note?: string; role?: string; right?: ReactNode;
}) {
  return (
    <section className="fade-in rounded-xl border border-line bg-surface p-4 shadow-sm">
      <div className="flex flex-wrap items-start gap-2">
        <div className="mr-auto">
          <h2 className="flex flex-wrap items-center gap-2 text-base font-semibold">
            {title}
            {role && <Badge>{role}</Badge>}
          </h2>
          {note && <p className="mt-0.5 text-sm text-muted">{note}</p>}
        </div>
        {right}
      </div>
      <div className="mt-3">{children}</div>
    </section>
  );
}

// A small label, e.g. the role that may use a form ("Nurse").
export function Badge({ children, tone = "accent" }: { children: ReactNode; tone?: "accent" | "ok" | "bad" | "warn" | "plain" }) {
  const style = {
    accent: "bg-accent-soft text-accent-text",
    ok: "bg-ok-bg text-ok-ink",
    bad: "bg-bad-bg text-bad-ink",
    warn: "bg-warn-bg text-warn-ink",
    plain: "bg-surface-2 text-muted",
  }[tone];
  return <span className={`whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-medium ${style}`}>{children}</span>;
}

// A number with a label, for the summary rows at the top of a page.
export function StatTile({ label, value, hint, tone }: { label: string; value: ReactNode; hint?: string; tone?: string }) {
  return (
    <div className="fade-in rounded-xl border border-line bg-surface p-3 shadow-sm">
      <p className="text-xs uppercase tracking-wide text-muted">{label}</p>
      <p className={`mt-1 text-2xl font-semibold tabular-nums ${tone ?? ""}`}>{value}</p>
      {hint && <p className="mt-0.5 text-xs text-muted">{hint}</p>}
    </div>
  );
}

// "How does this page work?" — a short guide the user can open and close.
export function HowItWorks({ title, children }: { title?: string; children: ReactNode }) {
  const { t } = useT();
  return (
    <details className="group fade-in rounded-xl border border-line bg-accent-soft/60 px-4 py-3 text-sm">
      <summary className="cursor-pointer list-none font-medium text-accent-text">
        <span className="mr-1 inline-block transition-transform group-open:rotate-90">▸</span>
        {title ?? t("ui.howItWorks")}
      </summary>
      <div className="mt-2 space-y-1 text-ink">{children}</div>
    </details>
  );
}

// Green box when an action worked, red box with the Oracle message when it was refused.
export type Result = { ok: boolean; text: string } | null;

// The answer to an action (accepted or refused by Oracle), shown as a pop-up at the top of the
// screen, under the top bar, wherever the page is scrolled. It closes by itself after 4 seconds
// (the thin bar shows the time left) or with ✕. Colours and texts are the usual green / red ones.
const RESULT_SECONDS = 4;

export function ResultBox({ result, onClose }: { result: Result; onClose?: () => void }) {
  const { t } = useT();
  // The latest onClose is kept in a ref, so the page re-drawing (e.g. reloading its data after
  // the action) does not restart the 4 seconds; only a new message does.
  const close = useRef(onClose);
  close.current = onClose;
  useEffect(() => {
    if (!result) return;
    const timer = setTimeout(() => close.current?.(), RESULT_SECONDS * 1000);
    return () => clearTimeout(timer);
  }, [result]);
  if (!result) return null;
  return (
    <div className="pointer-events-none fixed inset-x-0 top-20 z-50 flex justify-center px-4">
      <div role={result.ok ? "status" : "alert"}
        className={`toast-in pointer-events-auto relative flex w-full max-w-xl items-start gap-3 overflow-hidden rounded-xl border px-4 py-3 text-sm shadow-xl ${
          result.ok ? "border-ok-line bg-ok-bg text-ok-ink" : "border-bad-line bg-bad-bg text-bad-ink"
        }`}>
        <span className="mr-auto">
          <strong>{result.ok ? t("ui.done") : t("ui.refused")}</strong>
          {result.text}
          {!result.ok && (
            <span className="mt-1 block text-xs opacity-80">
              {t("ui.oracleNote")}
            </span>
          )}
        </span>
        {onClose && (
          <button onClick={onClose} aria-label={t("ui.closeMessage")} className="rounded px-1 opacity-70 hover:opacity-100">✕</button>
        )}
        {/* Time left before the message closes. key: restarts for every new message. */}
        <span key={result.text + String(result.ok)} aria-hidden
          className="toast-timer absolute bottom-0 left-0 h-1 bg-current opacity-30"
          style={{ animationDuration: `${RESULT_SECONDS}s` }} />
      </div>
    </div>
  );
}

// Runs a POST action and reports the result. onDone reloads the page data.
// done(id) gives the success text in the chosen language; Oracle's refusal messages are shown as Oracle wrote them.
export function useAction(onDone: () => void) {
  const [result, setResult] = useState<Result>(null);
  const [busy, setBusy] = useState(false);
  const run = async (path: string, body: object = {}, done?: (id: number | undefined, answer: ActionAnswer) => string) => {
    setBusy(true);
    try {
      const answer = await postAction(path, body);
      setResult({ ok: true, text: done ? done(answer.id, answer) : answer.message });
    } catch (error) {
      setResult({ ok: false, text: (error as Error).message });
    }
    setBusy(false);
    onDone();
  };
  return { result, run, busy, clear: () => setResult(null) };
}

// Loads one or more GET routes; reload() fetches them again.
export function useData(paths: string[]) {
  const [data, setData] = useState<Record<string, Row[]>>({});
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const key = paths.join("|");
  const reload = useCallback(() => {
    Promise.all(paths.map((p) => getData(p)))
      .then((lists) => {
        setData(Object.fromEntries(paths.map((p, i) => [p, lists[i]])));
        setError(null);
      })
      .catch((e: Error) => setError(e.message))
      .finally(() => setLoading(false));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);
  useEffect(reload, [reload]);
  return { data, error, loading, reload };
}

export function Button({ children, onClick, kind = "primary", type = "button", disabled, title }: {
  children: ReactNode; onClick?: () => void; kind?: "primary" | "plain" | "danger"; type?: "button" | "submit";
  disabled?: boolean; title?: string;
}) {
  const style = {
    primary: "bg-accent text-white hover:bg-accent-hover",
    plain: "border border-line bg-surface text-ink hover:bg-surface-2",
    danger: "border border-bad-line bg-bad-bg text-bad-ink hover:opacity-90",
  }[kind];
  return (
    <button type={type} onClick={onClick} disabled={disabled} title={title}
      className={`shrink-0 whitespace-nowrap rounded-lg px-3 py-1.5 text-sm font-medium transition active:scale-[0.97] disabled:cursor-not-allowed disabled:opacity-50 ${style}`}>
      {children}
    </button>
  );
}

export const inputStyle =
  "w-full rounded-lg border border-line bg-surface px-3 py-2 text-sm text-ink outline-none transition " +
  "focus:border-accent focus:ring-2 focus:ring-accent/25";

export function Field({ label, children, hint }: { label: string; children: ReactNode; hint?: string }) {
  return (
    <label className="block text-sm">
      <span className="mb-1 block text-muted">{label}</span>
      {children}
      {hint && <span className="mt-0.5 block text-xs text-muted">{hint}</span>}
    </label>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="rounded-lg border border-dashed border-line px-3 py-4 text-center text-sm text-muted">{children}</p>;
}

// A simple table: columns = [key, heading]. With search=true a filter box is shown above it.
export function Table({ rows, columns, search = false }: { rows: Row[]; columns: [string, string][]; search?: boolean }) {
  const { t } = useT();
  const [filter, setFilter] = useState("");
  const shown = filter.trim() === "" ? rows
    : rows.filter((r) => columns.some(([key]) => format(r[key]).toLowerCase().includes(filter.trim().toLowerCase())));
  return (
    <div>
      {search && rows.length > 0 && (
        <div className="mb-2 flex items-center gap-2">
          <input value={filter} onChange={(e) => setFilter(e.target.value)} placeholder={t("ui.searchTable")}
            className={`${inputStyle} max-w-xs`} />
          <span className="text-xs text-muted">{t("ui.rowsShown", { shown: shown.length, total: rows.length })}</span>
        </div>
      )}
      {shown.length === 0 ? <Empty>{t("ui.nothingToShow")}</Empty> : (
        <div className="overflow-x-auto rounded-lg border border-line">
          <table className="w-full text-left text-sm">
            <thead className="bg-surface-2">
              <tr className="text-muted">
                {columns.map(([key, heading]) => <th key={key} className="px-3 py-2 font-medium">{heading}</th>)}
              </tr>
            </thead>
            <tbody>
              {shown.map((row, i) => (
                <tr key={i} className="border-t border-line tabular-nums transition-colors hover:bg-surface-2">
                  {columns.map(([key]) => (
                    <td key={key} className={`px-3 py-2 ${isDate(row[key]) ? "whitespace-nowrap" : ""}`}>{format(row[key])}</td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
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
