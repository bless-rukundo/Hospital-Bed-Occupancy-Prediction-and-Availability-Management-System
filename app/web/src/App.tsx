// The page frame: the top bar (pages, language, light / dark, the logged-in user), then one page.
// Nobody is logged in -> the start page with the login form (only the findings dashboard is open).
// Logged in -> only the pages of the user's role are shown; Oracle still checks every action.
import { useEffect, useState } from "react";
import { currentUser, hasRole, hasToken, login, logout, whenSessionEnds, type Me, type Role } from "./api";
import { useT } from "./i18n";
import Navbar, { pages, type PageKey } from "./Navbar";
import BedsPage from "./pages/BedsPage";
import DashboardPage from "./pages/DashboardPage";
import AdminPage from "./pages/AdminPage";
import ChatPage from "./pages/ChatPage";
import Landing from "./pages/Landing";

// Who may open each page: "public" = everyone, "any" = any logged-in user.
const pageAccess: Record<PageKey, Role[] | "public" | "any"> = {
  beds: ["RECEPTIONIST", "NURSE", "DOCTOR"],
  dashboard: "public",
  admin: ["ADMINISTRATOR"],
  chat: "any",
};
export function canOpen(me: Me | null, page: PageKey): boolean {
  const access = pageAccess[page];
  if (access === "public") return true;
  if (!me) return false;
  return access === "any" || hasRole(me, ...access);
}
// The page a user lands on after logging in.
const homeOf = (me: Me): PageKey => (hasRole(me, "ADMINISTRATOR") ? "admin" : "beds");

export default function App() {
  const { t } = useT();
  const [me, setMe] = useState<Me | null>(null);
  const [checking, setChecking] = useState(hasToken());   // a saved login is being checked
  const [page, setPage] = useState<PageKey>("beds");
  const [apiError, setApiError] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);   // why the user was logged out

  useEffect(() => {
    fetch("/api/health").then((r) => setApiError(!r.ok)).catch(() => setApiError(true));
    // Session ended on the server (logout elsewhere, expired, deactivated, locked): back to login.
    whenSessionEnds((message) => {
      setMe(null);
      setNotice(message);
      setPage("beds");
    });
    // A login saved in this tab (page reload): ask the API who it belongs to.
    if (hasToken()) {
      currentUser()
        .then((user) => {
          setMe(user);
          setPage(homeOf(user));
        })
        .catch(() => setMe(null))
        .finally(() => setChecking(false));
    }
  }, []);

  const signIn = async (username: string, password: string) => {
    const user = await login(username, password);   // throws with Oracle's message if refused
    setMe(user);
    setNotice(null);
    setPage(homeOf(user));
    window.scrollTo({ top: 0 });
  };
  const signOut = async () => {
    await logout();
    setMe(null);
    setPage("beds");
    window.scrollTo({ top: 0 });
  };
  const openPage = (p: PageKey) => {
    setPage(p);
    window.scrollTo({ top: 0 });
  };

  const current = pages.find((p) => p.key === page)!;
  const showLanding = !me && !canOpen(null, page);
  const allowed = canOpen(me, page);

  if (checking) return null;

  return (
    <>
      <Navbar me={me} page={page} setPage={openPage} visible={(p) => canOpen(me, p)} onSignOut={signOut}
        onSignIn={() => openPage("beds")} />

      <div className="mx-auto max-w-6xl px-4 pb-10 pt-5">
        {apiError && <p className="mb-4 rounded-xl border border-bad-line bg-bad-bg px-4 py-3 text-sm text-bad-ink">{t("app.apiDown")}</p>}

        {!showLanding && (
          <div className="mb-5 flex flex-wrap items-end justify-between gap-2">
            <div>
              <h1 className="text-2xl font-semibold tracking-tight">{t(current.label)}</h1>
              <p className="text-sm text-muted">{t(current.about)}</p>
            </div>
          </div>
        )}

        {showLanding ? (
          <Landing onLogin={signIn} notice={notice} onOpen={openPage} />
        ) : !allowed ? (
          <p role="alert" className="rounded-xl border border-bad-line bg-bad-bg px-4 py-3 text-sm text-bad-ink">⛔ {t("app.noAccess")}</p>
        ) : (
          <main key={page} className="fade-in">
            {page === "beds" && me && <BedsPage me={me} />}
            {page === "dashboard" && <DashboardPage />}
            {page === "admin" && <AdminPage />}
            {page === "chat" && <ChatPage />}
          </main>
        )}
      </div>
    </>
  );
}
