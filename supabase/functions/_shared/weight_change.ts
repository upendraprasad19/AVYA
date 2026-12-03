/**
 * The app's ONE weight-change rule, server port (OI-538 Landing 4e-ii-a2-i; founder ruling (c): one rule for the
 * coach, the server and the app). Ports of lib/core/utils/weight_change.dart `weighIns`, `weightChangeOver` and
 * `weightChangeText` (Nutrition History's monthly rows compute it there), held to the same answers by the shared
 * fixture `_shared/testdata/weight_change_fixture.json` (also read by test/contracts/weight_change_rule_parity_test.dart).
 *
 * Stated differences (the app never stores these): the Dart day check accepts a year 0-99 and a signed part
 * (`int.tryParse`), the TS one (`isRealCalendarDate`) does not; the Dart list (`weightEntriesOf`) keeps a NaN or
 * Infinity `num`, this port drops any weight that is not a finite number > 0 (a server row is not pre-filtered).
 */
import { isRealCalendarDate } from "./tools/iso_date.ts";

export type WeighIn = [day: string, kg: number];
export interface WeightChange {
  change: number;
  /** The full day key (10 chars) of the last weigh-in BEFORE the period, or null (first to last inside). */
  anchorKey: string | null;
  /** The day the change is measured from: the anchor, else the first weigh-in inside the period (4e-ii-a2-ii-a). */
  fromKey: string;
}

/**
 * One weigh-in per day, sorted by day: a string date whose first 10 chars are a real calendar day (the rest is
 * ignored), a weight that is a finite number > 0; same day: the last in input order wins.
 */
export function weighIns(rows: Iterable<{ date?: unknown; weight_kg?: unknown }>): WeighIn[] {
  const byDay = new Map<string, number>();
  for (const r of rows) {
    const date = r?.date;
    const kg = r?.weight_kg;
    if (typeof date !== "string" || date.length < 10) continue;
    const day = date.slice(0, 10);
    if (!isRealCalendarDate(day)) continue;
    if (typeof kg !== "number" || !Number.isFinite(kg) || kg <= 0) continue;
    byDay.set(day, kg); // a later row of the same day replaces it
  }
  return [...byDay.keys()].sort().map((k) => [k, byDay.get(k)!] as WeighIn);
}

/**
 * The change over the weigh-ins whose key's first `keyLength` chars lie in [from, to] (10 = days, 7 = months): none
 * inside -> null; an anchor (the last weigh-in before `from`, any age) -> the last inside minus the anchor; no anchor
 * -> the last inside minus the first when at least two are inside, else null.
 */
export function weightChangeOver(
  ins: WeighIn[],
  from: string,
  to: string,
  keyLength: number,
): WeightChange | null {
  const inside = ins.filter(([k]) => k.slice(0, keyLength) >= from && k.slice(0, keyLength) <= to);
  if (inside.length === 0) return null;
  let anchor: WeighIn | null = null;
  for (const e of ins) if (e[0].slice(0, keyLength) < from) anchor = e;
  if (anchor === null) {
    return inside.length >= 2
      ? { change: inside[inside.length - 1][1] - inside[0][1], anchorKey: null, fromKey: inside[0][0] }
      : null;
  }
  return { change: inside[inside.length - 1][1] - anchor[1], anchorKey: anchor[0], fromKey: anchor[0] };
}

/** The app's rounding: one decimal, half away from zero (Dart `(x * 10).round() / 10`); never -0. */
export function roundChange(x: number): number {
  const r = Math.sign(x) * Math.round(Math.abs(x) * 10) / 10;
  return r === 0 ? 0 : r;
}

/** "+1.2 kg", "−0.4 kg", "0.0 kg" (never a signed zero), or "—" for null: the app's `weightChangeText`. */
export function weightChangeText(x: number | null): string {
  if (x === null) return "—";
  const r = roundChange(x);
  if (r === 0) return "0.0 kg";
  return `${r > 0 ? "+" : "−"}${Math.abs(r).toFixed(1)} kg`;
}
