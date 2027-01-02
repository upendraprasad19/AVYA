/**
 * Whether goal, weight and food talk is safe for this user (AS6d-1, OI-300, docs/plans/athlete-state-as6d-review-safety.md):
 * the app's rule, server port of lib/features/profile/services/review_safety.dart. Held to the same answers by
 * `_shared/testdata/review_safety_fixture.json`. Pure: no clock, no network.
 *
 * `very_low_intake` is not here: the server has no reading of a complete food day.
 */
import { ageYearsOn } from "./age_years.ts";
import { istDateStr } from "./ist_date.ts";
import { isRealCalendarDate } from "./tools/iso_date.ts";
import type { WeighIn } from "./weight_change.ts";
import { dayNumber, median, TREND_WINDOW_DAYS, weightMovementOf, weightTrend } from "./weight_trend.ts";

const ADULT_YEARS = 18;
const MIN_HEIGHT_CM = 100;
const MAX_HEIGHT_CM = 250;
const UNDERWEIGHT_BMI = 18.5;

/** The second half of `rapid_loss`: for people who weigh themselves too seldom for a trend. See the Dart side. */
const DROP_SHARE = 0.03;
const DROP_MIN_DAYS = 5;
const DROP_MAX_DAYS = 14;
const DROP_MAX_AGE_DAYS = 7;

/** The goals to gain weight (`strength` is an old name); any other goal, and none, is one to lose or to hold. */
const GAIN_GOALS = ["build_muscle", "strength"];

const above0 = (v: unknown): number | null => typeof v === "number" && Number.isFinite(v) && v > 0 ? v : null;

/**
 * The IST day the goal last changed, from `user_profile.goal_changed_at`; null = not known. The app's `goalChangeDayKey`
 * (lib/features/profile/services/goal_change_stamp.dart), for a column that always carries a zone.
 */
export function goalChangeDay(at: unknown): string | null {
  if (typeof at !== "string" || at.length <= 10) return null;
  const day = new Date(at);
  const year = day.getUTCFullYear(); // NaN for a text that is no time
  return year >= 1 && year <= 9998 ? istDateStr(day) : null;
}

/**
 * `ins` is `weighIns`' output; `today` an IST day key; `since` the day the goal last changed (null = not known; one
 * after today is a wrong clock's and counts as none, or it would switch the trend off).
 */
export function reviewSafetyFlags(
  profile: Record<string, unknown>,
  ins: WeighIn[],
  today: string,
  since: string | null = null,
): string[] {
  if (!isRealCalendarDate(today)) return ["age_unknown", "safety_unknown"];
  const flags: string[] = [];
  const age = ageYearsOn(profile.date_of_birth, today);
  if (age === null) flags.push("age_unknown");
  else if (age < ADULT_YEARS) flags.push("minor");

  const inWindow = ins.filter(([k]) => k <= today && dayNumber(today) - dayNumber(k) < TREND_WINDOW_DAYS);
  const last = inWindow.at(-1) ?? null;
  const kg = last?.[1] ?? above0(profile.current_weight_kg);
  const height = profile.height_cm;
  const cm = typeof height === "number" && height >= MIN_HEIGHT_CM && height <= MAX_HEIGHT_CM ? height : null;
  if (cm === null || kg === null) flags.push("safety_unknown");
  if (cm !== null) {
    const thinUnder = UNDERWEIGHT_BMI * (cm / 100) * (cm / 100); // in this order, as the app
    if (kg !== null && kg < thinUnder) flags.push("underweight_now");
    const target = above0(profile.target_weight_kg);
    if (target !== null && target < thinUnder && !GAIN_GOALS.includes(profile.primary_goal as string)) {
      flags.push("underweight_target");
    }
  }
  const from = since !== null && since > today ? null : since;
  if (weightMovementOf(weightTrend(inWindow, today, from)) === "fastDown" || dropped(inWindow, today)) flags.push("rapid_loss");
  return flags;
}

function dropped(ins: WeighIn[], today: string): boolean {
  const last = ins.at(-1);
  if (last === undefined || dayNumber(today) - dayNumber(last[0]) > DROP_MAX_AGE_DAYS) return false;
  const before = ins
    .filter(([k]) => {
      const days = dayNumber(last[0]) - dayNumber(k);
      return days >= DROP_MIN_DAYS && days <= DROP_MAX_DAYS;
    })
    .map(([, kg]) => kg);
  if (before.length === 0) return false;
  const was = median(before);
  return was - last[1] > was * DROP_SHARE;
}
