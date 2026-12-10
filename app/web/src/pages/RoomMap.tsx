// The room map of the Beds page: every department, its rooms, and every bed as a coloured dot.
// Click a room to see its beds and the patients in them.
import { useState } from "react";
import type { Row } from "../api";
import { useT } from "../i18n";
import { Badge, Button } from "../ui";

// Colours always come with the status written as text (never colour alone).
export const bedColours: Record<string, string> = {
  AVAILABLE: "#0aac23",
  OCCUPIED: "#257de0",
  CLEANING: "#fbb315",
  MAINTENANCE: "#9c9c9c",
};
const bedTone: Record<string, "ok" | "accent" | "warn" | "plain"> = {
  AVAILABLE: "ok", OCCUPIED: "accent", CLEANING: "warn", MAINTENANCE: "plain",
};
const roomLook: Record<string, { border: string; bg: string; tone: "ok" | "warn" | "bad" | "plain"; icon: string }> = {
  OK: { border: "border-line", bg: "bg-surface", tone: "ok", icon: "" },
  ALMOST_FULL: { border: "border-warn-line", bg: "bg-warn-bg", tone: "warn", icon: "⚠️ " },
  FULL: { border: "border-bad-line", bg: "bg-bad-bg", tone: "bad", icon: "⛔ " },
  NO_BEDS: { border: "border-line", bg: "bg-surface", tone: "plain", icon: "" },
};

function OccupancyBar({ pct, threshold }: { pct: number; threshold: number }) {
  const { t } = useT();
  return (
    <div className="relative mt-2 h-2.5 rounded-full bg-line" role="img" aria-label={t("beds.occupancyBar", { pct, threshold })}>
      <div className="h-full rounded-full transition-all duration-500"
        style={{ width: `${Math.min(pct, 100)}%`, background: pct >= threshold ? "#e5484d" : "#257de0" }} />
      <div className="absolute top-[-4px] h-[18px] w-[2px] rounded bg-ink" style={{ left: `${Math.min(threshold, 100)}%` }}
        title={t("beds.thresholdLine", { threshold })} />
    </div>
  );
}

export function Legend() {
  const { t, tv } = useT();
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-muted">
      {Object.entries(bedColours).map(([status, colour]) => (
        <span key={status} className="flex items-center gap-1.5">
          <span className="h-3 w-3 rounded-[3px]" style={{ background: colour }} />
          <strong className="text-ink">{tv("status", status)}</strong>
        </span>
      ))}
      <span className="flex items-center gap-1.5"><span className="h-3 w-5 rounded border border-warn-line bg-warn-bg" />
        {t("rooms.legendAlmost")}</span>
      <span className="flex items-center gap-1.5"><span className="h-3 w-5 rounded border border-bad-line bg-bad-bg" />
        {t("rooms.legendFull")}</span>
    </div>
  );
}

export default function RoomMap({ departments, rooms, beds, filter, busy, onClean }: {
  departments: Row[]; rooms: Row[]; beds: Row[]; filter: string; busy: boolean; onClean?: (bed: Row) => void;   // only for nurses
}) {
  const { t, tv } = useT();
  const [selected, setSelected] = useState<number | null>(null);
  const matches = (b: Row) => filter === "ALL" || b.bed_status === filter;

  return (
    <div className="space-y-4">
      {departments.map((d) => {
        const deptRooms = rooms.filter((r) => r.department_id === d.department_id);
        const open = deptRooms.find((r) => Number(r.room_id) === selected);
        const pct = Number(d.occupancy_pct ?? 0);
        const threshold = Number(d.alert_threshold_pct);
        return (
          <section key={String(d.department_id)} className="rounded-2xl border border-line bg-surface-2 p-4">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <div>
                <h3 className="text-lg font-semibold leading-tight">{d.department_name}</h3>
                <p className="text-xs text-muted">{t("rooms.count", { rooms: deptRooms.length, beds: d.total_beds, free: d.available_beds })}</p>
              </div>
              <div className="text-right">
                <span className="text-3xl font-semibold tabular-nums text-ok-ink">{d.available_beds}</span>
                <span className="ml-1 text-sm text-muted">{t("rooms.freeOfBeds", { total: d.total_beds })}</span>
                <p className={`text-xs ${pct >= threshold ? "font-medium text-bad-ink" : "text-muted"}`}>
                  {t("rooms.occupied", { pct })} · {pct >= threshold ? t("beds.overThreshold", { threshold }) : t("beds.alertAt", { threshold })}
                </p>
              </div>
            </div>
            <OccupancyBar pct={pct} threshold={threshold} />

            <div className="mt-4 grid grid-cols-2 gap-2.5 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5">
              {deptRooms.map((r) => {
                const look = roomLook[String(r.room_state)] ?? roomLook.NO_BEDS;
                const roomBeds = beds.filter((b) => b.room_id === r.room_id);
                const isOpen = Number(r.room_id) === selected;
                return (
                  <button key={String(r.room_id)} onClick={() => setSelected(isOpen ? null : Number(r.room_id))}
                    aria-expanded={isOpen} title={t("rooms.reminderAt", { n: r.low_beds_threshold })}
                    className={`rounded-xl border-2 p-3 text-left shadow-sm transition hover:-translate-y-0.5 hover:shadow-md ${look.border} ${look.bg} ${
                      isOpen ? "ring-2 ring-accent ring-offset-2 ring-offset-surface-2" : ""}`}>
                    <span className="flex items-center justify-between gap-1">
                      <span className="font-semibold">{r.room_number}</span>
                      {r.room_type !== "GENERAL" && <span className="text-xs uppercase tracking-wide text-muted">{tv("roomType", r.room_type)}</span>}
                    </span>
                    <span className="mt-1 flex items-baseline gap-1">
                      <span className={`text-2xl font-semibold tabular-nums ${Number(r.free_beds) === 0 ? "text-bad-ink" : "text-ok-ink"}`}>{r.free_beds}</span>
                      <span className="text-xs text-muted">{t("rooms.freeOfBeds", { total: r.total_beds })}</span>
                    </span>
                    <span className="mt-2 flex flex-wrap gap-1" aria-hidden>
                      {roomBeds.map((b) => (
                        <span key={String(b.bed_id)} className={`h-3 w-3 rounded-[3px] transition ${matches(b) ? "" : "opacity-20"}`}
                          style={{ background: bedColours[String(b.bed_status)] }} />
                      ))}
                    </span>
                    <span className="mt-2 block">
                      <Badge tone={look.tone}>{look.icon}{tv("roomState", r.room_state)}</Badge>
                    </span>
                  </button>
                );
              })}
            </div>

            {open && (
              <div className="fade-in mt-3 rounded-xl border border-accent bg-surface p-3 shadow-sm">
                <div className="mb-2 flex flex-wrap items-center gap-2">
                  <h4 className="font-semibold">{t("rooms.roomTitle", { room: open.room_number })}</h4>
                  <Badge tone={(roomLook[String(open.room_state)] ?? roomLook.NO_BEDS).tone}>{tv("roomState", open.room_state)}</Badge>
                  <span className="text-xs text-muted">
                    {t("rooms.detail", { occupied: open.occupied_beds, cleaning: open.cleaning_beds })} · {t("rooms.reminderAt", { n: open.low_beds_threshold })}
                  </span>
                  <button onClick={() => setSelected(null)} className="ml-auto rounded px-2 text-sm text-muted hover:text-ink"
                    aria-label={t("rooms.close")}>✕</button>
                </div>
                <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-4">
                  {beds.filter((b) => b.room_id === open.room_id).map((b) => (
                    <div key={String(b.bed_id)}
                      className={`flex items-center justify-between gap-2 rounded-lg border border-line border-l-4 px-3 py-2 text-sm ${matches(b) ? "" : "opacity-40"}`}
                      style={{ borderLeftColor: bedColours[String(b.bed_status)] }}>
                      <span className="min-w-0">
                        <span className="flex items-center gap-2 font-medium">{b.bed_code}
                          <Badge tone={bedTone[String(b.bed_status)] ?? "plain"}>{tv("status", b.bed_status)}</Badge></span>
                        <span className="block truncate text-xs text-muted">{b.patient_name ?? tv("statusAbout", b.bed_status)}</span>
                      </span>
                      {b.bed_status === "CLEANING" && onClean && (
                        <Button kind="plain" disabled={busy} onClick={() => onClean(b)}>{t("beds.markClean")}</Button>
                      )}
                    </div>
                  ))}
                </div>
              </div>
            )}
          </section>
        );
      })}
    </div>
  );
}
