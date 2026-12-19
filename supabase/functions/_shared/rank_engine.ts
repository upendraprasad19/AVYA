// Mirror of `lib/core/services/rank_ladder_data.dart`. Update both
// files in lockstep when migration 039/045 ladder rows change.
//
// APK Test #6 Plan G (G-8): adds Lt at ordinal 7, rebalances sailor
// gates, switches officer track to completionRateMinimum primary,
// MCPO becomes the transition rank with completion rate + maxGapDays.

export interface RankLadderEntry {
  code: string;
  displayName: string;
  shortName: string;
  ordinal: number;
  minWeeks: number;
  category: 'sailor' | 'officer';
  isTerminal: boolean;
}

export interface RankGate {
  streakAtLeast?: number;
  totalWorkoutsAtLeast?: number;
  deploymentsCompleteAtLeast?: number;
  minWeeksSinceSignup?: number;
  maxGapDays?: number;
  completionRateMinimum?: number;
  completionRateWindowWeeks?: number;
}

// 11-rung ladder, ordinal 0..10. Mirrors lib/core/services/rank_ladder_data.dart.
export const kRankLadder: RankLadderEntry[] = [
  { code: 'SD2',   displayName: 'Seaman 2nd Class',          shortName: 'SEAMAN 2',       ordinal: 0,  minWeeks: 0,   category: 'sailor',  isTerminal: false },
  { code: 'SD1',   displayName: 'Seaman 1st Class',          shortName: 'SEAMAN 1',       ordinal: 1,  minWeeks: 1,   category: 'sailor',  isTerminal: false },
  { code: 'LS',    displayName: 'Leading Seaman',            shortName: 'LEADING SEAMAN', ordinal: 2,  minWeeks: 4,   category: 'sailor',  isTerminal: false },
  { code: 'PO',    displayName: 'Petty Officer',             shortName: 'PETTY OFFICER',  ordinal: 3,  minWeeks: 12,  category: 'sailor',  isTerminal: false },
  { code: 'CPO',   displayName: 'Chief Petty Officer',       shortName: 'CHIEF PO',       ordinal: 4,  minWeeks: 26,  category: 'sailor',  isTerminal: false },
  { code: 'MCPO',  displayName: 'Master Chief Petty Officer',shortName: 'MASTER CHIEF',   ordinal: 5,  minWeeks: 52,  category: 'sailor',  isTerminal: false },
  { code: 'SubLt', displayName: 'Sub Lieutenant',            shortName: 'SUB LT',         ordinal: 6,  minWeeks: 104, category: 'officer', isTerminal: false },
  { code: 'Lt',    displayName: 'Lieutenant',                shortName: 'LIEUTENANT',     ordinal: 7,  minWeeks: 130, category: 'officer', isTerminal: false },
  { code: 'LtCdr', displayName: 'Lieutenant Commander',      shortName: 'LT CDR',         ordinal: 8,  minWeeks: 156, category: 'officer', isTerminal: false },
  { code: 'Cdr',   displayName: 'Commander',                 shortName: 'CDR',            ordinal: 9,  minWeeks: 208, category: 'officer', isTerminal: false },
  { code: 'Capt',  displayName: 'Captain',                   shortName: 'CAPTAIN',        ordinal: 10, minWeeks: 260, category: 'officer', isTerminal: true  },
];

export const kRankGates: Record<string, RankGate> = {
  'SD2':   {},
  'SD1':   { streakAtLeast: 7,  minWeeksSinceSignup: 1 },
  'LS':    { streakAtLeast: 14, minWeeksSinceSignup: 4 },
  'PO':    { streakAtLeast: 30, minWeeksSinceSignup: 12, deploymentsCompleteAtLeast: 2 },
  'CPO':   { streakAtLeast: 50, minWeeksSinceSignup: 26, deploymentsCompleteAtLeast: 3 },
  'MCPO':  { minWeeksSinceSignup: 52,  completionRateMinimum: 0.80, completionRateWindowWeeks: 12,  maxGapDays: 14 },
  'SubLt': { minWeeksSinceSignup: 104, completionRateMinimum: 0.80, completionRateWindowWeeks: 26  },
  'Lt':    { minWeeksSinceSignup: 130, completionRateMinimum: 0.80, completionRateWindowWeeks: 26  },
  'LtCdr': { minWeeksSinceSignup: 156, completionRateMinimum: 0.80, completionRateWindowWeeks: 52  },
  'Cdr':   { minWeeksSinceSignup: 208, completionRateMinimum: 0.80, completionRateWindowWeeks: 52  },
  'Capt':  { minWeeksSinceSignup: 260, completionRateMinimum: 0.85, completionRateWindowWeeks: 104 },
};

// Legacy aliases retained so existing callers (highestQualified / ranksUpTo /
// callers that imported `LADDER` / `GATES`) keep compiling without churn.
export const LADDER = kRankLadder;
export const GATES = kRankGates;

export interface EvalState {
  streak: number;
  totalWorkouts: number;
  weeksSinceSignup: number;
  deploymentsComplete: number;
  /** `daysSinceLastWorkoutIst` (ruling e); null passes the gap gate. */
  lastWorkoutDaysAgo: number | null;
  /** The rate over a gate's window; -1.0 = could not be read (fails the gate: -1 < every minimum). */
  completionRateProvider: (windowWeeks: number) => Promise<number> | number;
}

export async function qualifies(code: string, s: EvalState): Promise<boolean> {
  const gate = kRankGates[code];
  if (!gate) return false;
  const entry = kRankLadder.find((r) => r.code === code);
  if (!entry) return false;
  // A weeks value that is not a finite number never passes (`NaN < x` is false, which would pass every weeks gate).
  if (typeof s.weeksSinceSignup !== 'number' || !Number.isFinite(s.weeksSinceSignup)) return false;
  // Ladder-level minWeeks gate (always required).
  if (s.weeksSinceSignup < entry.minWeeks) return false;
  if (gate.streakAtLeast !== undefined && s.streak < gate.streakAtLeast) return false;
  if (gate.totalWorkoutsAtLeast !== undefined && s.totalWorkouts < gate.totalWorkoutsAtLeast) return false;
  if (gate.deploymentsCompleteAtLeast !== undefined && s.deploymentsComplete < gate.deploymentsCompleteAtLeast) return false;
  if (gate.minWeeksSinceSignup !== undefined && s.weeksSinceSignup < gate.minWeeksSinceSignup) return false;
  if (gate.maxGapDays !== undefined && s.lastWorkoutDaysAgo !== null && s.lastWorkoutDaysAgo > gate.maxGapDays) return false;
  if (gate.completionRateMinimum !== undefined) {
    const window = gate.completionRateWindowWeeks ?? 26;
    const rate = await Promise.resolve(s.completionRateProvider(window));
    if (rate < gate.completionRateMinimum) return false;
  }
  return true;
}

// Highest rung EARNED, evaluated SEQUENTIALLY — no skipping. Mirror of the
// client `RankService._qualifiedRankCode` (2026-05-31, diagnose b9f4d2, ADR
// rank-sequential). Walk from the bottom; advance only while each successive
// rung's gate passes; STOP at the first failure. The deployment-gated PO/CPO
// rungs cannot be leap-frogged by an officer-track completion-rate qualifier.
// (Pre-fix this picked the highest INDEPENDENTLY-qualifying rung.)
export async function highestQualified(s: EvalState): Promise<RankLadderEntry> {
  let winner = kRankLadder[0]; // SD2 — ordinal 0, empty gate
  for (let i = 1; i < kRankLadder.length; i++) {
    const r = kRankLadder[i];
    if (await qualifies(r.code, s)) {
      winner = r;
    } else {
      break; // sequential: a failed gate blocks every rung above it
    }
  }
  return winner;
}

/**
 * The workout count the rank rule states: the STORED `user_progress.total_workouts_done` (rule 25, OI-605). Port of
 * the app's `RankService.totalWorkoutsDone()` (lib/core/services/rank_service.dart): a stored number of any kind
 * truncated to an integer, anything else 0. Never a recount of log dates: the app, the coach's `getPromotionStatus`
 * and the promotion message all state the stored number, and the weekly recalc keeps it at or above the distinct-day
 * count (`mergeMonotonicTotal`). Fixture shared with the Dart test: `_shared/testdata/stored_total_workouts_fixture.json`.
 */
export function storedTotalWorkouts(v: unknown): number {
  if (typeof v !== "number" || !Number.isFinite(v)) return 0;
  const t = Math.trunc(v);
  return t === 0 ? 0 : t; // never -0
}

// The floor rung (ordinal 0) every account holds from sign-up (diagnose
// 8b1f3d). Written to rank_promotions as history, never announced: no
// ceremony row, no coach message, no push. Mirrors `isFloorRank` in
// lib/core/services/rank_ladder_data.dart; the trigger migration's
// WHEN (NEW.rank_code <> '<floor>') literal is pinned equal to both.
export function isFloorRank(code: string | null | undefined): boolean {
  return code != null && code === kRankLadder[0].code;
}

// OI-615: the ONE server reader of a rank's display name (the ladder's `displayName`, which
// supabase/functions/_shared/testdata/rank_ladder_fixture.json pins to the app's kRankLadder). An
// unknown code reads as the code itself. ceremony_text.ts and proactive-coach-promotion/congrats.ts
// each held a hand copy of these names before.
export function rankDisplayName(code: string): string {
  return kRankLadder.find((e) => e.code === code)?.displayName ?? code;
}

export function ranksUpTo(code: string): RankLadderEntry[] {
  const target = kRankLadder.find((r) => r.code === code);
  if (!target) return [kRankLadder[0]];
  return kRankLadder.filter((r) => r.ordinal <= target.ordinal);
}

// ---------------------------------------------------------------------------------------------------------------------
// OI-538 Landing 4b-i (plan docs/plans/2026-12-01-coach-parity-l4.md "4b"): the app's rank inputs, ported.
// Completion is no longer read here: the cron reads 4c's `schedule_completion.ts` (the app's week rows) and passes a
// provider. Fixtures shared with the Dart tests: `testdata/rank_gap_fixture.json`, `testdata/rank_weeks_fixture.json`.
// ---------------------------------------------------------------------------------------------------------------------

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;
const DAY_MS = 24 * 3600 * 1000;

/** Milliseconds at UTC midnight of a real calendar date key, else null (`2026-02-30` is not a day). */
function utcMidnightOfKey(key: string): number | null {
  if (!DATE_KEY.test(key)) return null;
  const y = Number(key.slice(0, 4));
  const m = Number(key.slice(5, 7));
  const d = Number(key.slice(8, 10));
  const t = Date.UTC(y, m - 1, d);
  const back = new Date(t);
  // Date.UTC rolls an impossible day over (02-30 -> 03-02): a real day reads back unchanged.
  return back.getUTCFullYear() === y && back.getUTCMonth() === m - 1 && back.getUTCDate() === d ? t : null;
}

/**
 * Ruling (e): whole IST days from the last workout day to today, both IST date keys (`YYYY-MM-DD`). Null when the
 * last day is absent, not exactly a date key, not a real day, or after today: null PASSES the MCPO gap gate. Twin of
 * the Dart `daysSinceLastWorkoutIst` (lib/core/services/rank_rules.dart).
 */
export function daysSinceLastWorkoutIst(lastKey: unknown, todayKey: string): number | null {
  if (typeof lastKey !== "string") return null;
  const last = utcMidnightOfKey(lastKey);
  const today = utcMidnightOfKey(todayKey);
  if (last === null || today === null || last > today) return null;
  return Math.round((today - last) / DAY_MS);
}

/**
 * A stored timestamptz as PostgREST returns it, in the forms Dart `DateTime.tryParse` accepts for one: a `T` or a
 * space, optional seconds and fraction, and a zone (`Z`, `+HH`, `+HHMM`, `+HH:MM`). Without a zone, or not a real
 * date and time, it is rejected (Dart would read a zoneless string as device-local time and roll an impossible day
 * over; neither comes from a timestamptz).
 */
const STAMP =
  /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:[.,](\d{1,9}))?)?\s?(Z|z|[+-]\d{2}(?::?\d{2})?)$/;

/** Epoch milliseconds of a stored timestamptz, or null when the form is not one `STAMP` accepts. */
export function parseStampMs(v: unknown): number | null {
  if (typeof v !== "string") return null;
  // No trim: Dart `DateTime.tryParse` reads a padded stamp as null, so the app treats it as absent and writes
  // nothing; trimming here would let the cron count weeks the app never would (B-pass 4b-i, seat A F2).
  const m = STAMP.exec(v);
  if (!m) return null;
  const [, y, mo, d, h, mi, s, frac, zone] = m;
  if (utcMidnightOfKey(`${y}-${mo}-${d}`) === null) return null;
  if (Number(h) > 23 || Number(mi) > 59 || Number(s ?? "0") > 59) return null;
  const ms = frac ? Math.floor(Number(`0.${frac}`) * 1000) : 0;
  let offsetMin = 0;
  if (zone !== "Z" && zone !== "z") {
    const sign = zone[0] === "-" ? -1 : 1;
    const digits = zone.slice(1).replace(":", "");
    const oh = Number(digits.slice(0, 2));
    const om = digits.length > 2 ? Number(digits.slice(2, 4)) : 0;
    if (om > 59) return null;
    offsetMin = sign * (oh * 60 + om);
  }
  const t = Date.UTC(Number(y), Number(mo) - 1, Number(d), Number(h), Number(mi), Number(s ?? "0"), ms);
  return t - offsetMin * 60 * 1000;
}

/**
 * Decision 2: whole days of service, counted from the onboarding stamp (`user_profile.onboarding_completed_at`),
 * floor((now - stamp) / 24 h), a future stamp = 0. Twin of the Dart `rankServiceDaysOf`.
 * - stamp present and readable -> from it;
 * - stamp ABSENT (null / undefined / empty) -> from `users.created_at` (today's rule; the one stated case where the
 *   cron can be louder than the app, which never writes a promotion without the stamp);
 * - stamp PRESENT but not readable -> null (not eligible: never promote on a value the app would not read);
 * - no readable base at all -> null.
 */
export function rankServiceDaysOf(onboardingAt: unknown, createdAt: unknown, nowMs: number): number | null {
  const absent = onboardingAt === null || onboardingAt === undefined || onboardingAt === "";
  const base = absent ? parseStampMs(createdAt) : parseStampMs(onboardingAt);
  if (base === null || !Number.isFinite(nowMs)) return null;
  return Math.max(0, Math.floor((nowMs - base) / DAY_MS));
}

/** Weeks of service from `rankServiceDaysOf` (days ~/ 7), or null. */
export function rankServiceWeeksOf(onboardingAt: unknown, createdAt: unknown, nowMs: number): number | null {
  const days = rankServiceDaysOf(onboardingAt, createdAt, nowMs);
  return days === null ? null : Math.floor(days / 7);
}

/// Kill switch for the blank-day rule: env DISABLE_LAPSE_GAP_POLICY=true (mirrors the client's configBox
/// `disable_lapse_gap_policy`). Passed by the cron as `schedule_completion.ts`'s `lapseGap` argument.
export function lapseGapPolicyOn(): boolean {
  return Deno.env.get('DISABLE_LAPSE_GAP_POLICY') !== 'true';
}

// OPT-E — pure grouping helpers for evaluate-rank-promotions' batch pre-fetch
// (one .in("user_id", allIds) call per table instead of one query per user per
// cron tick). Kept here rather than in index.ts so they're importable in a Deno
// test without triggering index.ts's module-level `serve()` (which binds a port
// on import). Each takes the raw rows from a `.in()` select and groups them by
// user_id — the actual `.in()` fetch + its error handling stays in index.ts
// (batch-read-in-a-whole-batch-cron → throw, per Unit C §2.24 precedent).

/** user_progress rows keyed by user_id. UNIQUE(user_id) at the DB level
 *  (migration 001) guarantees at most one row per key — no last-write-wins risk. */
export function buildUserProgressMap(
  rows: Array<Record<string, unknown>>,
): Map<string, Record<string, unknown>> {
  const map = new Map<string, Record<string, unknown>>();
  for (const row of rows) {
    map.set(row.user_id as string, row);
  }
  return map;
}

/** Already-earned rank codes per user, from rank_promotions (one row per
 *  earned (user_id, rank_code) pair — UNIQUE(user_id, rank_code), migration 039). */
export function buildRankPromotionsMap(
  rows: Array<Record<string, unknown>>,
): Map<string, Set<string>> {
  const map = new Map<string, Set<string>>();
  for (const row of rows) {
    const uid = row.user_id as string;
    if (!map.has(uid)) map.set(uid, new Set());
    map.get(uid)!.add(row.rank_code as string);
  }
  return map;
}

/** user_profile.current_rank_code per user. UNIQUE(user_id) (migration 001)
 *  guarantees at most one row per key. */
export function buildCurrentRankMap(
  rows: Array<Record<string, unknown>>,
): Map<string, string | null> {
  const map = new Map<string, string | null>();
  for (const row of rows) {
    map.set(row.user_id as string, (row.current_rank_code as string | null) ?? null);
  }
  return map;
}
