// First month 2a-2 (docs/plans/2026-12-29-first-month-2a2-early-message.md): one early message in place of the morning
// message, through the real handler. The database's side (who, when, one claim a day) is proven on a real Postgres by
// test/sql/workout_morning_message_local.sh; here a small store answers claim, release and the claims read.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handler, type MorningAlertDeps, realDeps } from "./index.ts";
import { sendPushNotificationDetailed } from "../_shared/send_notification.ts";
import { loadPartialDays } from "../_shared/partial_day_loader.ts";
import { loadScheduleDays } from "../_shared/schedule_rows.ts";
import { newEarlyRun, runEarlyWorkout } from "./early_workout.ts";
import { MONDAY_REMINDER_TEXT } from "./monday_reminder.ts";
import { assertNoStrayRequests, makeFake, quiet, TEST_CRON_SECRET, withCronSecret, withFetchStub } from "./fake_run.ts";

const FIXTURE = JSON.parse(Deno.readTextFileSync(new URL("../_shared/testdata/day_cards_fixture.json", import.meta.url)));

// 07:00 IST on Monday 2031-03-10, and the Tuesday after it.
const MONDAY = new Date("2031-03-10T01:30:00Z");
const TUESDAY = new Date("2031-03-11T01:30:00Z");
const M = "2031-03-10", T = "2031-03-11";
const JUST_SHOW_UP = "Don't overthink it, just show up.";

const pushDay = (over: Record<string, unknown> = {}) => ({
  type: "workout", status: "planned", completed_at: null, reason: null, workout_name: "Push Day", template_id: null, ...over,
});

interface World {
  now?: Date;
  /** Due for the early message; default u1 at 07:30. */
  due?: Array<{ user_id: string; usual_minute: number }>;
  /** Users with a stored morning message in this quarter; default u1 and u2. */
  morning?: string[];
  /** user id -> today's stored row (default a planned Push Day for every due user). */
  rows?: Record<string, Record<string, unknown>>;
  days?: Record<string, unknown>;
  tables?: Record<string, any[]>;
  partial?: Record<string, { workoutName: string; left: number }>;
  claims?: Array<{ user_id: string; sent_day: string; kind: string }>;
  result?: (userId: string) => unknown;
  rpc?: (name: string, args: any) => Promise<any> | null;
  failWhen?: (q: any) => boolean;
  deps?: Partial<MorningAlertDeps>;
  hangTable?: string;
}

function world(w: World = {}) {
  const today = (w.now ?? TUESDAY) === MONDAY ? M : T;
  const due = w.due ?? [{ user_id: "u1", usual_minute: 450 }];
  const ids = [...new Set([...due.map((d) => d.user_id), ...(w.morning ?? ["u1", "u2"])])];
  const claims = w.claims ?? [];
  const order: string[] = [];
  const tables: Record<string, any[]> = {
    users: ids.map((id) => ({ id, full_name: "Rahul Kumar" })),
    coach_memory: [], user_preferences: [], user_daily_snapshots: [], workout_logs: [], scheduled_workouts: [],
    user_day_cards: due.map((d) => ({ user_id: d.user_id, days: w.days ?? { [today]: FIXTURE.days[M] } })),
    workout_reminder_sends: claims,
    ...(w.tables ?? {}),
  };
  const rpc = (name: string, a: any) => {
    const own = w.rpc?.(name, a);
    if (own) return own;
    const ok = (data: unknown) => Promise.resolve({ data, error: null });
    if (name === "workout_morning_due") {
      order.push(`due:${a.p_offset}`);
      return ok(due.slice(a.p_offset, a.p_offset + a.p_limit));
    }
    if (name === "workout_reminder_claim") {
      order.push(`claim:${a.p_user}`);
      if (claims.some((c) => c.user_id === a.p_user && c.sent_day === a.p_day)) return ok("taken");
      if (!a.p_dry) claims.push({ user_id: a.p_user, sent_day: a.p_day, kind: a.p_kind });
      return ok("ok");
    }
    if (name === "workout_reminder_release") {
      order.push(`release:${a.p_user}`);
      const at = claims.findIndex((c) => c.user_id === a.p_user && c.sent_day === a.p_day && c.kind === a.p_kind);
      if (at >= 0) claims.splice(at, 1);
      return ok(at >= 0);
    }
    return null;
  };
  const fake = makeFake(
    tables,
    (w.morning ?? ["u1", "u2"]).map((user_id) => ({ user_id, snapshot_json: { morning_alert: `alert ${user_id}` } })),
    w.failWhen,
    rpc,
  );
  if (w.hangTable) {
    const from = fake.sb.from;
    fake.sb.from = (t: string) => {
      const b = from(t);
      if (t === w.hangTable) b.then = () => new Promise(() => {});
      return b;
    };
  }
  const early: any[] = [], morning: any[] = [], ends: any[] = [];
  const deps: MorningAlertDeps = {
    createClient: (() => fake.sb) as any,
    loadScheduleRequests: (() => { throw new Error("generate only"); }) as any,
    loadScheduleDays: (async (_sb: unknown, users: string[]) => ({
      days: new Map(users.map((id) => [id, new Map([[today, w.rows?.[id] ?? pushDay()]])])),
      failed: false,
    })) as any,
    loadDayVetoes: (async () => ({ statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set() })) as any,
    loadPartialDays: (async () => new Map(Object.entries(w.partial ?? {}))) as any,
    sendDetailed: (async (p: any) => {
      order.push(`push:${p.userId}`);
      early.push(p);
      return await (w.result?.(p.userId) ?? "sent");
    }) as any,
    sendPushNotification: (async (p: any) => { order.push(`morning:${p.userId}`); morning.push(p); return true; }) as any,
    logCronEnd: (async (_id: unknown, status: string, opts: any) => void ends.push({ status, summary: opts?.errorSummary })) as any,
    timingOn: () => true,
    now: () => w.now ?? TUESDAY,
    ...(w.deps ?? {}),
  };
  const run = async (body = '{"mode":"deliver"}') =>
    await withFetchStub((urls) =>
      withCronSecret(async () => {
        const req = new Request("https://example.test/fn", {
          method: "POST",
          headers: { Authorization: `Bearer ${TEST_CRON_SECRET}`, "Content-Type": "application/json" },
          body,
        });
        const { out } = await quiet(() => handler(req, deps));
        assertNoStrayRequests(urls);
        return { ...(await out.json()), http: out.status };
      })
    );
  return { run, deps, early, morning, ends, order, claims, fake, told: () => morning.map((m) => m.userId) };
}

const message = async (w: World) => {
  const x = world(w);
  await x.run();
  assertEquals(x.early.length, 1, JSON.stringify(x.ends));
  const { title, message, screen } = x.early[0];
  return { title, message, screen };
};
const prefs = (user_id: string, p: Record<string, boolean>) => ({
  user_id, notification_preferences: Object.fromEntries(Object.entries(p).map(([k, v]) => [k, { enabled: v }])),
});

Deno.test("2a-2: one message in the shared quarter; everybody else gets the morning message as ever", async () => {
  const x = world();
  const r = await x.run();
  assertEquals(x.early, [{
    userId: "u1",
    title: "Push Day at 7:30 AM",
    message: `Good morning, Rahul. 15 minutes today, Bench Press first. ${JUST_SHOW_UP}`,
    screen: "/home",
    timeoutMs: 10_000,
  }]);
  assertEquals(x.told(), ["u2"]);
  assertEquals(x.claims, [{ user_id: "u1", sent_day: T, kind: "morning" }]);
  assertEquals([r.early_sent, r.push_sent], [1, 1]);
  assertEquals(x.ends, [{ status: "success", summary: undefined }]);
});

Deno.test("2a-2: it runs when nobody has a morning message in this quarter", async () => {
  const x = world({ morning: [] });
  await x.run();
  assertEquals(x.early.length, 1);
  assertEquals(x.morning, []);
});

Deno.test("2a-2 words: what Home showed today, and only while it names the stored workout", async () => {
  const say = async (card: unknown, row = pushDay()) =>
    (await message({ days: { [T]: card }, rows: { u1: row } })).message;
  const all = (middle: string) => `Good morning, Rahul. ${middle}${JUST_SHOW_UP}`;
  assertEquals(await say({ w: "Push Day", m: 48, x: "Squat" }), all("48 minutes today, Squat first. "));
  assertEquals(await say({ w: "Push Day", m: 48 }), all("48 minutes today. "));
  assertEquals(await say({ w: "Push Day", x: "Squat" }), all("Squat first today. "));
  assertEquals(await say({ w: "Push Day", m: 1 }), all("1 minute today. "));
  assertEquals(await say({ w: "Push Day" }), all(""));
  assertEquals(await say({ w: "Pull Day", m: 48, x: "Row" }), all(""), "the day changed after the app sent it");
  assertEquals(await say(undefined), all(""));
  assertEquals(await say("text"), all(""));
  assertEquals(await say({ m: 48, x: "Squat" }, pushDay({ workout_name: undefined })), all(""), "no name on both sides");
  for (const m of [0, 301, 12.5, "48", -3, null]) {
    assertEquals(await say({ w: "Push Day", m, x: "Squat" }), all("Squat first today. "), String(m));
  }
  assertEquals(await say({ w: "Push Day", m: 300, x: 7 }), all("300 minutes today. "));
  assertEquals(await say({ w: "Push Day", x: "\u0000\u0007" }), all(""), "only refused characters");
  assertEquals(await say({ w: "Push Day", x: "Bench\nPress" }), all("Bench Press first today. "));
  assertEquals(await say({ w: "Push Day", x: "a".repeat(200) }), all(`${"a".repeat(80)} first today. `));
});

Deno.test("2a-2 words: the name", async () => {
  const hello = async (w: World) => (await message({ days: {}, ...w })).message.split(" " + JUST_SHOW_UP)[0];
  const user = (full_name: unknown) => ({ tables: { users: [{ id: "u1", full_name }] } });
  assertEquals(await hello(user(null)), "Good morning.");
  assertEquals(await hello(user("  ")), "Good morning.");
  assertEquals(await hello(user("\u0007")), "Good morning.");
  assertEquals(await hello(user(" Asha Rao")), "Good morning, Asha.");
  assertEquals(await hello(user("आशा राव")), "Good morning, आशा.");
  const memory = (private_mode: boolean) => ({
    tables: { users: [{ id: "u1", full_name: "Rahul Kumar" }], coach_memory: [{ user_id: "u1", preferred_name: "Champ", private_mode }] },
  });
  assertEquals(await hello(memory(false)), "Good morning, Champ.");
  assertEquals(await hello(memory(true)), "Good morning, Rahul.");
});

Deno.test("2a-2 words: the title", async () => {
  const title = async (name: unknown, usual_minute: number) =>
    (await message({ due: [{ user_id: "u1", usual_minute }], rows: { u1: pushDay({ workout_name: name }) } })).title;
  assertEquals(await title("Leg Day", 360), "Leg Day at 6:00 AM");
  assertEquals(await title(null, 725), "Workout at 12:05 PM");
});

Deno.test("2a-2 Monday: the weekly sentence ends the message, unless it is switched off", async () => {
  const last = async (w: World, env?: string) => {
    const before = Deno.env.get("DISABLE_WEEKLY_CHECKIN_REMINDER");
    if (env) Deno.env.set("DISABLE_WEEKLY_CHECKIN_REMINDER", env);
    try {
      return (await message({ now: MONDAY, days: {}, ...w })).message;
    } finally {
      if (before === undefined) Deno.env.delete("DISABLE_WEEKLY_CHECKIN_REMINDER");
      else Deno.env.set("DISABLE_WEEKLY_CHECKIN_REMINDER", before);
    }
  };
  assertEquals(await last({}), `Good morning, Rahul. ${MONDAY_REMINDER_TEXT}`);
  assertEquals(await last({}, "true"), `Good morning, Rahul. ${JUST_SHOW_UP}`);
  assertEquals(
    await last({ tables: { user_preferences: [prefs("u1", { weekly_checkin_reminder: false })] } }),
    `Good morning, Rahul. ${JUST_SHOW_UP}`,
  );
  assertEquals(await last({ now: TUESDAY }), `Good morning, Rahul. ${JUST_SHOW_UP}`);
});

Deno.test("2a-2 partial day: the line about what is left, on Train, the weekly sentence after it", async () => {
  const partial = { u1: { workoutName: "Leg Day", left: 2 } };
  const line = "Rahul — 2 exercises left in Leg Day. Finish up and tap Complete.";
  assertEquals(await message({ partial }), { title: "Leg Day at 7:30 AM", message: line, screen: "/train" });
  assertEquals((await message({ partial, now: MONDAY })).message, `${line} ${MONDAY_REMINDER_TEXT}`);
});

Deno.test("2a-2: an earlier quarter's early message still replaces the morning message; other kinds and days do not", async () => {
  const claims = [
    { user_id: "u1", sent_day: T, kind: "morning" },
    { user_id: "u2", sent_day: T, kind: "early" },
    { user_id: "u3", sent_day: M, kind: "morning" },
  ];
  const x = world({ due: [], morning: ["u1", "u2", "u3"], claims });
  await x.run();
  assertEquals(x.told(), ["u2", "u3"]);
  // Also when the reminder has been switched off since.
  const off = world({ due: [], morning: ["u1", "u2"], claims, deps: { timingOn: () => false } });
  await off.run();
  assertEquals(off.told(), ["u2"]);
});

Deno.test("2a-2: the Monday sentence alone is left out too", async () => {
  const tables = { user_preferences: [prefs("u1", { morning_checkin: false }), prefs("u2", { morning_checkin: false })] };
  const x = world({ now: MONDAY, tables });
  await x.run();
  assertEquals(x.early.length, 1);
  assertEquals(x.morning.map((m) => [m.userId, m.message]), [["u2", MONDAY_REMINDER_TEXT]]);
});

Deno.test("2a-2: rest day, trained already, reminder off, a veto: the morning message only", async () => {
  const cases: World[] = [
    { rows: { u1: pushDay({ type: "rest", status: "rest" }) } },
    { rows: { u1: pushDay({ status: "completed", completed_at: "2031-03-11T00:40:00Z" }) } },
    { tables: { workout_logs: [{ id: 1, user_id: "u1", date: T }] } },
    { tables: { user_preferences: [prefs("u1", { workout_reminders: false })] } },
    { deps: { loadDayVetoes: (async () => ({ statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set(["u1"]) })) as any } },
  ];
  for (const [i, c] of cases.entries()) {
    const x = world(c);
    await x.run();
    assertEquals(x.early, [], `case ${i}`);
    assertEquals(x.told(), ["u1", "u2"], `case ${i}`);
    assert(!x.order.some((o) => o.startsWith("claim")), `case ${i}`);
  }
});

Deno.test("2a-2: the claim gets the morning-message preference", async () => {
  for (const on of [true, false]) {
    const asked: unknown[] = [];
    const x = world({
      tables: { user_preferences: [prefs("u1", { morning_checkin: on })] },
      rpc: (n, a) => (n === "workout_reminder_claim" && asked.push([a.p_kind, a.p_morning_on, a.p_day, a.p_dry]), null),
    });
    await x.run();
    assertEquals(asked, [["morning", on, T, false]]);
    assertEquals(x.early.length, 1);
  }
});

Deno.test("2a-2: each failed read sends no early message, every morning message, and a failed row by its name", async () => {
  const two = [{ user_id: "u1", usual_minute: 450 }, { user_id: "u2", usual_minute: 450 }];
  const cases: Array<[string, World]> = [
    ["early_due_read_failed", { rpc: (n) => n === "workout_morning_due" ? Promise.resolve({ data: null, error: { code: "X" } }) : null }],
    ["early_schedule_read_failed", { deps: { loadScheduleDays: (async () => ({ days: new Map(), failed: true })) as any } }],
    ["early_schedule_read_failed", {
      due: two,
      deps: { loadDayVetoes: (async () => ({ statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set(["u1", "u2"]) })) as any },
    }],
    ["early_step_failed", { failWhen: (q) => q.table === "workout_logs" }],
    ["early_step_failed", { failWhen: (q) => q.table === "users" }],
    ["early_step_failed", { failWhen: (q) => q.table === "user_day_cards" }],
    ["early_step_failed", { deps: { loadScheduleDays: (() => { throw new Error("boom"); }) as any } }],
    ["early_step_failed", { deps: { loadPartialDays: (() => { throw new Error("boom"); }) as any } }],
    ["early_prefs_read_failed", { failWhen: (q) => q.table === "user_preferences" }],
  ];
  for (const [name, c] of cases) {
    const x = world(c);
    const r = await x.run();
    assertEquals([r.http, x.early.length, x.told()], [200, 0, ["u1", "u2"]], name);
    assertEquals(x.ends, [{ status: "failed", summary: name }]);
    const dry = world(c);
    await dry.run('{"mode":"deliver","dry_run":true}');
    assertEquals(dry.ends, [{ status: "success", summary: `dry_run; ${name}` }]);
  }
});

Deno.test("2a-2: a veto read that failed for some users is named and leaves only them out", async () => {
  const x = world({
    due: [{ user_id: "u1", usual_minute: 450 }, { user_id: "u2", usual_minute: 450 }],
    deps: { loadDayVetoes: (async () => ({ statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set(["u2"]) })) as any },
  });
  await x.run();
  assertEquals([x.early.map((p) => p.userId), x.told()], [["u1"], ["u2"]]);
  assertEquals(x.ends, [{ status: "success", summary: "early_veto_read_failed users=1" }]);
});

Deno.test("2a-2: a refused push gives the day back and the morning message goes, also when the release fails", async () => {
  for (const releaseFails of [false, true]) {
    const x = world({
      result: () => "refused",
      rpc: (n) => releaseFails && n === "workout_reminder_release" ? Promise.resolve({ data: null, error: { code: "X" } }) : null,
    });
    await x.run();
    assertEquals(x.told(), ["u1", "u2"]);
    assertEquals(x.claims.length, releaseFails ? 1 : 0);
    assertEquals(x.ends, [{ status: "failed", summary: "early_pushes_refused" }]);
  }
});

Deno.test("2a-2: one refused push among delivered ones is not a failed run", async () => {
  const x = world({
    due: [{ user_id: "u1", usual_minute: 450 }, { user_id: "u2", usual_minute: 450 }],
    result: (u) => u === "u1" ? "refused" : "sent",
  });
  await x.run();
  assertEquals(x.told(), ["u1"]);
  assertEquals(x.ends, [{ status: "success", summary: undefined }]);
});

Deno.test("2a-2: an unknown push answer, and a sender that throws, keep the claim: never told twice", async () => {
  for (const result of [() => "unknown", () => Promise.reject(new Error("x"))]) {
    const x = world({ result });
    await x.run();
    assertEquals(x.told(), ["u2"]);
    assertEquals(x.claims.length, 1);
    assert(!x.order.some((o) => o.startsWith("release")));
  }
});

Deno.test("2a-2: a claim that answers an error is given back once and the morning message goes", async () => {
  // The worst case: the row was written, the answer got lost and the release fails too.
  for (const answer of [{ data: null, error: { code: "57014" } }, { data: "maybe", error: null }]) {
    const claims: World["claims"] = [];
    const x = world({
      claims,
      rpc: (n, a) => {
        if (n === "workout_reminder_release") return Promise.resolve({ data: null, error: { code: "X" } });
        if (n !== "workout_reminder_claim") return null;
        claims!.push({ user_id: a.p_user, sent_day: a.p_day, kind: a.p_kind });
        return Promise.resolve(answer);
      },
    });
    await x.run();
    assertEquals([x.early.length, x.told()], [0, ["u1", "u2"]]);
    assertEquals(x.fake.queries.length > 0 && x.ends, [{ status: "failed", summary: "early_claims_failed" }]);
  }
  const released: string[] = [];
  const y = world({
    rpc: (n, a) => {
      if (n === "workout_reminder_release") released.push(a.p_kind);
      return n === "workout_reminder_claim" ? Promise.resolve({ data: null, error: { code: "X" } }) : null;
    },
  });
  await y.run();
  assertEquals(released, ["morning"]);
  await y.run('{"mode":"deliver","dry_run":true}');
  assertEquals(released, ["morning"], "a dry run gives nothing back");
});

Deno.test("2a-2: not_open and taken send nothing early; taken by another kind keeps the morning message", async () => {
  const closed = world({ rpc: (n) => n === "workout_reminder_claim" ? Promise.resolve({ data: "not_open", error: null }) : null });
  await closed.run();
  assertEquals([closed.early.length, closed.told()], [0, ["u1", "u2"]]);
  const taken = world({ claims: [{ user_id: "u1", sent_day: T, kind: "early" }] });
  await taken.run();
  assertEquals([taken.early.length, taken.told()], [0, ["u1", "u2"]]);
  assertEquals(taken.ends, [{ status: "success", summary: undefined }]);
});

const hang = () => new Promise<never>(() => {});

Deno.test("2a-2: a hung read, claim or push holds the morning messages back only until the deadline, and claims nothing later", async () => {
  const many = Array.from({ length: 21 }, (_, i) => ({ user_id: `d${String(i).padStart(2, "0")}`, usual_minute: 450 }));
  // The first push answers only after the deadline: the second group must then not begin.
  const late = new Promise((r) => setTimeout(() => r("sent"), 80));
  // d00's push hangs: told, perhaps. d20 is in the second group of 20 and is never claimed.
  const push = world({ due: many, morning: ["d00", "d20", "u2"], result: (u) => u === "d00" ? late : "sent", deps: { earlyDeadlineMs: 30 } });
  await push.run();
  assertEquals(push.told(), ["d20", "u2"]);
  assert(!push.order.includes("claim:d20"));
  // Nor is anything read for them while the morning messages go out.
  const reads = () => push.fake.queries.filter((q) => q.table === "coach_memory").length;
  const before = reads();
  await late;
  await new Promise((r) => setTimeout(r, 10));
  assertEquals(reads(), before);
  assertEquals(push.ends, [{ status: "failed", summary: "early_deadline" }]);
  const read = world({ rpc: (n) => n === "workout_morning_due" ? hang() : null, deps: { earlyDeadlineMs: 30 } });
  await read.run();
  assertEquals(read.told(), ["u1", "u2"]);
  const claim = world({ rpc: (n) => n === "workout_reminder_claim" ? hang() : null, deps: { earlyDeadlineMs: 30 } });
  await claim.run();
  assertEquals([claim.early.length, claim.told()], [0, ["u1", "u2"]]);
});

Deno.test("2a-2: a read that comes back after the deadline claims nobody", async () => {
  let release!: () => void;
  const late = new Promise<void>((r) => release = r);
  const x = world({ deps: { earlyDeadlineMs: 20, loadPartialDays: (async () => { await late; return new Map(); }) as any } });
  await x.run();
  assertEquals(x.told(), ["u1", "u2"]);
  release();
  await new Promise((r) => setTimeout(r, 20));
  assert(!x.order.some((o) => o.startsWith("claim")), x.order.join());
});

Deno.test("2a-2: the claims read failing or hanging once is asked again; twice leaves this run's own", async () => {
  const claims = () => [{ user_id: "u2", sent_day: T, kind: "morning" }];
  let n = 0;
  const once = world({ claims: claims(), failWhen: (q) => q.table === "workout_reminder_sends" && n++ === 0 });
  await once.run();
  assertEquals(once.told(), []);
  assertEquals(once.ends, [{ status: "success", summary: undefined }]);
  const failing = { failWhen: (q: any) => q.table === "workout_reminder_sends" };
  const hanging = { hangTable: "workout_reminder_sends", deps: { skipReadTimeoutMs: 10 } };
  for (const w of [failing, hanging]) {
    const x = world({ claims: claims(), ...w });
    await x.run();
    assertEquals([x.early.map((p) => p.userId), x.told()], [["u1"], ["u2"]]);
    assertEquals(x.ends, [{ status: "success", summary: "claims_read_failed" }]);
  }
});

Deno.test("2a-2: after two failed claims reads the run does not ask again", async () => {
  const morning = Array.from({ length: 45 }, (_, i) => `m${String(i).padStart(2, "0")}`);
  let asked = 0;
  const x = world({ due: [], morning, failWhen: (q) => q.table === "workout_reminder_sends" && ++asked > 0 });
  await x.run();
  assertEquals([asked, x.told().length], [2, 45]);
});

Deno.test("2a-2: every page of the pick is read before the first claim, and the claim comes right before its push", async () => {
  const due = Array.from({ length: 1001 }, (_, i) => ({ user_id: `d${i}`, usual_minute: 450 }));
  const x = world({ due, morning: [] });
  await x.run();
  assertEquals(x.order.filter((o) => o.startsWith("due")), ["due:0", "due:1000", "due:1001"]);
  assertEquals(x.order.findIndex((o) => o.startsWith("claim")), 3);
  assertEquals(x.early.length, 1001);
});

Deno.test("2a-2 dry run: claims dry, sends and writes nothing, and leaves them out of the morning count", async () => {
  const x = world();
  const r = await x.run('{"mode":"deliver","dry_run":true}');
  assertEquals([x.early, x.morning, x.claims, x.fake.writes], [[], [], [], []]);
  assertEquals([r.would_send_early, r.would_send, r.early_sent], [1, 1, 0]);
  assertEquals(x.ends, [{ status: "success", summary: "dry_run" }]);
  assert(!x.order.some((o) => o.startsWith("release")));
});

Deno.test("2a-2: the kill switch, real, stops the early message, dry or not", async () => {
  const before = Deno.env.get("DISABLE_WORKOUT_REMINDER_TIMING");
  try {
    for (const [value, sends] of [["true", 0], ["TRUE", 1]] as const) {
      Deno.env.set("DISABLE_WORKOUT_REMINDER_TIMING", value);
      const x = world({ deps: { timingOn: undefined } });
      await x.run();
      assertEquals(x.early.length, sends, value);
      const dry = world({ deps: { timingOn: undefined } });
      assertEquals((await dry.run('{"mode":"deliver","dry_run":true}')).would_send_early, sends, value);
    }
  } finally {
    if (before === undefined) Deno.env.delete("DISABLE_WORKOUT_REMINDER_TIMING");
    else Deno.env.set("DISABLE_WORKOUT_REMINDER_TIMING", before);
  }
});

Deno.test("2a-2: a step that is done in time leaves no deadline running", async () => {
  const x = world({ due: [] });
  const run = await runEarlyWorkout(x.fake.sb, { ...x.deps, earlyDeadlineMs: 10 }, {
    todayIST: T, dryRun: false, isMonday: false, reminderOff: false,
  });
  await new Promise((r) => setTimeout(r, 25));
  assertEquals(run, newEarlyRun());
});

Deno.test("2a-2: the real wiring", () => {
  const d = realDeps();
  assertEquals([d.sendDetailed, d.loadPartialDays, d.loadScheduleDays] as unknown[], [sendPushNotificationDetailed, loadPartialDays, loadScheduleDays]);
  assertEquals([d.earlyDeadlineMs, d.skipReadTimeoutMs, d.timingOn], [undefined, undefined, undefined]);
});
