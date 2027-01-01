/**
 * The app's one weight trend, server port (AS6d-1, OI-300): lib/core/utils/weight_trend.dart `weightTrend` and
 * `weightMovementOf`, without the error of the rate and the `high` grade, which nobody asks for here. The user's last
 * two weeks against the two before, by medians. Held to the same answers by
 * `_shared/testdata/review_safety_fixture.json`.
 */
import { roundHalfAwayFromZero } from "./target_reached.ts";
import { isRealCalendarDate } from "./tools/iso_date.ts";
import type { WeighIn } from "./weight_change.ts";

/** The window in days, today included. */
export const TREND_WINDOW_DAYS = 28;
const MIN_WINDOW_DAYS = 14;
const MIN_DAYS_PER_HALF = 2;
const USABLE_DAYS_PER_HALF = 4;
const MIN_CENTRE_GAP_DAYS = 10;
const MAX_LAST_WEIGH_IN_AGE_DAYS = 7;
const FLOOR_KG_PER_WEEK = 0.1;
const MAX_SHARE_PER_WEEK = 0.015;

export interface WeightTrend {
  usable: boolean;
  /** Below 0 when the user is losing, to 3 decimals. */
  kgPerWeek: number;
  /** The trend line's weight today, never outside the later half's weights. */
  nowKg: number;
}
export type WeightMovement = "unknown" | "fastDown" | "fastUp" | "steady" | "down" | "up";

/** Days since 1970 of a real day key. */
export const dayNumber = (key: string): number => Date.parse(`${key}T00:00:00Z`) / 86_400_000;

export function median(values: number[]): number {
  const s = [...values].sort((a, b) => a - b); // without a comparator 100 sorts before 95
  const mid = Math.floor(s.length / 2);
  return s.length % 2 === 1 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

/** `ins` is `weighIns`' output (one entry a day); `since` = the day the goal last changed. Null = no rate at all. */
export function weightTrend(ins: WeighIn[], today: string, since: string | null = null): WeightTrend | null {
  const end = dayNumber(today);
  let start = end - (TREND_WINDOW_DAYS - 1);
  if (since !== null && isRealCalendarDate(since)) start = Math.max(start, dayNumber(since));
  const length = end - start + 1;
  if (length < MIN_WINDOW_DAYS) return null;
  const half = Math.floor(length / 2);
  const all = ins.map(([k, kg]) => ({ d: dayNumber(k) - start, kg }));
  const early = all.filter((e) => e.d >= 0 && e.d < half);
  const late = all.filter((e) => e.d >= half && e.d < length);
  if (early.length < MIN_DAYS_PER_HALF || late.length < MIN_DAYS_PER_HALF) return null;

  const lateCentre = median(late.map((e) => e.d));
  const gap = lateCentre - median(early.map((e) => e.d));
  const lateMid = median(late.map((e) => e.kg));
  const kgPerWeek = roundHalfAwayFromZero((lateMid - median(early.map((e) => e.kg))) / (gap / 7) * 1000) / 1000 || 0; // never -0
  const projected = lateMid + kgPerWeek * (length - 1 - lateCentre) / 7;
  const nowKg = Math.min(Math.max(projected, Math.min(...late.map((e) => e.kg))), Math.max(...late.map((e) => e.kg)));
  const lastAge = length - 1 - Math.max(...late.map((e) => e.d));
  return {
    usable: Math.min(early.length, late.length) >= USABLE_DAYS_PER_HALF && gap >= MIN_CENTRE_GAP_DAYS &&
      lastAge <= MAX_LAST_WEIGH_IN_AGE_DAYS,
    kgPerWeek,
    nowKg,
  };
}

/** What the rate is called, whatever the goal. */
export function weightMovementOf(t: WeightTrend | null): WeightMovement {
  if (t === null || !t.usable) return "unknown";
  if (Math.abs(t.kgPerWeek) > t.nowKg * MAX_SHARE_PER_WEEK) return t.kgPerWeek < 0 ? "fastDown" : "fastUp";
  if (Math.abs(t.kgPerWeek) <= FLOOR_KG_PER_WEEK) return "steady";
  return t.kgPerWeek < 0 ? "down" : "up";
}
