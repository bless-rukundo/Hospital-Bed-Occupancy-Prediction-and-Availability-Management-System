// The page frame: the top bar (pages, language, light / dark, "sign in as"), then one page.
// Until a user is chosen, the Beds and Administration pages show the start page instead.
import { useEffect, useState } from "react";
import { getData, setCurrentUser, type Row } from "./api";
import { useT } from "./i18n";
import Navbar, { pages, type PageKey } from "./Navbar";
import BedsPage from "./pages/BedsPage";
import DashboardPage from "./pages/DashboardPage";
import AdminPage from "./pages/AdminPage";
import ChatPage from "./pages/ChatPage";
import Landing from "./pages/Landing";

export default function App() {
  const { t } = useT();
  const [users, setUsers] = useState<Row[]>([]);
  const [userId, setUserId] = useState<number | null>(null);
  const [page, setPage] = useState<PageKey>("beds");
  const [apiError, setApiError] = useState(false);

  const loadUsers = () =>
    getData("users")
      .then((list) => {
        setUsers(list);
        setApiError(false);
      })
      .catch(() => setApiError(true));

  useEffect(() => {
    loadUsers();
  }, []);

  const chooseUser = (id: number | null) => {
    setUserId(id);
    setCurrentUser(id);
    if (id === null) setPage("beds");   // signing out goes back to the start page
    window.scrollTo({ top: 0 });
  };
  const openPage = (p: PageKey) => {
    setPage(p);
    window.scrollTo({ top: 0 });
  };

  const me = users.find((u) => u.user_id === userId);
  const current = pages.find((p) => p.key === page)!;
  const needsUser = page === "beds" || page === "admin";
  const showLanding = !me && needsUser;

  return (
    <>
      <Navbar users={users} me={me} page={page} setPage={openPage} onChoose={chooseUser} onUsersOpen={loadUsers} />

      <div className="mx-auto max-w-6xl px-4 pb-10 pt-5">
        {apiError && <p className="mb-4 rounded-xl border border-bad-line bg-bad-bg px-4 py-3 text-sm text-bad-ink">{t("app.apiDown")}</p>}

        {me?.active_flag === "N" && (
          <p role="alert" className="mb-4 flex items-center gap-2 rounded-xl border border-bad-line bg-bad-bg px-4 py-2.5 text-sm text-bad-ink">
            <span aria-hidden>⛔</span><strong>{String(me.username)}</strong> {t("app.inactiveWarning")}
          </p>
        )}

        {!showLanding && (
          <div className="mb-5 flex flex-wrap items-end justify-between gap-2">
            <div>
              <h1 className="text-2xl font-semibold tracking-tight">{t(current.label)}</h1>
              <p className="text-sm text-muted">{t(current.about)}</p>
            </div>
          </div>
        )}

        {showLanding ? (
          <Landing users={users} onChoose={chooseUser} onOpen={openPage} />
        ) : (
          <main key={page} className="fade-in">
            {page === "beds" && <BedsPage />}
            {page === "dashboard" && <DashboardPage />}
            {page === "admin" && <AdminPage onUsersChanged={loadUsers} />}
            {page === "chat" && <ChatPage />}
          </main>
        )}
      </div>
    </>
  );
}
