// First month 3e: the evening question through the real handler (docs/plans/2026-12-29-first-month-3e-question-messages.md).
// Who is due and one claim a week are the database's rule, proven by test/sql/missed_workout_questions_local.sh.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { assertNoStrayRequests, makeFake, quiet, TEST_CRON_SECRET, withCronSecret, withFetchStub } from "../morning-alert/fake_run.ts";
import { handler } from "./index.ts";

const T = "2031-03-11";
const day = (over: Record<string, unknown> = {}) => ({
  type: "workout", status: "planned", completed_at: null, reason: null, workout_name: "Push Day", template_id: null, ...over,
});

interface World {
  due?: string[];
  /** Users with a streak of 8 days; they get the streak message unless they were asked. */
  streak?: string[];
  rows?: Record<string, Record<string, unknown>>;
  tables?: Record<string, any[]>;
  partial?: string[];
  result?: unknown;
  claim?: (user: string) => unknown;
  dueFails?: boolean;
  failWhen?: (q: any) => boolean;
  deps?: Record<string, unknown>;
}

function world(w: World = {}) {
  const due = w.due ?? ["u1"], streak = w.streak ?? ["u1", "u2"];
  const order: string[] = [], asks: any[] = [], questions: any[] = [], streaks: string[] = [], ends: any[] = [];
  const fake = makeFake(
    {
      user_progress: streak.map((user_id) => ({ id: user_id, user_id, current_streak_days: 8, last_workout_date: "2031-03-10" })),
      workout_logs: [], user_preferences: [], user_daily_snapshots: [], scheduled_workouts: [], ...(w.tables ?? {}),
    },
    [],
    w.failWhen,
    (name, a) => {
      const ok = (data: unknown) => Promise.resolve({ data, error: null });
      if (name === "missed_question_due") {
        asks.push(a);
        if (w.dueFails) return Promise.resolve({ data: null, error: { code: "57014" } });
        return ok(due.filter((id) => a.p_after === null || id > a.p_after).slice(0, 2).map((user_id) => ({ user_id })));
      }
      if (name === "missed_question_claim") {
        order.push(`claim:${a.p_user}:${a.p_day}:${a.p_dry}`);
        const own = w.claim ? w.claim(a.p_user) : true;
        return own instanceof Promise ? own as any : own === "error" ? Promise.resolve({ data: null, error: { code: "x" } }) : ok(own);
      }
      if (name === "missed_question_release") {
        order.push(`release:${a.p_user}:${a.p_day}`);
        return ok(true);
      }
      return null;
    },
  );
  const rowsOf = (id: string) => new Map([["2031-03-10", day({ status: "completed", completed_at: "2031-03-10T10:00:00Z" })], [T, w.rows?.[id] ?? day()]]);
  const deps: any = {
    createClient: () => fake.sb,
    loadPartialDays: async (_s: unknown, ids: string[]) =>
      new Map(ids.filter((id) => w.partial?.includes(id)).map((id) => [id, { planned: 3, logged: 1, left: 2, workoutName: "Push Day" }])),
    loadScheduleDays: async (_s: unknown, ids: string[]) => ({ days: new Map(ids.map((id) => [id, rowsOf(id)])), failed: false }),
    loadScheduleRequests: async (_s: unknown, rs: any[]) => ({
      days: new Map(rs.flatMap((r) => r.userIds).map((id: string) => [id, rowsOf(id)])), failed: false,
    }),
    sendPushNotification: async (p: any) => { order.push(`streak:${p.userId}`); streaks.push(p.userId); return true; },
    sendDetailed: async (p: any) => { order.push(`ask:${p.userId}`); questions.push(p); return w.result ?? "sent"; },
    logCronEnd: async (_i: unknown, status: string, o: any) => void ends.push({ status, summary: o?.errorSummary }),
    todayIST: () => T,
    ...(w.deps ?? {}),
  };
  const run = async (body = "{}") =>
    await withFetchStub((urls) =>
      withCronSecret(async () => {
        const { out } = await quiet(() =>
          handler(new Request("https://example.test/fn", {
            method: "POST",
            headers: { Authorization: `Bearer ${TEST_CRON_SECRET}`, "Content-Type": "application/json" },
            body,
          }), deps));
        assertNoStrayRequests(urls);
        return await out.json();
      })
    );
  return { run, order, asks, questions, streaks, ends, fake };
}
const prefs = (user_id: string, key: string) => ({ user_id, notification_preferences: { [key]: { enabled: false } } });

Deno.test("3e evening: the question goes first, and in place of the streak message", async () => {
  const x = world();
  const r = await x.run();
  assertEquals(x.questions, [{
    userId: "u1",
    title: "No Push Day yet today",
    message: "What got in the way? Tap and tell me. We'll find it a place.",
    screen: "/home",
    timeoutMs: 10_000,
  }]);
  assertEquals(x.streaks, ["u2"]);
  assertEquals(x.order, [`claim:u1:${T}:false`, "ask:u1", "streak:u2"]);
  assertEquals(r.questions_sent, 1);
  assertEquals(x.ends, [{ status: "success", summary: undefined }]);
  assertEquals(x.asks[0], { p_day: T, p_evening: true, p_users: null, p_after: null, p_limit: 1000 });
});

Deno.test("3e evening: it goes without anybody on a streak, and to every page", async () => {
  const x = world({ due: ["a", "b", "c", "d", "e"], streak: [] });
  const r = await x.run();
  assertEquals(x.questions.map((q) => q.userId).sort(), ["a", "b", "c", "d", "e"]);
  assertEquals(x.asks.map((a) => a.p_after), [null, "b", "d", "e"]);
  assertEquals([r.users_checked, r.questions_sent], [0, 5]);
});

Deno.test("3e evening: nobody is asked about a day that is not open, begun, or with reminders off", async () => {
  for (
    const [why, w] of Object.entries<World>({
      rest: { rows: { u1: day({ type: "rest" }) } },
      moved: { rows: { u1: day({ status: "moved" }) } },
      sick: { rows: { u1: day({ reason: "sick" }) } },
      logged: { tables: { workout_logs: [{ id: 1, user_id: "u1", date: T }] } },
      begun: { partial: ["u1"] },
      off: { tables: { user_preferences: [prefs("u1", "workout_reminders")] } },
      veto: { tables: { scheduled_workouts: [{ id: 1, user_id: "u1", scheduled_date: T, date: T, status: "completed" }] } },
      taken: { claim: () => false },
    })
  ) {
    const x = world(w);
    await x.run();
    assertEquals(x.questions, [], why);
    assertEquals(x.ends[0].status, "success", why);
  }
  const begun = world({ partial: ["u1"] });
  await begun.run();
  assertEquals(begun.streaks.sort(), ["u1", "u2"], "the line about what is left goes instead");
});

Deno.test("3e evening: another day's log does not answer for today, and streak alerts off still asks", async () => {
  const x = world({
    tables: { workout_logs: [{ id: 1, user_id: "u1", date: "2031-03-10" }], user_preferences: [prefs("u1", "streak_alerts")] },
  });
  await x.run();
  assertEquals(x.questions.length, 1);
});

Deno.test("3e evening: a refused push gives the week's message back and the streak message goes", async () => {
  const x = world({ result: "refused" });
  await x.run();
  assertEquals(x.order, [`claim:u1:${T}:false`, "ask:u1", `release:u1:${T}`, "streak:u1", "streak:u2"]);
  assertEquals(x.ends, [{ status: "failed", summary: "missed_question_pushes_refused" }]);
});

Deno.test("3e evening: an unknown answer may have arrived, so no second message", async () => {
  const x = world({ result: "unknown" });
  const r = await x.run();
  assertEquals(x.streaks, ["u2"]);
  assertEquals(r.questions_sent, 0);
  assert(!x.order.some((o) => o.startsWith("release")));
});

Deno.test("3e evening: every failure is named, and the streak messages go to everybody", async () => {
  for (
    const [summary, w] of Object.entries<World>({
      missed_question_due_read_failed: { dueFails: true },
      missed_question_claims_failed: { claim: () => "error" },
      missed_question_schedule_read_failed: { deps: { loadScheduleDays: async () => ({ days: new Map(), failed: true }) } },
      "missed_question_schedule_read_failed ": {
        deps: { loadDayVetoes: async (_s: unknown, asks: any[]) => ({
          statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set(asks.map((a) => a.userId)),
        }) },
      },
      missed_question_failed: { deps: { loadScheduleDays: () => { throw new Error("Some text: with detail"); } } },
      missed_question_deadline: { deps: { loadScheduleDays: () => new Promise(() => {}), eveningDeadlineMs: 20 } },
    })
  ) {
    const x = world(w);
    await x.run();
    assertEquals(x.streaks.sort(), ["u1", "u2"], summary);
    assertEquals(x.ends, [{ status: "failed", summary: summary.trim() }]);
    assertEquals(x.questions, []);
  }
  const failedClaim = world({ claim: () => "error" });
  await failedClaim.run();
  assert(failedClaim.order.includes(`release:u1:${T}`), "perhaps written, surely not told");
});

Deno.test("3e evening: preferences that cannot be read ask nobody", async () => {
  const x = world({ failWhen: (q) => q.table === "user_preferences" });
  await x.run();
  assertEquals([x.order, x.questions], [[], []]);
  assertEquals(x.ends[0].status, "failed");
  assert(x.ends[0].summary.startsWith("missed_question_prefs_read_failed"), x.ends[0].summary);
});

Deno.test("3e evening: people found after the time is up are not claimed", async () => {
  let arrive: () => void = () => {};
  const x = world({
    streak: [],
    deps: {
      eveningDeadlineMs: 20,
      loadScheduleDays: () => new Promise((r) => (arrive = () => r({ days: new Map([["u1", new Map([[T, day()]])]]), failed: false }))),
    },
  });
  await x.run();
  arrive();
  await new Promise((r) => setTimeout(r, 20));
  assertEquals(x.order, []);
});

Deno.test("3e evening: a claim that comes back after the time is up is given back, not sent", async () => {
  let answer: (v: unknown) => void = () => {};
  const x = world({ claim: () => new Promise((r) => (answer = r)), deps: { eveningDeadlineMs: 20 } });
  await x.run();
  assertEquals(x.streaks.sort(), ["u1", "u2"]);
  answer({ data: true, error: null });
  await new Promise((r) => setTimeout(r, 5));
  assertEquals(x.questions, []);
  assertEquals(x.order.at(-1), `release:u1:${T}`);
});

Deno.test("3e evening: a dry run asks the same people, sends and writes nothing", async () => {
  const x = world();
  const r = await x.run('{"dry_run":true}');
  assertEquals([r.would_ask, r.would_send, x.questions, x.streaks], [1, 1, [], []]);
  assertEquals(x.order, [`claim:u1:${T}:true`]);
  assertEquals(x.fake.writes, []);
  const broken = world({ claim: () => "error" });
  await broken.run('{"dry_run":true}');
  assertEquals(broken.order, [`claim:u1:${T}:true`]);
  assertEquals(broken.ends, [{ status: "success", summary: "dry_run; missed_question_claims_failed" }]);
});

Deno.test("3e evening: the kill switch, exactly `true`", async () => {
  for (const [value, asked] of [["true", 0], ["1", 1]] as const) {
    Deno.env.set("DISABLE_MISSED_QUESTION", value);
    try {
      const x = world();
      await x.run();
      assertEquals([x.asks.length > 0, x.questions.length], [asked === 1, asked]);
    } finally {
      Deno.env.delete("DISABLE_MISSED_QUESTION");
    }
  }
});

Deno.test("3e evening: without a name the title says workout", async () => {
  const x = world({ rows: { u1: day({ workout_name: null }) } });
  await x.run();
  assertEquals(x.questions[0].title, "No workout yet today");
});

Deno.test("first month 5: whoever gets the Sunday recap gets neither the question nor the streak message", async () => {
  const x = world({ due: ["u1", "u3"], streak: ["u1", "u2", "u3"], deps: { freeRecapTonight: () => Promise.resolve(new Set(["u1"])) } });
  await x.run();
  assertEquals(x.questions.map((q) => q.userId), ["u3"]);
  assertEquals(x.streaks, ["u2"]);
  assertEquals(x.order.filter((o) => o.includes("u1")), []);
});
