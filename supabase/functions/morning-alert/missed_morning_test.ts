// First month 3e: the question about yesterday at the end of the morning message, through the real handler
// (docs/plans/2026-12-29-first-month-3e-question-messages.md).
// deno-lint-ignore-file no-explicit-any
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handler } from "./index.ts";
import { assertNoStrayRequests, makeFake, quiet, TEST_CRON_SECRET, withCronSecret, withFetchStub } from "./fake_run.ts";

// 07:00 IST on Wednesday 2031-03-12.
const NOW = new Date("2031-03-12T01:30:00Z");
const T = "2031-03-12", Y = "2031-03-11";
const day = (over: Record<string, unknown> = {}) => ({
  type: "workout", status: "planned", completed_at: null, reason: null, workout_name: "Push Day", template_id: null, ...over,
});
const Q = " Push Day didn't happen yesterday. What got in the way? Tap and tell me.";

interface World {
  due?: string[];
  row?: Record<string, unknown>;
  tables?: Record<string, any[]>;
  partial?: string[];
  claim?: boolean | "error";
  dueFails?: boolean;
  dueHangs?: boolean;
  pushFails?: boolean;
  alert?: unknown;
  now?: Date;
  /** Users with a morning message in this quarter. */
  users?: string[];
  pages?: string[][];
}

function world(w: World = {}) {
  const order: string[] = [], asks: any[] = [], morning: any[] = [], ends: any[] = [], days: string[] = [];
  const pages = w.pages ?? [w.users ?? ["u1", "u2"]];
  const fake = makeFake(
    {
      users: [], coach_memory: [], user_preferences: [], user_daily_snapshots: [], workout_logs: [], scheduled_workouts: [],
      user_day_cards: [], workout_reminder_sends: [], ...(w.tables ?? {}),
    },
    [],
    undefined,
    (name, a) => {
      const ok = (data: unknown) => Promise.resolve({ data, error: null });
      if (name === "morning_alert_pick_quarter") {
        const page = pages[a.p_offset / a.p_limit] ?? [];
        const rows = page.map((user_id) => ({ user_id, snapshot_json: { morning_alert: "alert" in w ? w.alert : `alert ${user_id}` } }));
        // A full page makes the run read the next one.
        return ok(pages.length > 1 && a.p_offset === 0 ? Object.assign([...rows], { length: rows.length }) : rows);
      }
      if (name === "missed_question_due") {
        asks.push(a);
        if (w.dueHangs) return new Promise(() => {});
        if (w.dueFails) return Promise.resolve({ data: null, error: { code: "x" } });
        return ok((w.due ?? ["u1"]).filter((id) => a.p_after === null || id > a.p_after).map((user_id) => ({ user_id })));
      }
      if (name === "missed_question_claim") {
        order.push(`claim:${a.p_user}:${a.p_day}:${a.p_dry}`);
        return w.claim === "error" ? Promise.resolve({ data: null, error: { code: "x" } }) : ok(w.claim ?? true);
      }
      if (name === "missed_question_release") {
        order.push(`release:${a.p_user}:${a.p_day}`);
        return ok(true);
      }
      return null;
    },
  );
  const deps: any = {
    createClient: () => fake.sb,
    loadScheduleRequests: () => { throw new Error("generate only"); },
    loadScheduleDays: async (_s: unknown, ids: string[], from: string) => {
      days.push(from);
      return { days: new Map(ids.map((id) => [id, new Map([[from, w.row ?? day()]])])), failed: false };
    },
    loadDayVetoes: async () => ({ statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set() }),
    loadPartialDays: async (_s: unknown, ids: string[], on: string) =>
      new Map(ids.filter((id) => on === Y && w.partial?.includes(id)).map((id) => [id, { left: 1, workoutName: "Push Day" }])),
    sendDetailed: async () => "sent",
    sendPushNotification: async (p: any) => { order.push(`push:${p.userId}`); morning.push(p); return !w.pushFails; },
    logCronEnd: async (_i: unknown, status: string, o: any) => void ends.push({ status, summary: o?.errorSummary }),
    timingOn: () => false,
    now: () => w.now ?? NOW,
    missedDeadlineMs: 50,
  };
  const run = async (body = '{"mode":"deliver"}') =>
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
  const said = () => Object.fromEntries(morning.map((m) => [m.userId, m.message]));
  return { run, order, asks, morning, ends, days, fake, said };
}
const off = (user_id: string, key: string) => ({ user_id, notification_preferences: { [key]: { enabled: false } } });

Deno.test("3e morning: the question ends the message of whoever is due, opens Home, and is claimed first", async () => {
  const x = world();
  const r = await x.run();
  assertEquals(x.said(), { u1: `alert u1${Q}`, u2: "alert u2" });
  assertEquals(x.morning[0].screen, "/home");
  assertEquals(x.asks[0], { p_day: Y, p_evening: false, p_users: ["u1", "u2"], p_after: null, p_limit: 1000 });
  assertEquals(x.days, [Y]);
  assertEquals(x.order.indexOf(`claim:u1:${Y}:false`) < x.order.indexOf("push:u1"), true);
  assertEquals([r.push_sent, r.questions_asked], [2, 1]);
  assertEquals(x.ends, [{ status: "success", summary: undefined }]);
});

Deno.test("3e morning: the message goes as ever when there is nothing to ask", async () => {
  for (
    const [why, w] of Object.entries<World>({
      "not due": { due: [] },
      rest: { row: day({ type: "rest" }) },
      moved: { row: day({ status: "moved" }) },
      sick: { row: day({ reason: "sick" }) },
      logged: { tables: { workout_logs: [{ id: 1, user_id: "u1", date: Y }] } },
      begun: { partial: ["u1"] },
      off: { tables: { user_preferences: [off("u1", "workout_reminders")] } },
      taken: { claim: false },
      "claim failed": { claim: "error" },
    })
  ) {
    const x = world(w);
    const r = await x.run();
    assertEquals(x.said(), { u1: "alert u1", u2: "alert u2" }, why);
    assertEquals(r.questions_asked, 0, why);
  }
});

Deno.test("3e morning: a log of today does not answer for yesterday", async () => {
  const x = world({ tables: { workout_logs: [{ id: 1, user_id: "u1", date: T }] } });
  await x.run();
  assertEquals(x.said().u1, `alert u1${Q}`);
});

Deno.test("3e morning: nobody is told, nobody is claimed, when no morning message goes", async () => {
  for (const w of [{ alert: null }, { tables: { user_preferences: [off("u1", "morning_checkin"), off("u2", "morning_checkin")] } }]) {
    const x = world(w);
    await x.run();
    assertEquals([x.order, x.morning], [[], []]);
  }
  // Monday's sentence alone is not a morning message.
  const monday = world({ alert: null, now: new Date("2031-03-10T01:30:00Z") });
  await monday.run();
  assertEquals(monday.order.filter((o) => o.startsWith("claim")), []);
  assertEquals(monday.morning.length, 2);
});

Deno.test("3e morning: a push that did not go gives the question back", async () => {
  const x = world({ pushFails: true });
  const r = await x.run();
  assertEquals(x.order.filter((o) => o.startsWith("release")), [`release:u1:${Y}`]);
  assertEquals(r.questions_asked, 0);
});

Deno.test("3e morning: a failed or a hanging read stops no message, is named, and is not tried again", async () => {
  const many = Array.from({ length: 200 }, (_, i) => `a${i}`);
  for (const [summary, w] of [["missed_question_due_read_failed", { dueFails: true }], ["missed_question_deadline", { dueHangs: true }]] as const) {
    const x = world({ ...w, pages: [many, ["b1"]] });
    await x.run();
    assertEquals(x.morning.length, 201, summary);
    assertEquals(x.asks.length, 1);
    assertEquals(x.ends, [{ status: "failed", summary }]);
  }
});

Deno.test("3e morning: a dry run counts and writes nothing", async () => {
  const x = world();
  const r = await x.run('{"mode":"deliver","dry_run":true}');
  assertEquals([r.would_send, r.questions_asked, x.morning, x.fake.writes], [2, 1, [], []]);
  assertEquals(x.order, [`claim:u1:${Y}:true`]);
});

Deno.test("3e morning: the kill switch, and a day without a name", async () => {
  Deno.env.set("DISABLE_MISSED_QUESTION", "true");
  try {
    const x = world();
    await x.run();
    assertEquals([x.asks, x.said().u1], [[], "alert u1"]);
  } finally {
    Deno.env.delete("DISABLE_MISSED_QUESTION");
  }
  const x = world({ row: day({ workout_name: null }) });
  await x.run();
  assertEquals(x.said().u1, "alert u1 Your workout didn't happen yesterday. What got in the way? Tap and tell me.");
});

Deno.test("3b, 3e morning: sick today, said after 2 AM: no morning message at all; sick days that ended: as ever", async () => {
  const x = world({ due: ["u1", "u2"], tables: { user_sick_days: [{ user_id: "u1", days: { [T]: { p: true } } }, { user_id: "u2", days: { [Y]: { p: true, e: true } } }] } });
  await x.run();
  assertEquals(x.said(), { u2: `alert u2${Q}` });
  assertEquals(x.order.filter((o) => o.startsWith("claim")), [`claim:u2:${Y}:false`]);
  // Monday's weigh-in sentence is a reminder too.
  const monday = world({
    due: [], alert: null, now: new Date("2031-03-10T01:30:00Z"),
    tables: { user_sick_days: [{ user_id: "u1", days: { "2031-03-10": { p: true } } }] },
  });
  await monday.run();
  assertEquals(monday.morning.map((m) => m.userId), ["u2"]);
});
