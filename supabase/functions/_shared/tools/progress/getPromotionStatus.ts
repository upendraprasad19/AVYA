// supabase/functions/_shared/tools/progress/getPromotionStatus.ts
//
// Captain coach tool: the whole rank ladder, each rung's gates with the user's own current values, and the next
// rank's name. No time estimate (OI-538 Landing 4b-ii-b, plan docs/plans/2026-12-01-coach-parity-l4.md "4b-ii-b"):
// the next rank's time, open gates and binding constraint come only from the snapshot (`next_rank`,
// `eta_next_promotion`, built by the app's RankService.nextRankView), so every gate of the next rung reads `met: null`.
// The values are the app's own: weeks from the onboarding stamp (`rankServiceWeeksOf`), the stored streak only while
// `streakIsCurrent` holds (`_shared/streak_fresh_read.ts`), the MCPO gap in whole IST days (ruling e), the stored
// deployments and total workouts, completion over the app's week rows (`schedule_completion.ts`), the open gates by
// `unmetGates` (the TS twin of RankService._unmetGates).
//
// Source: APK Test #4 Plan C / C5; rewritten by OI-538 Landing 4b-ii-b.

import { z } from "npm:zod@3.25.76";
import type { ToolContext, ToolDefinition } from "../types.ts";
import {
  daysSinceLastWorkoutIst,
  GATES,
  LADDER,
  lapseGapPolicyOn,
  parseStampMs,
  type RankGate,
  rankServiceWeeksOf,
} from "../../rank_engine.ts";
import { rankAddressFor, rankDisplayFor } from "../../ceremony_text.ts";
import { istDateStr } from "../../ist_date.ts";
import { fetchPagesBounded } from "../../paged_fetch_bounded.ts";
import { countDistinctDates } from "../../distinct_dates.ts";
import { type CompletionInputs, completionRateOverWindow, loadCompletionInputs } from "../../schedule_completion.ts";
import { freshnessCandidate, loadStreakFreshness, type StreakFreshness } from "../../streak_fresh_read.ts";
import { unmetGates } from "../../rank_gates.ts";

const schema = z.object({
  scenario_cadence: z
    .number()
    .min(0)
    .max(14)
    .optional()
    .describe(
      "Ignored. Rank times do not depend on training cadence: the app gives a time only for the next rank, in the snapshot.",
    ),
});

type Args = z.infer<typeof schema>;

/** The soft read budgets inside the tool's 4,000 ms (ToolContext.softDeadlineMs overrides them in tests). */
export const COMPLETION_DEADLINE_MS = 2500;
export const FRESHNESS_DEADLINE_MS = 3000;
export const FRESHNESS_AFTER_PROGRESS_MS = 2500;
export const LOGS_DEADLINE_MS = 3000;
const RETRY_DELAY_MS = 300;

/** The widest completion window any gate reads (one read serves every rung). */
export function completionReadWeeks(gates: Record<string, RankGate> = GATES): number {
  let max = 0;
  for (const g of Object.values(gates)) {
    if (g.completionRateMinimum != null) max = Math.max(max, g.completionRateWindowWeeks ?? 26);
  }
  return max;
}

/** `promise`, or `fallback` once `ms` passed; the timer is cleared either way. The promise itself keeps running. */
export async function withDeadline<T, F>(promise: Promise<T>, ms: number, fallback: F): Promise<T | F> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      promise,
      new Promise<F>((resolve) => {
        timer = setTimeout(() => resolve(fallback), Math.max(0, ms));
      }),
    ]);
  } finally {
    if (timer !== undefined) clearTimeout(timer);
  }
}

type GateName = "streak" | "total_workouts" | "weeks" | "deployments" | "gap" | "completion";

interface LadderGate {
  gate: GateName;
  current: number | null;
  required: number;
  met: boolean | null;
  window_weeks?: number;
}

interface LadderRung {
  code: string;
  display: string;
  address: string;
  ordinal: number;
  is_terminal: boolean;
  achieved: boolean;
  completion_unavailable?: boolean;
  gates: LadderGate[];
}

interface PromotionStatusResult {
  current_rank_code: string;
  current_rank_display: string;
  current_rank_address: string;
  distinct_workout_days: number | null;
  total_workouts: number;
  weeks_since_signup: number;
  stamp_readable: boolean;
  streak_days: number | null;
  streak_stored?: number;
  streak_confirmed: boolean | null;
  days_since_last_workout: number | null;
  deployments_complete: number;
  next_rank: { code: string; display: string; address: string } | null;
  ladder: LadderRung[];
  profile_missing?: boolean;
}

const finiteInt = (v: unknown): number => (typeof v === "number" && Number.isFinite(v) ? Math.trunc(v) : 0);

// deno-lint-ignore no-explicit-any
type Row = Record<string, any> | null;
type ReadResult = { data: Row; error: unknown };

async function handler(ctx: ToolContext, _args: Args): Promise<PromotionStatusResult> {
  const { sb, userId } = ctx;
  const now = ctx.now ?? new Date();
  const todayIST = istDateStr(now);
  const startMs = Date.now();
  const soft = ctx.softDeadlineMs ?? {};
  const left = (budget: number) => budget - (Date.now() - startMs);

  // Required reads (Unit C, §2.24: a failed read throws after every started branch settles; the tool loop narrates
  // it, never a plausible default). Started together.
  const profileP: Promise<ReadResult> = Promise.resolve(
    sb.from("user_profile").select("current_rank_code, onboarding_completed_at").eq("user_id", userId).maybeSingle(),
  );
  const usersP: Promise<ReadResult> = Promise.resolve(
    sb.from("users").select("created_at").eq("id", userId).maybeSingle(),
  );
  const progressP: Promise<ReadResult> = Promise.resolve(
    sb.from("user_progress")
      .select("current_streak_days, last_workout_date, deployments_complete, total_workouts_done")
      .eq("user_id", userId)
      .maybeSingle(),
  );
  // Soft: distinct log days are shown as themselves only (no gate reads them); an error, a cut read or a read past
  // its deadline is null (B-pass 4b-ii-b seat A F1: an unbounded paged read could take the whole tool past 4,000 ms).
  const logsP: Promise<number | null> = withDeadline(
    fetchPagesBounded<{ date: string | null }>(
      (withCount) =>
        sb.from("workout_logs").select("date", withCount ? { count: "exact" } : undefined).eq("user_id", userId),
      { orderBy: [{ column: "date", ascending: false }, { column: "id" }], maxPages: 20, label: "getPromotionStatus:all-time" },
    ).then((r) => (r.truncated ? null : countDistinctDates(r.rows)), () => null),
    left(soft.logs ?? LOGS_DEADLINE_MS),
    null,
  );

  // Completion: after the profile read resolved without error (it needs the rank); skipped at Capt and with no
  // profile row. One read of the widest window serves every rung.
  const completionP: Promise<CompletionInputs | "unavailable" | null> = profileP.then((r) => {
    if (r.error || !r.data) return null;
    const code = LADDER.some((e) => e.code === r.data!.current_rank_code) ? r.data.current_rank_code : "SD2";
    if (code === LADDER[LADDER.length - 1].code) return null;
    return withDeadline(
      loadCompletionInputs(sb, [userId], todayIST, completionReadWeeks(), { retryDelayMs: RETRY_DELAY_MS }),
      left(soft.completion ?? COMPLETION_DEADLINE_MS),
      "unavailable" as const,
    );
  }, () => null);

  // Streak freshness: after the progress read resolved without error.
  const freshnessP: Promise<StreakFreshness | null> = progressP.then((r) => {
    if (r.error) return null;
    const stored = r.data?.current_streak_days;
    const lastRaw = r.data?.last_workout_date;
    if ((stored == null || stored === 0) && (lastRaw == null || lastRaw === "")) return "fresh"; // a confirmed 0
    const last = freshnessCandidate({ last: lastRaw }, todayIST);
    if (last === null) return "stale";
    const budget = soft.freshness !== undefined
      ? left(soft.freshness)
      : Math.min(left(FRESHNESS_DEADLINE_MS), FRESHNESS_AFTER_PROGRESS_MS);
    return withDeadline(
      loadStreakFreshness(sb, [{ userId, streak: finiteInt(stored), last }], todayIST, {
        label: "getPromotionStatus",
        retryDelayMs: RETRY_DELAY_MS,
      }).then((x) => x.states.get(userId) ?? "unknown"),
      budget,
      "unknown" as const,
    );
  }, () => null);

  const [profileS, usersS, progressS, logsS, completionS, freshnessS] = await Promise.allSettled([
    profileP,
    usersP,
    progressP,
    logsP,
    completionP,
    freshnessP,
  ]);
  for (const s of [profileS, usersS, progressS]) {
    if (s.status === "rejected") throw s.reason;
    if (s.value.error) throw s.value.error;
  }
  const profile = (profileS as PromiseFulfilledResult<ReadResult>).value.data;
  const userRow = (usersS as PromiseFulfilledResult<ReadResult>).value.data;
  const progress = (progressS as PromiseFulfilledResult<ReadResult>).value.data;
  const distinctDays = logsS.status === "fulfilled" ? logsS.value : null;
  // A rejected completion branch is unavailable, never "not read" (B-pass seat A F2: null would judge the gate open).
  const completion = completionS.status === "fulfilled" ? completionS.value : "unavailable";
  const freshness = freshnessS.status === "fulfilled" ? freshnessS.value : "unknown";

  const profileMissing = profile === null;
  const rawCode = profile?.current_rank_code;
  const code = LADDER.some((e) => e.code === rawCode) ? (rawCode as string) : LADDER[0].code;
  const stamp = profile?.onboarding_completed_at;
  // A present but unreadable stamp is treated as ABSENT (the app's `rankStampOf(stamp) ?? createdAt`).
  const stampReadable = parseStampMs(stamp) !== null;
  const weeks = rankServiceWeeksOf(stampReadable ? stamp : null, userRow?.created_at, now.getTime()) ?? 0;
  const gap = daysSinceLastWorkoutIst(progress?.last_workout_date, todayIST);
  const deployments = finiteInt(progress?.deployments_complete);
  const totalWorkouts = finiteInt(progress?.total_workouts_done);
  const storedStreak = finiteInt(progress?.current_streak_days);
  const streakConfirmed = freshness === "fresh" ? true : freshness === "stale" ? false : null;

  const completionUnavailable = completion === "unavailable" ||
    (completion !== null && (completion.failedUsers.has(userId) || !completion.bounds.has(userId)));
  const inputs = completion !== null && completion !== "unavailable" ? completion : null;
  const lapseGap = lapseGapPolicyOn();
  const rateOf = (w: number): number | null =>
    completionUnavailable || inputs === null
      ? null
      : completionRateOverWindow(inputs.rows.get(userId), inputs.bounds.get(userId) ?? null, todayIST, w, lapseGap);

  const currentIdx = LADDER.findIndex((e) => e.code === code);
  const nextEntry = profileMissing ? null : LADDER[currentIdx + 1] ?? null;

  const ladder: LadderRung[] = LADDER.map((entry, idx) => {
    const achieved = !profileMissing && idx <= currentIdx;
    const isNext = nextEntry !== null && entry.code === nextEntry.code;
    const gate: RankGate = GATES[entry.code] ?? {};
    const unmet = achieved || isNext || profileMissing ? null : unmetGates(entry.code, {
      weeksSinceSignup: weeks,
      streakDays: streakConfirmed === true ? storedStreak : 0,
      totalWorkouts,
      deploymentsComplete: deployments,
      daysSinceLastWorkout: gap,
      completionRate: (w) => rateOf(w),
    });
    const metOf = (g: GateName): boolean | null => (unmet === null ? null : !unmet.includes(g));
    const gates: LadderGate[] = [];
    const push = (g: GateName, current: number | null, required: number, extra: Partial<LadderGate> = {}) =>
      gates.push({ gate: g, current: achieved ? null : current, required, met: metOf(g), ...extra });
    if (gate.streakAtLeast != null) {
      push("streak", streakConfirmed === true ? storedStreak : null, gate.streakAtLeast);
      if (streakConfirmed !== true) gates[gates.length - 1].met = null;
    }
    if (gate.totalWorkoutsAtLeast != null) push("total_workouts", totalWorkouts, gate.totalWorkoutsAtLeast);
    const weeksRequired = Math.max(entry.minWeeks, gate.minWeeksSinceSignup ?? 0);
    if (weeksRequired > 0) push("weeks", weeks, weeksRequired);
    if (gate.deploymentsCompleteAtLeast != null) push("deployments", deployments, gate.deploymentsCompleteAtLeast);
    if (gate.maxGapDays != null) push("gap", gap, gate.maxGapDays);
    let rungUnavailable = false;
    if (gate.completionRateMinimum != null) {
      const window = gate.completionRateWindowWeeks ?? 26;
      const rate = achieved ? null : rateOf(window);
      push("completion", rate, gate.completionRateMinimum, { window_weeks: window });
      if (!achieved && completionUnavailable) {
        gates[gates.length - 1].met = null;
        rungUnavailable = true;
      }
    }
    const rung: LadderRung = {
      code: entry.code,
      display: rankDisplayFor(entry.code),
      address: rankAddressFor(entry.code),
      ordinal: entry.ordinal,
      is_terminal: entry.isTerminal,
      achieved,
      gates,
    };
    if (rungUnavailable) rung.completion_unavailable = true;
    return rung;
  });

  const out: PromotionStatusResult = {
    current_rank_code: code,
    current_rank_display: rankDisplayFor(code),
    current_rank_address: rankAddressFor(code),
    distinct_workout_days: distinctDays,
    total_workouts: totalWorkouts,
    weeks_since_signup: weeks,
    stamp_readable: stampReadable,
    streak_days: streakConfirmed === true ? storedStreak : null,
    streak_confirmed: streakConfirmed,
    days_since_last_workout: gap,
    deployments_complete: deployments,
    next_rank: nextEntry === null
      ? null
      : { code: nextEntry.code, display: rankDisplayFor(nextEntry.code), address: rankAddressFor(nextEntry.code) },
    ladder,
  };
  if (streakConfirmed !== true) out.streak_stored = storedStreak;
  if (profileMissing) out.profile_missing = true;
  return out;
}

export const getPromotionStatusTool: ToolDefinition<Args, PromotionStatusResult> = {
  name: "getPromotionStatus",
  family: "progress",
  kind: "read",
  tier: "free",
  description:
    "Returns the whole rank ladder: each rung's gates with the user's own current values, which rungs are achieved, and the next rank's name. It gives NO time estimate: the next rank's time, open gates and binding constraint are in the snapshot (next_rank, eta_next_promotion), and the app gives a time for no other rank. Call when the user asks about ranks beyond the next one, e.g. 'how do I reach Lt Cdr?', 'what does Captain take?', 'show me the full ladder'. For the next rank alone, read the snapshot.",
  schema,
  maxLatencyMs: 4000,
  handler,
};
