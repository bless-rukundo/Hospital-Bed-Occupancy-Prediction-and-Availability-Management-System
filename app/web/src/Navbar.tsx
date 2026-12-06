// The top bar: brand, page tabs, language, light / dark, and the user menu ("sign in as").
// It stays at the top while the page scrolls. On small screens the tabs move to a second row.
import { useEffect, useRef, useState, type ReactNode } from "react";
import type { Row } from "./api";
import { languages, useT, type Lang } from "./i18n";
import type { Key } from "./locales/en";
import { useTheme } from "./theme";

export type PageKey = "beds" | "dashboard" | "admin" | "chat";
export const pages: { key: PageKey; icon: string; label: Key; about: Key }[] = [
  { key: "beds", icon: "🛏️", label: "nav.beds", about: "nav.bedsAbout" },
  { key: "dashboard", icon: "📊", label: "nav.dashboard", about: "nav.dashboardAbout" },
  { key: "admin", icon: "🛡️", label: "nav.admin", about: "nav.adminAbout" },
  { key: "chat", icon: "✦", label: "nav.chat", about: "nav.chatAbout" },
];

const roleOrder = ["RECEPTIONIST", "NURSE", "DOCTOR", "ADMINISTRATOR"];
const roleColour: Record<string, string> = {
  RECEPTIONIST: "from-violet-500 to-fuchsia-500",
  NURSE: "from-emerald-500 to-teal-500",
  DOCTOR: "from-sky-500 to-blue-600",
  ADMINISTRATOR: "from-amber-500 to-orange-600",
};
const mainRole = (roles: unknown) => roleOrder.find((r) => String(roles ?? "").toUpperCase().includes(r)) ?? "";

// A round badge with the user's initials, coloured by role.
function Initials({ user, size = "h-8 w-8 text-xs" }: { user: Row; size?: string }) {
  const name = String(user.username ?? "?");
  const letters = name.split(/[._\s-]/).filter(Boolean).slice(0, 2).map((p) => p[0]).join("").toUpperCase();
  return (
    <span aria-hidden className={`grid shrink-0 place-items-center rounded-full bg-gradient-to-br font-semibold text-white shadow-sm ${size} ${
      roleColour[mainRole(user.roles)] ?? "from-slate-400 to-slate-500"}`}>
      {letters}
    </span>
  );
}

// A small dropdown that closes on a click outside or on Escape.
function Menu({ button, label, children, align = "right" }: {
  button: (open: boolean) => ReactNode; label: string; children: (close: () => void) => ReactNode; align?: "left" | "right";
}) {
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const onClick = (e: MouseEvent) => { if (!box.current?.contains(e.target as Node)) setOpen(false); };
    const onKey = (e: KeyboardEvent) => { if (e.key === "Escape") setOpen(false); };
    document.addEventListener("mousedown", onClick);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onClick);
      document.removeEventListener("keydown", onKey);
    };
  }, [open]);
  return (
    <div ref={box} className="relative">
      <button onClick={() => setOpen((o) => !o)} aria-haspopup="menu" aria-expanded={open} aria-label={label}
        className={`flex items-center gap-2 rounded-full border px-2 py-1.5 text-sm transition ${
          open ? "border-accent bg-accent-soft" : "border-line bg-surface hover:bg-surface-2"}`}>
        {button(open)}
      </button>
      {open && (
        <div role="menu"
          className={`fade-in absolute top-full z-50 mt-2 min-w-56 overflow-hidden rounded-2xl border border-line bg-surface p-1.5 shadow-xl ${
            align === "right" ? "right-0" : "left-0"}`}>
          {children(() => setOpen(false))}
        </div>
      )}
    </div>
  );
}

const Chevron = ({ open }: { open: boolean }) => (
  <svg viewBox="0 0 20 20" className={`h-4 w-4 text-muted transition-transform ${open ? "rotate-180" : ""}`} fill="currentColor" aria-hidden>
    <path d="M5.3 7.3a1 1 0 0 1 1.4 0L10 10.6l3.3-3.3a1 1 0 1 1 1.4 1.4l-4 4a1 1 0 0 1-1.4 0l-4-4a1 1 0 0 1 0-1.4Z" />
  </svg>
);

function LanguageMenu() {
  const { lang, setLang, t } = useT();
  return (
    <Menu label={t("lang.label")} button={(open) => (
      <>
        <svg viewBox="0 0 24 24" className="h-4 w-4 text-muted" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden>
          <circle cx="12" cy="12" r="9" /><path d="M3 12h18M12 3c2.5 2.7 3.8 5.7 3.8 9s-1.3 6.3-3.8 9c-2.5-2.7-3.8-5.7-3.8-9S9.5 5.7 12 3Z" />
        </svg>
        <span className="font-medium uppercase">{lang}</span>
        <Chevron open={open} />
      </>
    )}>
      {(close) => (
        <>
          <p className="px-3 pb-1 pt-1.5 text-[11px] font-medium uppercase tracking-wide text-muted">{t("lang.label")}</p>
          {languages.map((l) => (
            <button key={l.code} role="menuitemradio" aria-checked={lang === l.code}
              onClick={() => { setLang(l.code as Lang); close(); }}
              className={`flex w-full items-center gap-3 rounded-xl px-3 py-2 text-left text-sm transition hover:bg-surface-2 ${
                lang === l.code ? "font-semibold text-accent-text" : "text-ink"}`}>
              <span className="w-7 rounded-md bg-surface-2 py-0.5 text-center text-[11px] font-semibold uppercase text-muted">{l.code}</span>
              <span className="flex-1">{l.name}</span>
              {lang === l.code && <span aria-hidden>✓</span>}
            </button>
          ))}
        </>
      )}
    </Menu>
  );
}

function ThemeButton() {
  const { theme, toggle } = useTheme();
  const { t } = useT();
  const dark = theme === "dark";
  const label = dark ? t("theme.toLight") : t("theme.toDark");
  return (
    <button onClick={toggle} aria-label={label} title={label}
      className="grid h-9 w-9 place-items-center rounded-full border border-line bg-surface text-ink transition hover:bg-surface-2">
      {dark ? (
        <svg viewBox="0 0 24 24" className="h-[18px] w-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" aria-hidden>
          <circle cx="12" cy="12" r="4" /><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" />
        </svg>
      ) : (
        <svg viewBox="0 0 24 24" className="h-[18px] w-[18px]" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" aria-hidden>
          <path d="M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5Z" />
        </svg>
      )}
    </button>
  );
}

function UserMenu({ users, me, onChoose, onOpen }: {
  users: Row[]; me: Row | undefined; onChoose: (id: number | null) => void; onOpen: () => void;
}) {
  const { t, tv, roles } = useT();
  const sorted = [...users].sort((a, b) => roleOrder.indexOf(mainRole(a.roles)) - roleOrder.indexOf(mainRole(b.roles)));
  return (
    <Menu label={me ? String(me.username) : t("nav.signIn")} button={(open) => (
      <span className="flex items-center gap-2" onClick={onOpen}>
        {me ? <Initials user={me} /> : (
          <span aria-hidden className="grid h-8 w-8 place-items-center rounded-full bg-surface-2 text-muted">
            <svg viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8"><circle cx="12" cy="8" r="4" /><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7" /></svg>
          </span>
        )}
        <span className="hidden text-left leading-tight sm:block">
          <span className="block max-w-32 truncate whitespace-nowrap text-sm font-medium">{me ? String(me.username) : t("nav.signIn")}</span>
          {me && (
            <span className={`block text-[11px] ${me.active_flag === "N" ? "text-bad-ink" : "text-muted"}`}>
              {me.active_flag === "N" ? `✕ ${t("common.inactive")}` : roles(me.roles)}
            </span>
          )}
        </span>
        <Chevron open={open} />
      </span>
    )}>
      {(close) => (
        <>
          {me && (
            <div className="mb-1 rounded-xl bg-surface-2 p-3">
              <p className="text-[11px] uppercase tracking-wide text-muted">{t("nav.signedInAs")}</p>
              <div className="mt-1.5 flex items-center gap-2.5">
                <Initials user={me} size="h-10 w-10 text-sm" />
                <div className="min-w-0">
                  <p className="truncate font-semibold">{String(me.username)}</p>
                  <p className="text-xs text-accent-text">{roles(me.roles)}</p>
                </div>
              </div>
              <p className={`mt-2 text-xs ${me.active_flag === "N" ? "font-medium text-bad-ink" : "text-muted"}`}>
                {me.active_flag === "N" ? t("app.inactiveWarning") : tv("roleDoes", mainRole(me.roles))}
              </p>
            </div>
          )}
          <p className="px-3 pb-1 pt-1.5 text-[11px] font-medium uppercase tracking-wide text-muted">
            {me ? t("nav.switchUser") : t("app.whoTitle")}
          </p>
          {sorted.map((u) => (
            <button key={String(u.user_id)} role="menuitemradio" aria-checked={me?.user_id === u.user_id}
              onClick={() => { onChoose(Number(u.user_id)); close(); }}
              className={`flex w-72 max-w-full items-center gap-2.5 rounded-xl px-3 py-2 text-left transition hover:bg-surface-2 ${
                me?.user_id === u.user_id ? "bg-accent-soft" : ""}`}>
              <Initials user={u} />
              <span className="min-w-0 flex-1 leading-tight">
                <span className="block truncate text-sm font-medium">{String(u.username)}</span>
                <span className="block text-[11px] text-muted">{roles(u.roles)}</span>
              </span>
              {u.active_flag === "N" && <span className="rounded-full bg-bad-bg px-2 py-0.5 text-[10px] font-medium text-bad-ink">{t("common.inactive")}</span>}
              {me?.user_id === u.user_id && <span aria-hidden className="text-accent-text">✓</span>}
            </button>
          ))}
          {me && (
            <button onClick={() => { onChoose(null); close(); }}
              className="mt-1 flex w-full items-center gap-2 rounded-xl border-t border-line px-3 py-2.5 text-left text-sm text-bad-ink transition hover:bg-bad-bg">
              <svg viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" aria-hidden>
                <path d="M15 4h3a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3M10 17l-5-5 5-5M5 12h11" />
              </svg>
              {t("nav.signOut")}
            </button>
          )}
        </>
      )}
    </Menu>
  );
}

function Tabs({ page, setPage, className }: { page: PageKey; setPage: (p: PageKey) => void; className: string }) {
  const { t } = useT();
  return (
    <nav aria-label={t("nav.menu")} className={className}>
      <div className="flex gap-1 rounded-xl bg-surface-2 p-1">
        {pages.map((p) => {
          const active = page === p.key;
          return (
            <button key={p.key} onClick={() => setPage(p.key)} aria-current={active ? "page" : undefined} title={t(p.about)}
              className={`flex shrink-0 items-center gap-2 whitespace-nowrap rounded-lg px-3 py-1.5 text-sm font-medium transition ${
                active ? "bg-surface text-accent-text shadow-sm ring-1 ring-line" : "text-muted hover:bg-surface/60 hover:text-ink"}`}>
              <span aria-hidden className="text-base leading-none">{p.icon}</span>
              {t(p.label)}
            </button>
          );
        })}
      </div>
    </nav>
  );
}

export default function Navbar({ users, me, page, setPage, onChoose, onUsersOpen }: {
  users: Row[]; me: Row | undefined; page: PageKey; setPage: (p: PageKey) => void;
  onChoose: (id: number | null) => void; onUsersOpen: () => void;
}) {
  const { t } = useT();
  const [scrolled, setScrolled] = useState(false);
  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 4);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  return (
    <header className={`sticky top-0 z-40 border-b backdrop-blur-md transition-shadow ${
      scrolled ? "border-line bg-surface/85 shadow-sm" : "border-transparent bg-page/70"}`}>
      <div className="mx-auto flex h-16 max-w-6xl items-center gap-3 px-4">
        <button onClick={() => setPage("beds")} className="flex min-w-0 items-center gap-2.5 text-left" aria-label="HBOPAMS">
          <span aria-hidden className="grid h-9 w-9 shrink-0 place-items-center rounded-xl bg-gradient-to-br from-[#0f3d7a] via-accent to-sky-500 text-white shadow-md">
            <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
              <path d="M3 18v-6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v6M3 15h18M7 10V7a1 1 0 0 1 1-1h3a1 1 0 0 1 1 1v3M3 18v1M21 18v1" />
            </svg>
          </span>
          <span className="min-w-0 leading-tight">
            <span className="block text-base font-bold tracking-tight">HBOPAMS</span>
            <span className="hidden max-w-56 truncate text-[11px] text-muted xl:block" title={t("app.subtitle")}>{t("app.subtitle")}</span>
          </span>
        </button>

        <Tabs page={page} setPage={setPage} className="mx-auto hidden md:block" />

        <div className="ml-auto flex items-center gap-2 md:ml-0">
          <LanguageMenu />
          <ThemeButton />
          <UserMenu users={users} me={me} onChoose={onChoose} onOpen={onUsersOpen} />
        </div>
      </div>
      <Tabs page={page} setPage={setPage} className="mx-auto max-w-6xl overflow-x-auto px-4 pb-2 md:hidden" />
    </header>
  );
}
