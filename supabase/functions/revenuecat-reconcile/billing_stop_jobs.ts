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

/** No new job and no new cancel begins after this long: the rest of the run has a budget of its own behind it. */
export const JOBS_BUDGET_MS = 20_000;
/** A younger job may belong to a deletion that is still under way. */
export const JOB_MIN_AGE_MS = 10 * 60 * 1000;
/** Tries after which somebody has to look: a day, then every week. */
export const needsSomebody = (attempts: number) => attempts === 24 || (attempts > 24 && (attempts - 24) % 168 === 0);

/**
 * After this many tries a cancel the store takes each time counts as done, although RevenueCat still does not show it: it
 * says that it sees a cancellation "within a few hours".
 */
export const TAKEN_FOR_DONE = 23;

type Job = { user_id: string; razorpay_subscription_ids: string[]; play: boolean; play_txn: string | null; attempts: number };
export type JobsSummary = { billing_stopped: number; billing_waiting: number; billing_errors: number };

export async function runBillingStopJobs(db: BillingDb, deps: BillingDeps, clock: () => number = Date.now): Promise<JobsSummary> {
  const s: JobsSummary = { billing_stopped: 0, billing_waiting: 0, billing_errors: 0 };
  const started = clock();
  const timed = { ...deps, nowMs: clock, untilMs: started + JOBS_BUDGET_MS };
  let jobs: Job[];
  try {
    const { data, error } = await db.from(BILLING_JOBS).select("user_id, razorpay_subscription_ids, play, play_txn, attempts")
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
      if (await runOne(db, timed, job, clock)) s.billing_stopped++;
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

/** True: the job is gone. Whatever goes wrong on the way counts as a try, or nobody would ever be told. */
async function runOne(db: BillingDb, deps: BillingDeps, job: Job, clock: () => number): Promise<boolean> {
  const uid = job.user_id;
  let left = job.razorpay_subscription_ids;
  let status: Record<string, unknown> = {};
  let fault: unknown = null;
  try {
    const user = await db.from("users").select("id").eq("id", uid).maybeSingle();
    if (user.error) throw new Error("users read failed");
    // The deletion was refused after all: nobody touches the plan of an account that is there.
    let done = !!user.data;
    if (!done) {
      const razorpay = await stopRazorpay(left, deps);
      left = razorpay.left;
      // The job itself is the trace: without an answer of RevenueCat it waits.
      const play = job.play ? await stopPlay(uid, true, deps, job.play_txn) : null;
      status = { razorpay: razorpay.status, google_play: play?.status ?? "no_play_sub" };
      const quiet = play === null || play.state === "none" || play.state === "stopped" ||
        (play.state === "unconfirmed" && job.attempts >= TAKEN_FOR_DONE);
      done = left.length === 0 && quiet &&
        (play === null || await deletePlayCustomer(uid, deps));
    }
    if (done) {
      must(await db.from(BILLING_JOBS).delete().eq("user_id", uid));
      return true;
    }
  } catch (e) {
    fault = e;
    status = { ...status, fault: (e as { name?: string })?.name ?? "error" };
  }

  const attempts = job.attempts + 1;
  if (needsSomebody(attempts)) await alertBilling(db, "still_running", uid, { ...status, attempts });
  must(await db.from(BILLING_JOBS).update({
    attempts,
    last_tried_at: new Date(clock()).toISOString(),
    razorpay_subscription_ids: left,
  }).eq("user_id", uid));
  if (fault) throw fault;
  return false;
}
