// OI-538 Landing 4a: the server port of the app's week-strip rule, over the fixture the Dart test reads
// (test/contracts/server_push_day_rules_parity_test.dart runs the app's own getScheduleForDate + calendarDayStatusOf
// on the same cases).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  calendarDayStatusOf,
  dartTryParseIstDate,
  isStripTrainingDay,
  rowAsShown,
  stripDayStatusOf,
} from "./strip_day.ts";
import type { ScheduleDayRow } from "./schedule_rows.ts";

interface Fixture {
  today: string;
  cases: Array<{
    name: string;
    date: string;
    row: Record<string, unknown> | null;
    status: string;
    shown_status: string | null;
  }>;
  parses: Array<{ text: string; ist_date: string | null }>;
}

const fx: Fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/strip_day_fixture.json", import.meta.url)),
);

/** The row as `schedule_day_rows` returns it: the six text keys, absent ones as null. */
function asServerRow(row: Record<string, unknown> | null): ScheduleDayRow | null {
  if (row === null) return null;
  const t = (k: string) => (typeof row[k] === "string" ? row[k] as string : null);
  return {
    type: t("type"),
    status: t("status"),
    completed_at: t("completed_at"),
    reason: t("reason"),
    workout_name: t("workout_name"),
    template_id: t("template_id"),
  };
}

Deno.test("strip fixture: every case's status and shown row match the app", () => {
  assert(fx.cases.length >= 40, "fixture shrank");
  for (const c of fx.cases) {
    const row = asServerRow(c.row);
    assertEquals(stripDayStatusOf(row, c.date, fx.today), c.status, c.name);
    const shown = rowAsShown(row, c.date);
    const shownStatus = shown === null ? null : (shown.status ?? "(absent)");
    assertEquals(shownStatus, c.shown_status, `${c.name} (shown row)`);
    if (shown !== null && c.shown_status === "planned" && row?.status === "completed") {
      assertEquals(shown.completed_at, null, `${c.name}: a demoted row loses completed_at`);
    }
  }
});

Deno.test("strip fixture: Dart DateTime.tryParse -> IST date, every text", () => {
  assert(fx.parses.length >= 25, "fixture shrank");
  for (const p of fx.parses) {
    assertEquals(dartTryParseIstDate(p.text), p.ist_date, JSON.stringify(p.text));
  }
});

Deno.test("training days of the strip: completed, planned, missed only", () => {
  assert(isStripTrainingDay("completed"));
  assert(isStripTrainingDay("planned"));
  assert(isStripTrainingDay("missed"));
  assert(!isStripTrainingDay("rest"));
  assert(!isStripTrainingDay("none"));
});

Deno.test("calendarDayStatusOf: today is never missed", () => {
  const row: ScheduleDayRow = { type: "workout", status: "skipped", completed_at: null, reason: null, workout_name: null, template_id: null };
  assertEquals(calendarDayStatusOf(row, { isPast: true, isToday: true }), "none");
  assertEquals(calendarDayStatusOf(row, { isPast: true, isToday: false }), "missed");
});

Deno.test("rowAsShown never mutates the stored row", () => {
  const row: ScheduleDayRow = {
    type: "workout",
    status: "completed",
    completed_at: "2026-12-01",
    reason: null,
    workout_name: "Push",
    template_id: null,
  };
  const shown = rowAsShown(row, "2026-12-02");
  assertEquals(shown?.status, "planned");
  assertEquals(row.status, "completed");
  assertEquals(row.completed_at, "2026-12-01");
});
