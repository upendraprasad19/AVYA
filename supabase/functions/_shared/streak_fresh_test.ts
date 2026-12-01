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
