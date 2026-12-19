// OI-538 Landing 4e-ii-b: getProgressSummary's adherence is the app's (`getWorkoutAdherence`), read from the week rows
// (`schedule_day_rows` / `schedule_day_bounds`) with the cloud's newer day statuses, the onboarding stamp and the
// earliest workout log. Plan: docs/plans/2026-12-01-coach-parity-l4.md "4e-ii-b normative spec" + folds v1.1-v1.3.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { getProgressSummaryTool } from "../progress/getProgressSummary.ts";
import { addDaysToKey } from "../../schedule_rows.ts";
import { type FakeRpc, fakeSb } from "./fake_sb.ts";
import { scheduleRpc } from "./schedule_rpc_fake.ts";
import type { ToolContext } from "../types.ts";

// A fixed clock: 2031-06-14 10:00 IST.
const NOW = new Date("2031-06-14T04:30:00Z");
const TODAY = "2031-06-14";
const ago = (n: number) => addDaysToKey(TODAY, -n);
const JOINED = "2030-01-01T00:00:00Z"; // before every window below (365 days back is 2030-06-15)

function ctx(
  weekRows: any[],
  tables: Record<string, any[]> = {},
  opts: { rpc?: FakeRpc; failTables?: string[]; failIf?: (c: any) => boolean } = {},
  extra: Partial<ToolContext> = {},
) {
  const fake = fakeSb({
    user_profile: [{ user_id: "u1", target_history: null, onboarding_completed_at: JOINED }],
    ...tables,
  }, { rpc: scheduleRpc(weekRows), ...opts });
  const c = { userId: "u1", isPro: false, sb: fake.sb, requestId: "t", now: NOW, readRetryDelayMs: 0, ...extra } as
    ToolContext;
  return { c, fake };
}

const run = (c: ToolContext, periodDays = 7) => getProgressSummaryTool.handler!(c, { periodDays }) as Promise<any>;
const row = (day: string, over: Record<string, unknown> = {}) => ({ user_id: "u1", day, type: "workout", status: "planned", ...over });
const cloud = (day: string, status: string | null, completed_at: string | null = null) => ({
  id: Math.floor(Math.random() * 1e9),
  user_id: "u1",
  scheduled_date: day,
  status,
  completed_at,
});
const counts = (r: any) => [r.workouts_planned, r.workouts_completed, r.adherence_pct];

Deno.test("4e-ii-b: the week rows, classified as the app does (rest, moved, dropped, pre-onboarding, today pending out)", async () => {
  const { c } = ctx([
    row(ago(6), { status: "completed", completed_at: `${ago(6)}T05:00:00Z` }),
    row(ago(5), { status: "completed" }),
    row(ago(4)), // due, not done
    row(ago(3), { type: "rest", status: "completed" }),
    row(ago(2), { status: "moved" }),
    row(ago(1), { status: "dropped" }),
    row(TODAY), // today, not done: not counted
  ]);
  const r = await run(c);
  assertEquals(counts(r), [3, 2, 66]); // floor(200 / 3), never round (67)
  assertEquals(r.adherence_unavailable, undefined);
});

Deno.test("4e-ii-b: a pre-onboarding reason, an off type and a not-completed logged row are not counted", async () => {
  const { c } = ctx([
    row(ago(6), { reason: "pre_onboarding" }),
    row(ago(5), { type: "off" }),
    row(ago(4), { type: "logged" }),
    row(ago(3), { type: "logged", status: "completed" }),
  ]);
  assertEquals(counts(await run(c)), [1, 1, 100]);
});

Deno.test("4e-ii-b: nothing planned leaves adherence_pct OUT (never 0 %) and is not 'unavailable'", async () => {
  const { c } = ctx([]);
  const r = await run(c);
  assertEquals([r.workouts_planned, r.workouts_completed], [0, 0]);
  assertEquals("adherence_pct" in r, false);
  assertEquals(r.adherence_unavailable, undefined);
});

Deno.test("4e-ii-b: today counts once it is completed", async () => {
  const { c } = ctx([row(TODAY, { status: "completed", completed_at: `${TODAY}T03:00:00Z` })]);
  assertEquals(counts(await run(c)), [1, 1, 100]);
});

Deno.test("4e-ii-b: a day completed early for a later date reads planned (the strip's demotion)", async () => {
  const { c } = ctx([row(ago(2), { status: "completed", completed_at: `${ago(4)}T05:00:00Z` })]);
  assertEquals(counts(await run(c)), [1, 0, 0]);
});

Deno.test("4e-ii-b: the window's first day is read for every period (weeks = ceil(periodDays / 7))", async () => {
  for (const p of [7, 8, 9, 30, 365]) {
    const first = ago(p - 1);
    const { c } = ctx([
      row(first, { status: "completed" }),
      row(ago(p), { status: "completed" }), // the day before the window: never counted
    ]);
    assertEquals(counts(await run(c, p)), [1, 1, 100], `periodDays ${p}`);
  }
});

Deno.test("4e-ii-b: days before the anchor are not counted; the anchor is the earlier of onboarding and the first log", async () => {
  const rows = [row(ago(6), { status: "completed" }), row(ago(5)), row(ago(4), { status: "completed" })];
  // Joined (IST) on ago(5): ago(6) dropped.
  const joined = ctx(rows, { user_profile: [{ user_id: "u1", onboarding_completed_at: `${ago(6)}T19:00:00Z` }] });
  assertEquals(counts(await run(joined.c)), [2, 1, 50]);
  // A log on ago(6) moves the anchor back: counted again.
  const logged = ctx(rows, {
    user_profile: [{ user_id: "u1", onboarding_completed_at: `${ago(6)}T19:00:00Z` }],
    workout_logs: [{ id: 1, user_id: "u1", date: ago(6) }],
  });
  assertEquals(counts(await run(logged.c)), [3, 2, 66]);
  // Two logs: the EARLIEST is the anchor, never the latest (B-pass B-F1; the read orders by date ascending).
  const two = ctx(rows, {
    user_profile: [{ user_id: "u1", onboarding_completed_at: `${ago(1)}T04:30:00Z` }],
    workout_logs: [{ id: 2, user_id: "u1", date: ago(4) }, { id: 1, user_id: "u1", date: ago(6) }],
  });
  assertEquals(counts(await run(two.c)), [3, 2, 66]);
  // No stamp and no log: no anchor.
  const none = ctx(rows, { user_profile: [] });
  assertEquals(counts(await run(none.c)), [3, 2, 66]);
});

Deno.test("4e-ii-b overlay: a day the cloud completed since the last plan push counts (completed the same IST day)", async () => {
  const { c } = ctx([row(ago(3))], { scheduled_workouts: [cloud(ago(3), "completed", `${ago(3)}T17:00:00Z`)] });
  assertEquals(counts(await run(c)), [1, 1, 100]);
});

Deno.test("4e-ii-b overlay: a cloud completion on an EARLIER IST day stays due (never louder than the app)", async () => {
  // 19:00Z is the next IST day: ago(4)T19:00Z = ago(3) IST, the same day -> completed; ago(5)T19:00Z = ago(4) -> early.
  const same = ctx([row(ago(3))], { scheduled_workouts: [cloud(ago(3), "completed", `${ago(4)}T19:00:00Z`)] });
  assertEquals(counts(await run(same.c)), [1, 1, 100]);
  const early = ctx([row(ago(3))], { scheduled_workouts: [cloud(ago(3), "completed", `${ago(5)}T19:00:00Z`)] });
  assertEquals(counts(await run(early.c)), [1, 0, 0]);
  // The week row itself completed early, the cloud too: due.
  const both = ctx([row(ago(3), { status: "completed", completed_at: `${ago(5)}T05:00:00Z` })], {
    scheduled_workouts: [cloud(ago(3), "completed", `${ago(5)}T05:00:00Z`)],
  });
  assertEquals(counts(await run(both.c)), [1, 0, 0]);
  // Two cloud rows, one of them early: due.
  const two = ctx([row(ago(3))], {
    scheduled_workouts: [cloud(ago(3), "completed", `${ago(3)}T05:00:00Z`), cloud(ago(3), "completed", `${ago(6)}T05:00:00Z`)],
  });
  assertEquals(counts(await run(two.c)), [1, 0, 0]);
  // Today completed early for today (a stamp on yesterday): not counted at all.
  const today = ctx([row(TODAY)], { scheduled_workouts: [cloud(TODAY, "completed", `${ago(1)}T05:00:00Z`)] });
  assertEquals(counts(await run(today.c)), [0, 0, undefined]);
});

Deno.test("4e-ii-b overlay: a week row moved or dropped away from today is never turned into a completion", async () => {
  for (const status of ["moved", "dropped"]) {
    const { c } = ctx([row(TODAY, { status })], { scheduled_workouts: [cloud(TODAY, "completed", null)] });
    assertEquals(counts(await run(c)), [0, 0, undefined], status);
  }
});

Deno.test("4e-ii-b overlay: today completed in the cloud with no week row counts; a null completed_at is completed", async () => {
  const { c } = ctx([], { scheduled_workouts: [cloud(TODAY, "completed", null)] });
  assertEquals(counts(await run(c)), [1, 1, 100]);
});

Deno.test("4e-ii-b overlay: a cloud move / drop / rest excludes the day; mixed statuses keep the week row", async () => {
  const moved = ctx([row(ago(3)), row(ago(2))], {
    scheduled_workouts: [cloud(ago(3), "moved"), cloud(ago(2), "rest")],
  });
  assertEquals(counts(await run(moved.c)), [0, 0, undefined]);
  const mixed = ctx([row(ago(3))], { scheduled_workouts: [cloud(ago(3), "moved"), cloud(ago(3), "planned")] });
  assertEquals(counts(await run(mixed.c)), [1, 0, 0]);
  const partly = ctx([row(ago(3))], { scheduled_workouts: [cloud(ago(3), "completed"), cloud(ago(3), "planned")] });
  assertEquals(counts(await run(partly.c)), [1, 0, 0]);
});

Deno.test("4e-ii-b overlay: a past day on a deleted template is still counted (the app keeps past ghost days)", async () => {
  const tmpl = "tmpl_11111111-2222-3333-4444-555555555555";
  const { c, fake } = ctx([row(ago(3), { type: "custom_template", template_id: tmpl })], {
    workout_templates: [{ id: tmpl.substring(5), user_id: "u1", deleted_at: "2031-06-01T00:00:00Z" }],
  });
  assertEquals(counts(await run(c)), [1, 0, 0]);
  assertEquals(fake.calls.some((x: any) => x.table === "workout_templates"), false);
});

Deno.test("4e-ii-b: the cloud statuses are asked only for the due days and today, at most 100 dates per request", async () => {
  const rows = [];
  for (let i = 1; i < 365; i++) rows.push(row(ago(i), i % 2 === 0 ? { status: "completed" } : {}));
  const { c, fake } = ctx(rows);
  const r = await run(c, 365);
  assertEquals([r.workouts_planned, r.workouts_completed], [364, 182]);
  const sw = fake.calls.filter((x: any) => x.table === "scheduled_workouts");
  assertEquals(sw.length, 2); // B-pass B-F4: 183 dates = 100 + 83 (the URL stays short)
  const lists = sw.map((x: any) => x.filters.find(([op, col]: any) => op === "in" && col === "scheduled_date")?.[2] as string[]);
  assert(lists.every((l: string[]) => l.length <= 100));
  const asked = new Set(lists.flat());
  assertEquals(asked.size, 183); // the 182 due days + today
  assert(asked.has(TODAY));
});

for (
  const [name, opts] of [
    ["the week-row read fails", { rpc: scheduleRpc([], (n) => n === "schedule_day_rows" ? { data: null, error: { code: "X" } } : undefined) }],
    ["the bounds read fails", { rpc: scheduleRpc([], (n) => n === "schedule_day_bounds" ? { data: null, error: { code: "X" } } : undefined) }],
    ["the earliest-log read fails", { failTables: ["workout_logs"] }],
    ["the cloud-status read fails", { failIf: (call: any) => call.table === "scheduled_workouts" }],
    ["the profile read fails", { failTables: ["user_profile"] }],
  ] as Array<[string, any]>
) {
  Deno.test(`4e-ii-b: ${name}: adherence unavailable (no number), the rest of the summary stands`, async () => {
    const { c } = ctx([row(ago(3), { status: "completed" })], {
      weight_logs: [{ id: 1, user_id: "u1", date: ago(2), weight_kg: 70 }],
    }, opts);
    const r = await run(c);
    assertEquals(r.adherence_unavailable, true);
    assertEquals(counts(r), [null, null, null]);
    assertEquals(r.weight_logs_count, 1);
    assertEquals(r.workout_days_logged, 0);
  });
}

Deno.test("4e-ii-b: a schedule read that never answers: the rest inside the budget, adherence unavailable", async () => {
  const hang: FakeRpc = (n, a, nth) => n === "schedule_day_rows" ? "hang" : scheduleRpc([])(n, a, nth);
  const { c } = ctx([], {}, { rpc: hang }, { softDeadlineMs: { adherence: 200 } });
  const t0 = Date.now();
  const r = await run(c);
  assert(Date.now() - t0 < 2000);
  assertEquals(r.adherence_unavailable, true);
  assertEquals(r.workout_days_logged, 0);
});

Deno.test("4e-ii-b: rows that answer after the deadline start no further read", async () => {
  const { c, fake } = ctx([row(ago(3))], {}, {}, { softDeadlineMs: { adherence: 50 } });
  const inner = fake.sb.rpc.bind(fake.sb);
  let timer: ReturnType<typeof setTimeout> | undefined;
  let delayed = false;
  fake.sb.rpc = (name: string, args: Record<string, unknown>) => {
    // Only the FIRST rows call is late; the loader's next page and the bounds then answer at once, so without the
    // cancelled check the veto read WOULD start inside the wait below.
    const late = name === "schedule_day_rows" && !delayed;
    if (late) delayed = true;
    const p = late
      ? new Promise((res) => {
        timer = setTimeout(() => res(inner(name, args)), 300);
      })
      : inner(name, args);
    return Object.assign(p, { limit: () => p });
  };
  const r = await run(c);
  assertEquals(r.adherence_unavailable, true);
  await new Promise((res) => setTimeout(res, 500)); // let the late rows arrive and the loader finish
  if (timer !== undefined) clearTimeout(timer);
  assertEquals(fake.rpcCalls.some((x: any) => x.name === "schedule_day_bounds"), true); // the loader did finish
  assertEquals(fake.calls.some((x: any) => x.table === "scheduled_workouts"), false);
});

Deno.test("4e-ii-b: a main read that throws still waits for the adherence read (no timer outlives the handler)", async () => {
  // B-pass B-F2: the schedule read never answers; weight_logs fails, so the main Promise.all rejects at once. The
  // handler must await the adherence promise (its 150 ms deadline) before it rethrows; without that await the
  // deadline's timer would still be pending when the test ends (Deno's sanitizer fails the test) and the rejection
  // would come before the deadline.
  const hang: FakeRpc = (n, a, nth) => n === "schedule_day_rows" ? "hang" : scheduleRpc([])(n, a, nth);
  const { c } = ctx([], {}, { rpc: hang, failTables: ["weight_logs"] }, { softDeadlineMs: { adherence: 150 } });
  const t0 = Date.now();
  let threw = false;
  try {
    await run(c);
  } catch {
    threw = true;
  }
  assert(threw, "the failed main read still throws");
  assert(Date.now() - t0 >= 140, "the handler waited for the adherence deadline before rethrowing");
});

Deno.test("4e-ii-b: an rpc that throws synchronously is unavailable, never a rejected tool", async () => {
  const { c, fake } = ctx([]);
  fake.sb.rpc = () => {
    throw new Error("boom");
  };
  const r = await run(c);
  assertEquals(r.adherence_unavailable, true);
});
