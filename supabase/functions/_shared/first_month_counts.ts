/**
 * First month 6: who comes back after signing up, in the founder's 08:00 digest
 * (docs/plans/2026-12-29-first-month-6-who-comes-back.md). The counting is the database's
 * (`founder_first_month_counts`, without the marked `test_accounts`); here is only what it says. Counts alone: no name,
 * no id and never a person's own words.
 */

const COUNTS = [
  "joined", "signed_up", "older_app", "time_set", "push_on", "first_workout", "first_meal", "fortnight", "three_workouts",
  "next_unknown", "month_unknown", "marked",
] as const;
/** Null while the record of opened days is too young to say. */
const MAYBE = ["next_day", "month_joined", "month_here"] as const;

export type FirstMonthCounts =
  & Record<typeof COUNTS[number], number>
  & Record<typeof MAYBE[number], number | null>
  & { missed: Record<string, number> };

/** The answers of the missed-workout card, as its buttons say them. */
const MISSED: ReadonlyArray<[string, string]> = [
  ["no_time", "No time"], ["too_tired", "Too tired"], ["forgot", "Forgot"], ["no_gym", "No gym"], ["sick", "Sick"],
  ["hurt", "Hurt"], ["other", "Other"],
];

const isCount = (v: unknown): v is number => typeof v === "number" && Number.isInteger(v) && v >= 0;

/** Throws unless every number is there: a gap is unreadable, never zero. */
export function firstMonthCountsOf(raw: unknown): FirstMonthCounts {
  const o = (raw ?? {}) as Record<string, unknown>;
  for (const k of COUNTS) if (!isCount(o[k])) throw new Error(`no count: ${k}`);
  for (const k of MAYBE) if (o[k] !== null && !isCount(o[k])) throw new Error(`no count: ${k}`);
  if (o.missed === null || typeof o.missed !== "object" || !Object.values(o.missed).every(isCount)) {
    throw new Error("no count: missed");
  }
  return o as FirstMonthCounts;
}

const unknown = (n: number) => n > 0 ? ` (${n} not known: older app)` : "";

export function firstMonthLines(c: FirstMonthCounts): string[] {
  const week = [
    `Joined last week: ${c.joined}.`,
    ...(c.next_day === null ? [] : [`Back next day: ${c.next_day}${unknown(c.next_unknown)}.`]),
    `First workout: ${c.first_workout}.`,
  ];
  return [
    week.join(" "),
    ...(c.month_joined === null || c.month_here === null
      ? []
      : [`Joined 4 weeks ago: ${c.month_joined}. Still here: ${c.month_here}${unknown(c.month_unknown)}.`]),
    "Of those who joined last week:",
    `finished sign-up ${c.signed_up} · set a workout time ${c.time_set} · allowed notifications ${c.push_on} · ` +
    `first workout ${c.first_workout} · first meal ${c.first_meal}`,
    ...(c.older_app > 0 ? [`(${c.older_app} on an older app: time and notifications not known)`] : []),
    `3 workouts in 14 days: ${c.three_workouts} of ${c.fortnight} who joined 2 to 3 weeks ago`,
    `Missed, last 7 days: ${MISSED.map(([k, label]) => `${label} ${c.missed[k] ?? 0}`).join(", ")}.`,
    ...(c.marked === 0 ? ["No test account is marked: testers are counted too."] : []),
  ];
}
