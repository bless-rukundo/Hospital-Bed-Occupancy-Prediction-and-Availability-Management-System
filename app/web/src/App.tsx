// The page frame: choose who you are ("log in as"), then one of the pages.
import { useEffect, useState } from "react";
import { getData, setCurrentUser, type Row } from "./api";
import BedsPage from "./pages/BedsPage";
import DashboardPage from "./pages/DashboardPage";
import AdminPage from "./pages/AdminPage";

const pages = [
  { key: "beds", label: "Beds & patients" },
  { key: "dashboard", label: "Findings dashboard" },
  { key: "admin", label: "Administration" },
] as const;
type PageKey = (typeof pages)[number]["key"];

export default function App() {
  const [users, setUsers] = useState<Row[]>([]);
  const [userId, setUserId] = useState<number | null>(null);
  const [page, setPage] = useState<PageKey>("beds");
  const [apiError, setApiError] = useState<string | null>(null);

  const loadUsers = () =>
    getData("users")
      .then((list) => {
        setUsers(list);
        setApiError(null);
      })
      .catch(() => setApiError("Cannot reach the API. Start it with: cd app/api, then npm run dev"));

  useEffect(() => {
    loadUsers();
  }, []);

  const chooseUser = (id: number) => {
    setUserId(id);
    setCurrentUser(id);
  };

  const me = users.find((u) => u.user_id === userId);

  return (
    <div className="mx-auto max-w-6xl px-4 py-4">
      <header className="mb-4 flex flex-wrap items-center gap-3 border-b border-black/10 pb-3">
        <div className="mr-auto">
          <h1 className="text-xl font-semibold">HBOPAMS</h1>
          <p className="text-sm text-[#666666]">Hospital Bed Occupancy Prediction and Availability Management</p>
        </div>
        <label className="text-sm">
          <span className="mr-2 text-[#666666]">Logged in as</span>
          <select
            className="rounded-md border border-black/15 bg-white px-2 py-1.5"
            value={userId ?? ""}
            onChange={(e) => chooseUser(Number(e.target.value))}
            onFocus={loadUsers}
          >
            <option value="" disabled>choose a user…</option>
            {users.map((u) => (
              <option key={String(u.user_id)} value={String(u.user_id)}>
                {u.username} ({u.roles}){u.active_flag === "N" ? " – INACTIVE" : ""}
              </option>
            ))}
          </select>
        </label>
      </header>

      {apiError && <p className="mb-4 rounded-md bg-red-50 px-4 py-3 text-sm text-red-800">{apiError}</p>}

      <nav className="mb-4 flex gap-1">
        {pages.map((p) => (
          <button
            key={p.key}
            onClick={() => setPage(p.key)}
            className={`rounded-md px-3 py-1.5 text-sm font-medium ${
              page === p.key ? "bg-[#1757ac] text-white" : "text-[#191919] hover:bg-black/5"
            }`}
          >
            {p.label}
          </button>
        ))}
      </nav>

      {!me && page !== "dashboard" ? (
        <p className="rounded-md border border-black/10 bg-white px-4 py-6 text-center text-sm text-[#666666]">
          Choose a user at the top right. Each user has one role (receptionist, nurse, doctor or administrator),
          and Oracle checks that role for every action.
        </p>
      ) : (
        <>
          {page === "beds" && <BedsPage />}
          {page === "dashboard" && <DashboardPage />}
          {page === "admin" && <AdminPage onUsersChanged={loadUsers} />}
        </>
      )}
    </div>
  );
}
