import { assert, assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { addDaysToKey } from "../_shared/schedule_rows.ts";
import { CATALOGUE } from "./contract.ts";
import { type Deps, handle, periodKeyOf, serverSafety } from "./index.ts";
import { SINCE } from "./since.ts";

const USER = "11111111-1111-4111-8111-111111111111";

interface World {
  user?: string | null;
  pro?: boolean | "error";
  rows?: Record<string, unknown>[];
  writeError?: { code: string };
  readError?: { code: string };
  /** What another request stores between our look and our write. */
  winner?: Record<string, unknown>;
  /** What another request stores between our look at this period and our look at the earlier ones. */
  quicker?: Record<string, unknown>;
  /** The read of two ids fails: with an error, or by throwing. */
  severalFails?: "error" | "throw";
  loseWrite?: boolean;
  /** What the safety check reads: null = no profile, "error" = a read that fails, "throw" = one that throws. */
  profile?: Record<string, unknown> | null | "error" | "throw";
  weights?: { user_id: string; date: string; weight_kg: unknown }[] | "error" | "throw";
}

const PROFILE = {
  user_id: USER, date_of_birth: "1996-05-01", height_cm: 170, current_weight_kg: 80, target_weight_kg: 72, primary_goal: "lose_fat",
};

/** The tables the function touches, with the real rule of the write: a conflict changes nothing. */
function world(w: World = {}) {
  const rows = w.rows ?? [];
  const calls: string[] = [];
  const range: string[] = [];
  const client = {
    auth: {
      getUser: (token: string) => {
        calls.push(`getUser ${token}`);
        return Promise.resolve(
          w.user === null || token === "" ? { data: { user: null }, error: { message: "no" } } : { data: { user: { id: w.user ?? USER } }, error: null },
        );
      },
    },
    from(table: string) {
      const filters: Record<string, unknown> = {};
      let columns: string[] = [];
      let from = "", to = "9999", newest = false;
      const q = {
        select: (c: string) => (columns = c.split(", "), q),
        eq: (k: string, v: unknown) => (filters[k] = v, q),
        gt: () => q,
        gte: (k: string, v: string) => (assertEquals(k, "date"), from = v, q),
        lte: (k: string, v: string) => (assertEquals(k, "date"), to = v, q),
        order: (k: string, o: unknown) => (assertEquals([k, o], ["created_at", { ascending: false }]), newest = true, q),
        limit: (most: number) => {
          calls.push(`read ${table}`);
          if (table === "user_profile" || table === "weight_logs") {
            if (table === "weight_logs") range.push(from, to);
            const has = table === "user_profile" ? (w.profile === undefined ? PROFILE : w.profile) : w.weights ?? [];
            if (has === "throw") return Promise.reject(new TypeError(`fetch failed: https://x/${filters.user_id}`));
            if (has === "error") return Promise.resolve({ data: null, error: { code: "57014", message: "x" } });
            // deno-lint-ignore no-explicit-any
            const all = (Array.isArray(has) ? has : has === null ? [] : [has]) as any[];
            return Promise.resolve({
              data: all
                .filter((r) => r.user_id === filters.user_id && (r.date === undefined || (r.date >= from && r.date <= to)))
                .slice(0, most)
                .map((r) => Object.fromEntries(columns.map((c) => [c, r[c]]))),
              error: null,
            });
          }
          if (table === "subscriptions") {
            return Promise.resolve(
              w.pro === "error" ? { data: null, error: { code: "57014", message: "x" } } : { data: w.pro ? [{ user_id: USER }] : [], error: null },
            );
          }
          if (w.readError) return Promise.resolve({ data: null, error: w.readError });
          if (most === 24 && w.quicker) rows.push(w.quicker);
          if (columns.length === 1 && w.severalFails === "throw") return Promise.reject(new TypeError("fetch failed"));
          if (columns.length === 1 && w.severalFails) return Promise.resolve({ data: null, error: { code: "57014", message: "x" } });
          let own = rows.filter((r) => Object.entries(filters).every(([k, v]) => r[k] === v));
          if (newest) own = own.toSorted((a, b) => String(b.created_at).localeCompare(String(a.created_at)));
          return Promise.resolve({ data: own.slice(0, most).map((r) => Object.fromEntries(columns.map((c) => [c, r[c]]))), error: null });
        },
        upsert: (row: Record<string, unknown>, options: unknown) => {
          calls.push(`write ${table}`);
          assertEquals(options, { onConflict: "user_id,period_key", ignoreDuplicates: true });
          if (w.writeError) return Promise.resolve({ error: w.writeError });
          if (w.winner) rows.push(w.winner);
          const taken = rows.some((r) => r.user_id === row.user_id && r.period_key === row.period_key);
          if (!taken && !w.loseWrite) rows.push({ id: "new", created_at: "2026-12-24T10:00:00+00:00", ...row });
          return Promise.resolve({ error: null });
        },
      };
      return q;
    },
  };
  return { client, rows, calls, range };
}

const LIFT = { code: "lift_up", values: { lift: "Secret Curl", from: { kg: 61.7, reps: 8 }, to: { kg: 66.7, reps: 8 } } };
const GOAL = { code: "goal_on_track", values: { date: "2027-03-01" } };
const body = (over: Record<string, unknown> = {}) => ({
  contract_version: 1,
  ask: "free_review",
  for_user: USER,
  findings: [LIFT, GOAL],
  safety_flags: [],
  ...over,
});

async function call(w: ReturnType<typeof world>, send: unknown, over: Partial<Deps> & { method?: string; headers?: Record<string, string> } = {}) {
  const log: string[] = [];
  const { method = "POST", headers = { Authorization: "Bearer tok" }, ...deps } = over;
  const res = await handle(
    new Request("http://x/progress-review", {
      method,
      headers,
      ...(method === "POST" ? { body: typeof send === "string" ? send : JSON.stringify(send) } : {}),
    }),
    {
      client: w.client,
      safety: () => Promise.resolve("clear" as const),
      now: () => new Date("2026-12-24T10:00:00Z"),
      log: (l) => log.push(l),
      ...deps,
    },
  );
  const text = await res.text();
  assertEquals(res.headers.get("Access-Control-Allow-Origin"), "*");
  // deno-lint-ignore no-explicit-any
  return { status: res.status, json: (text.startsWith("{") ? JSON.parse(text) : text) as any, log: log.join("\n") };
}
const wrote = (w: ReturnType<typeof world>) => w.calls.includes("write progress_reviews");

/** With the off switch of the environment set to `value`. */
async function withSwitch<T>(value: string, run: () => Promise<T>, name = "DISABLE_PROGRESS_REVIEW"): Promise<T> {
  Deno.env.set(name, value);
  try {
    return await run();
  } finally {
    Deno.env.delete(name);
  }
}

const TODAY = "2026-12-24";
const on = (date: string, weight_kg: unknown, user_id = USER) => ({ user_id, date, weight_kg });

Deno.test("the real safety check: the user's own profile and weigh-ins of 28 days, today included", async () => {
  const says = (w: World) => serverSafety(USER, world(w).client, TODAY);
  assertEquals(await says({}), "clear");
  assertEquals(await says({ profile: null }), "unknown");
  for (
    const over of [
      { date_of_birth: null }, { date_of_birth: "2010-01-01" }, { height_cm: null }, { current_weight_kg: null },
      { current_weight_kg: 50 }, { target_weight_kg: 50 },
    ]
  ) assertEquals(await says({ profile: { ...PROFILE, ...over } }), "flagged", JSON.stringify(over));
  // The weigh-in goes before the profile's weight, on its first and its last day, and not outside them.
  const thin = (date: string, user?: string) => says({ weights: [on(date, 50, user)] });
  assertEquals([await thin("2026-11-27"), await thin(TODAY)], ["flagged", "flagged"]);
  assertEquals([await thin("2026-11-26"), await thin("2026-12-25")], ["clear", "clear"]);
  assertEquals(await thin(TODAY, "somebody else"), "clear");
  assertEquals(await says({ profile: { ...PROFILE, user_id: "somebody else" } }), "unknown");
  assertEquals(await says({ weights: [on("2026-12-10", 84), on("2026-12-20", 80)] }), "flagged", "lost 4 kg in ten days");
  // One a day fills the window: the last of all 28 counts too.
  const daily = Array.from({ length: 28 }, (_, i) => on(addDaysToKey("2026-11-27", i), i === 27 ? 80 : 84));
  assertEquals([await says({ weights: daily.slice(0, 27) }), await says({ weights: daily })], ["clear", "flagged"]);
  // A target weight says nothing about somebody who wants to gain.
  assertEquals(await says({ profile: { ...PROFILE, target_weight_kg: 50, primary_goal: "build_muscle" } }), "clear");
  const w = world();
  await serverSafety(USER, w.client, TODAY);
  assertEquals(w.range, ["2026-11-27", TODAY]);
});

Deno.test("the real safety check starts the trend on the day the goal changed", async () => {
  // Gained until 20 days ago, changed the goal that evening, and loses 2.8 kg a week since then.
  const kgs: [number, number][] = [[27, 70], [26, 70], [25, 70], [23, 70], [21, 70], [20, 88], [16, 88], [14, 80], [12, 80], [8, 80], [6, 80], [4, 80], [1, 80]];
  const weights = kgs.map(([n, weight_kg]) => ({ user_id: USER, date: addDaysToKey(TODAY, -n), weight_kg }));
  const says = (goal_changed_at: unknown) => serverSafety(USER, world({ weights, profile: { ...PROFILE, goal_changed_at } }).client, TODAY);
  assertEquals(await says(`${addDaysToKey(TODAY, -21)}T18:30:00+00:00`), "flagged", "00:00 IST of the day 20 days ago");
  // The weigh-in of the day before is of the old goal: with the UTC day, or a day cut one too early, it would count.
  assertEquals(await says(`${addDaysToKey(TODAY, -21)}T18:29:59+00:00`), "clear", "23:59 IST of the day 21 days ago");
  for (const none of [null, undefined, "junk", `${addDaysToKey(TODAY, 1)}T06:00:00+00:00`]) assertEquals(await says(none), "clear", String(none));
});

Deno.test("a goal changed today switches the real safety check off for nobody", async () => {
  // 2 kg a week, steadily: the trend has one day left after the change, the two latest weigh-ins still say it.
  const weights = Array.from({ length: 27 }, (_, i) => ({ user_id: USER, date: addDaysToKey(TODAY, i - 26), weight_kg: 88 - (i * 2) / 7 }));
  for (const goal_changed_at of [null, `${TODAY}T04:00:00+00:00`]) {
    assertEquals(await serverSafety(USER, world({ weights, profile: { ...PROFILE, goal_changed_at } }).client, TODAY), "flagged", String(goal_changed_at));
  }
});

Deno.test("with the real safety check: a clear one is stored, a flagged one reduced and not stored, and the log names no flag", async () => {
  const real = { safety: undefined };
  const clear = world();
  const r = await call(clear, body(), real);
  assertEquals([r.json.stored, r.json.review.reduced, wrote(clear)], [true, false, true]);
  assertEquals(clear.calls.slice(0, 4), ["getUser tok", "read user_profile", "read weight_logs", "read subscriptions"]);
  for (const profile of [{ ...PROFILE, date_of_birth: "2010-01-01" }, null]) {
    const w = world({ profile });
    const flagged = await call(w, body(), real);
    assertEquals([flagged.json.stored, flagged.json.review.reduced, wrote(w)], [false, true, false]);
    assertEquals(flagged.log.includes("minor"), false);
    assert(flagged.log.includes(`"server_safety":"${profile === null ? "unknown" : "flagged"}"`), flagged.log);
    assertEquals(JSON.stringify(flagged.json).includes("minor"), false);
  }
  // The phone's own flag is enough: nothing is read.
  const phone = world();
  await call(phone, body({ safety_flags: ["minor"] }), real);
  assertEquals(phone.calls, ["getUser tok"]);
});

Deno.test("a safety read that fails is no review at all, not a thin one", async () => {
  for (const broken of [{ profile: "error" }, { weights: "error" }, { profile: "throw" }, { weights: "throw" }] as World[]) {
    const w = world(broken);
    const r = await call(w, body(), { safety: undefined });
    assertEquals([r.status, r.json.error, wrote(w)], [503, "try_later", false], JSON.stringify(broken));
    assertEquals(w.calls, ["getUser tok", "read user_profile", "read weight_logs"]);
    assertEquals(r.log.includes(USER), false, "the address of a failed request holds the user's id");
  }
});

Deno.test("the off switch of the environment", async () => {
  for (const send of [body(), ask("status"), ask("list")]) {
    const w = world();
    const r = await withSwitch("true", () => call(w, send));
    assertEquals([r.status, r.json], [200, { status: "disabled" }]);
    assertEquals(w.calls, ["getUser tok"], "the token first, then nothing");
  }
  assertEquals((await withSwitch("true", () => call(world({ user: null }), body()))).status, 401);
  for (const other of ["1", "True", "", "true "]) {
    assertEquals((await withSwitch(other, () => call(world(), body()))).json.status, "ready", other);
  }
});

Deno.test("OPTIONS, other methods, no user", async () => {
  assertEquals((await call(world(), "", { method: "OPTIONS" })).status, 200);
  assertEquals((await call(world(), "", { method: "GET" })).status, 405);
  const w = world({ user: null });
  const r = await call(w, body());
  assertEquals([r.status, r.json.error, w.calls.length], [401, "unauthorized", 1]);
  const none = world();
  assertEquals((await call(none, body(), { headers: {} })).status, 401);
  assertEquals(none.calls, ["getUser "], "no header is an empty token, which nobody has");
  const preflight = await handle(new Request("http://x", { method: "OPTIONS" }), { client: none.client });
  for (const h of ["authorization", "x-client-info", "apikey", "content-type"]) {
    assert(preflight.headers.get("Access-Control-Allow-Headers")!.includes(h), h);
  }
});

Deno.test("a bad body: 400 with a closed code, nothing read or stored", async () => {
  for (
    const [send, error] of [
      ["{", "bad_request"],
      ["", "bad_request"],
      [body({ contract_version: 2 }), "unsupported_version"],
      [body({ findings: [] }), "no_findings"],
      [body({ ask: "status" }), "bad_request"],
      [body({ ask: "list" }), "bad_request"],
      [body({ ask: "all" }), "bad_request"],
      [body({ for_user: 7 }), "bad_request"],
      [{ contract_version: 2 }, "unsupported_version"],
      [{ contract_version: 1, findings: [LIFT], safety_flags: [] }, "bad_request"],
      [body({ findings: [{ code: "Secret", values: {} }] }), "bad_finding"],
      [`${JSON.stringify(body())}${" ".repeat(20_000)}`, "bad_request"],
    ] as [unknown, string][]
  ) {
    const w = world();
    const r = await call(w, send);
    assertEquals([r.status, r.json.error, w.calls.length], [400, error, 1]);
    assert(!JSON.stringify(r).includes("Secret"));
  }
});

Deno.test("free: one review for life; every later request gets the stored one", async () => {
  const w = world();
  const first = await call(w, body());
  assertEquals([first.json.status, first.json.stored, w.rows.length], ["ready", true, 1]);
  assertEquals([w.rows[0].period_key, first.json.review.id, first.json.review.period_key], ["free_lifetime", "new", "free_lifetime"]);
  assertEquals(first.json.review.findings.map((f: { code: string }) => f.code), ["goal_on_track", "lift_up"]);
  const later = await call(w, body({ findings: [{ code: "protein_even", values: {} }] }), { now: () => new Date("2028-05-01T00:00:00Z") });
  assertEquals(later.json, first.json);
  // Also when this request alone would be too thin, or had a finding left out.
  for (const findings of [[{ code: "weight_steady", values: {} }], [LIFT, { code: "goal_behind", values: { date: 1 } }]]) {
    assertEquals((await call(w, body({ findings }))).json, first.json);
  }
  assertEquals(w.rows.length, 1);
});

Deno.test("PRO: one a month, by the IST month", async () => {
  assertEquals([periodKeyOf(true, "2026-12-24"), periodKeyOf(false, "2026-12-24")], ["pro_2026-12", "free_lifetime"]);
  const w = world({ pro: true });
  await call(w, body(), { now: () => new Date("2026-12-31T18:29:59Z") });
  await call(w, body(), { now: () => new Date("2026-12-31T18:30:00Z") });
  assertEquals(w.rows.length, 2, "midnight in India");
  await call(w, body(), { now: () => new Date("2027-01-31T10:00:00Z") });
  assertEquals(w.rows.map((r) => r.period_key), ["pro_2026-12", "pro_2027-01"]);
});

Deno.test("an unreadable subscription is never free", async () => {
  const w = world({ pro: "error" });
  const r = await call(w, body());
  assertEquals([r.status, r.json.error, w.calls], [503, "try_later", ["getUser tok", "read subscriptions"]]);
});

Deno.test("any flag, or a server check that does not clear: no goal or weight, nothing stored, the stored one not shown", async () => {
  const stored = { user_id: USER, period_key: "free_lifetime", id: "old", created_at: "x", review: { headline: { text: "goal talk" } } };
  const cases: [Record<string, unknown>, Partial<Deps>][] = [
    [{ safety_flags: ["very_low_intake"] }, {}],
    [{ safety_flags: ["minor"] }, {}],
    [{}, { safety: () => Promise.resolve("flagged") }],
    [{}, { safety: () => Promise.resolve("unknown") }],
  ];
  for (const [over, deps] of cases) {
    const w = world({ rows: [{ ...stored }] });
    const r = await call(w, body(over), deps);
    assertEquals([r.json.stored, r.json.review.reduced, r.json.review.id], [false, true, undefined]);
    assertEquals(r.json.review.findings.map((f: { code: string }) => f.code), ["lift_up"]);
    assertEquals(w.calls, ["getUser tok"], "neither the subscription nor the stored review is read");
    assertEquals((await call(w, body({ ...over, findings: [GOAL] }), deps)).json, { status: "insufficient_data", reduced: true });
  }
  const asked: unknown[] = [];
  await call(world(), body(), { safety: (user, _client, today) => (asked.push(user, today), Promise.resolve("clear")) });
  assertEquals(asked, [USER, TODAY]);
});

Deno.test("a finding left out: the review comes back, and uses nothing up", async () => {
  const w = world();
  const r = await call(w, body({ findings: [LIFT, { code: "goal_behind", values: { date: "soon" } }] }));
  assertEquals([r.json.stored, r.json.review.reduced, r.json.review.findings.length, wrote(w)], [false, false, 1, false]);
  assertEquals((await call(w, body())).json.stored, true);
  // Nothing left at all: not called reduced, because it is not about safety.
  assertEquals((await call(world(), body({ findings: [{ code: "goal_behind", values: { date: "soon" } }] }))).json, { status: "insufficient_data" });
});

Deno.test("a second finding of a group, or a fourth lift: returned and not stored either", async () => {
  const lift = (name: string) => ({ ...LIFT, values: { ...LIFT.values, lift: name } });
  for (const findings of [[GOAL, { code: "goal_held", values: {} }], ["A", "B", "C", "D"].map(lift)]) {
    const w = world();
    const r = await call(w, body({ findings }));
    assertEquals([r.json.status, r.json.stored, wrote(w)], ["ready", false, false]);
  }
});

Deno.test("the size of the body: 20,000 characters, and a huge one is not read", async () => {
  const json = JSON.stringify(body());
  const at = (n: number) => json + " ".repeat(n - json.length);
  assertEquals((await call(world(), at(20_000))).status, 200);
  assertEquals((await call(world(), at(20_001))).status, 400);
  let read = false;
  const req = new Request("http://x", { method: "POST", headers: { Authorization: "Bearer t", "Content-Length": "80001" }, body: json });
  req.text = () => (read = true, Promise.resolve(json));
  const res = await handle(req, { client: world().client, log: () => {} });
  assertEquals([res.status, read], [400, false]);
  // Switched off, a body of any size is not read; switched on, this one is.
  const small = new Request("http://x", { method: "POST", headers: { Authorization: "Bearer t" }, body: json });
  small.text = () => (read = true, Promise.resolve(json));
  assertEquals((await withSwitch("true", () => handle(small, { client: world().client, log: () => {} }))).status, 200);
  assertEquals(read, false);
  await handle(small, { client: world().client, log: () => {} });
  assertEquals(read, true);
});

Deno.test("notes alone are not a review, and use nothing up", async () => {
  const w = world();
  const r = await call(w, body({ findings: [{ code: "weight_steady", values: {} }] }));
  assertEquals([r.status, r.json, wrote(w)], [200, { status: "insufficient_data" }, false]);
});

Deno.test("two requests at once: both get the row that won", async () => {
  const winner = { user_id: USER, period_key: "free_lifetime", id: "theirs", created_at: "x", review: { headline: { text: "theirs" } } };
  const w = world({ winner });
  const r = await call(w, body());
  assertEquals([r.json.stored, r.json.review.id, r.json.review.headline.text, w.rows.length], [true, "theirs", "theirs", 1]);
});

Deno.test("a failed read, a failed write, or no row after it: 500, never a review", async () => {
  for (const w of [world({ readError: { code: "57014" } }), world({ writeError: { code: "23503" } }), world({ loseWrite: true })]) {
    const r = await call(w, body());
    assertEquals([r.status, r.json.error, Object.keys(r.json).sort()], [500, "internal_error", ["error", "request_id"]]);
  }
  const w = world({ readError: { code: "57014" } });
  await call(w, body());
  assertEquals(wrote(w), false, "nothing is stored when the look at the stored one failed");
});

Deno.test("the log holds outcomes and counts, never a user, a name, a value or what a finding says", async () => {
  const lines = [
    (await call(world(), body())).log,
    (await call(world(), body({ safety_flags: ["underweight_now"] }))).log,
    (await call(world({ writeError: { code: "23503" } }), body())).log,
    (await call(world(), body(), { safety: undefined, now: () => { throw new TypeError(`url ${USER}`); } })).log,
  ];
  for (const line of lines) {
    assertEquals(line.split("\n").length, 1);
    for (const secret of [USER, "Secret", "61.7", "66.7", "2027-03-01", "underweight", "tok", "lift_up", "goal_"]) assert(!line.includes(secret), line);
  }
  assert(lines[0].includes('"findings":2') && lines[0].includes('"outcome":"stored"'), lines[0]);
  assert(lines[0].includes('"dropped":{"bad_value":0') && lines[0].includes('"period":"free"'), lines[0]);
  assert(lines[0].includes('"reduced":false,"flags":0') && lines[1].includes('"reduced":true,"flags":1'), lines[1]);
  assert(/"request_id":"[0-9a-f]{8}"/.test(lines[0]), lines[0]);
  assert(lines[2].includes("write 23503"), lines[2]);
  const badRead = (await call(world({ readError: { code: "57014", message: `for ${USER}` } as never }), body())).log;
  assert(badRead.includes('"error":"read 57014"') && !badRead.includes(USER), badRead);
  assert(lines[3].includes('"error":"TypeError"'), lines[3]);
});

const ask = (what: string, over: Record<string, unknown> = {}) => body({ ask: what, ...(what === "status" || what === "list" ? { findings: [] } : {}), ...over });
const kept = (period_key: string, created_at: string) => ({
  user_id: USER, period_key, id: period_key, created_at, review: { headline: { text: period_key } },
});

Deno.test("where the user stands: the period, its review if it is there, else the newest one", async () => {
  const says = async (pro: boolean, ...rows: Record<string, unknown>[]) => {
    const w = world({ pro, rows });
    const r = await call(w, ask("status"));
    assertEquals([r.status, r.json.status, r.json.reduced, wrote(w)], [200, "state", false, false]);
    return [r.json.period, r.json.done, r.json.review?.period_key ?? null];
  };
  const free = kept("free_lifetime", "2026-10-02T08:00:00+00:00");
  const nov = kept("pro_2026-11", "2026-11-30T08:00:00+00:00"), dec = kept("pro_2026-12", "2026-12-01T08:00:00+00:00");
  assertEquals(await says(false), ["free_lifetime", false, null]);
  assertEquals(await says(false, free), ["free_lifetime", true, "free_lifetime"]);
  assertEquals(await says(true, free), ["pro_2026-12", false, "free_lifetime"], "became PRO after the free one");
  assertEquals(await says(true, free, nov), ["pro_2026-12", false, "pro_2026-11"]);
  assertEquals(await says(true, nov, dec), ["pro_2026-12", true, "pro_2026-12"]);
  assertEquals(await says(false, nov), ["free_lifetime", false, "pro_2026-11"], "PRO ended, the free one was never used");
  assertEquals(await says(false, free, nov), ["free_lifetime", true, "free_lifetime"], "PRO ended, the free one was");
  // PRO in December, ended, the free one used, PRO again in the same month.
  assertEquals(await says(true, dec, kept("free_lifetime", "2026-12-20T08:00:00+00:00")), ["pro_2026-12", true, "pro_2026-12"]);
  assertEquals(await says(true, { ...dec, user_id: "somebody else" }), ["pro_2026-12", false, null]);
});

Deno.test("where a user stands who gets no goal and weight talk: that, and no more", async () => {
  for (const [over, deps] of [[{ safety_flags: ["minor"] }, {}], [{}, { safety: () => Promise.resolve("flagged" as const) }]] as const) {
    const w = world({ rows: [kept("free_lifetime", "2026-10-02T08:00:00+00:00"), kept("pro_2026-11", "2026-11-02T08:00:00+00:00")] });
    for (const what of ["status", "list"]) assertEquals((await call(w, ask(what, over), deps)).json, { status: "state", reduced: true });
    assertEquals(w.calls, ["getUser tok", "getUser tok"]);
  }
  assertEquals((await call(world({ profile: "error" }), ask("list"), { safety: undefined })).status, 503);
  assertEquals((await call(world({ readError: { code: "57014" } }), ask("list"))).status, 500);
  assertEquals((await call(world({ profile: "error" }), ask("status"), { safety: undefined })).status, 503);
  assertEquals((await call(world({ pro: "error" }), ask("status"))).status, 503);
  assertEquals((await call(world({ readError: { code: "57014" } }), ask("status"))).status, 500);
});

Deno.test("the free review is spent only with a yes; a PRO user needs none", async () => {
  const w = world();
  assertEquals((await call(w, ask("review"))).json, { status: "confirm_free" });
  assertEquals([w.rows.length, wrote(w)], [0, false]);
  assertEquals((await call(w, ask("free_review"))).json.stored, true);
  assertEquals((await call(w, ask("review"))).json.review.period_key, "free_lifetime", "the stored one comes back without one");
  // Nothing to say, and nothing that would be stored: no question either.
  assertEquals((await call(world(), ask("review", { findings: [{ code: "weight_steady", values: {} }] }))).json.status, "insufficient_data");
  assertEquals((await call(world(), ask("review", { findings: [LIFT, { code: "goal_behind", values: { date: "soon" } }] }))).json.stored, false);
  assertEquals((await call(world(), ask("review", { safety_flags: ["minor"] }))).json.stored, false);
  for (const what of ["review", "free_review"]) {
    const pro = world({ pro: true });
    assertEquals([(await call(pro, ask(what))).json.stored, pro.rows[0].period_key], [true, "pro_2026-12"]);
  }
});

Deno.test("a request built for somebody else: nothing is read or written", async () => {
  for (const what of ["status", "review", "free_review", "list"]) {
    const w = world();
    const r = await call(w, ask(what, { for_user: "22222222-2222-4222-8222-222222222222" }), { safety: undefined });
    assertEquals([r.status, r.json.error, w.calls], [409, "other_user", ["getUser tok"]]);
    assert(!r.log.includes("2222"), r.log);
  }
});

const OFF = "DISABLE_REVIEW_COMPARISON";
const squat = (from: number, to: number) => ({ code: "lift_up", values: { lift: "Squat", from: { kg: from, reps: 5 }, to: { kg: to, reps: 5 } } });
const at = (iso: string) => ({ now: () => new Date(iso) });

Deno.test("the second review is in the other words, the third in the first ones again; a later one says what changed", async () => {
  const w = world({ pro: true });
  const month = async (iso: string, ...findings: unknown[]) => {
    const { json } = await call(w, ask("review", { findings }), at(iso));
    assertEquals(json.several, w.rows.length > 1 ? true : undefined);
    w.rows.at(-1)!.created_at = iso;
    assertEquals([json.status, json.stored], ["ready", true]);
    return json.review;
  };
  const first = await month("2027-01-05T10:00:00Z", squat(75, 80));
  assertEquals([first.wins[0].text, first.wording, first.since], [CATALOGUE.lift_up.text, undefined, undefined]);
  assertEquals(Object.keys(first).includes("wording"), false, "a first review is what it was");
  const second = await month("2027-02-03T10:00:00Z", squat(80, 85));
  assertEquals([second.wins[0].text, second.next_four_weeks[0].text], [CATALOGUE.lift_up.other.text, CATALOGUE.lift_up.other.next]);
  assertEquals([second.wording, second.since], ["other", undefined], "80 kg is where its own line starts");
  const third = await month("2027-03-03T10:00:00Z", squat(85, 90));
  assertEquals([third.wins[0].text, third.wording], [CATALOGUE.lift_up.text, undefined]);
  assertEquals(third.since, {
    day: "2027-01-05",
    lines: [{ code: "since_lift", text: SINCE.since_lift, values: { lift: "Squat", before: { kg: 80, reps: 5 }, now: { kg: 90, reps: 5 } } }],
  });
  assertEquals((await month("2027-04-03T10:00:00Z", squat(90, 95))).wording, "other");
  // Every one is stored as it was answered.
  // deno-lint-ignore no-explicit-any
  assertEquals((w.rows[2].review as any).since, third.since);
  assertEquals((await call(w, ask("review"), at("2027-03-20T10:00:00Z"))).json.review.since, third.since);
});

Deno.test("a lift that found no place in the review is not compared either", async () => {
  const lift = (name: string, to: number) => ({ ...squat(95, to), values: { ...squat(95, to).values, lift: name } });
  const rows = [{ user_id: USER, period_key: "pro_2026-08", id: "a", created_at: "2026-08-05T10:00:00Z", review: { findings: ["A", "B", "C"].map((n) => lift(n, 60)) } }];
  // Three wins at most, and the goal comes before the lifts.
  const r = await call(world({ rows }), ask("free_review", { findings: [GOAL, ...["A", "B", "C"].map((n) => lift(n, 100))] }));
  assertEquals(r.json.review.wins.length, 3);
  assertEquals(r.json.review.since.lines.map((l: { values: { lift: string } }) => l.values.lift), ["A", "B"]);
});

Deno.test("only this user's reviews, and none beside a review that is not kept", async () => {
  const old = { user_id: USER, period_key: "pro_2026-08", id: "a", created_at: "2026-08-05T10:00:00Z", review: { findings: [squat(1, 60)] } };
  const get = async (rows: Record<string, unknown>[], over: Record<string, unknown> = {}, deps: Partial<Deps> = {}) =>
    (await call(world({ rows }), ask("free_review", { findings: [squat(95, 100)], ...over }), deps)).json.review;
  assertEquals([(await get([old])).since?.day, (await get([old])).wording], ["2026-08-05", "other"]);
  const theirs = await get([{ ...old, user_id: "somebody else" }]);
  assertEquals([theirs.since, theirs.wording], [undefined, undefined]);
  for (
    const passing of [
      await get([old], { safety_flags: ["minor"] }),
      await get([old], {}, { safety: () => Promise.resolve("flagged") }),
      await get([old], { findings: [squat(95, 100), { code: "goal_behind", values: { date: "soon" } }] }),
    ]
  ) assertEquals([passing.since, passing.wording, passing.wins[0].text], [undefined, undefined, CATALOGUE.lift_up.text]);
});

Deno.test("the list: every stored review of the user, the newest first, two years of them", async () => {
  const rows = Array.from({ length: 30 }, (_, i) => kept(`pro_${2025 + Math.floor(i / 12)}-${String(i % 12 + 1).padStart(2, "0")}`, `${2025 + Math.floor(i / 12)}-${String(i % 12 + 1).padStart(2, "0")}-03T08:00:00+00:00`));
  const w = world({ pro: false, rows: [...rows.slice(10), { ...rows[29], user_id: "somebody else", period_key: "theirs" }, ...rows.slice(0, 10)] });
  const r = await call(w, ask("list"));
  assertEquals([r.status, r.json.status, r.json.reviews.length], [200, "list", 24]);
  assertEquals([r.json.reviews[0], r.json.reviews[23].period_key], [
    { headline: { text: "pro_2027-06" }, id: "pro_2027-06", period_key: "pro_2027-06", created_at: "2027-06-03T08:00:00+00:00" },
    "pro_2025-07",
  ]);
  assertEquals(w.calls, ["getUser tok", "read progress_reviews"], "it asks nothing else and writes nothing");
  assert(r.log.includes('"reviews":24') && !r.log.includes("pro_2027"), r.log);
  assertEquals((await call(world(), ask("list"))).json, { status: "list", reviews: [] });
});

Deno.test("another phone was quicker with this month's review: it is the answer, and one review is not several", async () => {
  const quicker = { id: "q", user_id: USER, period_key: "pro_2026-12", review: { contract_version: 1 }, created_at: "2026-12-24T09:59:59+00:00" };
  const w = world({ pro: true, quicker });
  const { json } = await call(w, body({ ask: "review" }));
  assertEquals([json.stored, json.review.id, json.several, w.rows.length], [true, "q", undefined, 1]);
});

Deno.test("the question whether there are several cannot be answered: no button, and everything else as always", async () => {
  for (const severalFails of ["error", "throw"] as const) {
    const rows = [
      { id: "1", user_id: USER, period_key: "pro_2026-11", review: { contract_version: 1 }, created_at: "2026-11-02T10:00:00+00:00" },
      { id: "2", user_id: USER, period_key: "pro_2026-12", review: { contract_version: 1 }, created_at: "2026-12-02T10:00:00+00:00" },
    ];
    for (const what of ["status", "review"]) {
      const { status, json, log } = await call(world({ pro: true, rows, severalFails }), ask(what));
      assertEquals([status, json.review.id, "several" in json], [200, "2", false], what);
      assert(log.includes('"several":"failed"'));
    }
  }
});

Deno.test("where the user stands says `several` from the second stored review on", async () => {
  const [free, nov] = [kept("free_lifetime", "2026-10-02T08:00:00+00:00"), kept("pro_2026-11", "2026-11-30T08:00:00+00:00")];
  const says = async (pro: boolean, ...rows: Record<string, unknown>[]) => (await call(world({ pro, rows }), ask("status"))).json;
  for (const pro of [true, false]) {
    assertEquals((await says(pro, free, nov)).several, true);
    for (const rows of [[], [free], [free, { ...nov, user_id: "somebody else" }]]) assert(!("several" in await says(pro, ...rows)));
  }
});

Deno.test("with its own switch off everything answers as before it, and the list is paused", async () => {
  const rows = () => [
    { user_id: USER, period_key: "pro_2026-08", id: "a", created_at: "2026-08-05T10:00:00Z", review: { findings: [squat(1, 60)] } },
    { user_id: USER, period_key: "pro_2026-09", id: "b", created_at: "2026-09-05T10:00:00Z", review: { findings: [squat(1, 70)] } },
  ];
  const send = ask("free_review", { findings: [squat(95, 100)] });
  const w = world({ rows: rows() });
  const off = (await withSwitch("true", () => call(w, send), OFF)).json;
  const first = (await call(world(), send)).json;
  assertEquals(JSON.stringify(off), JSON.stringify(first), "the review of somebody who never had one");
  assertEquals(w.calls, ["getUser tok", "read subscriptions", "read progress_reviews", "write progress_reviews", "read progress_reviews"]);
  const status = world({ rows: rows() });
  assert(!("several" in (await withSwitch("true", () => call(status, ask("status")), OFF)).json));
  assertEquals(status.calls.length, 4, "the token, the tier, the period, the newest");
  assertEquals((await withSwitch("true", () => call(world(), ask("list")), OFF)).json, { status: "disabled" });
  // A month with the switch on writes in the first words; the next review takes the other ones.
  const month = world({ pro: true });
  await withSwitch("true", () => call(month, ask("review"), at("2027-01-05T10:00:00Z")), OFF);
  month.rows[0].created_at = "2027-01-05T10:00:00Z";
  assertEquals((await call(month, ask("review"), at("2027-02-05T10:00:00Z"))).json.review.wording, "other");
  for (const other of ["1", "True", ""]) {
    assertEquals((await withSwitch(other, () => call(world({ rows: rows() }), send), OFF)).json.review.since.day, "2026-08-05", other);
  }
});

Deno.test("a comparison that is stored already goes with the switch, in every answer", async () => {
  const since = { day: "2026-08-05", lines: [] };
  const rows = () => [{ user_id: USER, period_key: "free_lifetime", id: "a", created_at: "2026-11-05T10:00:00Z", review: { headline: { text: "x" }, wording: "other", since } }];
  // deno-lint-ignore no-explicit-any
  const sent = async (what: string, of: (json: any) => any) => {
    const [on, off] = [await call(world({ rows: rows() }), ask(what)), await withSwitch("true", () => call(world({ rows: rows() }), ask(what)), OFF)];
    return [of(on.json)?.since, of(off.json) && ["since" in of(off.json), of(off.json).wording]];
  };
  assertEquals(await sent("status", (j) => j.review), [since, [false, "other"]]);
  assertEquals(await sent("review", (j) => j.review), [since, [false, "other"]]);
  assertEquals((await sent("list", (j) => j.reviews?.[0]))[0], since);
});

Deno.test("a review that is there already says as well that there are more", async () => {
  const [free, nov] = [kept("free_lifetime", "2026-10-02T08:00:00+00:00"), kept("pro_2026-12", "2026-12-02T08:00:00+00:00")];
  const w = world({ pro: true, rows: [free, nov] });
  const r = await call(w, ask("review"));
  assertEquals([r.json.review.period_key, r.json.several], ["pro_2026-12", true]);
  assert(!("several" in (await call(world({ pro: true, rows: [nov] }), ask("review"))).json));
  assert(!("several" in (await withSwitch("true", () => call(world({ pro: true, rows: [free, nov] }), ask("review")), OFF)).json));
});

/** One answer of each kind, as the app gets it: test/profile/progress_review_answer_test.dart reads the same file. */
Deno.test("the answers the app's test reads are the ones given here", async () => {
  const FILE = new URL("../_shared/testdata/progress_review_answers.json", import.meta.url);
  const free = "2026-10-02T08:00:00+00:00";
  const soon = { code: "goal_behind", values: { date: "soon" } };
  const flagged = { safety_flags: ["minor"] };
  const stored = async (pro: boolean) => {
    const w = world({ pro });
    await call(w, ask("free_review", { findings: [LIFT, { code: "training_days", values: { days: [1, 4] } }, { code: "weight_steady", values: {} }] }));
    return w.rows.map((row) => ({ ...row, created_at: free }));
  };
  const cases: [string, World, unknown, { method?: string; off?: true; now?: () => Date }?][] = [
    ["switched off", {}, ask("status"), { off: true }],
    ["stands: free, nothing written", {}, ask("status")],
    ["stands: free, written", { rows: await stored(false) }, ask("status")],
    ["stands: PRO, nothing written", { pro: true }, ask("status")],
    ["stands: PRO, this month's is written", { pro: true, rows: await stored(true) }, ask("status")],
    ["stands: PRO, the free one is there", { pro: true, rows: await stored(false) }, ask("status")],
    ["stands: PRO ended, the free one is not used", { rows: await stored(true) }, ask("status")],
    ["stands: PRO, with several", { pro: true, rows: [...await stored(false), ...await stored(true)] }, ask("status")],
    ["stands: flagged, with a stored one", { rows: await stored(false) }, ask("status", flagged)],
    ["asked without the yes", {}, ask("review")],
    ["asked with the yes: written", {}, ask("free_review")],
    ["asked: written before", { rows: await stored(false) }, ask("review")],
    ["asked: compared with an earlier one", { pro: true, rows: await stored(false) }, ask("review", {
      findings: [squat(61.7, 100), { ...LIFT, values: { ...LIFT.values, to: { kg: 70, reps: 8 }, from: { kg: 65, reps: 8 } } }],
    }), { now: () => new Date("2027-01-04T10:00:00Z") }],
    ["the list", { rows: [...await stored(false), { ...(await stored(true))[0], created_at: "2026-11-02T08:00:00+00:00" }] }, ask("list")],
    ["the list: none", {}, ask("list")],
    ["the list: flagged", { rows: await stored(false) }, ask("list", flagged)],
    ["asked: a finding was left out", {}, ask("free_review", { findings: [LIFT, soon] })],
    ["asked: flagged", {}, ask("review", flagged)],
    ["asked: flagged, nothing left", {}, ask("review", { ...flagged, findings: [GOAL] })],
    ["asked: nothing to say", {}, ask("free_review", { findings: [{ code: "weight_steady", values: {} }] })],
    ["a later version", {}, { ...ask("status"), contract_version: 2 }],
    ["no findings", {}, ask("review", { findings: [] })],
    ["a body nobody can read", {}, "{"],
    ["a finding nobody knows", {}, ask("review", { findings: [{ code: "x", values: {} }] })],
    ["another method", {}, "", { method: "GET" }],
    ["another user", {}, ask("status", { for_user: "22222222-2222-4222-8222-222222222222" })],
    ["no user", { user: null }, ask("status")],
    ["the tier cannot be read", { pro: "error" }, ask("status")],
    ["the store fails", { readError: { code: "57014" } }, ask("status")],
  ];
  const given = [];
  for (const [name, w, send, { off, ...over } = {}] of cases) {
    const once = () => call(world(w), send, over);
    const r = await (off ? withSwitch("true", once) : once());
    if (r.json.request_id) r.json.request_id = "00000000";
    given.push({ name, status: r.status, body: r.json });
  }
  const file = JSON.parse(await Deno.readTextFile(FILE));
  if (Deno.env.get("RECORD_PROGRESS_REVIEW_ANSWERS") === "1") {
    await Deno.writeTextFile(FILE, JSON.stringify({ ...file, answers: given }, null, 2) + "\n");
  } else {
    assertEquals(file.answers, given);
  }
});

const SECTIONS = [
  { code: "food_kcal", values: { kcal: 2010, full_days: 21 } },
  { code: "train_done", values: { done: 19, planned: 24, weeks: 8 } },
];
async function withoutSections<T>(run: () => Promise<T>): Promise<T> {
  Deno.env.set("DISABLE_REVIEW_SECTIONS", "true");
  try {
    return await run();
  } finally {
    Deno.env.delete("DISABLE_REVIEW_SECTIONS");
  }
}
// deno-lint-ignore no-explicit-any
const idsOf = (review: any) => review.sections?.map((s: { id: string }) => s.id);

Deno.test("sections: stored with the review and read back; an app that sends none gets a review without them", async () => {
  const w = world();
  const r = await call(w, body({ sections: SECTIONS }));
  assertEquals([r.status, r.json.stored, idsOf(r.json.review)], [200, true, ["training", "strength", "muscles", "body", "food", "next"]]);
  // deno-lint-ignore no-explicit-any
  assertEquals(idsOf((w.rows[0] as any).review), idsOf(r.json.review));
  assertEquals((await call(w, body({ ask: "status", findings: [] }))).json.review, r.json.review);
  const old = await call(world(), body());
  assertEquals("sections" in old.json.review, false);
  const { sections: _, ...same } = r.json.review;
  assertEquals(same, old.json.review);
});

Deno.test("sections: one that cannot be right costs itself; with none left the free review is shown and not spent", async () => {
  const w = world();
  const r = await call(w, body({ sections: [{ code: "food_kcal", values: { kcal: -1 } }, SECTIONS[1]] }));
  assertEquals([r.status, r.json.stored, w.rows.length, idsOf(r.json.review)?.length], [200, true, 1, 6]);
  for (const sections of [[{ code: "later", values: {} }], null, "x", {}, Array(41).fill(SECTIONS[1])]) {
    const free = world();
    const shown = await call(free, body({ sections }));
    const what = JSON.stringify(sections)?.slice(0, 40);
    assertEquals([shown.status, shown.json.stored, "sections" in shown.json.review, free.rows.length], [200, false, false, 0], what);
    // PRO has one every month: it is stored, without sections and without an untrue "nothing to count yet".
    const pro = world({ pro: true });
    const kept = await call(pro, body({ ask: "review", sections }));
    assertEquals([kept.status, kept.json.stored, "sections" in kept.json.review, pro.rows.length], [200, true, false, 1], what);
  }
  // Nothing sent at all: each section says what is missing, and the review counts.
  const none = await call(world(), body({ sections: [] }));
  assertEquals([none.json.stored, idsOf(none.json.review)?.length], [true, 6]);
});

Deno.test("sections: a flag of the phone or of the server alone, and a stored review with sections, show no body or food", async () => {
  const sections = [...SECTIONS, { code: "body_fat", values: { percent: 22.5, day: "2026-12-03", source: "tape" } }];
  const w = world();
  await call(w, body({ sections }));
  const flagged = { safety: () => Promise.resolve("flagged" as const) };
  for (
    const r of [
      await call(world(), body({ sections, safety_flags: ["minor"] })),
      await call(world(), body({ sections }), flagged),
      await call(w, body({ sections }), flagged),
    ]
  ) {
    assertEquals([r.json.stored, idsOf(r.json.review)], [false, ["training", "strength", "muscles", "next"]]);
    assert(!/22\.5|2010|"food|"body/.test(JSON.stringify(r.json)));
  }
  for (const ask of ["status", "list"]) {
    assertEquals((await call(w, body({ ask, findings: [] }), flagged)).json, { status: "state", reduced: true });
  }
});

Deno.test("sections: beside a question that only looks they are ignored", async () => {
  for (const ask of ["status", "list"]) assertEquals((await call(world(), body({ ask, findings: [], sections: SECTIONS }))).status, 200);
});

Deno.test("sections switched off: accepted, not written, and not sent from a stored one", async () => {
  const w = world();
  await call(w, body({ sections: SECTIONS }));
  await withoutSections(async () => {
    assertEquals("sections" in (await call(w, body({ ask: "status", findings: [] }))).json.review, false);
    assertEquals("sections" in (await call(w, body({ ask: "list", findings: [] }))).json.reviews[0], false);
    const off = world({ pro: true });
    const r = await call(off, body({ sections: SECTIONS }));
    assertEquals([r.status, r.json.stored], [200, true]);
    assert(!JSON.stringify(off.rows).includes("sections"));
  });
  assert((await call(w, body({ ask: "status", findings: [] }))).json.review.sections);
});

Deno.test("sections switched off: the one free review is shown and not spent; an app that knows no sections gets its own", async () => {
  const w = world();
  await withoutSections(async () => {
    const r = await call(w, body({ sections: SECTIONS }));
    assertEquals([r.status, r.json.stored, "sections" in r.json.review, w.rows.length], [200, false, false, 0]);
    assertEquals((await call(w, body({ ask: "review", sections: SECTIONS }))).json, { status: "confirm_free" });
    assertEquals((await call(world(), body())).json.stored, true);
  });
  assertEquals((await call(w, body({ sections: SECTIONS }))).json.stored, true);
});

Deno.test("sections: the log holds counts, no value and no name", async () => {
  const sections = [...SECTIONS, { code: "strength_lift", values: { lift: "Secret Curl", from: { kg: 61.7, reps: 8 }, to: { kg: 66.7, reps: 8 } } }, { code: "x" }];
  const r = await call(world(), body({ sections }));
  const text = JSON.stringify(r.log);
  assert(text.includes('section_lines\\":3') && text.includes('dropped_sections\\":1'), text);
  assert(!/Secret|2010|66\.7/.test(text));
});
