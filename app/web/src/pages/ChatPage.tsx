// "Ask the system": a chat with the HBOPAMS assistant. Data answers come from the approved reporting
// views (run read-only in Oracle); the SQL and rows are shown under each data answer.
import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent } from "react";
import type { Row } from "../api";
import { useT } from "../i18n";
import type { Key } from "../locales/en";
import { Table } from "../ui";

type Message =
  | { role: "user"; text: string; at: Date }
  | { role: "assistant"; text: string; kind: string; sql: string | null; rows: Row[]; at: Date };

// Starter questions shown as cards on the welcome screen and as chips during the chat.
const starters: { icon: string; title: Key; question: Key }[] = [
  { icon: "👋", title: "chat.cat1", question: "chat.example1" },
  { icon: "🛏️", title: "chat.cat2", question: "chat.example3" },
  { icon: "⚠️", title: "chat.cat3", question: "chat.example6" },
  { icon: "📈", title: "chat.cat4", question: "chat.example4" },
  { icon: "🔮", title: "chat.cat5", question: "chat.example5" },
  { icon: "💡", title: "chat.cat6", question: "chat.example2" },
];
const MAX = 500;

function Avatar() {
  return (
    <span aria-hidden className="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-gradient-to-br from-accent to-sky-500 text-sm text-white shadow-sm">
      ✦
    </span>
  );
}

const time = (d: Date) => d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });

// The query and its rows, behind a "How this answer was found" toggle.
function Evidence({ sql, rows }: { sql: string; rows: Row[] }) {
  const { t } = useT();
  return (
    <details className="group mt-3 rounded-xl border border-line bg-surface-2/70">
      <summary className="flex cursor-pointer list-none items-center gap-2 px-3 py-2 text-xs font-medium text-muted hover:text-ink">
        <span className="transition-transform group-open:rotate-90">▸</span>
        {t("chat.how")}
        <span className="ml-auto rounded-full bg-surface px-2 py-0.5 text-[11px] tabular-nums">{t("chat.rows", { n: rows.length })}</span>
      </summary>
      <div className="space-y-2 px-3 pb-3">
        <p className="text-[11px] uppercase tracking-wide text-muted">{t("chat.sqlLabel")}</p>
        <pre className="overflow-x-auto rounded-lg bg-slate-900 p-3 text-xs leading-relaxed text-slate-100"><code>{sql}</code></pre>
        {rows.length > 0 && <Table rows={rows} columns={Object.keys(rows[0]).map((k) => [k, k] as [string, string])} />}
      </div>
    </details>
  );
}

function CopyButton({ text }: { text: string }) {
  const { t } = useT();
  const [done, setDone] = useState(false);
  return (
    <button type="button" aria-label={t("chat.copy")}
      onClick={() => navigator.clipboard?.writeText(text).then(() => { setDone(true); setTimeout(() => setDone(false), 1500); })}
      className="rounded-md px-1.5 py-0.5 text-[11px] text-muted opacity-0 transition hover:bg-surface-2 hover:text-ink focus:opacity-100 group-hover:opacity-100">
      {done ? `✓ ${t("chat.copied")}` : `⧉ ${t("chat.copy")}`}
    </button>
  );
}

export default function ChatPage() {
  const { t, lang } = useT();
  const [input, setInput] = useState("");
  const [messages, setMessages] = useState<Message[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<{ text: string; question: string } | null>(null);
  const scroller = useRef<HTMLDivElement>(null);
  const box = useRef<HTMLTextAreaElement>(null);

  // Keep the newest message in view. (Braces: an effect may only return a clean-up function.)
  useEffect(() => {
    scroller.current?.scrollTo({ top: scroller.current.scrollHeight, behavior: "smooth" });
  }, [messages, busy, error]);

  // The text box grows with the text, up to about 6 lines.
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    el.style.height = "auto";
    el.style.height = `${Math.min(el.scrollHeight, 160)}px`;
  }, [input]);

  const send = async (text: string, retry = false) => {
    const question = text.trim();
    if (question === "" || busy) return;
    // The last 3 exchanges go with the question, so follow-ups like "and in 2020?" work.
    const earlier = retry ? messages.slice(0, -1) : messages;
    const history = earlier.slice(-6).map((m) => ({ role: m.role, content: m.text }));
    if (!retry) setMessages((list) => [...list, { role: "user", text: question, at: new Date() }]);
    setInput("");
    setBusy(true);
    setError(null);
    try {
      const response = await fetch("/api/chat", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ question, history, language: lang }),
      });
      const body = await response.json();
      if (!response.ok) throw new Error(body.error ?? `HTTP ${response.status}`);
      setMessages((list) => [...list,
        { role: "assistant", text: body.answer, kind: body.kind, sql: body.sql, rows: body.rows, at: new Date() }]);
    } catch (e) {
      setError({ text: (e as Error).message, question });
    } finally {
      setBusy(false);
      box.current?.focus();
    }
  };

  const submit = (event: FormEvent) => {
    event.preventDefault();
    send(input);
  };
  // Enter sends, Shift+Enter starts a new line.
  const onKey = (event: KeyboardEvent<HTMLTextAreaElement>) => {
    if (event.key === "Enter" && !event.shiftKey && !event.nativeEvent.isComposing) {
      event.preventDefault();
      send(input);
    }
  };
  const newChat = () => {
    setMessages([]);
    setError(null);
    setInput("");
    box.current?.focus();
  };

  const empty = messages.length === 0 && !busy && !error;

  return (
    <section className="fade-in flex h-[calc(100vh-15rem)] min-h-[34rem] flex-col overflow-hidden rounded-2xl border border-line bg-surface shadow-sm">
      {/* Header */}
      <header className="flex items-center gap-3 border-b border-line bg-gradient-to-r from-accent-soft to-surface px-4 py-3">
        <Avatar />
        <div className="min-w-0">
          <h2 className="font-semibold leading-tight">{t("chat.title")}</h2>
          <p className="flex items-center gap-1.5 text-xs text-muted">
            <span className="relative flex h-2 w-2">
              <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-emerald-400 opacity-60 motion-reduce:hidden" />
              <span className="relative inline-flex h-2 w-2 rounded-full bg-emerald-500" />
            </span>
            {t("chat.status")}
          </p>
        </div>
        {messages.length > 0 && (
          <button onClick={newChat} disabled={busy}
            className="ml-auto rounded-full border border-line bg-surface px-3 py-1.5 text-xs font-medium text-ink transition hover:bg-surface-2 disabled:opacity-50">
            ＋ {t("chat.newChat")}
          </button>
        )}
      </header>

      {/* Conversation */}
      <div ref={scroller} className="flex-1 overflow-y-auto px-4 py-5" aria-live="polite">
        {empty ? (
          <div className="mx-auto flex max-w-2xl flex-col items-center pt-4 text-center">
            <span aria-hidden className="mb-4 grid h-14 w-14 place-items-center rounded-2xl bg-gradient-to-br from-accent to-sky-500 text-2xl text-white shadow-md">✦</span>
            <h3 className="text-xl font-semibold">{t("chat.welcome")}</h3>
            <p className="mt-1 max-w-lg text-sm text-muted">{t("chat.welcomeText")}</p>
            <div className="mt-6 grid w-full gap-2.5 sm:grid-cols-2 lg:grid-cols-3">
              {starters.map((s) => (
                <button key={s.question} onClick={() => send(t(s.question))}
                  className="group flex h-full flex-col items-start justify-start rounded-xl border border-line bg-surface p-3 text-left shadow-sm transition hover:-translate-y-0.5 hover:border-accent hover:shadow-md">
                  <span className="flex items-center gap-2 text-xs font-medium text-muted group-hover:text-accent-text">
                    <span aria-hidden className="text-base">{s.icon}</span>{t(s.title)}
                  </span>
                  <span className="mt-1 block text-sm text-ink">{t(s.question)}</span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <ol className="mx-auto max-w-3xl space-y-5">
            {messages.map((m, i) => m.role === "user" ? (
              <li key={i} className="fade-in flex flex-col items-end">
                <p className="max-w-[85%] whitespace-pre-line rounded-2xl rounded-br-md bg-gradient-to-br from-accent to-accent-hover px-4 py-2.5 text-sm text-white shadow-sm">
                  {m.text}
                </p>
                <span className="mt-1 text-[11px] text-muted">{t("chat.you")} · {time(m.at)}</span>
              </li>
            ) : (
              <li key={i} className="group fade-in flex gap-3">
                <Avatar />
                <div className="min-w-0 max-w-[85%] flex-1">
                  <div className={`rounded-2xl rounded-tl-md border px-4 py-3 text-sm leading-relaxed shadow-sm ${
                    m.kind === "data" || m.kind === "chat" || m.kind === "system"
                      ? "border-line bg-surface" : "border-warn-line bg-warn-bg text-warn-ink"}`}>
                    {m.kind === "data" && (
                      <span className="mb-1.5 inline-flex items-center gap-1 rounded-full bg-ok-bg px-2 py-0.5 text-[11px] font-medium text-ok-ink">
                        ● {t("chat.fromData")}
                      </span>
                    )}
                    <p className="whitespace-pre-line">{m.text}</p>
                    {m.sql && <Evidence sql={m.sql} rows={m.rows} />}
                  </div>
                  <div className="mt-1 flex items-center gap-1 text-[11px] text-muted">
                    <span>{t("chat.title")} · {time(m.at)}</span>
                    <CopyButton text={m.text} />
                  </div>
                </div>
              </li>
            ))}

            {busy && (
              <li className="fade-in flex gap-3" aria-label={t("chat.thinking")}>
                <Avatar />
                <div className="rounded-2xl rounded-tl-md border border-line bg-surface px-4 py-3 shadow-sm">
                  <span className="flex items-center gap-1.5" aria-hidden>
                    <span className="typing-dot" /><span className="typing-dot" /><span className="typing-dot" />
                  </span>
                  <p className="mt-1.5 text-xs text-muted">{t("chat.thinking")}</p>
                </div>
              </li>
            )}

            {error && (
              <li className="fade-in flex gap-3">
                <Avatar />
                <div className="rounded-2xl rounded-tl-md border border-bad-line bg-bad-bg px-4 py-3 text-sm text-bad-ink">
                  <p>{error.text}</p>
                  <button onClick={() => send(error.question, true)}
                    className="mt-2 rounded-full border border-bad-line bg-surface px-3 py-1 text-xs font-medium text-bad-ink hover:opacity-90">
                    ↻ {t("chat.retry")}
                  </button>
                </div>
              </li>
            )}
          </ol>
        )}
      </div>

      {/* Composer */}
      <footer className="border-t border-line bg-surface px-4 pb-3 pt-3">
        {!empty && (
          <div className="mx-auto mb-2 flex max-w-3xl gap-2 overflow-x-auto pb-1">
            {starters.slice(1).map((s) => (
              <button key={s.question} onClick={() => send(t(s.question))} disabled={busy}
                className="shrink-0 rounded-full border border-line bg-surface-2 px-3 py-1 text-xs text-ink transition hover:border-accent hover:bg-accent-soft disabled:opacity-50">
                <span aria-hidden>{s.icon}</span> {t(s.question)}
              </button>
            ))}
          </div>
        )}
        <form onSubmit={submit}
          className="mx-auto flex max-w-3xl items-end gap-2 rounded-2xl border border-line bg-surface-2 p-2 transition focus-within:border-accent focus-within:ring-2 focus-within:ring-accent/20">
          <textarea ref={box} rows={1} value={input} maxLength={MAX} autoFocus
            onChange={(e) => setInput(e.target.value)} onKeyDown={onKey}
            placeholder={t("chat.placeholder")} aria-label={t("chat.placeholder")}
            className="max-h-40 flex-1 resize-none bg-transparent px-2 py-1.5 text-sm text-ink outline-none placeholder:text-muted" />
          <span className={`hidden self-center text-[11px] tabular-nums sm:block ${input.length > MAX * 0.9 ? "text-bad-ink" : "text-muted"}`}>
            {input.length}/{MAX}
          </span>
          <button type="submit" disabled={busy || input.trim() === ""} aria-label={t("chat.send")}
            className="grid h-9 w-9 shrink-0 place-items-center rounded-xl bg-accent text-white shadow-sm transition hover:bg-accent-hover active:scale-95 disabled:cursor-not-allowed disabled:opacity-40">
            {busy ? <span className="h-4 w-4 animate-spin rounded-full border-2 border-white/40 border-t-white" />
              : <svg viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
                  <path d="M12 19V5M5 12l7-7 7 7" />
                </svg>}
          </button>
        </form>
        <p className="mx-auto mt-2 max-w-3xl text-center text-[11px] text-muted">{t("chat.disclaimer")}</p>
      </footer>
    </section>
  );
}
