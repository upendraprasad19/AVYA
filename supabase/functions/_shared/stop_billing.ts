/**
 * stop_billing.ts - stops the renewal of everything a user pays for, before (delete-account) or after
 * (revenuecat-reconcile, `billing_stop_jobs`) their account is deleted. Plan: docs/plans/delete-cancels-subscription.md.
 *
 * It ends RENEWALS only: nothing here refunds or revokes.
 *
 * Google Play: RevenueCat is asked what runs, not our own table: a purchase whose webhook has not arrived stands there
 * and not here. Every Play entry that can still bill is cancelled, then RevenueCat is asked again. An answer that got lost
 * and a cancel that was done twice both read right in that second look.
 *
 * Razorpay: the web sells single payments, which never renew. The step acts on `razorpay_subscription_id`, which nothing
 * writes until renewing web plans exist (OI-213).
 *
 * Log safety: no body, key or user id is logged here; a status string holds store ids and codes only.
 */

import {
  fetchRevenueCatCustomer,
  REVENUECAT_API_BASE,
  RevenueCatReadError,
} from "./revenuecat_mirror.ts";
import { withDeadline } from "./with_deadline.ts";

/** For one request. The app and the gateway wait 150 seconds for a deletion, files and account included. */
export const BILLING_TIMEOUT_MS = 6_000;
/** Waits between the three tries of one cancel. */
export const RETRY_WAITS_MS = [500, 1_500];
/** No new request to a store begins after this long; what is left counts as not stopped. */
export const BILLING_BUDGET_MS = 60_000;
/** For one round trip to our own database. */
const DB_TRIP_MS = 3_000;
/**
 * How long after its expiry a Play subscription can still come back and bill: a pause lasts up to three months, a failed
 * payment is held for up to 60 days. Older than this is over.
 */
export const PLAY_TAIL_MS = 100 * 24 * 3600 * 1000;
/** An entry that is neither paused nor held and expired longer ago than this did not renew: it is over. */
export const PLAY_LATE_RENEWAL_MS = 3 * 24 * 3600 * 1000;

/**
 * `none`: nothing renews. `stopped`: it did, and no longer does. `unconfirmed`: the store took the cancel, and does not
 * show it yet. `unread`: RevenueCat gave no answer, and nothing of ours says that this user ever bought there.
 * `failed`: something renews, or may, and was not stopped.
 */
export type StopState = "none" | "stopped" | "unconfirmed" | "unread" | "failed";
export type StopResult = { state: StopState; status: string };

export type BillingFacts = {
  razorpayIds: string[];
  /** Whether our own tables know of a Play purchase of this user that could still bill. */
  playTrace: boolean;
  /** The transaction id of our own Play row, when it says that the plan renews. */
  playTxn: string | null;
};

export type BillingDeps = {
  /** REVENUECAT_SECRET_KEY; empty when Play is not set up. */
  revenueCatSecret: string;
  /** `key_id:key_secret`. */
  razorpayAuth: string;
  fetchFn?: typeof fetch;
  nowMs?: () => number;
  sleepFn?: (ms: number) => Promise<void>;
  timeoutMs?: number;
  /** The instant after which no new cancel begins (by [nowMs]). */
  untilMs?: number;
};

const sleep = (ms: number) => new Promise<void>((r) => setTimeout(r, ms));
const good = (code: string) => code === "200" || code === "201" || code === "204";

/** One request: the HTTP status as text (or `timeout` / `network`), and the body of a refusal. */
async function once(
  deps: BillingDeps,
  method: string,
  url: string,
  authorization: string,
): Promise<{ code: string; body: string }> {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), deps.timeoutMs ?? BILLING_TIMEOUT_MS);
  try {
    const res = await (deps.fetchFn ?? fetch)(url, {
      method,
      headers: { Authorization: authorization, Accept: "application/json", "Content-Type": "application/json" },
      signal: ctrl.signal,
    });
    const body = res.status === 400 ? await res.text() : "";
    if (!res.bodyUsed) await res.body?.cancel();
    return { code: String(res.status), body };
  } catch (e) {
    return { code: (e as { name?: string })?.name === "AbortError" ? "timeout" : "network", body: "" };
  } finally {
    clearTimeout(timer);
  }
}

/** Up to three tries; again only after what can get better by itself (no answer, 429, 5xx). */
async function tried(deps: BillingDeps, method: string, url: string, authorization: string) {
  const late = () => (deps.nowMs ?? Date.now)() >= (deps.untilMs ?? Infinity);
  if (late()) return { code: "no_time", body: "" };
  let last = await once(deps, method, url, authorization);
  for (const wait of RETRY_WAITS_MS) {
    if (!/^(timeout|network|429|5\d\d)$/.test(last.code) || late()) break;
    await (deps.sleepFn ?? sleep)(wait);
    last = await once(deps, method, url, authorization);
  }
  return last;
}

/** `over`: it has run out, and may still come back. */
export type PlayEntry = { product: string; txn: string | null; over: boolean };

const ms = (v: unknown) => (typeof v === "string" ? Date.parse(v) : NaN);

/** PURE. Whether a RevenueCat customer holds any Play subscription, running or not. */
function knowsPlay(customer: unknown): boolean {
  const subs = (customer as { subscriber?: { subscriptions?: unknown } } | null)?.subscriber?.subscriptions;
  return Object.values((subs ?? {}) as Record<string, { store?: unknown } | null>).some((e) => e?.store === "play_store");
}

/** PURE. The Play subscriptions of a RevenueCat customer that can still bill. */
export function playThatCanBill(customer: unknown, nowMs: number): PlayEntry[] {
  const subs = (customer as { subscriber?: { subscriptions?: unknown } } | null)?.subscriber?.subscriptions;
  const out: PlayEntry[] = [];
  for (const [product, raw] of Object.entries((subs ?? {}) as Record<string, unknown>)) {
    const e = raw as Record<string, unknown> | null;
    if (!e || e.store !== "play_store" || e.unsubscribe_detected_at != null) continue;
    const ends = ms(e.expires_date);
    const comesBack = e.billing_issues_detected_at != null || e.auto_resume_date != null;
    if (ends < nowMs - (comesBack ? PLAY_TAIL_MS : PLAY_LATE_RENEWAL_MS)) continue;
    const txn = e.store_transaction_id;
    out.push({
      product,
      txn: typeof txn === "string" || typeof txn === "number" ? String(txn) : null,
      over: ends <= nowMs,
    });
  }
  return out;
}

/** The name of an entry that stands in our own table alone. */
const OURS = "our_row";

/**
 * [trace]: what our tables know (null: they could not be read). It decides only when RevenueCat gives no answer. [ownTxn]:
 * the plan that renews by our own row; it is cancelled when RevenueCat answers and knows no Play purchase at all.
 */
export async function stopPlay(
  uid: string,
  trace: boolean | null,
  deps: BillingDeps,
  ownTxn: string | null = null,
): Promise<StopResult> {
  const now = deps.nowMs ?? Date.now;
  const none: StopResult = { state: "none", status: "no_play_sub" };
  if (!deps.revenueCatSecret) return trace === false ? none : { state: "failed", status: "no_secret" };

  const read = () =>
    fetchRevenueCatCustomer(uid, deps.revenueCatSecret, deps.fetchFn ?? fetch, deps.timeoutMs ?? BILLING_TIMEOUT_MS, deps.sleepFn);
  let found: PlayEntry[];
  try {
    const customer = await read();
    found = playThatCanBill(customer, now());
    if (ownTxn && !knowsPlay(customer)) found = [{ product: OURS, txn: ownTxn, over: false }];
  } catch (e) {
    const status = `read_failed:${e instanceof RevenueCatReadError ? e.code : "body"}`;
    return { state: trace === false ? "unread" : "failed", status };
  }
  if (found.length === 0) return none;

  const base = `${REVENUECAT_API_BASE}/subscribers/${encodeURIComponent(uid)}/subscriptions`;
  const refused = new Map<string, string>();
  const ended = new Set<string>();
  let form = "";
  for (const { product, txn, over } of found) {
    if (!txn) {
      refused.set(product, "no_txn");
      continue;
    }
    const cancel = async (id: string) =>
      (await tried(deps, "POST", `${base}/${encodeURIComponent(id)}/cancel`, `Bearer ${deps.revenueCatSecret}`)).code;
    let code = await cancel(txn);
    // A renewal adds "..N" to Google's order id, and RevenueCat does not say which form it takes.
    const first = txn.replace(/\.\.\d+$/, "");
    if (/^(400|404|422)$/.test(code) && first !== txn) {
      const again = await cancel(first);
      if (good(again)) form += ";id_without_renewal";
      code = good(again) || again === "410" ? again : `${code}/${again}`;
    }
    // Google answers 410 for a subscription that is over for good. Only where the entry says so as well: on a running one
    // the same answer is a fault.
    if (good(code) && product === OURS) form += ";by_our_row"; // nothing can confirm it: the log and the alert say so
    if (over && code === "410") ended.add(product);
    else if (!good(code)) refused.set(product, `${txn}:${code}`);
  }

  let left: PlayEntry[] | null = null;
  try {
    left = playThatCanBill(await read(), now()).filter((e) => !ended.has(e.product));
  } catch (_) {
    // No second look: what the cancels answered stands.
  }
  const runs = left === null ? [...refused.values()] : left.flatMap((e) => {
    const why = refused.get(e.product);
    return why === undefined ? [] : [why];
  }).concat(refused.get(OURS) ?? []); // the second look cannot speak for a plan RevenueCat does not know
  if (runs.length > 0) return { state: "failed", status: `cancel_failed:${runs.join(",")}`.slice(0, 400) };
  if (left === null || left.length > 0) return { state: "unconfirmed", status: `cancel_sent:${found.length}${form}` };
  return { state: "stopped", status: `cancelled:${found.length}${form}` };
}

/**
 * Razorpay's words for a subscription that no longer runs (400). Any other 400 is a fault, an id it does not know as well:
 * with the keys of the other mode every id is unknown, and a plan that bills would pass for a finished one.
 */
const RAZORPAY_OVER = /not cancellable in (cancelled|expired|completed) status/i;

export async function stopRazorpay(ids: string[], deps: BillingDeps): Promise<StopResult & { left: string[] }> {
  const left: string[] = [];
  const why: string[] = [];
  for (const id of ids) {
    const { code, body } = await tried(
      deps,
      "POST",
      `https://api.razorpay.com/v1/subscriptions/${encodeURIComponent(id)}/cancel`,
      `Basic ${btoa(deps.razorpayAuth)}`,
    );
    if (good(code) || (code === "400" && RAZORPAY_OVER.test(body))) continue;
    left.push(id);
    why.push(`${id}:${code}`);
  }
  if (left.length > 0) return { state: "failed", status: `cancel_failed:${why.join(",")}`.slice(0, 400), left };
  return ids.length > 0 ? { state: "stopped", status: "cancelled", left } : { state: "none", status: "no_active_sub", left };
}

export type Billing = { razorpay: StopResult & { left: string[] }; play: StopResult; playTxn: string | null };

/** Both stores, each whatever became of the other. [readFacts] null: our tables could not be read. Never throws. */
export async function stopBilling(
  uid: string,
  readFacts: () => Promise<BillingFacts | null>,
  given: BillingDeps,
): Promise<Billing> {
  const deps = { ...given, untilMs: given.untilMs ?? (given.nowMs ?? Date.now)() + BILLING_BUDGET_MS };
  const facts = await readFacts().catch(() => null) ?? await readFacts().catch(() => null);
  // Side by side: a store that hangs does not use up the time of the other.
  const [razorpay, play] = await Promise.all([
    facts ? stopRazorpay(facts.razorpayIds, deps) : { state: "failed" as const, status: "lookup_failed", left: [] as string[] },
    stopPlay(uid, facts ? facts.playTrace : null, deps, facts?.playTxn),
  ]);
  return { razorpay, play, playTxn: facts?.playTxn ?? null };
}

/** Deletes the RevenueCat customer. True: gone, or never there. Only after the account is gone and nothing renews. */
export async function deletePlayCustomer(uid: string, deps: BillingDeps): Promise<boolean> {
  if (!deps.revenueCatSecret) return true;
  const { code } = await tried(
    deps,
    "DELETE",
    `${REVENUECAT_API_BASE}/subscribers/${encodeURIComponent(uid)}`,
    `Bearer ${deps.revenueCatSecret}`,
  );
  return good(code) || code === "404";
}

// --------------------------------------------------------------------------------------------------------------------
// Our side: what we know of the user's purchases, the jobs, the alert
// --------------------------------------------------------------------------------------------------------------------

// deno-lint-ignore no-explicit-any
export type BillingDb = { from: (table: string) => any };

export function billingDepsFromEnv(): BillingDeps {
  return {
    revenueCatSecret: Deno.env.get("REVENUECAT_SECRET_KEY") ?? "",
    razorpayAuth: `${Deno.env.get("RAZORPAY_KEY_ID") ?? ""}:${Deno.env.get("RAZORPAY_KEY_SECRET") ?? ""}`,
  };
}

export async function readBillingFacts(db: BillingDb, uid: string, nowMs = Date.now()): Promise<BillingFacts | null> {
  const [rows, events] = await Promise.all([
    trip(
      db.from("subscriptions").select("store, end_date, auto_renew, store_original_transaction_id, razorpay_subscription_id")
        .eq("user_id", uid).or(`razorpay_subscription_id.not.is.null,store.eq.play`).limit(50),
    ),
    trip(db.from("subscription_events").select("id").eq("user_id", uid).neq("event_type", "TEST").limit(1)),
  ]);
  if (rows.error || events.error || !Array.isArray(rows.data) || !Array.isArray(events.data)) return null;
  type Row = {
    store: string | null;
    end_date: string;
    auto_renew: boolean | null;
    store_original_transaction_id: string | null;
    razorpay_subscription_id: string | null;
  };
  const play = (rows.data as Row[]).filter((r) => r.store === "play");
  // At most one: Google has one product of ours (subscriptions_play_product_uq).
  const renews = play.find((r) => r.auto_renew === true && Date.parse(r.end_date) >= nowMs - PLAY_LATE_RENEWAL_MS);
  return {
    playTxn: renews?.store_original_transaction_id ?? null,
    razorpayIds: (rows.data as Row[]).flatMap((r) => r.razorpay_subscription_id ? [r.razorpay_subscription_id] : []),
    // An event without a row: a purchase the mirror has not written yet.
    playTrace: play.length > 0 ? play.some((r) => !(Date.parse(r.end_date) < nowMs - PLAY_TAIL_MS)) : events.data.length > 0,
  };
}

export const BILLING_JOBS = "billing_stop_jobs";

/** One round trip with a limit: the user waits for the answer. */
// deno-lint-ignore no-explicit-any
const trip = (op: PromiseLike<any>): Promise<any> => withDeadline(Promise.resolve(op), DB_TRIP_MS, { error: { code: "timeout" } });

/**
 * What the hourly job has to finish for a user whose account goes. Returns the mark of the row ([dropBillingStop]), null
 * when it could not be written. Two requests for one user can overlap, and the later one finds our tables empty already:
 * so one with something [open] only ever adds to a row that is there, and one with nothing open leaves it as it is.
 */
export async function queueBillingStop(
  db: BillingDb,
  uid: string,
  job: { open: boolean; razorpayIds: string[]; play: boolean; playTxn: string | null; reason: string },
): Promise<string | null> {
  // Anew on a second request too: the hourly job leaves a young one alone, for its deletion may be under way.
  const mark = new Date().toISOString();
  try {
    const { error } = await trip(db.from(BILLING_JOBS).upsert({
      user_id: uid,
      ...(job.razorpayIds.length > 0 ? { razorpay_subscription_ids: job.razorpayIds } : {}),
      play: job.play,
      ...(job.playTxn ? { play_txn: job.playTxn } : {}),
      created_at: mark,
      reason: job.reason.slice(0, 400),
    }, { onConflict: "user_id", ignoreDuplicates: !job.open }));
    return error ? null : mark;
  } catch (_) {
    return null;
  }
}

/** Everything is done: removes the row of this [mark], never one that another request wrote or wrote again. Never throws: a
 * row that stays is found done, and removed, by the hourly job. */
export async function dropBillingStop(db: BillingDb, uid: string, mark: string): Promise<void> {
  try {
    const { error } = await trip(db.from(BILLING_JOBS).delete().eq("user_id", uid).eq("created_at", mark));
    if (error) console.error(`[stop_billing] job not removed code=${error.code ?? "unknown"}`);
  } catch (e) {
    console.error(`[stop_billing] job not removed name=${(e as { name?: string })?.name ?? "error"}`);
  }
}

export const BILLING_ALERT_SOURCE = "account_delete_billing";

const SUMMARY = {
  kept: "A user asked us to delete their account; their subscription could not be stopped, so the account was kept",
  deleted: "An account is deleted although its subscription could not be stopped; the server tries again every hour",
  not_queued: "An account is deleted, its subscription may still bill, and the hourly retry cannot stop it",
  still_running: "The subscription of a deleted account is not seen to be stopped",
};
export type BillingAlert = keyof typeof SUMMARY;

const ACTION: Record<BillingAlert, string> = {
  kept: "The user can cancel in Google Play, try again or delete anyway; an app older than this only says: try again or write to us. If they write to us, or we delete for them: cancel by hand, then delete the account.",
  deleted: "Nothing yet. A second alert comes if it still runs after a day. If the account is still there after all, the retries end and its owner decides again.",
  not_queued: "Look whether billing_stop_jobs holds a row of this user after all (a slow write can still land). If not, cancel it by hand now.",
  still_running: "Look whether it still renews and cancel it if so; the hourly job then finds it stopped and removes its own row. If it does not renew and this alert comes again, delete the customer at RevenueCat and the row of billing_stop_jobs by hand. A sub_... id that Razorpay does not know (400): check that the keys are the live ones first.",
};

/** One open critical alert for a user and a case in 24 hours. Never throws. */
export async function alertBilling(
  db: BillingDb,
  how: BillingAlert,
  uid: string,
  context: Record<string, unknown>,
): Promise<void> {
  try {
    const open = await trip(
      db.from("alerts").select("id").eq("source", BILLING_ALERT_SOURCE).eq("context_json->>user_id", uid)
        .eq("context_json->>how", how).is("resolved_at", null)
        .gte("detected_at", new Date(Date.now() - 24 * 3600 * 1000).toISOString()).limit(1),
    );
    if (!open.error && (open.data?.length ?? 0) > 0) return;
    const { error } = await trip(db.from("alerts").insert({
      source: BILLING_ALERT_SOURCE,
      severity: "critical",
      summary: SUMMARY[how],
      suggested_action: `${ACTION[how]} By hand: RevenueCat, Customers, the user_id of context_json, Cancel; a sub_... id in ` +
        "the Razorpay dashboard. No refund. Then set resolved_at and take user_id out of context_json.",
      context_json: { ...context, user_id: uid, how },
    }));
    if (error) console.error(`[stop_billing] alert ${how} not written code=${error.code ?? "unknown"}`);
  } catch (e) {
    console.error(`[stop_billing] alert ${how} not written name=${(e as { name?: string })?.name ?? "error"}`);
  }
}

/** The account is gone after all: "kept" is no longer true. Never throws. */
export async function settleKeptAlert(db: BillingDb, uid: string): Promise<void> {
  try {
    const { error } = await trip(
      db.from("alerts").update({ resolved_at: new Date().toISOString() }).eq("source", BILLING_ALERT_SOURCE)
        .eq("context_json->>user_id", uid).eq("context_json->>how", "kept").is("resolved_at", null),
    );
    if (error) console.error(`[stop_billing] alert kept stays open code=${error.code ?? "unknown"}`);
  } catch (e) {
    console.error(`[stop_billing] alert kept stays open name=${(e as { name?: string })?.name ?? "error"}`);
  }
}
