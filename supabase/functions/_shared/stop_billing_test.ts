// The renewal of everything a user pays for, stopped (docs/plans/delete-cancels-subscription.md).
// Run: deno test --allow-read --allow-env supabase/functions/_shared/stop_billing_test.ts
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  BILLING_BUDGET_MS, alertBilling, type BillingDb, type BillingDeps, deletePlayCustomer, playThatCanBill, PLAY_TAIL_MS, readBillingFacts, stopBilling, stopPlay,
  stopRazorpay,
} from "./stop_billing.ts";

const UID = "11111111-1111-4111-8111-111111111111";
const NOW = Date.parse("2027-01-02T10:00:00Z");
const DAY = 24 * 3600 * 1000;
const iso = (d: number) => new Date(NOW + d * DAY).toISOString();

type Entry = Record<string, unknown>;
const entry = (o: Entry = {}): Entry => ({
  store: "play_store", store_transaction_id: "GPA.1-2-3-4..5", purchase_date: iso(-10), expires_date: iso(20),
  unsubscribe_detected_at: null, billing_issues_detected_at: null, auto_resume_date: null, refunded_at: null, is_sandbox: true, ...o,
});

/** RevenueCat and Razorpay. [cancel]: the answers to cancels in turn, the last one for ever. [reads]: the same for reads. */
function stores(o: { subs?: Record<string, Entry>; cancel?: (number | "drop")[]; takes?: boolean; reads?: number[]; razorpay?: [number, string?][] }) {
  const calls: string[] = [];
  const subs = structuredClone(o.subs ?? {});
  const turn = <T>(list: T[], i: number) => list[Math.min(i, list.length - 1)];
  let c = 0, r = 0, z = 0;
  const waits: number[] = [];
  const fetchFn = ((url: string, init: RequestInit) => {
    const path = new URL(url).pathname;
    calls.push(`${init.method} ${path.replace(`/v1/subscribers/${UID}`, "~")}`);
    if (url.includes("razorpay")) {
      const [status, body] = turn(o.razorpay ?? [[200]], z++);
      return Promise.resolve(new Response(body ?? "{}", { status }));
    }
    if (init.method === "GET") {
      const status = turn(o.reads ?? [200], r++);
      return Promise.resolve(new Response(JSON.stringify({ subscriber: { subscriptions: subs } }), { status }));
    }
    if (init.method === "DELETE") return Promise.resolve(new Response("{}", { status: 200 }));
    const answer = turn(o.cancel ?? [200], c++);
    if (answer === 200 ? o.takes !== false : o.takes === true) {
      for (const e of Object.values(subs)) if (path.includes(String(e.store_transaction_id).replace(/\.\.\d+$/, ""))) e.unsubscribe_detected_at = iso(0);
    }
    return answer === "drop" ? Promise.reject(new TypeError("dropped")) : Promise.resolve(new Response("{}", { status: answer }));
  }) as unknown as typeof fetch;
  const deps: BillingDeps = {
    revenueCatSecret: "sk", razorpayAuth: "id:secret", fetchFn, nowMs: () => NOW,
    sleepFn: (ms) => { waits.push(ms); return Promise.resolve(); },
  };
  return { deps, calls, waits, posts: () => calls.filter((x) => x.startsWith("POST")) };
}

Deno.test("what can still bill", () => {
  const bills = (o: Entry) => playThatCanBill({ subscriber: { subscriptions: { avya_pro: entry(o) } } }, NOW).length === 1;
  assertEquals(bills({}), true, "it renews");
  assertEquals(bills({ unsubscribe_detected_at: iso(-1) }), false, "the user has cancelled");
  assertEquals(bills({ store: "app_store" }), false, "not Google's");
  assertEquals(bills({ expires_date: iso(-1) }), true, "the renewal may be late");
  assertEquals(bills({ expires_date: iso(-4) }), false, "it did not renew");
  assertEquals(bills({ expires_date: iso(-40), auto_resume_date: iso(10) }), true, "paused");
  assertEquals(bills({ expires_date: iso(-40), billing_issues_detected_at: iso(-41) }), true, "held after a failed payment");
  assertEquals(bills({ expires_date: new Date(NOW - PLAY_TAIL_MS - 1).toISOString(), auto_resume_date: iso(1) }), false);
  assertEquals(bills({ expires_date: undefined }), true, "no date: nobody can say that it is over");
  assertEquals(playThatCanBill({ subscriber: { subscriptions: { any_other: entry() } } }, NOW).length, 1, "a product we do not know bills too");
  for (const odd of [null, {}, { subscriber: null }, { subscriber: { subscriptions: { a: null } } }]) assertEquals(playThatCanBill(odd, NOW), []);
});

Deno.test("Google Play: cancelled by its transaction id, and looked at again", async () => {
  const s = stores({ subs: { avya_pro: entry() } });
  assertEquals(await stopPlay(UID, true, s.deps), { state: "stopped", status: "cancelled:1" });
  assertEquals(s.calls, ["GET ~", "POST ~/subscriptions/GPA.1-2-3-4..5/cancel", "GET ~"]);
});

Deno.test("nothing that renews: nothing is cancelled", async () => {
  for (const subs of [{}, { avya_pro: entry({ unsubscribe_detected_at: iso(-1) }) }] as Record<string, Entry>[]) {
    const s = stores({ subs });
    assertEquals((await stopPlay(UID, false, s.deps)).state, "none");
    assertEquals(s.posts(), []);
  }
});

Deno.test("a purchase our tables do not know of is cancelled all the same", async () => {
  const s = stores({ subs: { avya_pro: entry() } });
  assertEquals((await stopPlay(UID, false, s.deps)).state, "stopped");
});

Deno.test("no answer, 429 and 5xx are tried three times; a refusal once, and once more by the id without its renewal number", async () => {
  for (const [answers, posts, state] of [
    [[503, 200], 2, "stopped"], [["drop", 429, 200], 3, "stopped"], [[500], 3, "failed"], [[403], 1, "failed"], [[404], 2, "failed"], [[404, 200], 2, "stopped"], [[410], 1, "failed"],
  ] as [(number | "drop")[], number, string][]) {
    const s = stores({ subs: { avya_pro: entry() }, cancel: answers });
    assertEquals((await stopPlay(UID, true, s.deps)).state, state, `${answers}`);
    assertEquals(s.posts().length, posts, `${answers}`);
  }
});

Deno.test("the cancel went through although its answer was lost: the second look says so", async () => {
  const s = stores({ subs: { avya_pro: entry() }, cancel: ["drop"], takes: true });
  assertEquals((await stopPlay(UID, true, s.deps)).state, "stopped");
});

Deno.test("taken, and not to be seen yet: unconfirmed; the same when there is no second look", async () => {
  assertEquals((await stopPlay(UID, true, stores({ subs: { avya_pro: entry() }, takes: false }).deps)).state, "unconfirmed");
  assertEquals((await stopPlay(UID, true, stores({ subs: { avya_pro: entry() }, reads: [200, 500] }).deps)).state, "unconfirmed");
  assertEquals((await stopPlay(UID, true, stores({ subs: { avya_pro: entry() }, reads: [200, 500], cancel: [403] }).deps)).state, "failed");
});

Deno.test("two subscriptions, one refused: failed, and it names the one", async () => {
  const s = stores({ subs: { a: entry({ store_transaction_id: "GPA.a" }), b: entry({ store_transaction_id: "GPA.b" }) }, cancel: [200, 403] });
  assertEquals(await stopPlay(UID, true, s.deps), { state: "failed", status: "cancel_failed:GPA.b:403" });
  assertEquals(s.posts().length, 2);
});

Deno.test("no transaction id: nobody can cancel it", async () => {
  assertEquals((await stopPlay(UID, true, stores({ subs: { avya_pro: entry({ store_transaction_id: null }) } }).deps)).status, "cancel_failed:no_txn");
});

Deno.test("over for good: 410 on one that has run out; any other refusal is one, on a refunded one too", async () => {
  const held = entry({ expires_date: iso(-20), billing_issues_detected_at: iso(-20) });
  const refunded = entry({ refunded_at: iso(-1) });
  for (const [e, code, state] of [[held, 410, "stopped"], [held, 404, "failed"], [refunded, 404, "failed"], [refunded, 410, "failed"]] as [Entry, number, string][]) {
    assertEquals((await stopPlay(UID, true, stores({ subs: { avya_pro: e }, cancel: [code] }).deps)).state, state, `${code}`);
  }
});

Deno.test("RevenueCat is down: only somebody who may have bought there is held up", async () => {
  for (const [trace, state] of [[true, "failed"], [null, "failed"], [false, "unread"]] as const) {
    assertEquals(await stopPlay(UID, trace, stores({ reads: [500] }).deps), { state, status: "read_failed:http_500" });
  }
});

Deno.test("Play is not set up: no call; a trace of a purchase is a failure", async () => {
  for (const [trace, state] of [[false, "none"], [true, "failed"], [null, "failed"]] as const) {
    const s = stores({});
    assertEquals((await stopPlay(UID, trace, { ...s.deps, revenueCatSecret: "" })).state, state);
    assertEquals(s.calls, []);
  }
});

Deno.test("Razorpay: none, cancelled, over already, refused", async () => {
  const run = (ids: string[], razorpay: [number, string?][]) => stopRazorpay(ids, stores({ razorpay }).deps);
  assertEquals(await run([], []), { state: "none", status: "no_active_sub", left: [] });
  assertEquals(await run(["sub_1"], [[200]]), { state: "stopped", status: "cancelled", left: [] });
  assertEquals((await run(["sub_1"], [[400, '{"error":{"description":"Subscription is not cancellable in cancelled status."}}']])).state, "stopped");
  assertEquals((await run(["sub_1"], [[400, '{"error":{"description":"Another operation is in progress"}}']])).state, "failed");
  assertEquals(await run(["sub_1", "sub_2"], [[200], [401]]), { state: "failed", status: "cancel_failed:sub_2:401", left: ["sub_2"] });
});

Deno.test("both stores: each is stopped whatever became of the other", async () => {
  const facts = () => Promise.resolve({ razorpayIds: ["sub_1"], playTrace: true, playTxn: null });
  const both = await stopBilling(UID, facts, stores({ subs: { avya_pro: entry() } }).deps);
  assertEquals([both.razorpay.state, both.play.state], ["stopped", "stopped"]);
  const s = stores({ subs: { avya_pro: entry() }, razorpay: [[500]] });
  const one = await stopBilling(UID, facts, s.deps);
  assertEquals([one.razorpay.state, one.play.state], ["failed", "stopped"]);
});

Deno.test("a store that hangs does not use up the time of the other", async () => {
  let now = NOW;
  const s = stores({ subs: { avya_pro: entry() } });
  const fetchFn = ((url: string, init: RequestInit) => {
    if (!url.includes("razorpay")) return s.deps.fetchFn!(url, init);
    now += BILLING_BUDGET_MS; // the first id alone takes all of it
    return Promise.reject(new TypeError("dropped"));
  }) as unknown as typeof fetch;
  const facts = () => Promise.resolve({ razorpayIds: ["sub_1", "sub_2"], playTrace: true, playTxn: null });
  // Play is asked in the same breath; one after the other it would find no time left.
  const slow = ((url: string, init: RequestInit) => url.includes("razorpay") ? new Promise((ok) => setTimeout(ok, 5)).then(() => fetchFn(url, init)) : fetchFn(url, init)) as unknown as typeof fetch;
  const r = await stopBilling(UID, facts, { ...s.deps, fetchFn: slow, nowMs: () => now });
  assertEquals([r.razorpay.state, r.play.state], ["failed", "stopped"]);
});

Deno.test("our tables cannot be read: asked twice, then a failure", async () => {
  let n = 0;
  const flaky = () => ++n === 1 ? Promise.reject(new Error("x")) : Promise.resolve({ razorpayIds: [], playTrace: false, playTxn: null });
  assertEquals((await stopBilling(UID, flaky, stores({}).deps)).razorpay.state, "none");
  const dead = await stopBilling(UID, () => Promise.resolve(null), stores({}).deps);
  assertEquals([dead.razorpay.state, dead.razorpay.status, dead.play.state], ["failed", "lookup_failed", "none"]);
});

Deno.test("RevenueCat knows no Play purchase, our row says it renews: cancelled by our row; what it answers stands", async () => {
  const other = { web: entry({ store: "rc_billing" }) };
  for (const [subs, cancel, state] of [[{}, 200, "stopped"], [other, 200, "stopped"], [{}, 404, "failed"], [{}, 500, "failed"]] as [Record<string, Entry>, number, string][]) {
    const s = stores({ subs, cancel: [cancel] });
    assertEquals((await stopPlay(UID, true, s.deps, "GPA.9")).state, state, `${cancel}`);
    assertEquals(s.posts()[0], "POST ~/subscriptions/GPA.9/cancel");
  }
  assertEquals((await stopPlay(UID, true, stores({}).deps, "GPA.9")).status, "cancelled:1;by_our_row");
  // RevenueCat knows it, and that it was cancelled: our row is only late.
  const late = stores({ subs: { avya_pro: entry({ unsubscribe_detected_at: iso(-1) }) } });
  assertEquals([(await stopPlay(UID, true, late.deps, "GPA.1-2-3-4..5")).state, late.posts()], ["none", []]);
});

Deno.test("both answers stand when both forms of the id are refused", async () => {
  assertEquals((await stopPlay(UID, true, stores({ subs: { avya_pro: entry() }, cancel: [400, 404] }).deps)).status, "cancel_failed:GPA.1-2-3-4..5:400/404");
});

Deno.test("the id of a renewal: as it stands first, then without its number; an id without one is sent once", async () => {
  const s = stores({ subs: { avya_pro: entry() }, cancel: [404, 200], takes: false });
  assertEquals((await stopPlay(UID, true, s.deps)).status, "cancel_sent:1;id_without_renewal");
  assertEquals(s.posts(), ["POST ~/subscriptions/GPA.1-2-3-4..5/cancel", "POST ~/subscriptions/GPA.1-2-3-4/cancel"]);
  const plain = stores({ subs: { avya_pro: entry({ store_transaction_id: "GPA.1" }) }, cancel: [404] });
  await stopPlay(UID, true, plain.deps);
  assertEquals(plain.posts().length, 1);
});

Deno.test("no cancel begins after the time is up; what is left counts as not stopped", async () => {
  const s = stores({ subs: { avya_pro: entry() } });
  let t = NOW;
  const facts = () => { t += BILLING_BUDGET_MS; return Promise.resolve({ razorpayIds: ["sub_1"], playTrace: true, playTxn: null }); };
  const r = await stopBilling(UID, facts, { ...s.deps, nowMs: () => t });
  assertEquals([r.razorpay.status, r.play.status, s.posts()], ["cancel_failed:sub_1:no_time", "cancel_failed:GPA.1-2-3-4..5:no_time", []]);
});

Deno.test("the customer: a 404 is gone too", async () => {
  const at = (status: number): BillingDeps => ({
    ...stores({}).deps, fetchFn: (() => Promise.resolve(new Response(null, { status }))) as unknown as typeof fetch,
  });
  assertEquals([await deletePlayCustomer(UID, at(200)), await deletePlayCustomer(UID, at(404)), await deletePlayCustomer(UID, at(500))], [true, true, false]);
});

/** Any chain of calls ends in [answers] of its table. */
function tables(answers: Record<string, unknown>, written: [string, unknown][] = []): BillingDb {
  return {
    from: (t) => {
      let insert = false;
      const q: unknown = new Proxy({}, {
        get: (_, k) => k === "then"
          ? (ok: (v: unknown) => void) => ok(insert ? { error: null } : answers[t])
          : (...a: unknown[]) => { if (k === "insert") { insert = true; written.push([t, a[0]]); } return q; },
      });
      return q;
    },
  };
}

Deno.test("what our tables know: rows with an id, a Play row that can bill, an event without a row", async () => {
  const read = (rows: unknown[], events: unknown[] = []) =>
    readBillingFacts(tables({ subscriptions: { data: rows, error: null }, subscription_events: { data: events, error: null } }), UID, NOW);
  const row = (o: Entry) => ({ store: null, auto_renew: null, store_original_transaction_id: null, end_date: iso(5), razorpay_subscription_id: null, ...o });
  assertEquals(await read([]), { razorpayIds: [], playTrace: false, playTxn: null });
  assertEquals(await read([row({ razorpay_subscription_id: "sub_1" })]), { razorpayIds: ["sub_1"], playTrace: false, playTxn: null });
  const mine = (o: Entry) => row({ store: "play", auto_renew: true, store_original_transaction_id: "GPA.9", ...o });
  assertEquals((await read([mine({})]))?.playTxn, "GPA.9");
  assertEquals((await read([mine({ auto_renew: false })]))?.playTxn, null, "it does not renew");
  assertEquals((await read([mine({ end_date: iso(-4) })]))?.playTxn, null, "it did not renew");
  assertEquals((await read([row({ store: "play" })]))?.playTrace, true);
  assertEquals((await read([row({ store: "play", end_date: iso(-101) })], [{ id: 1 }]))?.playTrace, false, "long over");
  assertEquals((await read([], [{ id: 1 }]))?.playTrace, true, "the mirror has not written it yet");
  assertEquals(await readBillingFacts(tables({ subscriptions: { data: null, error: {} }, subscription_events: { data: [], error: null } }), UID), null);
});

Deno.test("the alert: once for a user and a case; it names the user only in its context", async () => {
  const written: [string, Record<string, unknown>][] = [];
  await alertBilling(tables({ alerts: { data: [], error: null } }, written), "kept", UID, { google_play: "x" });
  assertEquals(written[0][1].severity, "critical");
  assertEquals(written[0][1].context_json, { google_play: "x", user_id: UID, how: "kept" });
  assertEquals(`${written[0][1].summary}${written[0][1].suggested_action}`.includes(UID), false);
  await alertBilling(tables({ alerts: { data: [{ id: 1 }], error: null } }, written), "kept", UID, {});
  assertEquals(written.length, 1);
  await alertBilling({ from: () => { throw new Error("x"); } }, "kept", UID, {});
});
