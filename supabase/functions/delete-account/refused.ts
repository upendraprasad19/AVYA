// delete-account/refused.ts — a deletion the user confirmed and that did not happen (OI-753).
//
// Until 2026-12-25 every account that held a meal was refused by the database (OI-752), for a month, and nobody heard of
// it: this function wrote a log line, the app showed a sentence, and `account_deletion_log` holds successes only. By then
// the subscription is cancelled and the files are erased, so somebody must finish the job: a critical `alerts` row. A
// second one that says the same of the same user within 24 hours is a `warn`: it stands there, and pages nobody.
//
// The files stay the step BEFORE the deletion on purpose: a function that is cut off between the two leaves an account
// whose owner can try again; the other way round it would leave photos of somebody who no longer exists.

import type { AlertDb } from "../_shared/payment_alert.ts";
import { withDeadline } from "../_shared/with_deadline.ts";

export const DELETE_REFUSED_ALERT_SOURCE = "account_delete_refused";

/** The app and the gateway stop waiting after 150 seconds: whatever hangs is heard of before that. */
export const NOT_FINISHED_AFTER_MS = 140_000;
/** For each of the two requests of a report: the user's answer waits for them. */
const REPORT_TRIP_MS = 3_000;

/** The error's own short code; never its message, which may hold what the database said about a row. */
export function codeOf(error: unknown): string {
  const e = error as { code?: unknown; status?: unknown; name?: unknown } | null | undefined;
  // A status of 0 is "no answer": the name says more.
  for (const part of [e?.code, e?.status || undefined, e?.name]) {
    if ((typeof part === "string" && part !== "") || typeof part === "number") return String(part).slice(0, 60);
  }
  return "unknown";
}

/**
 * `refused`: the sign-in service said no, and knows the user. `fault`: anything else went wrong. `not_finished`: neither,
 * for too long. `left_behind`: the account is gone, but a subscription may run on, or files stayed.
 */
type How = "refused" | "fault" | "not_finished" | "left_behind";

const SUMMARY: Record<How, string> = {
  refused: "A user asked us to delete their account and it is still there",
  fault: "An account deletion broke off; look whether the account is still there",
  not_finished: "An account deletion runs for more than two minutes; the account may be gone or not",
  left_behind: "An account is deleted, but its subscription may still run or some of its files are left",
};

const SETTLED = new Set(["cancelled", "no_active_sub"]);

export type DeletionWatch = {
  /** The step that begins now, and what is known of the ones before it. */
  at(step: string, known?: Record<string, unknown>): void;
  /** The deletion ends here with the account untouched, and the user knows it: nothing to tell. */
  kept(): void;
  /** Writes the alert, once for a request (a "not finished" before it does not count). Never throws. */
  report(how: "refused" | "fault", error: unknown): Promise<void>;
  /**
   * The account is gone: nothing after this is a refusal. Settles the "not finished" of this request, and writes one
   * when [razorpay] is no settled state or files are left: nobody else can tell us any more. Never throws.
   */
  gone(razorpay: string, files: unknown): Promise<void>;
};

/** What the purge did, in numbers: its errors hold paths and what the storage said. */
export function countsOf(files: unknown): Record<string, number> {
  const counts: Record<string, number> = {};
  for (const [k, v] of Object.entries(files ?? {})) {
    if (typeof v === "number") counts[k] = v;
    else if (Array.isArray(v)) counts[k] = v.length;
  }
  return counts;
}

/** From the user's confirmation on. Whoever starts it ends it, with [report] or [gone]. */
export function watchDeletion(
  db: AlertDb,
  about: { userId: string; requestId: string },
  limits: { afterMs?: number; tripMs?: number } = {},
): DeletionWatch {
  const context: Record<string, unknown> = { user_id: about.userId, request_id: about.requestId, step: "start" };
  const trip = limits.tripMs ?? REPORT_TRIP_MS;
  let over = false;
  /** The "not finished" that is on its way or was written. */
  let late: Promise<boolean> | null = null;

  async function write(how: How, error: unknown): Promise<string> {
    // Whether one that says the same of this user is open. A read that fails or hangs: no.
    const open = await withDeadline(
      Promise.resolve(
        db.from("alerts").select("id").eq("source", DELETE_REFUSED_ALERT_SOURCE)
          .eq("context_json->>user_id", about.userId).eq("context_json->>how", how).is("resolved_at", null)
          .gte("detected_at", new Date(Date.now() - 24 * 3600 * 1000).toISOString()).limit(1),
      ).catch(() => null),
      trip,
      null,
    ) as { data?: unknown[] | null } | null;
    const again = (open?.data?.length ?? 0) > 0;

    const answer = await withDeadline(
      Promise.resolve(db.from("alerts").insert({
        source: DELETE_REFUSED_ALERT_SOURCE,
        severity: again ? "warn" : "critical",
        summary: `${SUMMARY[how]} (request ${about.requestId})`,
        suggested_action:
          `select context_json from alerts where context_json->>'request_id' = '${about.requestId}': the user's id, the ` +
          "step it stopped at and what was done before it. The Postgres log of this time names the table that refused. " +
          "Remove the cause, delete the account if it is still there (Authentication, Users), and write to the user. A " +
          "subscription that could not be stopped has an alert of its own (account_delete_billing). Files that are left stand under the user's id in each bucket. " +
          "Then set resolved_at, and take user_id out of context_json.",
        context_json: { ...context, how, code: codeOf(error) },
      })),
      trip,
      { error: { code: "timeout" } },
    ) as { error: { code?: string } | null };
    return answer.error ? `failed:${answer.error.code ?? "unknown"}` : again ? "sent_again" : "sent";
  }

  /** Whether the row was written. */
  async function tell(how: How, error: unknown): Promise<boolean> {
    const step = context.step;
    const said = await write(how, error).catch((e) => `failed:${codeOf(e)}`);
    console.error(`[delete-account] request_id=${about.requestId} ${how} step=${step} alert=${said}`);
    return said.startsWith("sent");
  }

  async function settleLate(): Promise<void> {
    await late;
    const answer = await withDeadline(
      Promise.resolve(
        db.from("alerts").update({ resolved_at: new Date().toISOString() }).eq("source", DELETE_REFUSED_ALERT_SOURCE)
          .eq("context_json->>request_id", about.requestId).eq("context_json->>how", "not_finished"),
      ).catch((e) => ({ error: { code: codeOf(e) } })),
      trip,
      { error: { code: "timeout" } },
    ) as { error?: { code?: string } | null };
    if (answer?.error) {
      console.error(`[delete-account] request_id=${about.requestId} not_finished stays open code=${answer.error.code ?? "unknown"}`);
    }
  }

  const timer = setTimeout(() => {
    late = tell("not_finished", null);
  }, limits.afterMs ?? NOT_FINISHED_AFTER_MS);
  return {
    at: (step, known = {}) => void Object.assign(context, known, { step }),
    kept: () => {
      over = true;
      clearTimeout(timer);
      if (late) void settleLate().catch(() => {});
    },
    report: async (how, error) => {
      if (over) return;
      over = true;
      clearTimeout(timer);
      await late;
      // The outcome stands in a row of its own: "runs" is no longer true.
      if (await tell(how, error) && late) await settleLate().catch(() => {});
    },
    gone: async (razorpay, files) => {
      if (over) return;
      over = true;
      clearTimeout(timer);
      if (late) await settleLate().catch(() => {});
      if (!SETTLED.has(razorpay) || (countsOf(files).errors ?? 0) > 0) await tell("left_behind", null);
    },
  };
}

/** The error of [run], null when it had none. A rejection without a value is an error too. */
export async function errorOf(run: () => Promise<{ error: unknown }>): Promise<unknown> {
  try {
    return (await run()).error || null;
  } catch (e) {
    return e ?? new Error("rejected without a reason");
  }
}

/**
 * Whether the sign-in service still knows the user. `gone`: the deletion went through although its answer was an error
 * (the line dropped after the commit), or an earlier request had done it. A 404 with another code, or none we can read,
 * is not that answer. After a [refusal] that was no answer of the service (the line dropped, a gateway spoke) a user who
 * is still there proves nothing: the deletion may be about to go through. `unknown` then.
 */
export async function whereIsUser(
  refusal: unknown,
  getUserById: () => Promise<{ error: { status?: number; code?: string } | null }>,
  ms = REPORT_TRIP_MS,
): Promise<"there" | "gone" | "unknown"> {
  const answer = await withDeadline(getUserById().catch(() => null), ms, null);
  if (!answer) return "unknown";
  if (!answer.error) {
    // By the status alone: the client gives every one from 500 up the same name.
    const status = (refusal as { status?: number } | null)?.status ?? 0;
    return status >= 400 && status <= 500 ? "there" : "unknown";
  }
  return answer.error.code === "user_not_found" ? "gone" : "unknown";
}
