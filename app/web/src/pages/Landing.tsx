// The start page, shown until a user is chosen: what HBOPAMS is, a live snapshot from Oracle,
// and one card per demo user to "sign in" with.
import type { Row } from "../api";
import { useT } from "../i18n";
import type { Key } from "../locales/en";
import { useData } from "../ui";

const roleIcon: Record<string, string> = { RECEPTIONIST: "🗂️", NURSE: "💉", DOCTOR: "🩺", ADMINISTRATOR: "🛡️" };
const roleOrder = ["RECEPTIONIST", "NURSE", "DOCTOR", "ADMINISTRATOR"];
const mainRole = (roles: unknown) => roleOrder.find((r) => String(roles ?? "").toUpperCase().includes(r)) ?? "";

const features: { icon: string; title: Key; text: Key }[] = [
  { icon: "🛏️", title: "land.f1Title", text: "land.f1Text" },
  { icon: "📊", title: "land.f2Title", text: "land.f2Text" },
  { icon: "🔮", title: "land.f3Title", text: "land.f3Text" },
  { icon: "🔒", title: "land.f4Title", text: "land.f4Text" },
];

const sum = (rows: Row[], key: string) => rows.reduce((total, r) => total + Number(r[key] ?? 0), 0);

// The live snapshot card in the hero: totals and one bar per department.
function Snapshot() {
  const { t } = useT();
  const { data } = useData(["departments"]);
  const rooms = useData(["rooms"]).data.rooms ?? [];
  const departments = data.departments ?? [];
  const total = sum(departments, "total_beds");
  const free = sum(departments, "available_beds");
  const occupied = sum(departments, "occupied_beds");
  const pct = total ? Math.round((100 * occupied) / total) : 0;
  const almost = rooms.filter((r) => r.room_state === "ALMOST_FULL").length;
  const full = rooms.filter((r) => r.room_state === "FULL").length;

  return (
    <div className="rounded-2xl border border-white/25 bg-surface p-5 text-ink shadow-2xl">
      <div className="flex items-center justify-between">
        <p className="text-sm font-semibold">{t("land.liveTitle")}</p>
        <span className="flex items-center gap-1.5 rounded-full bg-ok-bg px-2 py-0.5 text-[11px] font-medium text-ok-ink">
          <span className="h-1.5 w-1.5 rounded-full bg-ok-ink" />{t("land.live")}
        </span>
      </div>
      {departments.length === 0 ? <p className="mt-6 text-sm text-muted">{t("beds.loading")}</p> : (
        <>
          <div className="mt-4 flex items-end gap-2">
            <span className="text-5xl font-semibold leading-none tabular-nums text-ok-ink">{free}</span>
            <span className="pb-1 text-sm text-muted">{t("land.free")} · {t("land.ofBeds", { total })}</span>
          </div>
          <div className="mt-4 grid grid-cols-3 gap-2 text-center">
            <div className="rounded-xl bg-surface-2 px-2 py-2">
              <p className="text-lg font-semibold tabular-nums">{pct}%</p>
              <p className="text-[11px] text-muted">{t("land.occupancy")}</p>
            </div>
            <div className={`rounded-xl px-2 py-2 ${almost > 0 ? "bg-warn-bg text-warn-ink" : "bg-surface-2"}`}>
              <p className="text-lg font-semibold tabular-nums">{almost}</p>
              <p className="text-[11px] opacity-80">{t("land.almostFull")}</p>
            </div>
            <div className={`rounded-xl px-2 py-2 ${full > 0 ? "bg-bad-bg text-bad-ink" : "bg-surface-2"}`}>
              <p className="text-lg font-semibold tabular-nums">{full}</p>
              <p className="text-[11px] opacity-80">{t("land.full")}</p>
            </div>
          </div>
          <ul className="mt-4 space-y-2.5">
            {departments.map((d) => {
              const share = Number(d.total_beds) ? (100 * Number(d.occupied_beds)) / Number(d.total_beds) : 0;
              return (
                <li key={String(d.department_id)}>
                  <div className="flex justify-between text-xs">
                    <span className="font-medium">{d.department_name}</span>
                    <span className="tabular-nums text-muted">{t("land.freeShort", { free: d.available_beds, total: d.total_beds })}</span>
                  </div>
                  <div className="mt-1 h-1.5 overflow-hidden rounded-full bg-line">
                    <div className="h-full rounded-full bg-accent transition-all duration-700" style={{ width: `${Math.max(share, 2)}%` }} />
                  </div>
                </li>
              );
            })}
          </ul>
        </>
      )}
    </div>
  );
}

export default function Landing({ users, onChoose, onOpen }: {
  users: Row[]; onChoose: (id: number) => void; onOpen: (page: "dashboard" | "chat") => void;
}) {
  const { t, tv, roles } = useT();
  const toRoles = () => document.getElementById("choose-user")?.scrollIntoView({ behavior: "smooth", block: "start" });

  return (
    <div className="space-y-10 pb-6">
      {/* Hero */}
      <section className="fade-in relative overflow-hidden rounded-3xl bg-gradient-to-br from-[#0f3d7a] via-accent to-sky-500 px-6 py-10 text-white shadow-lg sm:px-10 sm:py-12">
        <div aria-hidden className="pointer-events-none absolute -right-24 -top-24 h-72 w-72 rounded-full bg-white/10 blur-2xl" />
        <div aria-hidden className="pointer-events-none absolute -bottom-32 left-1/3 h-72 w-72 rounded-full bg-sky-300/20 blur-3xl" />
        <div className="relative grid items-center gap-10 lg:grid-cols-[1.15fr_1fr]">
          <div>
            <span className="inline-flex items-center gap-2 rounded-full border border-white/30 bg-white/10 px-3 py-1 text-xs font-medium backdrop-blur">
              <span aria-hidden>🏥</span>{t("land.badge")}
            </span>
            <h2 className="mt-4 text-3xl font-bold leading-tight tracking-tight sm:text-4xl">{t("land.title")}</h2>
            <p className="mt-4 max-w-xl text-base text-white/85">{t("land.text")}</p>
            <div className="mt-7 flex flex-wrap gap-3">
              <button onClick={toRoles}
                className="rounded-xl bg-white px-5 py-2.5 text-sm font-semibold text-[#0f3d7a] shadow-md transition hover:-translate-y-0.5 hover:shadow-lg active:scale-[0.98]">
                {t("land.start")} →
              </button>
              <button onClick={() => onOpen("dashboard")}
                className="rounded-xl border border-white/40 bg-white/10 px-5 py-2.5 text-sm font-semibold text-white backdrop-blur transition hover:bg-white/20">
                📊 {t("land.explore")}
              </button>
              <button onClick={() => onOpen("chat")}
                className="rounded-xl border border-white/40 bg-white/10 px-5 py-2.5 text-sm font-semibold text-white backdrop-blur transition hover:bg-white/20">
                ✦ {t("land.ask")}
              </button>
            </div>
          </div>
          <Snapshot />
        </div>
      </section>

      {/* Sign in as */}
      <section id="choose-user" className="scroll-mt-4">
        <div className="mb-4 text-center">
          <h2 className="text-2xl font-semibold tracking-tight">{t("app.whoTitle")}</h2>
          <p className="mx-auto mt-1 max-w-2xl text-sm text-muted">{t("app.whoText")}</p>
        </div>
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          {[...users].sort((a, b) => roleOrder.indexOf(mainRole(a.roles)) - roleOrder.indexOf(mainRole(b.roles))).map((u) => {
            const role = mainRole(u.roles);
            const inactive = u.active_flag === "N";
            return (
              <button key={String(u.user_id)} onClick={() => onChoose(Number(u.user_id))}
                className={`group flex h-full flex-col rounded-2xl border bg-surface p-5 text-left shadow-sm transition hover:-translate-y-1 hover:border-accent hover:shadow-lg ${
                  inactive ? "border-bad-line" : "border-line"}`}>
                <span aria-hidden className="grid h-12 w-12 place-items-center rounded-xl bg-accent-soft text-2xl transition group-hover:scale-105">
                  {roleIcon[role] ?? "👤"}
                </span>
                <span className="mt-4 text-xs font-semibold uppercase tracking-wide text-accent-text">{roles(u.roles)}</span>
                <span className="mt-0.5 text-lg font-semibold">{u.username}</span>
                <span className="mt-1 flex-1 text-sm text-muted">{role ? tv("roleDoes", role) : "—"}</span>
                {inactive && (
                  <span className="mt-3 w-fit rounded-full bg-bad-bg px-2 py-0.5 text-xs font-medium text-bad-ink">✕ {t("common.inactive")}</span>
                )}
                <span className="mt-4 text-sm font-semibold text-accent-text transition group-hover:translate-x-1">{t("land.continue")} →</span>
              </button>
            );
          })}
        </div>
      </section>

      {/* What's inside */}
      <section>
        <h2 className="mb-4 text-center text-2xl font-semibold tracking-tight">{t("land.featuresTitle")}</h2>
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          {features.map((f) => (
            <div key={f.title} className="rounded-2xl border border-line bg-surface p-5 shadow-sm">
              <span aria-hidden className="text-2xl">{f.icon}</span>
              <h3 className="mt-3 font-semibold">{t(f.title)}</h3>
              <p className="mt-1 text-sm text-muted">{t(f.text)}</p>
            </div>
          ))}
        </div>
      </section>

      <footer className="border-t border-line pt-5 text-center text-xs text-muted">{t("land.footer")}</footer>
    </div>
  );
}
