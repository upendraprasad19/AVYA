// The hourly retry for deleted accounts (docs/plans/delete-cancels-subscription.md).
// Run: deno test --allow-read --allow-env supabase/functions/revenuecat-reconcile/billing_stop_jobs_test.ts
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import type { BillingDb } from "../_shared/stop_billing.ts";
import { JOB_MIN_AGE_MS, JOBS_BUDGET_MS, needsSomebody, runBillingStopJobs } from "./billing_stop_jobs.ts";

const NOW = Date.parse("2027-01-02T10:00:00Z");
const MARK = "2027-01-02T08:00:00.123+00:00";
const DAY = 24 * 3600 * 1000;
type Job = { user_id: string; razorpay_subscription_ids: string[]; play: boolean; play_txn: string | null; attempts: number; created_at: string };
const job = (o: Partial<Job> = {}): Job => ({ user_id: "u1", razorpay_subscription_ids: [], play: true, play_txn: null, attempts: 0, created_at: MARK, ...o });

async function run(jobs: Job[], o: { renews?: boolean; cancel?: number; customer?: number; account?: boolean; usersFail?: boolean; readFails?: boolean; step?: number; razorpay?: number[]; secret?: string; takes?: boolean } = {}) {
  const calls: string[] = [], log: string[] = [], filters: string[] = [];
  let cancelled = false, t = NOW, z = 0;
  const db: BillingDb = {
    from: (table) => {
      let op = "select", patch: Record<string, unknown> = {}, uid = "", mark = "";
      const q: unknown = new Proxy({}, {
        get: (_, k) => k === "then"
          ? (ok: (v: unknown) => void) => {
            if (table === "users") return ok(o.usersFail ? { data: null, error: { code: "x" } } : { data: o.account ? { id: uid } : null, error: null });
            if (table === "alerts") return ok(op === "select" ? { data: [], error: null } : (log.push(`alert ${(patch.context_json as { how: string }).how}`), { error: null }));
            if (op === "select") return ok(o.readFails ? { data: null, error: { code: "x" } } : { data: jobs, error: null });
            assertEquals(mark, MARK, "a row that was written again meanwhile is not touched");
            log.push(op === "delete" ? `done ${uid}` : `again ${uid} ${patch.attempts} ${patch.razorpay_subscription_ids}`);
            return ok({ error: null });
          }
          : (...a: unknown[]) => {
            if (k === "update" || k === "insert") { op = k; patch = a[0] as Record<string, unknown>; }
            if (k === "delete") op = "delete";
            if (k === "eq" && (a[0] === "user_id" || a[0] === "id")) uid = String(a[1]);
            if (k === "eq" && a[0] === "created_at") mark = String(a[1]);
            if (k === "lt") filters.push(`${a[0]} ${a[1]}`);
            return q;
          },
      });
      return q;
    },
  };
  const fetchFn = ((url: string, init: RequestInit) => {
    calls.push(`${init.method} ${new URL(url).host}`);
    if (url.includes("razorpay")) return Promise.resolve(new Response("{}", { status: (o.razorpay ?? [o.cancel ?? 200])[z++] ?? o.cancel ?? 200 }));
    if (init.method === "DELETE") return Promise.resolve(new Response(null, { status: o.customer ?? 200 }));
    if (init.method === "POST") { if ((o.cancel ?? 200) === 200 && o.takes !== false) cancelled = true; return Promise.resolve(new Response("{}", { status: o.cancel ?? 200 })); }
    const e = { store: "play_store", store_transaction_id: "GPA.1", expires_date: new Date(NOW + DAY).toISOString(), unsubscribe_detected_at: cancelled ? "x" : null };
    return Promise.resolve(new Response(JSON.stringify({ subscriber: { subscriptions: o.renews === false ? {} : { avya_pro: e } } }), { status: 200 }));
  }) as unknown as typeof fetch;
  const error = console.error;
  console.error = () => {};
  try {
    const s = await runBillingStopJobs(db, { revenueCatSecret: o.secret ?? "sk", razorpayAuth: "a:b", fetchFn, sleepFn: () => Promise.resolve() }, () => (t += o.step ?? 0));
    return { ...s, calls, log, filters };
  } finally {
    console.error = error;
  }
}

Deno.test("stopped: the customer is deleted, then the job", async () => {
  const r = await run([job()]);
  assertEquals([r.billing_stopped, r.log, r.calls.at(-1)], [1, ["done u1"], "DELETE api.revenuecat.com"]);
  assertEquals((await run([job()], { renews: false })).log, ["done u1"]);
});

Deno.test("still not: counted, the customer stays, and only what is left is kept", async () => {
  const r = await run([job({ razorpay_subscription_ids: ["sub_1"], attempts: 3 })], { cancel: 500 });
  assertEquals([r.billing_waiting, r.log, r.calls.some((c) => c.startsWith("DELETE"))], [1, ["again u1 4 sub_1"], false]);
});

Deno.test("taken each time and never shown: never dropped in silence; somebody is asked to look, and the customer stays", async () => {
  const r = await run([job({ attempts: 23 })], { takes: false });
  assertEquals([r.log, r.calls.some((c) => c.startsWith("DELETE"))], [["alert still_running", "again u1 24 "], false]);
});

Deno.test("a plan RevenueCat does not know: the job goes on by the id of our old row", async () => {
  assertEquals((await run([job({ play_txn: "GPA.9" })], { renews: false, cancel: 404 })).log, ["again u1 1 "]);
  const r = await run([job({ play_txn: "GPA.9" })], { renews: false });
  assertEquals([r.log, r.calls.filter((c) => c.startsWith("POST")).length], [["done u1"], 1]);
});

Deno.test("Google Play stopped, one of two Razorpay plans not: the job stays with that one, the customer too", async () => {
  const r = await run([job({ razorpay_subscription_ids: ["sub_1", "sub_2"] })], { razorpay: [200, 401] });
  assertEquals([r.log, r.calls.some((c) => c.startsWith("DELETE"))], [["again u1 1 sub_2"], false]);
});

Deno.test("our key of RevenueCat is gone: the job waits, it does not take that for nothing to stop", async () => {
  assertEquals((await run([job()], { secret: "" })).log, ["again u1 1 "]);
});

Deno.test("the time is up in the middle of a job: no cancel begins, it waits", async () => {
  // Each look at the clock takes seven seconds: the job begins in time, its cancel would not.
  const r = await run([job()], { step: 7_000 });
  assertEquals([r.billing_waiting, r.calls.some((c) => c.startsWith("POST"))], [1, false]);
});

Deno.test("Razorpay alone: RevenueCat is not asked", async () => {
  const r = await run([job({ play: false, razorpay_subscription_ids: ["sub_1"] })]);
  assertEquals([r.log, r.calls], [["done u1"], ["POST api.razorpay.com"]]);
});

Deno.test("an account that is there after all: nobody touches its plan, the job goes", async () => {
  const r = await run([job({ razorpay_subscription_ids: ["sub_1"] })], { account: true });
  assertEquals([r.log, r.calls], [["done u1"], []]);
});

Deno.test("a fault counts as a try, so that somebody is told of it", async () => {
  const x = await run([job()], { usersFail: true });
  assertEquals([x.billing_errors, x.log, x.calls], [1, ["again u1 1 "], []]);
  assertEquals((await run([job({ attempts: 23 })], { usersFail: true })).log, ["alert still_running", "again u1 24 "]);
});

Deno.test("the customer cannot be deleted: the job stays", async () => {
  assertEquals((await run([job()], { customer: 500 })).log, ["again u1 1 "]);
});

Deno.test("somebody is told after a day, then every week", async () => {
  assertEquals([1, 23, 24, 25, 191, 192, 193, 360].filter(needsSomebody), [24, 192, 360]);
  assertEquals((await run([job({ attempts: 23 })], { cancel: 500 })).log, ["alert still_running", "again u1 24 "]);
});

Deno.test("a young job is left alone; no new one starts after the budget; a failed read is an error of the run", async () => {
  const r = await run([job(), job({ user_id: "u2" })], { step: JOBS_BUDGET_MS / 2 });
  assertEquals(r.filters, [`created_at ${new Date(NOW + JOBS_BUDGET_MS / 2 - JOB_MIN_AGE_MS).toISOString()}`]);
  assertEquals(r.log.some((l) => l.includes("u2")), false);
  assertEquals((await run([], { readFails: true })).billing_errors, 1);
});
