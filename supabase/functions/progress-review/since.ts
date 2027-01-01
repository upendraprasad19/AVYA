/**
 * What is different now from an earlier review (AS6e-2a, OI-300; docs/plans/athlete-state-as6e2a-review-comparison.md).
 * Pure. A lift's own line in a review compares the last four weeks with the four before them; this looks further back.
 *
 * The lines are ours and stand in a table of their own: `parseRequest` takes every code of the CATALOGUE from the app.
 */
import { istDateStr } from "../_shared/ist_date.ts";
import { addDaysToKey } from "../_shared/schedule_rows.ts";
import { CATALOGUE, type Finding } from "./contract.ts";

/**
 * What a lift's own line compares: the last four weeks with the four before them (`kLiftHalfDays`; the shared file holds
 * the number for the app's test). A nearer review would have counted some of the same days.
 */
export const SINCE_MIN_DAYS = 56;
export const SINCE_MAX_DAYS = 370;
/** Fewer days of food more or less than this, out of 28, say nothing: one a week. */
export const SINCE_LOGGING_DAYS = 4;

/** The day of "that review" stands in the card's title. */
export const SINCE = {
  since_lift: "{{lift}}: {{before}} at that review, {{now}} now.",
  since_protein_enough: "On average, your days of food were short of protein at that review. Now they bring enough.",
  since_protein_short: "On average, your days of food brought enough protein at that review. Now they are short of it.",
  since_logging: "You logged more than a single meal on {{before_days}} of {{window_days}} days at that review, and on {{good_days}} now.",
} as const;
export type SinceCode = keyof typeof SINCE;

export interface Since {
  /** The IST day the earlier review was written. */
  day: string;
  lines: { code: SinceCode; text: string; values: Record<string, unknown> }[];
}

/** A stored review as the table holds it. What it was written from is read with care: an older version wrote it. */
export interface StoredReview {
  review: Record<string, unknown> | null;
  created_at: string;
}

type Fact = { code: string; values: Record<string, unknown> };
type Set = { kg: number; reps: number };

function factsOf(review: Record<string, unknown> | null): Fact[] {
  const findings = review?.findings;
  if (!Array.isArray(findings)) return [];
  return findings.filter((f) => typeof f?.code === "string" && typeof f.values === "object" && f.values !== null);
}

/** A set with repetitions: without them there is nothing to compare. */
function setOf(v: unknown): Set | null {
  const { kg, reps } = (v ?? {}) as Record<string, unknown>;
  return typeof kg === "number" && kg > 0 && typeof reps === "number" && reps > 0 ? { kg, reps } : null;
}

const same = (a: Set, b: Set | null) => a.kg === b?.kg && a.reps === b?.reps;
const nameOf = (f: Fact) => String(f.values.lift).toLowerCase();
const inGroup = (facts: Fact[], group: string) => facts.filter((f) => CATALOGUE[f.code]?.group === group);

function linesOf(then: Fact[], now: Fact[]): Since["lines"] {
  const lines: Since["lines"] = [];
  const add = (code: SinceCode, values: Record<string, unknown> = {}) => lines.push({ code, text: SINCE[code], values });

  for (const lift of inGroup(now, "lifts")) {
    const earlier = inGroup(then, "lifts").find((f) => nameOf(f) === nameOf(lift));
    const before = setOf(earlier?.values.to), to = setOf(lift.values.to);
    // What the lift's own line says already is not said again.
    if (!before || !to || same(before, to) || same(before, setOf(lift.values.from))) continue;
    add("since_lift", { lift: lift.values.lift, before, now: to });
  }

  const [ate, eats] = [then, now].map((facts) => inGroup(facts, "protein")[0]?.code);
  if (ate && eats && ate !== eats) add(eats === "protein_even" ? "since_protein_enough" : "since_protein_short");

  const [was, is] = [then, now].map((facts) => inGroup(facts, "logging")[0]?.values);
  if (
    was && is && typeof was.good_days === "number" && was.window_days === is.window_days &&
    Math.abs((is.good_days as number) - was.good_days) >= SINCE_LOGGING_DAYS
  ) {
    add("since_logging", { before_days: was.good_days, window_days: is.window_days, good_days: is.good_days });
  }
  return lines;
}

/**
 * [findings] of the review of [today] (the IST day) beside those of an [earlier] one: the oldest of the right age that
 * differs, so that the day it is compared with stays the same for as long as it can. Null when there is none.
 */
export function sinceOf(findings: Finding[], earlier: StoredReview[], today: string): Since | null {
  const [first, last] = [addDaysToKey(today, -SINCE_MAX_DAYS), addDaysToKey(today, -SINCE_MIN_DAYS)];
  for (const { review, created_at } of [...earlier].sort((a, b) => Date.parse(a.created_at) - Date.parse(b.created_at))) {
    const day = istDateStr(new Date(created_at));
    if (day < first || day > last) continue;
    const lines = linesOf(factsOf(review), findings);
    if (lines.length > 0) return { day, lines };
  }
  return null;
}
