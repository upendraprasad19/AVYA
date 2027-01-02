// The whole function against made-up services: what is asked of whom, in which order, and what the user is answered
// (docs/plans/delete-cancels-subscription.md). Nothing leaves this process: global fetch is replaced.
// Run: deno test --allow-read --allow-env supabase/functions/delete-account/index_test.ts
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

const ENV: Record<string, string> = {
  SUPABASE_URL: "http://db.test", SUPABASE_SERVICE_ROLE_KEY: "service-key", RAZORPAY_KEY_ID: "id", RAZORPAY_KEY_SECRET: "secret",
  ONESIGNAL_APP_ID: "app", ONESIGNAL_REST_API_KEY: "rest", REVENUECAT_SECRET_KEY: "sk",
};
const UID = "11111111-1111-4111-8111-111111111111";
const TOKEN = `DELETE-MY-ACCOUNT-${UID.slice(0, 8)}`;
const day = (d: number) => new Date(Date.now() + d * 24 * 3600 * 1000).toISOString();

type World = {
  play?: boolean; razorpay?: boolean; playCancel?: number; razorpayCancel?: number; revenueCatReads?: number; playTakes?: boolean;
  jobs?: number; customerDelete?: number; rows?: unknown[]; unknownToStore?: boolean; tablesFail?: boolean; account?: number; store?: { row: Record<string, unknown> | null };
};

async function run(w: World, o: { body?: Record<string, unknown>; bearer?: string; env?: Record<string, string> } = {}) {
  const calls: string[] = [];
  const written: Record<string, Record<string, unknown>[]> = {};
  let cancelled = false;
  const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } }));
  const fake = async (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const req = input instanceof Request ? input : new Request(input, init);
    const url = new URL(req.url);
    const what = `${req.method} ${url.host}${url.pathname}`;
    calls.push(what);
    if (url.host === "api.revenuecat.com") {
      if (req.method === "GET") {
        return json({
          subscriber: {
            subscriptions: w.play && !w.unknownToStore
              ? { avya_pro: { store: "play_store", store_transaction_id: "GPA.1", purchase_date: day(-5), expires_date: day(25), unsubscribe_detected_at: cancelled ? day(0) : null } }
              : {},
          },
        }, w.revenueCatReads ?? 200);
      }
      if (req.method === "DELETE") return json({}, w.customerDelete ?? 200);
      if ((w.playCancel ?? 200) === 200 && w.playTakes !== false) cancelled = true;
      return json({}, w.playCancel ?? 200);
    }
    if (url.host === "api.razorpay.com") return json({}, w.razorpayCancel ?? 200);
    if (url.host !== "db.test") throw new Error(`a call to ${url.host}`);
    if (url.pathname === "/auth/v1/user") return json({ id: UID, aud: "authenticated" });
    if (url.pathname.startsWith("/auth/v1/admin/users/")) {
      return req.method === "GET" && w.account ? json({ code: "user_not_found", msg: "x" }, w.account) : json({});
    }
    if (url.pathname.startsWith("/storage/")) return json([]);
    const table = url.pathname.split("/").pop()!;
    if (url.pathname.includes("/rpc/")) return (written.limit ??= []).push(await req.json()), json(1); // the limit of five an hour: the first
    if (table === "billing_stop_jobs") {
      // As Postgres does it: one row a user. `ignore` leaves the one that is there, `merge` changes only what is sent.
      if (req.method === "DELETE") {
        if (w.store?.row && url.searchParams.get("created_at") === `eq.${w.store.row.created_at}`) w.store.row = null;
        return new Response(null, { status: 204 });
      }
      if (req.method === "POST" && w.store && !w.jobs) {
        const sent = await req.clone().json();
        const ignore = (req.headers.get("Prefer") ?? "").includes("ignore-duplicates");
        if (!w.store.row || !ignore) w.store.row = { ...(w.store.row ?? { razorpay_subscription_ids: [], play_txn: null }), ...sent };
      }
    }
    if (req.method === "PATCH") {
      (written[`${table} changed`] ??= []).push({ ...await req.json(), where: url.search });
      return new Response(null, { status: 204 });
    }
    if (req.method === "POST") {
      (written[table] ??= []).push(await req.json());
      return table === "billing_stop_jobs" && w.jobs ? json({ code: "XX000", message: "x" }, w.jobs) : new Response(null, { status: 201 });
    }
    if (table === "subscriptions") {
      if (w.tablesFail) return json({ code: "XX000", message: "x" }, 500);
      return json(w.rows ?? [
        ...(w.play ? [{ store: "play", end_date: day(25), auto_renew: true, store_original_transaction_id: "GPA.1", razorpay_subscription_id: null }] : []),
        ...(w.razorpay ? [{ store: null, end_date: day(25), razorpay_subscription_id: "sub_1" }] : []),
      ]);
    }
    return json([]);
  };
  const before = { fetch: globalThis.fetch, setTimeout: globalThis.setTimeout, error: console.error, warn: console.warn, log: console.log };
  for (const [k, v] of Object.entries({ ...ENV, ...o.env })) Deno.env.set(k, v);
  const { handler } = await import("./index.ts");
  globalThis.fetch = fake as typeof fetch;
  // The waits between two tries are not waited for; the limits of a request stay as they are.
  globalThis.setTimeout = ((f: () => void, ms?: number) => before.setTimeout(f, ms === 500 || ms === 1500 ? 0 : ms)) as typeof setTimeout;
  console.error = console.warn = console.log = () => {};
  try {
    const res = await handler(new Request("http://f/delete-account", {
      method: "POST",
      headers: { Authorization: `Bearer ${o.bearer ?? "user-token"}` },
      body: JSON.stringify({ confirmation_token: TOKEN, ...o.body }),
    }));
    return {
      status: res.status, error: (await res.json()).error, calls, written,
      deleted: calls.includes(`DELETE db.test/auth/v1/admin/users/${UID}`),
      erased: calls.some((c) => c.includes("/storage/")),
      customerGone: calls.includes(`DELETE api.revenuecat.com/v1/subscribers/${UID}`),
      cancels: calls.filter((c) => c.endsWith("/cancel")).map((c) => c.split(" ")[1].split("/")[0]),
      alerts: (written.alerts ?? []).map((a) => (a.context_json as { how: string }).how),
      jobLeft: calls.includes("POST db.test/rest/v1/billing_stop_jobs") && !calls.includes("DELETE db.test/rest/v1/billing_stop_jobs"),
      at: (s: string) => calls.findIndex((c) => c.includes(s)),
    };
  } finally {
    Object.assign(globalThis, { fetch: before.fetch, setTimeout: before.setTimeout });
    Object.assign(console, { error: before.error, warn: before.warn, log: before.log });
    for (const k of [...Object.keys(ENV), ...Object.keys(o.env ?? {})]) Deno.env.delete(k);
  }
}

Deno.test("no subscription: deleted, nothing cancelled, no alert, no job left", async () => {
  const r = await run({});
  assertEquals([r.status, r.deleted, r.cancels, r.alerts, r.jobLeft], [200, true, [], [], false]);
  // Cut off after the account, the customer at RevenueCat would stay: the job stands from before the one until after the other.
  const at = ["POST db.test/rest/v1/billing_stop_jobs", `DELETE db.test/auth/v1/admin/users/`, "DELETE api.revenuecat.com", "DELETE db.test/rest/v1/billing_stop_jobs"].map(r.at);
  assertEquals([at, at.includes(-1)], [[...at].sort((a, b) => a - b), false]);
  assertEquals([r.written.billing_stop_jobs[0].play, r.written.billing_stop_jobs[0].razorpay_subscription_ids], [true, undefined]);
  // A job that cannot be written is nobody's concern where nothing is open.
  assertEquals((await run({ jobs: 500 })).alerts, []);
  assertEquals(r.written.account_deletion_log[0].razorpay_cancel_status, "no_active_sub");
  // An earlier "the account was kept" is no longer true.
  const settled = r.written["alerts changed"][0];
  assert(settled.resolved_at && ["account_delete_billing", UID, "eq.kept"].every((x) => String(settled.where).includes(x)));
});

Deno.test("Google Play: the renewal is stopped before anything is erased; the customer goes after the account", async () => {
  const r = await run({ play: true });
  assertEquals([r.status, r.deleted, r.cancels, r.alerts], [200, true, ["api.revenuecat.com"], []]);
  assert(r.at("/cancel") < r.at("/storage/") && r.at("/storage/") < r.at("/admin/users/") && r.at("/admin/users/") < r.at(`DELETE api.revenuecat.com`));
});

Deno.test("Razorpay: cancelled first", async () => {
  const r = await run({ razorpay: true });
  assertEquals([r.status, r.deleted, r.cancels], [200, true, ["api.razorpay.com"]]);
  assertEquals(r.written.account_deletion_log[0].razorpay_cancel_status, "cancelled");
});

Deno.test("both: both are cancelled", async () => {
  const r = await run({ play: true, razorpay: true });
  assertEquals([r.status, r.deleted, r.cancels.sort()], [200, true, ["api.razorpay.com", "api.revenuecat.com"]]);
});

Deno.test("a cancellation that fails: nothing is erased, the user is told which, we are alerted", async () => {
  for (const [world, error] of [
    [{ play: true, playCancel: 500 }, "billing_not_stopped_play"],
    [{ play: true, revenueCatReads: 500 }, "billing_not_stopped_play"],
    [{ razorpay: true, razorpayCancel: 500 }, "billing_not_stopped_web"],
    [{ play: true, razorpay: true, playCancel: 403, razorpayCancel: 500 }, "billing_not_stopped_play"],
  ] as [World, string][]) {
    const r = await run(world);
    assertEquals([r.status, r.error, r.deleted, r.erased, r.customerGone], [409, error, false, false, false], error);
    assertEquals([r.alerts, r.written.billing_stop_jobs, r.written.account_deletion_log], [["kept"], undefined, undefined]);
  }
});

Deno.test("delete anyway: it is tried again, then deleted, with a job written before the account goes; the customer stays", async () => {
  const r = await run({ play: true, razorpay: true, playCancel: 500, razorpayCancel: 500 }, { body: { delete_anyway: true } });
  assertEquals([r.status, r.deleted, r.customerGone], [200, true, false]);
  assertEquals(r.alerts.includes("deleted"), true);
  const job = r.written.billing_stop_jobs[0];
  assertEquals([job.user_id, job.play, job.razorpay_subscription_ids], [UID, true, ["sub_1"]]);
  assert(r.at("billing_stop_jobs") < r.at("/admin/users/"));
});

Deno.test("delete anyway, a plan of the web alone: the job names it and stays", async () => {
  const r = await run({ razorpay: true, razorpayCancel: 500 }, { body: { delete_anyway: true } });
  const job = r.written.billing_stop_jobs[0];
  assertEquals([r.status, r.jobLeft, job.razorpay_subscription_ids, r.customerGone], [200, true, ["sub_1"], true]);
});

Deno.test("RevenueCat does not know a plan that renews by our own table: it is cancelled, and a refusal keeps the account", async () => {
  const r = await run({ play: true, unknownToStore: true });
  assertEquals([r.status, r.deleted, r.cancels.length], [200, true, 1]);
  assertEquals((await run({ play: true, unknownToStore: true, playCancel: 404 })).status, 409);
  const anyway = await run({ play: true, unknownToStore: true, playCancel: 404 }, { body: { delete_anyway: true } });
  assertEquals(anyway.written.billing_stop_jobs[0].play_txn, "GPA.1");
});

Deno.test("our tables cannot be read: kept; after delete anyway the job overwrites no id, and somebody has to look", async () => {
  assertEquals([(await run({ tablesFail: true })).error], ["billing_not_stopped_web"]);
  const r = await run({ tablesFail: true }, { body: { delete_anyway: true } });
  const job = r.written.billing_stop_jobs[0];
  assertEquals(["razorpay_subscription_ids" in job, "play_txn" in job, r.alerts.includes("not_queued")], [false, false, true]);
});

Deno.test("trying again does not use up the last way out; a job asked for again is young again", async () => {
  const limit = async (body: Record<string, unknown>) => (await run({}, { body })).written.limit[0].p_limit;
  assertEquals([await limit({}), await limit({ delete_anyway: true }), await limit({ delete_anyway: "true" })], [5, 10, 5]);
  const r = await run({ play: true, playCancel: 500 }, { body: { delete_anyway: true } });
  assert(Math.abs(Date.parse(String(r.written.billing_stop_jobs[0].created_at)) - Date.now()) < 10_000);
});

Deno.test("two requests for one user: the second, which finds our tables empty, takes nothing from the job of the first", async () => {
  const store: World["store"] = { row: null };
  const anyway = { body: { delete_anyway: true } };
  await run({ play: true, unknownToStore: true, razorpay: true, playCancel: 404, razorpayCancel: 500, store }, anyway);
  const open = () => [store.row?.razorpay_subscription_ids, store.row?.play_txn];
  assertEquals(open(), [["sub_1"], "GPA.1"]);
  await run({ store });
  assertEquals(open(), [["sub_1"], "GPA.1"], "all done for the second");
  await run({ store, revenueCatReads: 500 });
  assertEquals(open(), [["sub_1"], "GPA.1"], "something open for the second too");
  // The other way round: an empty row is there, and the one with something open writes into it.
  const empty = () => ({ user_id: UID, razorpay_subscription_ids: [], play_txn: null, created_at: "earlier" });
  const web: World["store"] = { row: empty() };
  await run({ razorpay: true, razorpayCancel: 500, store: web }, anyway);
  assertEquals([web.row?.razorpay_subscription_ids, web.row?.created_at === "earlier"], [["sub_1"], false]);
  const play: World["store"] = { row: empty() };
  await run({ play: true, playTakes: false, store: play });
  assertEquals([play.row?.play_txn, play.row?.created_at === "earlier"], ["GPA.1", false]);
  // Alone, it takes its own row away again.
  const own: World["store"] = { row: null };
  await run({ store: own });
  assertEquals(own.row, null);
});

Deno.test("delete anyway needs the word true", async () => {
  assertEquals((await run({ play: true, playCancel: 500 }, { body: { delete_anyway: "true" } })).status, 409);
});

Deno.test("the switch: a failure never holds the deletion up; only the exact word turns it", async () => {
  assertEquals((await run({ play: true, playCancel: 500 }, { env: { DISABLE_DELETE_BILLING_GATE: "true" } })).deleted, true);
  assertEquals((await run({ play: true, playCancel: 500 }, { env: { DISABLE_DELETE_BILLING_GATE: "1" } })).deleted, false);
});

Deno.test("taken but not seen yet, or RevenueCat down for somebody who never bought: deleted, and the job looks again", async () => {
  for (const w of [{ play: true, playTakes: false }, { revenueCatReads: 500 }] as World[]) {
    const r = await run(w);
    assertEquals([r.status, r.deleted, r.customerGone, r.alerts, r.written.billing_stop_jobs[0].play], [200, true, false, [], true]);
  }
});

Deno.test("the job cannot be written: somebody is told to do it by hand", async () => {
  const r = await run({ play: true, playCancel: 500, jobs: 500 }, { body: { delete_anyway: true } });
  assertEquals([r.status, r.alerts.includes("not_queued")], [200, true]);
  // The same where nothing had failed until then.
  assertEquals((await run({ play: true, playTakes: false, jobs: 500 })).alerts, ["not_queued"]);
});

Deno.test("the customer cannot be deleted: the job does it", async () => {
  const r = await run({ customerDelete: 500 });
  assertEquals([r.status, r.jobLeft, r.written.billing_stop_jobs[0].play, r.alerts], [200, true, true, []]);
  assertEquals((await run({ customerDelete: 500, jobs: 500 })).alerts, ["not_queued"]);
});

Deno.test("an operator deletes for somebody else with the service key alone, by the same steps", async () => {
  const op = (body: Record<string, unknown>, bearer = "service-key") => run({ play: true }, { bearer, body });
  const r = await op({ on_behalf_of: UID });
  assertEquals([r.status, r.deleted, r.cancels.length, r.calls.includes("GET db.test/auth/v1/user")], [200, true, 1, false]);
  assertEquals((await op({})).error, "on_behalf_of_missing");
  assertEquals((await op({ on_behalf_of: UID, confirmation_token: "x" })).error, "confirmation_token_mismatch");
  // An id nobody has reaches no store; one that cannot be looked up does not either.
  for (const [account, status] of [[404, 404], [500, 500]]) {
    const gone = await run({ play: true, account }, { bearer: "service-key", body: { on_behalf_of: UID } });
    assertEquals([gone.status, gone.deleted, gone.calls.some((c) => c.includes("revenuecat"))], [status, false, false]);
  }
  // A user who names somebody else deletes nobody but themselves.
  const other = "22222222-2222-4222-8222-222222222222";
  const u = await op({ on_behalf_of: other }, "user-token");
  assertEquals([u.deleted, u.calls.some((c) => c.includes(other))], [true, false]);
});
