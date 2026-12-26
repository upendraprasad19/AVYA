// OI-538 Landing 4b-ii-b: the streak freshness read shared by the rank cron and getPromotionStatus.
// deno-lint-ignore-file no-explicit-any
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { freshnessCandidate, loadStreakFreshness } from "./streak_fresh_read.ts";
import { fakeSb } from "./tools/__tests__/fake_sb.ts";
import { scheduleRpc } from "./tools/__tests__/schedule_rpc_fake.ts";

const TODAY = "2031-06-14";
const opts = { label: "t", retryDelayMs: 1 };

Deno.test("freshnessCandidate: the normalised key inside [today - 56, today], else null", () => {
  assertEquals(freshnessCandidate({ last: "2031-06-14T10:00:00" }, TODAY), "2031-06-14");
  assertEquals(freshnessCandidate({ last: "2031-04-19" }, TODAY), "2031-04-19"); // today - 56
  assertEquals(freshnessCandidate({ last: "2031-04-18" }, TODAY), null); // before the floor
  assertEquals(freshnessCandidate({ last: "2031-06-15" }, TODAY), null); // future
  assertEquals(freshnessCandidate({ last: "14/06/2031" }, TODAY), null); // malformed
  assertEquals(freshnessCandidate({ last: null }, TODAY), null);
  assertEquals(freshnessCandidate({ last: 20310614 }, TODAY), null);
});

const completedYesterday = [
  { user_id: "a", day: "2031-06-13", type: "workout", status: "completed" },
];

Deno.test("loadStreakFreshness: a completed last day with nothing missed since is fresh", async () => {
  const { sb } = fakeSb({}, { rpc: scheduleRpc(completedYesterday) });
  const r = await loadStreakFreshness(sb, [{ userId: "a", streak: 9, last: "2031-06-13" }], TODAY, opts);
  assertEquals(r.states.get("a"), "fresh");
  assertEquals([r.asked, r.scheduleFailed, r.vetoAsked, r.vetoFailed], [1, false, 0, 0]);
});

Deno.test("loadStreakFreshness: a missed planned day after the last workout is stale", async () => {
  const rows = [...completedYesterday.map((r) => ({ ...r, day: "2031-06-12" })), {
    user_id: "a", day: "2031-06-13", type: "workout", status: "skipped",
  }];
  const { sb } = fakeSb({}, { rpc: scheduleRpc(rows) });
  const r = await loadStreakFreshness(sb, [{ userId: "a", streak: 9, last: "2031-06-12" }], TODAY, opts);
  assertEquals(r.states.get("a"), "stale");
});

Deno.test("loadStreakFreshness: a schedule read that fails twice makes every asked user unknown", async () => {
  const { sb } = fakeSb({}, {
    rpc: scheduleRpc(completedYesterday, (n) => n === "schedule_day_rows" ? { data: null, error: { code: "X" } } : undefined),
  });
  const r = await loadStreakFreshness(sb, [
    { userId: "a", streak: 9, last: "2031-06-13" },
    { userId: "b", streak: 9, last: "2031-06-13" },
  ], TODAY, opts);
  assertEquals([r.states.get("a"), r.states.get("b")], ["unknown", "unknown"]);
  assertEquals([r.asked, r.scheduleFailed, r.vetoAsked], [2, true, 0]);
});

Deno.test("loadStreakFreshness: a schedule read that fails once is retried (retryDelayMs reaches it)", async () => {
  const { sb, rpcCalls } = fakeSb({}, {
    rpc: scheduleRpc(completedYesterday, (n, _a, nth) =>
      n === "schedule_day_rows" && nth === 0 ? { data: null, error: { code: "X" } } : undefined),
  });
  const t0 = Date.now();
  const r = await loadStreakFreshness(sb, [{ userId: "a", streak: 9, last: "2031-06-13" }], TODAY, {
    label: "t",
    retryDelayMs: 50,
  });
  assertEquals(r.states.get("a"), "fresh");
  assertEquals(Date.now() - t0 < 1500, true); // not the 2,000 ms default
  assertEquals(rpcCalls.filter((c) => c.name === "schedule_day_rows").length >= 2, true);
});

const plannedLastDay = [{ user_id: "a", day: "2031-06-13", type: "workout", status: "planned" }];

Deno.test("loadStreakFreshness: a planned last day is read in the cloud; completed there = fresh", async () => {
  const { sb } = fakeSb({
    scheduled_workouts: [{ id: 1, user_id: "a", scheduled_date: "2031-06-13", status: "completed" }],
  }, { rpc: scheduleRpc(plannedLastDay) });
  const r = await loadStreakFreshness(sb, [{ userId: "a", streak: 9, last: "2031-06-13" }], TODAY, opts);
  assertEquals(r.states.get("a"), "fresh");
  assertEquals([r.vetoAsked, r.vetoFailed], [1, 0]);
});

Deno.test("loadStreakFreshness: a failed veto read makes that user unknown", async () => {
  const { sb } = fakeSb({}, { rpc: scheduleRpc(plannedLastDay), failTables: ["scheduled_workouts"] });
  const r = await loadStreakFreshness(sb, [{ userId: "a", streak: 9, last: "2031-06-13" }], TODAY, opts);
  assertEquals(r.states.get("a"), "unknown");
  assertEquals([r.vetoAsked, r.vetoFailed], [1, 1]);
});

Deno.test("loadStreakFreshness: entries are sorted by last before chunking (fromIST is the oldest)", async () => {
  const rows = [
    { user_id: "a", day: "2031-06-13", type: "workout", status: "completed" },
    { user_id: "b", day: "2031-06-01", type: "workout", status: "completed" },
  ];
  const { sb, rpcCalls } = fakeSb({}, { rpc: scheduleRpc(rows) });
  await loadStreakFreshness(sb, [
    { userId: "a", streak: 9, last: "2031-06-13" },
    { userId: "b", streak: 9, last: "2031-06-01" },
  ], TODAY, opts);
  const first = rpcCalls.find((c) => c.name === "schedule_day_rows")!;
  assertEquals(String(first.args.p_from) <= "2031-06-01", true);
});

Deno.test("loadStreakFreshness: no entries = no read", async () => {
  const { sb, rpcCalls, calls } = fakeSb({}, { rpc: scheduleRpc([]) });
  const r = await loadStreakFreshness(sb, [], TODAY, opts);
  assertEquals([r.asked, rpcCalls.length, calls.length], [0, 0, 0]);
});
