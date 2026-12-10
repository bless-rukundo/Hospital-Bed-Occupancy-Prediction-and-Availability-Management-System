// The start page, shown until someone logs in:
//   top     what HBOPAMS is + live totals (left) and the sign-in card (right), no scrolling needed
//   middle  free beds per department, live from Oracle (totals only, no names)
//   bottom  what is inside the project
import { useState, type FormEvent, type ReactNode } from "react";
import type { Row } from "../api";
import { useT } from "../i18n";
import type { Key } from "../locales/en";
import { useData } from "../ui";

// ---------- small line icons (one style everywhere, instead of emojis) ----------
const Icon = ({ children, className = "h-5 w-5" }: { children: ReactNode; className?: string }) => (
  <svg viewBox="0 0 24 24" className={className} fill="none" stroke="currentColor" strokeWidth="1.8"
    strokeLinecap="round" strokeLinejoin="round" aria-hidden>{children}</svg>
);
const icons = {
  user: <><circle cx="12" cy="8" r="4" /><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7" /></>,
  lock: <><rect x="4" y="11" width="16" height="10" rx="2" /><path d="M8 11V7a4 4 0 0 1 8 0v4" /></>,
  eye: <><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12Z" /><circle cx="12" cy="12" r="3" /></>,
  eyeOff: <><path d="M3 3l18 18M10.6 5.1A10.8 10.8 0 0 1 12 5c6.4 0 10 7 10 7a17.6 17.6 0 0 1-3.2 4.1M6.6 6.6A17.4 17.4 0 0 0 2 12s3.6 7 10 7a10 10 0 0 0 5.4-1.6" /><path d="M9.9 9.9a3 3 0 0 0 4.2 4.2" /></>,
  bed: <path d="M3 18v-6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v6M3 15h18M7 10V7a1 1 0 0 1 1-1h3a1 1 0 0 1 1 1v3M3 18v1M21 18v1" />,
  chart: <path d="M4 20V10M10 20V4M16 20v-7M22 20H2" />,
  trend: <path d="M3 17l6-6 4 4 8-8M15 7h6v6" />,
  shield: <><path d="M12 3 4 6v6c0 4.5 3.4 8.3 8 9 4.6-.7 8-4.5 8-9V6l-8-3Z" /><path d="m9 12 2 2 4-4" /></>,
  arrow: <path d="M5 12h14M13 6l6 6-6 6" />,
  chevron: <path d="m6 9 6 6 6-6" />,
  alert: <><path d="M12 9v4M12 17h.01" /><path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z" /></>,
};

const features: { icon: keyof typeof icons; title: Key; text: Key }[] = [
  { icon: "bed", title: "land.f1Title", text: "land.f1Text" },
  { icon: "chart", title: "land.f2Title", text: "land.f2Text" },
  { icon: "trend", title: "land.f3Title", text: "land.f3Text" },
  { icon: "shield", title: "land.f4Title", text: "land.f4Text" },
];

// The four demo accounts (also in database/INSTALLATION.md). Clicking one fills in the form;
// the password is still checked by Oracle like any other login.
const demoAccounts = [
  { username: "grace.recep", password: "Recep@2026", role: "RECEPTIONIST", colour: "from-violet-500 to-fuchsia-500" },
  { username: "aline.nurse", password: "Nurse@2026", role: "NURSE", colour: "from-emerald-500 to-teal-500" },
  { username: "eric.doctor", password: "Doctor@2026", role: "DOCTOR", colour: "from-sky-500 to-blue-600" },
  { username: "data.admin", password: "Admin@2026", role: "ADMINISTRATOR", colour: "from-amber-500 to-orange-600" },
];

const sum = (rows: Row[], key: string) => rows.reduce((total, r) => total + Number(r[key] ?? 0), 0);

// ---------- sign-in card ----------
function LoginCard({ onLogin, notice }: { onLogin: (username: string, password: string) => Promise<void>; notice: string | null }) {
  const { t, tv } = useT();
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [show, setShow] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await onLogin(username, password);
    } catch (e) {
      setError((e as Error).message);   // Oracle's reason: wrong password, locked, inactive...
      setPassword("");
    } finally {
      setBusy(false);
    }
  };

  const field = "w-full rounded-xl border border-line bg-surface py-2.5 pl-10 pr-3 text-sm text-ink outline-none transition " +
    "placeholder:text-muted/70 focus:border-accent focus:ring-4 focus:ring-accent/15";

  return (
    <div className="rounded-2xl bg-surface p-7 text-ink shadow-2xl ring-1 ring-black/5 sm:p-8">
      <span className="grid h-11 w-11 place-items-center rounded-xl bg-accent-soft text-accent-text">
        <Icon className="h-5 w-5">{icons.lock}</Icon>
      </span>
      <h2 className="mt-4 text-2xl font-semibold tracking-tight">{t("login.title")}</h2>
      <p className="mt-1 text-sm text-muted">{t("login.text")}</p>

      {notice && (
        <p role="alert" className="mt-4 flex gap-2 rounded-xl border border-warn-line bg-warn-bg px-3 py-2.5 text-sm text-warn-ink">
          <Icon className="mt-0.5 h-4 w-4 shrink-0">{icons.alert}</Icon>{t("login.sessionEnded", { reason: notice })}
        </p>
      )}

      <form onSubmit={submit} className="mt-6 space-y-4">
        <label className="block">
          <span className="text-sm font-medium">{t("login.username")}</span>
          <span className="relative mt-1.5 block">
            <span className="pointer-events-none absolute inset-y-0 left-3 grid place-items-center text-muted"><Icon className="h-4 w-4">{icons.user}</Icon></span>
            <input value={username} onChange={(e) => setUsername(e.target.value)} autoComplete="username" required
              placeholder="name.role" className={field} />
          </span>
        </label>
        <label className="block">
          <span className="text-sm font-medium">{t("login.password")}</span>
          <span className="relative mt-1.5 block">
            <span className="pointer-events-none absolute inset-y-0 left-3 grid place-items-center text-muted"><Icon className="h-4 w-4">{icons.lock}</Icon></span>
            <input type={show ? "text" : "password"} value={password} onChange={(e) => setPassword(e.target.value)}
              autoComplete="current-password" required placeholder="••••••••" className={`${field} pr-11`} />
            <button type="button" onClick={() => setShow((s) => !s)} aria-label={show ? t("login.hide") : t("login.show")} title={show ? t("login.hide") : t("login.show")}
              className="absolute inset-y-0 right-1.5 my-1.5 grid w-8 place-items-center rounded-lg text-muted transition hover:bg-surface-2 hover:text-ink">
              <Icon className="h-4 w-4">{show ? icons.eyeOff : icons.eye}</Icon>
            </button>
          </span>
        </label>

        {error && (
          <p role="alert" className="flex gap-2 rounded-xl border border-bad-line bg-bad-bg px-3 py-2.5 text-sm text-bad-ink">
            <Icon className="mt-0.5 h-4 w-4 shrink-0">{icons.alert}</Icon>{error}
          </p>
        )}

        <button type="submit" disabled={busy}
          className="flex h-11 w-full items-center justify-center gap-2 rounded-xl bg-accent text-sm font-semibold text-white shadow-sm transition hover:bg-accent-hover disabled:opacity-60">
          {busy ? (
            <><span className="h-4 w-4 animate-spin rounded-full border-2 border-white/40 border-t-white" />{t("login.working")}</>
          ) : (
            <>{t("login.submit")}<Icon className="h-4 w-4">{icons.arrow}</Icon></>
          )}
        </button>
      </form>

      {/* Demo accounts: folded away so the card stays clean, opened during the presentation. */}
      <details className="group mt-6 border-t border-line pt-4">
        <summary className="flex cursor-pointer list-none items-center justify-between text-sm font-medium text-accent-text">
          {t("login.demoTitle")}
          <Icon className="h-4 w-4 transition group-open:rotate-180">{icons.chevron}</Icon>
        </summary>
        <p className="mt-2 text-xs text-muted">{t("login.demoHint")}</p>
        <ul className="mt-3 divide-y divide-line overflow-hidden rounded-xl border border-line">
          {demoAccounts.map((a) => (
            <li key={a.username}>
              <button type="button" onClick={() => { setUsername(a.username); setPassword(a.password); setError(null); }}
                className="flex w-full items-center gap-3 px-3 py-2.5 text-left transition hover:bg-surface-2">
                <span aria-hidden className={`grid h-8 w-8 shrink-0 place-items-center rounded-full bg-gradient-to-br text-xs font-semibold text-white ${a.colour}`}>
                  {a.username.split(".").map((p) => p[0]).join("").toUpperCase()}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-sm font-medium">{a.username}</span>
                  <span className="block text-xs text-muted">{tv("role", a.role)}</span>
                </span>
                <code className="rounded-md bg-surface-2 px-2 py-0.5 text-xs text-muted">{a.password}</code>
              </button>
            </li>
          ))}
        </ul>
        <p className="mt-3 text-xs text-muted">{t("login.lockHint")}</p>
      </details>
    </div>
  );
}

// ---------- page ----------
export default function Landing({ onLogin, notice, onOpen }: {
  onLogin: (username: string, password: string) => Promise<void>; notice: string | null;
  onOpen: (page: "dashboard") => void;
}) {
  const { t } = useT();
  const departments = useData(["departments"]).data.departments ?? [];
  const rooms = useData(["rooms"]).data.rooms ?? [];
  const total = sum(departments, "total_beds");
  const free = sum(departments, "available_beds");
  const occupied = sum(departments, "occupied_beds");
  const pct = total ? Math.round((100 * occupied) / total) : 0;
  const almost = rooms.filter((r) => r.room_state === "ALMOST_FULL").length;
  const full = rooms.filter((r) => r.room_state === "FULL").length;

  const stats: { value: string | number; label: string }[] = [
    { value: departments.length ? free : "—", label: t("land.free") },
    { value: departments.length ? `${pct}%` : "—", label: t("land.occupancy") },
    { value: almost, label: t("land.almostFull") },
    { value: full, label: t("land.full") },
  ];

  return (
    <div className="space-y-10 pb-6">
      {/* Top: what HBOPAMS is + sign in */}
      <section className="fade-in relative overflow-hidden rounded-3xl bg-gradient-to-br from-[#0b2f63] via-[#1757ac] to-[#2b8fd6] px-6 py-10 text-white shadow-lg sm:px-10 sm:py-12">
        <div aria-hidden className="pointer-events-none absolute -right-24 -top-24 h-80 w-80 rounded-full bg-white/10 blur-3xl" />
        <div aria-hidden className="pointer-events-none absolute -bottom-40 left-1/4 h-80 w-80 rounded-full bg-sky-300/20 blur-3xl" />
        <div className="relative grid items-center gap-10 lg:grid-cols-[1fr_440px]">
          <div>
            <span className="inline-flex items-center gap-2 rounded-full border border-white/25 bg-white/10 px-3 py-1 text-xs font-medium backdrop-blur">
              <span className="h-1.5 w-1.5 rounded-full bg-emerald-300" />{t("land.badge")}
            </span>
            <h1 className="mt-5 text-4xl font-bold leading-[1.1] tracking-tight sm:text-5xl">{t("land.title")}</h1>
            <p className="mt-5 max-w-xl text-base text-white/80">{t("land.text")}</p>

            <div className="mt-8 grid max-w-xl grid-cols-2 gap-3 sm:grid-cols-4">
              {stats.map((s) => (
                <div key={s.label} className="rounded-xl border border-white/15 bg-white/10 px-3 py-3 backdrop-blur">
                  <p className="text-2xl font-semibold tabular-nums">{s.value}</p>
                  <p className="mt-0.5 text-xs leading-tight text-white/75">{s.label}</p>
                </div>
              ))}
            </div>
            <p className="mt-3 flex items-center gap-1.5 text-xs text-white/70">
              <span className="h-1.5 w-1.5 animate-pulse rounded-full bg-emerald-300" />{t("land.live")} · {t("land.ofBeds", { total })}
            </p>

            <button onClick={() => onOpen("dashboard")}
              className="mt-7 inline-flex items-center gap-2 rounded-xl border border-white/30 bg-white/10 px-5 py-2.5 text-sm font-semibold backdrop-blur transition hover:bg-white/20">
              <Icon className="h-4 w-4">{icons.chart}</Icon>{t("land.explore")}
            </button>
          </div>

          <div id="login" className="scroll-mt-24">
            <LoginCard onLogin={onLogin} notice={notice} />
          </div>
        </div>
      </section>

      {/* Middle: free beds per department, live */}
      <section>
        <div className="mb-4 flex items-end justify-between gap-2">
          <h2 className="text-xl font-semibold tracking-tight">{t("land.liveTitle")}</h2>
          <span className="flex items-center gap-1.5 rounded-full bg-ok-bg px-2.5 py-1 text-xs font-medium text-ok-ink">
            <span className="h-1.5 w-1.5 rounded-full bg-ok-ink" />{t("land.live")}
          </span>
        </div>
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
          {departments.map((d) => {
            const share = Number(d.total_beds) ? (100 * Number(d.occupied_beds)) / Number(d.total_beds) : 0;
            return (
              <div key={String(d.department_id)} className="rounded-2xl border border-line bg-surface p-4 shadow-sm">
                <p className="text-sm font-medium text-muted">{d.department_name}</p>
                <p className="mt-1 text-3xl font-semibold tabular-nums text-ok-ink">{d.available_beds}</p>
                <p className="text-xs text-muted">{t("land.freeShort", { free: d.available_beds, total: d.total_beds })}</p>
                <div className="mt-3 h-1.5 overflow-hidden rounded-full bg-line">
                  <div className="h-full rounded-full bg-accent transition-all duration-700" style={{ width: `${Math.max(share, 2)}%` }} />
                </div>
              </div>
            );
          })}
        </div>
      </section>

      {/* Bottom: what is inside */}
      <section>
        <h2 className="mb-4 text-xl font-semibold tracking-tight">{t("land.featuresTitle")}</h2>
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          {features.map((f) => (
            <div key={f.title} className="rounded-2xl border border-line bg-surface p-5 shadow-sm">
              <span className="grid h-10 w-10 place-items-center rounded-xl bg-accent-soft text-accent-text">
                <Icon>{icons[f.icon]}</Icon>
              </span>
              <h3 className="mt-4 font-semibold">{t(f.title)}</h3>
              <p className="mt-1.5 text-sm text-muted">{t(f.text)}</p>
            </div>
          ))}
        </div>
      </section>

      <footer className="border-t border-line pt-5 text-center text-xs text-muted">{t("land.footer")}</footer>
    </div>
  );
}
