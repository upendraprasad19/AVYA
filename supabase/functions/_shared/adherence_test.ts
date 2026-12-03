// OI-538 Landing 4e-ii-b: the server port of the app's workout adherence over the shared fixture (the Dart test
// test/contracts/server_adherence_parity_test.dart runs the APP's `getWorkoutAdherence` over the same cases), plus
// the pure overlay's cases the loader cannot produce (one cloud row per user and day, migration 013).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { anchorKeyOf, classifyScheduleDay, type CloudDay, daysToAsk, overlayVetoes, workoutAdherence } from "./adherence.ts";
import { addDaysToKey, type ScheduleDayRow } from "./schedule_rows.ts";
import { fixtureText } from "./testdata/capture_adherence_fixture.ts";

const FIXTURE = new URL("./testdata/adherence_fixture.json", import.meta.url);

const asRow = (r: Record<string, string | null>): ScheduleDayRow => ({
  type: r.type ?? null,
  status: r.status ?? null,
  completed_at: r.completed_at ?? null,
  reason: r.reason ?? null,
  workout_name: r.workout_name ?? null,
  template_id: r.template_id ?? null,
});

Deno.test("the committed fixture is exactly what capture_adherence_fixture.ts writes", async () => {
  assertEquals(await Deno.readTextFile(FIXTURE), fixtureText());
});

const fixture = JSON.parse(await Deno.readTextFile(FIXTURE));
for (const c of fixture.cases) {
  Deno.test(`adherence port equals the fixture: ${c.name}`, () => {
    const today: string = c.today ?? fixture.today;
    const from = addDaysToKey(today, -c.days);
    const weekRows = new Map<string, ScheduleDayRow>(
      Object.entries(c.week_rows ?? c.rows).map(([d, r]) => [d, asRow(r as Record<string, string | null>)]),
    );
    let cloud: Map<string, CloudDay> | undefined;
    if (c.cloud) {
      // Only the days the handler asks about reach the overlay (`daysToAsk`).
      const asked = new Set(daysToAsk(weekRows, from, today));
      cloud = new Map();
      for (const [d, list] of Object.entries(c.cloud as Record<string, Array<{ status: string | null; completed_at: string | null }>>)) {
        if (!asked.has(d)) continue;
        cloud.set(d, { statuses: list.map((x) => x.status), completedAts: list.map((x) => x.completed_at) });
      }
    }
    const logs: string[] = c.logs ?? [];
    const earliest = logs.length > 0 ? [...logs].sort()[0] : null;
    const got = workoutAdherence(weekRows, anchorKeyOf(c.onboarding ?? null, earliest), from, today, cloud);
    // The app's map names the rate `rate_percent` and omits it at planned 0.
    const asApp = got.ratePercent === undefined
      ? { planned: got.planned, completed: got.completed }
      : { planned: got.planned, completed: got.completed, rate_percent: got.ratePercent };
    assertEquals(asApp, c.expected);
  });
}

Deno.test("classifyScheduleDay: the Dart table, in order", () => {
  const r = (o: Partial<ScheduleDayRow>) => ({ ...asRow({}), ...o });
  assertEquals(classifyScheduleDay(null), "excluded");
  assertEquals(classifyScheduleDay(r({ type: "rest", status: "completed" })), "excluded");
  assertEquals(classifyScheduleDay(r({ status: "dropped" })), "excluded");
  assertEquals(classifyScheduleDay(r({ reason: "pre_onboarding", status: "completed" })), "excluded");
  assertEquals(classifyScheduleDay(r({ type: "logged", status: "completed" })), "completed");
  assertEquals(classifyScheduleDay(r({ type: "logged" })), "excluded");
  assertEquals(classifyScheduleDay(r({ type: "", status: "" })), "pending");
});

Deno.test("anchorKeyOf: the earlier of the onboarding IST day and the log date; junk ignored", () => {
  assertEquals(anchorKeyOf("2031-05-01T19:00:00Z", null), "2031-05-02"); // never slice(0, 10)
  assertEquals(anchorKeyOf("2031-05-01T19:00:00Z", "2031-04-30"), "2031-04-30");
  assertEquals(anchorKeyOf(null, "2031-04-30extra"), "2031-04-30");
  assertEquals(anchorKeyOf("junk", "30-04-2031"), null);
  assertEquals(anchorKeyOf(42, 42), null);
});

Deno.test("overlayVetoes (pure): several cloud rows, one of them early, stay due; nothing read keeps the week row", () => {
  const week = asRow({ type: "workout", status: "planned" });
  const two: CloudDay = {
    statuses: ["completed", "completed"],
    completedAts: ["2031-06-12T05:00:00Z", "2031-06-09T05:00:00Z"],
  };
  const shown = overlayVetoes(week, "2031-06-12", two);
  assertEquals(shown?.status, "completed");
  assertEquals(shown?.completed_at, "2031-06-09T05:00:00Z"); // the demoting stamp, so rowAsShown reads it due
  assertEquals(overlayVetoes(week, "2031-06-12", undefined), week);
  assertEquals(overlayVetoes(week, "2031-06-12", { statuses: [], completedAts: [] }), week);
  assertEquals(overlayVetoes(null, "2031-06-12", undefined), null);
});

Deno.test("overlayVetoes (pure): a moved / dropped week row is kept; a week row already completed is kept", () => {
  const cloud: CloudDay = { statuses: ["completed"], completedAts: [null] };
  for (const status of ["moved", "dropped", "completed"]) {
    const week = asRow({ type: "workout", status, completed_at: "2031-06-01T00:00:00Z" });
    assertEquals(overlayVetoes(week, "2031-06-12", cloud), week, status);
  }
});

Deno.test("overlayVetoes (pure): a rest / off-type week row lifted to completed is still not counted (B-pass A-F4)", () => {
  const cloud: CloudDay = { statuses: ["completed"], completedAts: [null] };
  for (const type of ["rest", "off"]) {
    const shown = overlayVetoes(asRow({ type, status: "planned" }), "2031-06-12", cloud);
    assertEquals(shown?.status, "completed");
    assertEquals(classifyScheduleDay(shown), "excluded", type);
  }
});

Deno.test("daysToAsk: the due days and today, never a counted or excluded day", () => {
  const rows = new Map<string, ScheduleDayRow>([
    ["2031-06-10", asRow({ type: "workout", status: "planned" })],
    ["2031-06-11", asRow({ type: "workout", status: "completed" })],
    ["2031-06-12", asRow({ type: "rest" })],
  ]);
  assertEquals(daysToAsk(rows, "2031-06-09", "2031-06-14"), ["2031-06-10", "2031-06-14"]);
});
