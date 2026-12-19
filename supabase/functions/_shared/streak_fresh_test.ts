// OI-538 Landing 4a: is the stored streak still the walk's value today? Exact `fresh` per fixture case (an "always
// false" or "always true" port reddens it). The Dart test runs the app's real bookkeeping and walk on the dart:true
// cases of the same file.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { daysBetweenKeys, STREAK_FRESH_MAX_SPAN_DAYS, streakIsCurrent } from "./streak_fresh.ts";
import type { ScheduleDayRow } from "./schedule_rows.ts";

interface Case {
  name: string;
  today: string;
  last_workout_date: string | null;
  rows: Record<string, Record<string, unknown>>;
  fresh: boolean;
}

const fx: { cases: Case[] } = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/streak_fresh_fixture.json", import.meta.url)),
);

function rowsOf(c: Case): Map<string, ScheduleDayRow> {
  const m = new Map<string, ScheduleDayRow>();
  for (const [day, r] of Object.entries(c.rows)) {
    const t = (k: string) => (typeof r[k] === "string" ? r[k] as string : null);
    m.set(day, {
      type: t("type"),
      status: t("status"),
      completed_at: t("completed_at"),
      reason: t("reason"),
      workout_name: t("workout_name"),
      template_id: t("template_id"),
    });
  }
  return m;
}

Deno.test("streak fixture: the exact fresh value of every case", () => {
  assert(fx.cases.length >= 20, "fixture shrank");
  assert(fx.cases.some((c) => c.fresh) && fx.cases.some((c) => !c.fresh), "both answers present");
  for (const c of fx.cases) {
    assertEquals(streakIsCurrent(c.last_workout_date, c.today, rowsOf(c)), c.fresh, c.name);
  }
});

Deno.test("a failed read (no rows) is never fresh", () => {
  for (const c of fx.cases) {
    assertEquals(streakIsCurrent(c.last_workout_date, c.today, null), false, c.name);
  }
});

Deno.test("the span bound is 56 days", () => {
  assertEquals(STREAK_FRESH_MAX_SPAN_DAYS, 56);
  assertEquals(daysBetweenKeys("2026-04-09", "2026-06-04"), 56);
  assertEquals(daysBetweenKeys("2026-06-04", "2026-06-04"), 0);
});

Deno.test("a completed today whose completed_at is missing or unreadable is never fresh, even with last == today", () => {
  // B-pass delta D1: the guard reads today's completion clock; when it cannot be read the answer is the quieter one
  // (no push). The app never shows such a row as planned, so no push is lost (`rowAsShown` keeps it completed).
  const base = fx.cases.find((c) => c.name === "the last workout is today");
  assert(base, "fixture case 'the last workout is today' present");
  assert(streakIsCurrent(base.last_workout_date, base.today, rowsOf(base)), "the base case is fresh");
  for (const stamp of [undefined, "", "not a date", "2026-13-40T10:00:00"]) {
    const rows = structuredClone(base.rows);
    if (stamp === undefined) delete rows[base.today].completed_at;
    else rows[base.today].completed_at = stamp;
    assertEquals(
      streakIsCurrent(base.last_workout_date, base.today, rowsOf({ ...base, rows })),
      false,
      `completed_at ${JSON.stringify(stamp)}`,
    );
  }
});

// ── Hermes fold H-1 (FR2-F2): the week row lags a completion until the next plan push; the user's own
// `scheduled_workouts` row for `last_workout_date` reading `completed` (pushed at once) lets that day count. ─────────
const r = (status: string | null, type: string | null = "workout"): ScheduleDayRow => ({
  type,
  status,
  completed_at: null,
  reason: null,
  workout_name: "Push",
  template_id: null,
});
const LAST = "2026-11-30";
const TODAY_H1 = "2026-12-01";

Deno.test("H-1: week row `planned` + cloud completed -> as completed (fresh); without the flag -> not fresh", () => {
  const days = new Map([[LAST, r("planned")], [TODAY_H1, r("planned")]]);
  assertEquals(streakIsCurrent(LAST, TODAY_H1, days, { lastDayCompletedInCloud: true }), true);
  assertEquals(streakIsCurrent(LAST, TODAY_H1, days, { lastDayCompletedInCloud: false }), false);
  assertEquals(streakIsCurrent(LAST, TODAY_H1, days), false);
});

Deno.test("H-1: no row for the last day + cloud completed -> as completed; a null-status row too", () => {
  assertEquals(streakIsCurrent(LAST, TODAY_H1, new Map([[TODAY_H1, r("planned")]]), { lastDayCompletedInCloud: true }), true);
  assertEquals(streakIsCurrent(LAST, TODAY_H1, new Map([[LAST, r(null)]]), { lastDayCompletedInCloud: true }), true);
});

Deno.test("H-1: a `skipped` (or any other) week-row status is never overridden by the cloud status", () => {
  for (const status of ["skipped", "missed", "pending", "partial"]) {
    const days = new Map([[LAST, r(status)]]);
    assertEquals(streakIsCurrent(LAST, TODAY_H1, days, { lastDayCompletedInCloud: true }), false, status);
  }
});

Deno.test("H-1: the flag never rescues a broken gap day or an empty read", () => {
  const gap = new Map([[LAST, r("planned")]]);
  assertEquals(streakIsCurrent(LAST, "2026-12-02", gap, { lastDayCompletedInCloud: true }), false, "a blank day between");
  assertEquals(streakIsCurrent(LAST, TODAY_H1, null, { lastDayCompletedInCloud: true }), false);
});

Deno.test("H-1: the flag does not turn a completed-early today fresh", () => {
  const days = new Map([[LAST, r("planned")], [TODAY_H1, { ...r("completed"), completed_at: "2026-11-29T08:00:00" }]]);
  assertEquals(streakIsCurrent(LAST, TODAY_H1, days, { lastDayCompletedInCloud: true }), false);
});
