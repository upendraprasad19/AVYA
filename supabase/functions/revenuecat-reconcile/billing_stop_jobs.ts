// The subscriptions of deleted accounts that could not be stopped at the time, tried again every hour
// (docs/plans/delete-cancels-subscription.md). It does not read the mirror switch: a payer without an account must stop
// being billed even with the mirror off. Whatever goes wrong here never costs the rest of the run.

import {
  alertBilling,
  BILLING_JOBS,
  type BillingDb,
  type BillingDeps,
  deletePlayCustomer,
  stopPlay,
  stopRazorpay,
} from "../_shared/stop_billing.ts";

/** No new job starts after this long; one takes about a minute at the very worst. */
export const JOBS_BUDGET_MS = 20_000;
/** A younger job may belong to a deletion that is still under way. */
export const JOB_MIN_AGE_MS = 10 * 60 * 1000;
/** Tries after which somebody has to look: a day, then every week. */
export const needsSomebody = (attempts: number) => attempts === 24 || (attempts > 24 && (attempts - 24) % 168 === 0);

type Job = { user_id: string; razorpay_subscription_ids: string[]; play: boolean; attempts: number };
export type JobsSummary = { billing_stopped: number; billing_waiting: number; billing_errors: number };

export async function runBillingStopJobs(db: BillingDb, deps: BillingDeps, clock: () => number = Date.now): Promise<JobsSummary> {
  const s: JobsSummary = { billing_stopped: 0, billing_waiting: 0, billing_errors: 0 };
  const started = clock();
  let jobs: Job[];
  try {
    const { data, error } = await db.from(BILLING_JOBS).select("user_id, razorpay_subscription_ids, play, attempts")
      .lt("created_at", new Date(started - JOB_MIN_AGE_MS).toISOString())
      .order("last_tried_at", { ascending: true, nullsFirst: true }).limit(10);
    if (error) throw error;
    jobs = data ?? [];
  } catch (e) {
    console.error(`[billing_stop_jobs] read failed code=${(e as { code?: string })?.code ?? "unknown"}`);
    return { ...s, billing_errors: 1 };
  }
  for (const job of jobs) {
    if (clock() - started >= JOBS_BUDGET_MS) break;
    try {
      if (await runOne(db, deps, job, clock)) s.billing_stopped++;
      else s.billing_waiting++;
    } catch (e) {
      s.billing_errors++;
      console.error(`[billing_stop_jobs] job failed name=${(e as { name?: string })?.name ?? "error"}`);
    }
  }
  return s;
}

const must = ({ error }: { error: { code?: string } | null }) => {
  if (error) throw new Error(`billing_stop_jobs write failed: ${error.code ?? "unknown"}`);
};

/** True: nothing renews any more, and the job is gone. */
async function runOne(db: BillingDb, deps: BillingDeps, job: Job, clock: () => number): Promise<boolean> {
  const uid = job.user_id;
  const razorpay = await stopRazorpay(job.razorpay_subscription_ids, deps);
  // The job itself is the trace: without an answer of RevenueCat it waits.
  const play = job.play ? await stopPlay(uid, true, { ...deps, nowMs: clock }) : null;
  const settled = razorpay.left.length === 0 && (play === null || play.state === "none" || play.state === "stopped");

  if (settled) {
    const user = await db.from("users").select("id").eq("id", uid).maybeSingle();
    if (user.error) throw new Error("users read failed");
    // An account that is still there (its deletion was refused after all) keeps its customer.
    if (user.data || play === null || await deletePlayCustomer(uid, deps)) {
      must(await db.from(BILLING_JOBS).delete().eq("user_id", uid));
      return true;
    }
  }

  const attempts = job.attempts + 1;
  must(await db.from(BILLING_JOBS).update({
    attempts,
    last_tried_at: new Date(clock()).toISOString(),
    razorpay_subscription_ids: razorpay.left,
  }).eq("user_id", uid));
  if (needsSomebody(attempts)) {
    await alertBilling(db, "still_running", uid, { razorpay: razorpay.status, google_play: play?.status ?? "no_play_sub", attempts });
  }
  return false;
}
