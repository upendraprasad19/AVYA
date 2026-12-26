// _shared/adherence_reads.ts: the reads behind the ONE server adherence (`_shared/adherence.ts` `workoutAdherence`,
// concept `server_adherence_rule`). Moved here unchanged from `tools/progress/getProgressSummary.ts` (coach one-rule
// Batch 4, OI-592) so the weekly report states the same adherence the coach tool and the app state, from the same
// reads; the tool's own tests are the proof nothing changed for it.

import { type CloudDay, daysToAsk } from "./adherence.ts";
import { loadCompletionInputs } from "./schedule_completion.ts";
import type { ScheduleDayRow } from "./schedule_rows.ts";
import { cloudRowsOf, loadDayVetoes } from "./schedule_vetoes.ts";
import { withDeadline } from "./with_deadline.ts";

/** The default soft budget of the adherence reads: inside the coach tool's 6000 ms (they run beside its other reads). */
export const ADHERENCE_READ_DEADLINE_MS = 4500;
// Shorter than the cron readers' SCHEDULE_ROWS_RETRY_MS (2000): a chat turn cannot wait 2 s for one retry inside its
// 4.5 s budget. A retry inside the same blip fails quietly (adherence unavailable), never a wrong number (B-pass B-F5).
const ADHERENCE_RETRY_DELAY_MS = 300;
/** The asked dates per cloud-status request (B-pass B-F4: 365 dates in one `.in()` list is ~4.7 KB of URL). */
const VETO_DATES_PER_REQUEST = 100;

export interface AdherenceInputs {
  rows: Map<string, ScheduleDayRow>;
  cloud: Map<string, CloudDay>;
  earliestLogDate: unknown;
}

/**
 * The adherence reads (OI-538 Landing 4e-ii-b): the week rows over the period (`loadCompletionInputs`), the earliest
 * workout-log date (the anchor's log half) and the cloud statuses of the days the week rows read due plus today
 * (`loadDayVetoes`, with `completed_at`). Resolves `null` (adherence unavailable) on any failure or once the deadline
 * passed; never rejects. After the deadline no further read starts. `opts.retryDelayMs` and `opts.deadlineMs` default
 * with `??` (a 0 the caller passes survives); `opts.label` names the caller in the logs and the veto read.
 */
export function readAdherenceInputs(
  // deno-lint-ignore no-explicit-any
  sb: any,
  userId: string,
  fromIST: string,
  todayIST: string,
  periodDays: number,
  opts: { label: string; retryDelayMs?: number; deadlineMs?: number },
): Promise<AdherenceInputs | null> {
  let cancelled = false;
  const retryDelayMs = opts.retryDelayMs ?? ADHERENCE_RETRY_DELAY_MS;
  const work = (async (): Promise<AdherenceInputs | null> => {
    try {
      const [inputs, earliest] = await Promise.all([
        loadCompletionInputs(sb, [userId], todayIST, Math.ceil(periodDays / 7), { retryDelayMs }),
        (async () => {
          try {
            const r = await sb.from("workout_logs").select("date").eq("user_id", userId)
              .order("date", { ascending: true }).limit(1);
            if (r.error) return { failed: true as const };
            return { failed: false as const, date: Array.isArray(r.data) ? r.data[0]?.date ?? null : null };
          } catch {
            return { failed: true as const };
          }
        })(),
      ]);
      if (cancelled) return null;
      if (inputs.failedUsers.has(userId) || !inputs.bounds.has(userId) || earliest.failed) {
        console.error(`[${opts.label}] adherence read failed: schedule or log`);
        return null;
      }
      const rows = inputs.rows.get(userId) ?? new Map<string, ScheduleDayRow>();
      const asked = daysToAsk(rows, fromIST, todayIST);
      const parts: string[][] = [];
      for (let i = 0; i < asked.length; i += VETO_DATES_PER_REQUEST) parts.push(asked.slice(i, i + VETO_DATES_PER_REQUEST));
      const vs = await Promise.all(parts.map((dates) =>
        loadDayVetoes(sb, [{ userId, dates }], { label: opts.label, retryDelayMs, withCompletedAt: true })
      ));
      if (cancelled) return null;
      if (vs.some((v) => v.failedUsers.has(userId))) return null;
      const cloud = new Map<string, CloudDay>();
      for (const v of vs) {
        for (const d of asked) {
          const c = cloudRowsOf(v, userId, d);
          if (c !== undefined) cloud.set(d, c);
        }
      }
      return { rows, cloud, earliestLogDate: earliest.date };
    } catch (e) {
      console.error(`[${opts.label}] adherence read failed: ${e instanceof Error ? e.name : "error"}`);
      return null;
    }
  })();
  return withDeadline(work, opts.deadlineMs ?? ADHERENCE_READ_DEADLINE_MS, null)
    .then((r) => {
      if (r === null) cancelled = true;
      return r;
    })
    .catch(() => {
      cancelled = true;
      return null;
    });
}
