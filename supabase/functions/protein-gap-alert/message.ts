import { type FoodTypeKey, normalizeFoodType } from "../_shared/food_types.ts";
import { dayTargetOf, historyAsOf, mealEntriesOfCloudRows, parseTargetHistory } from "../_shared/on_target.ts";

/**
 * The quick fix by food type (diet plan Unit 2b, 2026-11-14, plan
 * diet-food-type-server §2.3). `diet` is user_profile.diet_preference in ANY
 * spelling (onboarding's old 'veg', Edit Profile's 'vegetarian' / 'keto',
 * the canonical five keys); it is read through the ONE normaliser
 * (_shared/food_types.ts): null / '' / keto -> non_veg, an unknown value ->
 * veg. Bands: >= 40 g, >= 20 g, else. Each new cell covers its band's lower
 * bound; the veg and non-veg cells are unchanged copy.
 */
const QUICK_FIX: Record<FoodTypeKey, [string, string, string]> = {
  veg: [
    "200g paneer + a glass of milk.",
    "100g paneer or a scoop of whey.",
    "a glass of milk + 30g almonds.",
  ],
  eggetarian: [
    "4 boiled eggs + 100g paneer.",
    "3 boiled eggs + a glass of milk.",
    "2 boiled eggs.",
  ],
  pescatarian: [
    "200g fish (rohu, tuna) or 3 boiled eggs + a glass of milk.",
    "100g fish + a glass of milk.",
    "2 boiled eggs.",
  ],
  vegan: [
    "200g firm tofu + a cup of soy milk, or 50g dry soya chunks.",
    "50g dry soya chunks or a cup of roasted chana.",
    "30g roasted peanuts + a cup of soy milk.",
  ],
  non_veg: [
    "150g chicken breast or 4 boiled eggs.",
    "100g chicken or 3 boiled eggs.",
    "2 boiled eggs.",
  ],
};

export function pickQuickFix(gap: number, diet: string | null): string {
  const row = QUICK_FIX[normalizeFoodType(diet)];
  const cell = gap >= 40 ? row[0] : gap >= 20 ? row[1] : row[2];
  return `Quick fix: ${cell}`;
}

export function buildProteinGapMessage(firstName: string | null, gap: number, diet: string | null): string {
  const quickFix = pickQuickFix(gap, diet);
  const greeting = firstName ? `${firstName} — ` : "";
  return `${greeting}${gap}g short on protein today. ${quickFix} Want a dinner suggestion?`;
}

/**
 * Founder decision 4 (2026-12-01, OI-538 Landing 4c): the 8 pm protein push goes to a PRO user whose protein so far
 * today is under 80 % of the day's target (was 60 %). At or over the bar = on track. A target that is not a positive
 * number never asks for a push (the handler counts it as no target first).
 */
export const IN_DAY_PROTEIN_BAR = 0.8;

export function proteinGapNeeded(consumed: number, target: number): boolean {
  if (!(target > 0) || !Number.isFinite(target)) return false;
  return consumed / target < IN_DAY_PROTEIN_BAR;
}

/**
 * Today's protein per user as the app counts it (B-pass seat B F6): the restore's admitted slot rows, its clamp and
 * rounding and its one-copy-per-entry rule (`mealEntriesOfCloudRows`), never a raw `total_protein` sum (a stale or
 * duplicate copy would count twice). `rows` carry `user_id` plus the restore's fields.
 */
export function todayProteinByUser(rows: ReadonlyArray<Record<string, unknown>>, todayIST: string): Map<string, number> {
  const byUser = new Map<string, Record<string, unknown>[]>();
  for (const r of rows) {
    if (typeof r.user_id !== "string") continue;
    (byUser.get(r.user_id) ?? byUser.set(r.user_id, []).get(r.user_id)!).push(r);
  }
  const out = new Map<string, number>();
  for (const [u, rs] of byUser) {
    let p = 0;
    for (const e of mealEntriesOfCloudRows(rs)) if (e.date === todayIST) p += e.protein;
    out.set(u, p);
  }
  return out;
}

/**
 * Today's protein target as the app's history judges today (decision D-4): the `target_history` entry in force today
 * (`dayTargetOf`); null when there is none (no push: quieter, never a guessed target). A zero target is none.
 */
export function proteinTargetOf(targetHistory: unknown, todayIST: string): number | null {
  const t = dayTargetOf(todayIST, historyAsOf(parseTargetHistory(targetHistory), todayIST));
  return t !== null && t.protein > 0 ? t.protein : null;
}

/**
 * The per-user decision of one run (hermes 4c: the handler's own arithmetic was unpinned). `consumed` is the
 * user's entry in `todayProteinByUser`, absent when the user logged nothing today (that is 0 g, so a user with a
 * target and no meal is pushed, as the app's rule says). `gap` is the grams short, rounded.
 */
export type ProteinGapDecision =
  | { kind: "no_target" }
  | { kind: "on_track" }
  | { kind: "send"; target: number; consumed: number; gap: number };

export function proteinGapDecisionOf(
  targetHistory: unknown,
  consumed: number | undefined,
  todayIST: string,
): ProteinGapDecision {
  const target = proteinTargetOf(targetHistory, todayIST);
  if (target === null) return { kind: "no_target" };
  const c = consumed ?? 0;
  if (!proteinGapNeeded(c, target)) return { kind: "on_track" };
  return { kind: "send", target, consumed: c, gap: Math.round(target - c) };
}
