// The noon check-in: whom it goes to, once a day, and what a dry run does
// (plan docs/plans/2026-12-30-welcome-back.md, section 5).
// deno-lint-ignore-file no-explicit-any
import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { makeFake, TEST_CRON_SECRET, withCronSecret } from "../morning-alert/fake_run.ts";
import { ranBefore, runCheckIn } from "./check_in.ts";
import { buildReengagementMessage } from "./message.ts";

const NOW = new Date("2031-06-20T06:30:00Z"); // Friday 12:00 IST
const TODAY = "2031-06-20";
/** An IST clock time as the UTC instant the database returns. */
const ist = (day: string, clock: string) => new Date(`${day}T${clock}+05:30`).toISOString();
const user = (id: string, last_active_at: string | null, over: Record<string, unknown> = {}) => ({
  id, full_name: `${id} Rao`, last_active_at, is_deleted: false, ...over,
});

function world(tables: Record<string, any[]>, opts: { ok?: boolean; fail?: (q: any) => boolean } = {}) {
  const fake = makeFake({
    users: [], coach_memory: [], user_preferences: [], user_daily_snapshots: [], user_sick_days: [], ...tables,
  }, [], opts.fail);
  const pushes: any[] = [], marked: string[] = [];
  const run = (dryRun = false, now = NOW) =>
    runCheckIn(fake.sb, {
      send: (p) => {
        pushes.push(p);
        return Promise.resolve(opts.ok ?? true);
      },
      markSent: (id) => {
        marked.push(id);
        return Promise.resolve();
      },
    }, { now, dryRun });
  return { ...fake, pushes, marked, run };
}

Deno.test("day 3, 7 and 14 in IST days, to the minute; no other day, nobody without a day", async () => {
  const w = world({
    users: [
      user("two", ist("2031-06-18", "00:00:00")),
      user("three_late", ist("2031-06-17", "23:59:59")), // 60 hours: the old 72-hour cutoff left it out
      user("three_early", ist("2031-06-17", "00:00:00")),
      user("four", ist("2031-06-16", "23:59:59")),
      user("seven", ist("2031-06-13", "18:00:00")),
      user("eight", ist("2031-06-12", "18:00:00")),
      user("fourteen", ist("2031-06-06", "09:00:00")),
      user("fifteen", ist("2031-06-05", "23:59:59")),
      user("never", null),
    ],
  });
  const counts = await w.run();
  assertEquals(w.pushes.map((p) => p.userId), ["three_early", "three_late", "seven", "fourteen"]);
  assertEquals(counts, { day_3: 2, day_7: 1, day_14: 1, sent: 4, prefs_off: 0, sick: 0, errors: 0 });
  assertEquals(w.marked, ["three_early", "three_late", "seven", "fourteen"]);
});

Deno.test("the run after midnight IST counts from the new day", async () => {
  const w = world({ users: [user("a", ist("2031-06-18", "10:00:00"))] });
  await w.run(false, new Date("2031-06-20T18:29:00Z"));
  assertEquals(w.pushes.length, 0);
  await w.run(false, new Date("2031-06-20T18:30:00Z"));
  assertEquals(w.pushes.length, 1);
});

Deno.test("not to a deleted account, with the switch off, or on a sick day", async () => {
  const at = ist("2031-06-17", "10:00:00");
  const w = world({
    users: [user("gone", at, { is_deleted: true }), user("off", at), user("sick", at), user("null_flag", at, { is_deleted: null })],
    user_preferences: [{ user_id: "off", notification_preferences: { re_engagement: { enabled: false } } }],
    user_sick_days: [{ user_id: "sick", days: { [TODAY]: {} } }],
  });
  const counts = await w.run();
  assertEquals(w.pushes.map((p) => p.userId), ["null_flag"]);
  assertEquals([counts.day_3, counts.sent, counts.prefs_off, counts.sick], [3, 1, 1, 1]);
});

Deno.test("the name: what the coach was told, none in private mode, the account's without a coach row", async () => {
  const at = ist("2031-06-17", "10:00:00");
  const w = world({
    users: ["a", "b", "c", "d"].map((id) => user(id, at, { full_name: "Asha Rao" })),
    coach_memory: [
      { user_id: "a", preferred_name: "Ashu", private_mode: false },
      { user_id: "b", preferred_name: "Ashu", private_mode: true },
      { user_id: "c", preferred_name: null, private_mode: null },
    ],
  });
  await w.run();
  assertEquals(w.pushes.map((p) => p.message), ["Ashu", null, null, "Asha"].map(buildReengagementMessage));
  assertEquals([w.pushes[0].title, w.pushes[0].screen], ["Just checking in", "/ai_coach"]);
});

Deno.test("a dry run counts and sends nothing; a refused push is an error and is not marked", async () => {
  const users = [user("a", ist("2031-06-17", "10:00:00"))];
  const dry = world({ users });
  assertEquals((await dry.run(true)).sent, 1);
  assertEquals([dry.pushes.length, dry.marked.length, dry.writes.length], [0, 0, 0]);
  const refused = world({ users }, { ok: false });
  const counts = await refused.run();
  assertEquals([counts.sent, counts.errors, refused.marked.length], [0, 1, 0]);
});

Deno.test("a failed read of the accounts fails the run", async () => {
  await assertRejects(() => world({}, { fail: (q) => q.table === "users" }).run());
});

Deno.test("another run of today that began before and did not fail stops this one", async () => {
  const row = (id: number, status: string, started_at = "2031-06-20T06:30:00.000Z", function_name = "re-engagement") => ({
    id, status, started_at, function_name,
  });
  const before = (rows: any[], ownId: number | null = 10, fail = false) =>
    ranBefore(makeFake({ cron_call_log: rows }, [], () => fail).sb, ownId, NOW);
  assertEquals(await before([row(10, "started")]), false, "its own row");
  assertEquals(await before([row(9, "success"), row(10, "started")]), true);
  assertEquals(await before([row(9, "started"), row(10, "started")]), true, "died halfway, or still running");
  assertEquals(await before([row(9, "failed"), row(10, "started")]), false);
  assertEquals(await before([row(10, "started"), row(11, "started")]), false, "the lower id sends");
  assertEquals(await before([row(9, "success", "2031-06-19T18:29:59.000Z")]), false, "yesterday in IST");
  assertEquals(await before([row(9, "success", "2031-06-19T18:30:00.000Z")]), true);
  assertEquals(await before([row(9, "success", undefined, "morning-alert")]), false);
  assertEquals(await before([row(9, "success")], null), true, "its own row could not be written");
  assertEquals(await before([row(9, "success")], 10, true), false, "a failed question does not stop it");
});

Deno.test("the handler: a second run and a dry run send nothing, an unknown body is refused", async () => {
  const env: Record<string, string> = {
    SUPABASE_URL: "https://fake-project.supabase.test", SUPABASE_SERVICE_ROLE_KEY: "k",
    ONESIGNAL_APP_ID: "app", ONESIGNAL_REST_API_KEY: "key",
  };
  const had = Object.fromEntries(Object.keys(env).map((k) => [k, Deno.env.get(k)]));
  for (const [k, v] of Object.entries(env)) Deno.env.set(k, v);
  const serve = Deno.serve, realFetch = globalThis.fetch;
  let handler!: (r: Request) => Promise<Response>;
  let earlier: unknown[] = [];
  let urls: string[] = [];
  try {
    (Deno as any).serve = (h: any) => {
      handler = h;
    };
    globalThis.fetch = ((input: any, init?: RequestInit) => {
      const url = String(input?.url ?? input), method = init?.method ?? "GET";
      urls.push(`${method} ${url}`);
      const body = !url.includes("cron_call_log") ? [] : method === "POST" ? { id: 10 } : method === "GET" ? earlier : [];
      return Promise.resolve(Response.json(body));
    }) as typeof fetch;
    await import("./index.ts?handler");
    const call = (body: string) => {
      urls = [];
      return withCronSecret(() =>
        handler(new Request("https://x.test", { method: "POST", body, headers: { Authorization: `Bearer ${TEST_CRON_SECRET}` } }))
      );
    };
    const asked = () => urls.filter((u) => u.includes("/users?")).length;

    const first = await call("{}");
    assertEquals([first.status, (await first.json()).status, asked()], [200, "success", 3]);
    earlier = [{ id: 9 }];
    const second = await call("{}");
    assertEquals([(await second.json()).status, asked()], ["already_ran", 0]);
    const dry = await call('{"dry_run": true}');
    assertEquals([(await dry.json()).dry_run, asked()], [true, 3]);
    assertEquals(urls.filter((u) => u.includes("cron_call_log")), [], "never today's run");
    const odd = await call('{"dryrun": true}');
    await odd.body?.cancel();
    assertEquals([odd.status, asked()], [400, 0]);
    const stranger = await handler(new Request("https://x.test", { method: "POST" }));
    await stranger.body?.cancel();
    assertEquals(stranger.status, 401);
  } finally {
    (Deno as any).serve = serve;
    globalThis.fetch = realFetch;
    for (const [k, v] of Object.entries(had)) v === undefined ? Deno.env.delete(k) : Deno.env.set(k, v);
  }
});
