/**
 * Writes adherence_fixture.json: the cases the ONE workout-adherence rule is held to by both languages
 * (`_shared/adherence_test.ts` runs the port, test/contracts/server_adherence_parity_test.dart runs the APP's
 * `WorkoutRepository.getWorkoutAdherence`). OI-538 Landing 4e-ii-b. It imports NOTHING from the rule: every expected
 * count is written out here by hand.
 *
 *   ~/.deno/bin/deno run --allow-write=supabase/functions/_shared/testdata supabase/functions/_shared/testdata/capture_adherence_fixture.ts
 *
 * `adherence_test.ts` checks that `fixtureText()` equals the committed file, so a hand edit of the JSON fails.
 *
 * A case: `rows` are the app's local `schedule_<date>` rows (the Dart side seeds them through the writer) and, unless
 * `week_rows` is given, also the server's week rows. An OVERLAY case gives `week_rows` (what the last plan push left in
 * the cloud) and `cloud` (the `scheduled_workouts` rows the fan-out pushed since, per date): the server reads those and
 * must count what the app counts over `rows`. `onboarding` is the profile's `onboarding_completed_at`, `logs` the
 * `wlog_` dates (the server reads the earliest). `days` is the app's `getWorkoutAdherence(days:)` (the tool's period
 * minus one). Today is `TODAY`; the Dart test runs at 10:00 IST on it.
 */

type Row = Record<string, string | null>;
interface Case {
  name: string;
  /** IST today for this case (default `TODAY`). */
  today?: string;
  days: number;
  rows: Record<string, Row>;
  week_rows?: Record<string, Row>;
  cloud?: Record<string, Array<{ status: string | null; completed_at: string | null }>>;
  onboarding?: string;
  logs?: string[];
  expected: { planned: number; completed: number; rate_percent?: number };
}

export const TODAY = "2031-06-14";
const W = (over: Row = {}): Row => ({ type: "workout", status: "planned", ...over });
const DONE = (over: Row = {}): Row => W({ status: "completed", ...over });
const E = (planned: number, completed: number, rate?: number) =>
  rate === undefined ? { planned, completed } : { planned, completed, rate_percent: rate };

export function buildFixture() {
  const cases: Case[] = [
    { name: "nothing planned: no rate (never 0 %)", days: 7, rows: {}, expected: E(0, 0) },
    {
      name: "floor: 2 of 3 is 66, never 67",
      days: 7,
      rows: { "2031-06-08": DONE(), "2031-06-09": W(), "2031-06-10": DONE() },
      expected: E(3, 2, 66),
    },
    { name: "today due is not counted", days: 7, rows: { "2031-06-13": DONE(), [TODAY]: W() }, expected: E(1, 1, 100) },
    {
      name: "today completed is counted",
      days: 7,
      rows: { "2031-06-13": W(), [TODAY]: DONE({ completed_at: "2031-06-14T03:00:00.000Z" }) },
      expected: E(2, 1, 50),
    },
    {
      name: "completed early for a later date reads due",
      days: 7,
      rows: { "2031-06-12": DONE({ completed_at: "2031-06-10T05:00:00.000Z" }) },
      expected: E(1, 0, 0),
    },
    {
      name: "completed_at across the UTC/IST boundary",
      days: 7,
      rows: {
        // 17:00Z = 22:30 IST the same day: completed. 19:00Z the day before = 00:30 IST on the row's day: completed.
        "2031-06-10": DONE({ completed_at: "2031-06-10T17:00:00.000Z" }),
        "2031-06-11": DONE({ completed_at: "2031-06-10T19:00:00.000Z" }),
        // 19:00Z two days before = the IST day before the row's: early, due.
        "2031-06-12": DONE({ completed_at: "2031-06-10T19:00:00.000Z" }),
      },
      expected: E(3, 2, 66),
    },
    {
      name: "a null or unparseable completed_at stays completed",
      days: 7,
      rows: { "2031-06-10": DONE({ completed_at: null }), "2031-06-11": DONE({ completed_at: "not a time" }) },
      expected: E(2, 2, 100),
    },
    {
      name: "moved, dropped, rest status and rest / off types are not counted",
      days: 7,
      rows: {
        "2031-06-08": W({ status: "moved" }),
        "2031-06-09": W({ status: "dropped" }),
        "2031-06-10": W({ status: "rest" }),
        "2031-06-11": W({ type: "rest" }),
        "2031-06-12": W({ type: "off", status: "completed" }),
        "2031-06-13": DONE(),
      },
      expected: E(1, 1, 100),
    },
    {
      name: "pre-onboarding reason, a due logged row out; a completed logged row counted",
      days: 7,
      rows: {
        "2031-06-09": W({ reason: "pre_onboarding" }),
        "2031-06-10": W({ type: "logged" }),
        "2031-06-11": DONE({ type: "logged" }),
      },
      expected: E(1, 1, 100),
    },
    {
      name: "skipped, unknown and null statuses on a training day are due; a null type is training",
      days: 7,
      rows: {
        "2031-06-09": W({ status: "skipped" }),
        "2031-06-10": W({ status: "whatever" }),
        "2031-06-11": W({ status: null }),
        "2031-06-12": DONE({ type: null }),
        "2031-06-13": W({ type: "custom_template" }),
      },
      expected: E(5, 1, 20),
    },
    {
      name: "the window's first day counts, the day before does not (days 7)",
      days: 7,
      rows: { "2031-06-06": DONE(), "2031-06-07": DONE(), "2031-06-08": W() },
      expected: E(2, 1, 50),
    },
    {
      name: "the window's first day counts, the day before does not (days 8)",
      days: 8,
      rows: { "2031-06-05": DONE(), "2031-06-06": DONE(), "2031-06-08": W() },
      expected: E(2, 1, 50),
    },
    {
      name: "anchor from onboarding (Z, IST next day): days before it are out; the anchor day is in",
      days: 7,
      onboarding: "2031-06-09T19:00:00.000Z", // 06-10 00:30 IST
      rows: { "2031-06-09": DONE(), "2031-06-10": W(), "2031-06-11": DONE() },
      expected: E(2, 1, 50),
    },
    {
      name: "anchor from onboarding (+00:00 with microseconds, as the cloud returns it)",
      days: 7,
      onboarding: "2031-06-09T20:30:00.123456+00:00", // 06-10 02:00 IST
      rows: { "2031-06-09": DONE(), "2031-06-10": W(), "2031-06-11": DONE() },
      expected: E(2, 1, 50),
    },
    {
      name: "an earlier workout log moves the anchor back",
      days: 7,
      onboarding: "2031-06-11T04:30:00.000Z",
      logs: ["2031-06-12", "2031-06-09"],
      rows: { "2031-06-08": DONE(), "2031-06-09": DONE(), "2031-06-10": W(), "2031-06-11": DONE() },
      expected: E(3, 2, 66),
    },
    {
      name: "a malformed onboarding stamp gives no anchor",
      days: 7,
      onboarding: "yesterday",
      rows: { "2031-06-08": DONE(), "2031-06-09": W() },
      expected: E(2, 1, 50),
    },
    {
      name: "an onboarding stamp after today drops every day: nothing planned",
      days: 7,
      onboarding: "2031-06-20T04:30:00.000Z",
      rows: { "2031-06-12": DONE() },
      expected: E(0, 0),
    },
    {
      name: "an onboarding stamp with an IST offset",
      days: 7,
      onboarding: "2031-06-10T00:30:00+05:30", // 06-10 IST
      rows: { "2031-06-09": DONE(), "2031-06-10": W(), "2031-06-11": DONE() },
      expected: E(2, 1, 50),
    },
    {
      name: "a completed past day of a deleted template is counted (the server mirrors the deleting device)",
      days: 7,
      rows: {
        "2031-06-11": DONE({ type: "custom_template", template_id: "tmpl_11111111-2222-3333-4444-555555555555" }),
      },
      expected: E(1, 1, 100),
    },
    {
      name: "a window across a year end",
      today: "2032-01-02",
      days: 7,
      rows: { "2031-12-26": DONE(), "2031-12-31": W(), "2032-01-01": DONE() },
      expected: E(3, 2, 66),
    },
    {
      name: "a window across a leap day",
      today: "2032-03-02",
      days: 7,
      rows: { "2032-02-24": DONE(), "2032-02-29": W(), "2032-03-01": DONE() },
      expected: E(3, 2, 66),
    },
    // ── OVERLAY: the week row is older than the app's row; the cloud's day rows carry what changed since. ──
    {
      name: "overlay: completed since the plan push (same IST day)",
      days: 7,
      rows: { "2031-06-12": DONE({ completed_at: "2031-06-12T05:00:00.000Z" }) },
      week_rows: { "2031-06-12": W() },
      cloud: { "2031-06-12": [{ status: "completed", completed_at: "2031-06-12T05:00:00+00:00" }] },
      expected: E(1, 1, 100),
    },
    {
      name: "overlay: completed early since the plan push stays due",
      days: 7,
      rows: { "2031-06-12": DONE({ completed_at: "2031-06-10T05:00:00.000Z" }) },
      week_rows: { "2031-06-12": W() },
      cloud: { "2031-06-12": [{ status: "completed", completed_at: "2031-06-10T05:00:00+00:00" }] },
      expected: E(1, 0, 0),
    },
    {
      name: "overlay: completed with no stamp since the plan push",
      days: 7,
      rows: { "2031-06-12": DONE({ completed_at: null }) },
      week_rows: { "2031-06-12": W() },
      cloud: { "2031-06-12": [{ status: "completed", completed_at: null }] },
      expected: E(1, 1, 100),
    },
    {
      name: "overlay: moved / rest / dropped since the plan push are not counted",
      days: 7,
      rows: { "2031-06-11": W({ status: "moved" }), "2031-06-12": W({ status: "rest" }), "2031-06-13": W({ status: "dropped" }) },
      week_rows: { "2031-06-11": W(), "2031-06-12": W(), "2031-06-13": W() },
      cloud: {
        "2031-06-11": [{ status: "moved", completed_at: null }],
        "2031-06-12": [{ status: "rest", completed_at: null }],
        "2031-06-13": [{ status: "dropped", completed_at: null }],
      },
      expected: E(0, 0),
    },
    {
      name: "overlay: today completed with no week row yet",
      days: 7,
      rows: { [TODAY]: DONE({ completed_at: "2031-06-14T03:00:00.000Z" }) },
      week_rows: {},
      cloud: { [TODAY]: [{ status: "completed", completed_at: "2031-06-14T03:00:00+00:00" }] },
      expected: E(1, 1, 100),
    },
    {
      // The cloud row carries NO stamp, so only the week-row-completed exception keeps the day due (B-pass A-F4).
      name: "overlay: the week row already completed early is not lifted by the cloud",
      days: 7,
      rows: { "2031-06-12": DONE({ completed_at: "2031-06-10T05:00:00.000Z" }) },
      week_rows: { "2031-06-12": DONE({ completed_at: "2031-06-10T05:00:00.000Z" }) },
      cloud: { "2031-06-12": [{ status: "completed", completed_at: null }] },
      expected: E(1, 0, 0),
    },
    {
      name: "overlay: a rest-type week row stays out even when the cloud reads completed",
      days: 7,
      rows: { "2031-06-12": W({ type: "rest", status: "completed" }) },
      week_rows: { "2031-06-12": W({ type: "rest" }) },
      cloud: { "2031-06-12": [{ status: "completed", completed_at: null }] },
      expected: E(0, 0),
    },
  ];
  return { today: TODAY, cases };
}

export function fixtureText(): string {
  return JSON.stringify(buildFixture(), null, 1) + "\n";
}

if (import.meta.main) {
  await Deno.writeTextFile(new URL("./adherence_fixture.json", import.meta.url), fixtureText());
  console.log("wrote adherence_fixture.json");
}
