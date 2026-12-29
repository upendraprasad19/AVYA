// First month 5: whom the free Sunday recap goes to, what it says, and that it stays the one message of the evening.
// deno-lint-ignore-file no-explicit-any
import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { makeFake } from "../morning-alert/fake_run.ts";
import { freeRecapOn, freeRecapTonight, freeRecapWeeks, recapSentTo, recapText, sendFreeRecaps, weekCounts } from "./free_recap.ts";
import type { ScheduleDayRow } from "./schedule_rows.ts";

const SUN = "2031-06-15", MON = "2031-06-09", WED = "2031-06-11", FRI = "2031-06-13";
const row = (over: Partial<ScheduleDayRow> = {}): ScheduleDayRow => ({
  type: "workout", status: "planned", completed_at: null, reason: null, workout_name: "Push", template_id: null, ...over,
});
const done = (d: string) => row({ status: "completed", completed_at: `${d}T10:00:00Z` });
const meal = (user_id: string, date: string, id = `${user_id}${date}`) => ({
  id, user_id, date, rev: 1, meal_type: "lunch", entries: [{ id, t: { calories: 600, protein: 30, carbs: 80, fat: 20, fiber: 5 } }],
});

interface World {
  tables?: Record<string, any[]>;
  days?: Record<string, Record<string, ScheduleDayRow>>;
  failWhen?: (q: any) => boolean;
  ok?: boolean;
}
const goodWeek = { [MON]: done(MON), [WED]: done(WED), [FRI]: row() };
function world(w: World = {}) {
  const users = ["u1", "u2"];
  const fake = makeFake({
    users: users.map((id) => ({ id, full_name: id === "u1" ? "Asha Rao" : " ", last_active_at: "2031-06-14T10:00:00Z" })),
    user_day_cards: users.map((user_id) => ({ user_id })),
    subscriptions: [], user_preferences: [], user_daily_snapshots: [], user_sick_days: [], scheduled_workouts: [], coach_memory: [],
    nutrition_logs: [meal("u1", MON), meal("u1", MON, "again"), meal("u1", SUN), meal("u1", "2031-06-08")],
    ...(w.tables ?? {}),
  }, [], w.failWhen);
  const days: NonNullable<World["days"]> = w.days ?? { u1: goodWeek, u2: { [MON]: row(), [SUN]: row() } };
  const asked: any[] = [], pushes: any[] = [];
  const deps = {
    loadScheduleDays: (_s: any, ids: string[], from: string, to: string) => {
      asked.push([from, to]);
      return Promise.resolve({ days: new Map(ids.map((id) => [id, new Map(Object.entries(days[id] ?? {}))])), failed: false });
    },
    sendPushNotification: (p: any) => {
      pushes.push(p);
      return Promise.resolve(w.ok ?? true);
    },
  } as any;
  const who = async () => [...(await freeRecapWeeks(fake.sb, deps, SUN)).keys()];
  return { sb: fake.sb, writes: fake.writes, deps, asked, pushes, who };
}

Deno.test("the week's workouts and days with food, and the words for a good and a quiet week", async () => {
  const x = world();
  const run = await sendFreeRecaps(x.sb, x.deps, { todayIST: SUN, dryRun: false });
  assertEquals(run, { due: 2, sent: 2, errors: 0 });
  assertEquals(x.asked, [[MON, SUN]]);
  assertEquals(
    x.writes.map((w: any) => [w.table, w.op, w.payload.user_id, w.payload.sent_day, w.payload.kind]),
    ["u1", "u2"].map((id) => ["workout_reminder_sends", "upsert", id, SUN, "recap"]),
  );
  assertEquals(x.pushes, [
    { userId: "u1", title: "Your week", message: "2 workouts and 2 days of meals, Asha. See your week.", screen: "/profile/recap" },
    { userId: "u2", title: "Your week", message: "Your plan is still here. One workout restarts it.", screen: "/profile/recap" },
  ]);
  assertEquals(recapText({ name: "Asha", workouts: 1, meals: 1 }).message, "1 workout and 1 day of meals, Asha. See your week.");
  assertEquals(recapText({ name: null, workouts: 3, meals: 0 }).message, "3 workouts. See your week.");
  assertEquals(recapText({ name: "Asha", workouts: 0, meals: 4 }).message, "Your plan is still here, Asha. One workout restarts it.");
});

Deno.test("whom not: PRO, an older app, away for two weeks, switched off, sick today, nothing due", async () => {
  const later = new Date(Date.now() + 9e9).toISOString();
  const cases: Array<[string, World]> = [
    ["PRO", { tables: { subscriptions: [{ id: "s", user_id: "u1", status: "active", end_date: later }] } }],
    ["older app", { tables: { user_day_cards: [{ user_id: "u2" }] } }],
    ["away", { tables: { users: [{ id: "u1", full_name: null, last_active_at: "2031-05-31T18:29:00Z" }, { id: "u2", full_name: null, last_active_at: "2031-05-31T18:30:00.000Z" }] } }],
    ["switched off", { tables: { user_preferences: [{ user_id: "u1", notification_preferences: { weekly_recap: { enabled: false } } }] } }],
    ["sick today", { tables: { user_sick_days: [{ user_id: "u1", days: { [SUN]: {} } }] } }],
    ["sick all week, not protected", { days: { u1: { [MON]: row({ reason: "sick" }), [WED]: row({ reason: "sick" }) }, u2: goodWeek } }],
    ["nothing due", { days: { u1: { [MON]: row({ type: "rest", status: "rest" }) }, u2: goodWeek } }],
  ];
  for (const [name, w] of cases) assertEquals(await world(w).who(), ["u2"], name);
});

Deno.test("the week as the app draws it: a day finished on the phone counts before the week row says so", () => {
  const rows = new Map(Object.entries({ [MON]: row(), [WED]: row({ status: "moved" }), [FRI]: row(), [SUN]: row() }));
  assertEquals(weekCounts(rows, MON, SUN, new Map()), { done: 0, due: 3 });
  const cloud = new Map([
    [MON, { statuses: ["completed"], completedAts: [`${MON}T10:00:00Z`] }],
    [FRI, { statuses: ["rest"], completedAts: [null] }],
  ]);
  assertEquals(weekCounts(rows, MON, SUN, cloud), { done: 1, due: 2 });
  // A sick day whose streak was not protected keeps its workout: it is not owed, and counts when it was done.
  const sick = new Map([[MON, row({ reason: "sick" })], [WED, { ...done(WED), reason: "sick" }]]);
  assertEquals(weekCounts(sick, MON, SUN, new Map()), { done: 1, due: 1 });
});

Deno.test("a dry run counts, sends and writes nothing; a second run the same evening is silent", async () => {
  const x = world();
  assertEquals(await sendFreeRecaps(x.sb, x.deps, { todayIST: SUN, dryRun: true }), { due: 2, sent: 0, errors: 0 });
  assertEquals([x.pushes, x.writes], [[], []]);
  const had = (kind: string, sent_day: string) =>
    world({ tables: { workout_reminder_sends: ["u1", "u2"].map((user_id) => ({ user_id, sent_day, kind })) } });
  const again = had("recap", SUN);
  assertEquals(await sendFreeRecaps(again.sb, again.deps, { todayIST: SUN, dryRun: false }), { due: 0, sent: 0, errors: 0 });
  assertEquals([...await recapSentTo(again.sb, ["u1"], SUN)], ["u1"]);
  for (const other of [had("recap", "2031-06-08"), had("early", SUN)]) {
    assertEquals((await sendFreeRecaps(other.sb, other.deps, { todayIST: SUN, dryRun: false })).sent, 2);
  }
  // What the coach keeps of the person changes on every chat: it says nothing about a message of today.
  const chatted = world({ tables: { coach_memory: [{ user_id: "u1", last_proactive_type: "weekly_recap", updated_at: new Date().toISOString() }] } });
  assertEquals((await sendFreeRecaps(chatted.sb, chatted.deps, { todayIST: SUN, dryRun: false })).sent, 2);
});

Deno.test("not on a Monday, not with the switch", async () => {
  const x = world();
  assertEquals((await sendFreeRecaps(x.sb, x.deps, { todayIST: "2031-06-16", dryRun: false })).due, 0);
  assertEquals((await freeRecapTonight(x.sb, "2031-06-14", x.deps)).size, 0);
  assertEquals([...await freeRecapTonight(x.sb, SUN, x.deps)], ["u1", "u2"]);
  Deno.env.set("DISABLE_FREE_RECAP", "true");
  try {
    assertEquals((await sendFreeRecaps(x.sb, x.deps, { todayIST: SUN, dryRun: false })).due, 0);
    assertEquals((await freeRecapTonight(x.sb, SUN, x.deps)).size, 0);
  } finally {
    Deno.env.delete("DISABLE_FREE_RECAP");
  }
  assertEquals([freeRecapOn(undefined), freeRecapOn("1"), freeRecapOn("true")], [true, true, false]);
});

Deno.test("a failed read: nobody is written to, the run says so, and nobody is left out elsewhere", async () => {
  for (const table of ["users", "user_day_cards", "user_preferences", "subscriptions", "nutrition_logs", "scheduled_workouts", "user_sick_days"]) {
    const x = world({ failWhen: (q) => q.table === table });
    await assertRejects(() => freeRecapWeeks(x.sb, x.deps, SUN), Error, undefined, table);
    const run = await sendFreeRecaps(x.sb, x.deps, { todayIST: SUN, dryRun: false });
    assertEquals([run.sent, x.pushes.length, run.problem?.startsWith("free_recap_")], [0, 0, true], table);
    assertEquals((await freeRecapTonight(x.sb, SUN, x.deps)).size, 0, table);
  }
  const options: unknown[] = [];
  const y = world();
  const from = y.sb.from;
  y.sb.from = (table: string) => {
    const b = from(table), upsert = b.upsert;
    b.upsert = (payload: unknown, o: unknown) => (options.push(o), upsert(payload));
    return b;
  };
  await sendFreeRecaps(y.sb, y.deps, { todayIST: SUN, dryRun: false });
  assertEquals(options, [{ onConflict: "user_id" }, { onConflict: "user_id" }], "one row a person");
  const refused = world({ ok: false });
  assertEquals(await sendFreeRecaps(refused.sb, refused.deps, { todayIST: SUN, dryRun: false }), {
    due: 2, sent: 0, errors: 2, problem: "free_recap_pushes_failed",
  });
  assertEquals(refused.writes, [], "the 21:00 nudge still comes");
  const x = world({ failWhen: (q) => q.table === "workout_reminder_sends" && q.filters.length > 0 });
  assertEquals((await sendFreeRecaps(x.sb, x.deps, { todayIST: SUN, dryRun: false })).sent, 0, "who had it is not known");
  const unmarked = world({ failWhen: (q) => q.table === "workout_reminder_sends" && q.filters.length === 0 });
  assertEquals(await sendFreeRecaps(unmarked.sb, unmarked.deps, { todayIST: SUN, dryRun: false }), {
    due: 2, sent: 2, errors: 0, problem: "free_recap_mark_failed",
  });
});
