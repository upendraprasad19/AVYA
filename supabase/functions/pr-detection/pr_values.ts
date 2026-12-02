// pr-detection/pr_values.ts — OI-538 Landing 4e-i-a (diagnose 4e1a7c).
//
// Which rows are celebratable is decided before this module (`celebratablePrsInWindow`). Here each one is VALUED as
// the app values it (`_shared/pr_value.ts` `loadExerciseValues`: the exercise's logs as the app holds them after its
// restore, the app's PR rule), and the per-user push is planned from the VALUED rows only, so the title, the message
// and the dedup slot never follow a row the push cannot state. A row is never valued as a weight by default.
//
// A load that THROWS is retried once (about 2 s later); a second throw, a load whose values are unavailable, a row
// with no matching log and a log with no positive value are each counted as `unvalued` by cause. The hourly windows
// are disjoint (`window.ts`), so a row left unvalued at its tick is never announced later (stated in the diagnose).

import { resolveDay } from "../_shared/exercise_day.ts";
import { type ExerciseValues, prNameKey, prReadLabelOf } from "../_shared/pr_value.ts";
import type { PrRecord } from "./message.ts";

export interface CelebratableRow {
  user_id: string;
  exercise_id: string;
  exercise_name?: string | null;
  workout_log_id: string | null;
  completed_at: string;
}

export type ExerciseLoader = (userId: string, exerciseId: string) => Promise<ExerciseValues>;

export type UnvaluedCause = "failed" | "unavailable" | "no_log" | "no_value";

export interface ValuedPr extends PrRecord {
  user_id: string;
}

export interface ValuedResult {
  /** The valued rows, in input order. */
  valued: ValuedPr[];
  unvalued: Record<UnvaluedCause, number>;
  /** The label of each load that failed twice (never an error message). */
  failedReads: string[];
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** Values every celebratable row: one load per (user, exercise name key), at most 4 in flight. */
export async function valueCelebratable<T extends CelebratableRow>(
  rows: readonly T[],
  dayMap: Map<string, string>,
  load: ExerciseLoader,
  opts: { retryDelayMs?: number; concurrency?: number } = {},
): Promise<ValuedResult> {
  const retryDelayMs = opts.retryDelayMs ?? 2000;
  const concurrency = opts.concurrency ?? 4;
  const groupKey = (r: T) => `${r.user_id}|${prNameKey(r.exercise_id)}`;
  const groups = new Map<string, T>();
  for (const r of rows) if (!groups.has(groupKey(r))) groups.set(groupKey(r), r);

  const results = new Map<string, ExerciseValues | "failed">();
  const failedReads: string[] = [];
  const keys = [...groups.keys()];
  let next = 0;
  const worker = async () => {
    while (next < keys.length) {
      const k = keys[next++];
      const r = groups.get(k)!;
      try {
        results.set(k, await load(r.user_id, r.exercise_id));
      } catch {
        await sleep(retryDelayMs);
        try {
          results.set(k, await load(r.user_id, r.exercise_id));
        } catch (e2) {
          results.set(k, "failed");
          failedReads.push(prReadLabelOf(e2));
        }
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(concurrency, keys.length) }, worker));

  const unvalued: Record<UnvaluedCause, number> = { failed: 0, unavailable: 0, no_log: 0, no_value: 0 };
  const valued: ValuedPr[] = [];
  for (const r of rows) {
    const res = results.get(groupKey(r));
    if (res === undefined || res === "failed") {
      unvalued.failed++;
      continue;
    }
    if (!res.valuesAvailable) {
      unvalued.unavailable++;
      continue;
    }
    const day = resolveDay(r, dayMap);
    const nameKey = prNameKey(r.exercise_name ?? r.exercise_id);
    const log = res.logs.find((l) => l.day === day && l.nameKey === nameKey);
    if (log === undefined) {
      unvalued.no_log++;
      continue;
    }
    if (log.text === null) {
      unvalued.no_value++;
      continue;
    }
    valued.push({ user_id: r.user_id, exercise_id: r.exercise_id, text: log.text });
  }
  return { valued, unvalued, failedReads };
}

export interface UserPush {
  /** Exactly `New PR! 🏆` for one PR, else `${n} new PRs! 🏆`. */
  title: string;
  prs: PrRecord[];
}

/** The push per user, from the VALUED rows only; a user with none has no entry (no slot is spent). */
export function planUserPushes(valued: readonly ValuedPr[]): Map<string, UserPush> {
  const byUser = new Map<string, PrRecord[]>();
  for (const v of valued) {
    const list = byUser.get(v.user_id) ?? [];
    list.push({ exercise_id: v.exercise_id, text: v.text });
    byUser.set(v.user_id, list);
  }
  const out = new Map<string, UserPush>();
  for (const [userId, prs] of byUser) {
    out.set(userId, { title: prs.length === 1 ? "New PR! 🏆" : `${prs.length} new PRs! 🏆`, prs });
  }
  return out;
}

/** The unvalued count over every cause. */
export function unvaluedTotal(u: Record<UnvaluedCause, number>): number {
  return u.failed + u.unavailable + u.no_log + u.no_value;
}

/**
 * B-pass B5: nothing could be stated and at least one load failed twice. The real run ends its cron row `failed` (it
 * pages): the hourly windows are disjoint, so these PRs are never announced later.
 */
export function valuingFailed(r: Pick<ValuedResult, "valued" | "unvalued">): boolean {
  return r.valued.length === 0 && r.unvalued.failed > 0;
}

/** The failed-read labels for a log line: at most 10, then `+N more` (B-pass B8); `none` when empty. */
export function readLabelsLine(labels: readonly string[]): string {
  if (labels.length === 0) return "none";
  const head = labels.slice(0, 10).join(",");
  return labels.length > 10 ? `${head},+${labels.length - 10} more` : head;
}

/** The real run's cron row status (B-pass seat C finding 2): `failed` exactly when `valuingFailed`. */
export function cronStatusOf(r: Pick<ValuedResult, "valued" | "unvalued">): "success" | "failed" {
  return valuingFailed(r) ? "failed" : "success";
}
