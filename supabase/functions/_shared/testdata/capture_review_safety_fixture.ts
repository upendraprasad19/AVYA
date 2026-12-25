/**
 * Writes review_safety_fixture.json: the cases the Progress Review's safety rule is held to by both languages
 * (`_shared/review_safety_test.ts`, test/contracts/review_safety_parity_test.dart). It imports NOTHING from the rule:
 * the expected flags are written out here, and a weight at the underweight line is the rule's own arithmetic in its own
 * order (18.5 * h * h), which JSON carries to the last digit.
 *
 *   ~/.deno/bin/deno run --allow-write=supabase/functions/_shared/testdata supabase/functions/_shared/testdata/capture_review_safety_fixture.ts
 *
 * `review_safety_test.ts` checks that `buildFixture()` equals the committed file, so a hand edit of the JSON fails.
 */
import { addDaysToKey } from "../schedule_rows.ts";

const TODAY = "2026-12-24";
/** The day key `n` days before TODAY (below 0 = after it). */
const ago = (n: number): string => addDaysToKey(TODAY, -n);
const line = (cm: number): number => 18.5 * (cm / 100) * (cm / 100);

type Weigh = [string, unknown];
interface Case {
  name: string;
  profile: Record<string, unknown>;
  weigh: Weigh[];
  since: string | null;
  expected: string[];
}

/** An adult of 170 cm and 80 kg who wants to lose: nothing speaks against anything. */
const ADULT = { date_of_birth: "1996-05-01", height_cm: 170, current_weight_kg: 80, target_weight_kg: 72, primary_goal: "lose_fat" };

export function buildFixture() {
  const cases: Case[] = [];
  const c = (name: string, over: Record<string, unknown>, weigh: Weigh[], expected: string[], since: string | null = null) =>
    cases.push({ name, profile: { ...ADULT, ...over }, weigh, since, expected });

  c("nothing to say", {}, [], []);

  // Age.
  c("18 today", { date_of_birth: "2008-12-24" }, [], []);
  c("18 tomorrow", { date_of_birth: "2008-12-25" }, [], ["minor"]);
  c("18 yesterday", { date_of_birth: "2008-12-23" }, [], []);
  c("a time behind the date", { date_of_birth: "2008-12-25T00:00:00.000" }, [], ["minor"]);
  c("a time behind the date, after a space", { date_of_birth: "2008-12-25 00:00:00" }, [], ["minor"]);
  c("spaces round the date", { date_of_birth: " 1996-05-01 " }, [], []);
  c("born today", { date_of_birth: TODAY }, [], ["minor"]);
  for (
    const [what, dob] of [
      ["none", null], ["blank", ""], ["no text", 19960501], ["no such day", "1995-02-29"], ["no such month", "1995-13-01"],
      ["the other way round", "01-05-1996"], ["a letter behind it", "1996-05-01x"], ["tomorrow", ago(-1)],
      ["120 years ago", "1906-12-24"], ["the first century", "0050-01-01"],
    ] as [string, unknown][]
  ) c(`date of birth: ${what}`, { date_of_birth: dob }, [], ["age_unknown"]);
  c("119 years old", { date_of_birth: "1906-12-25" }, [], []);
  c("a minor without a height", { date_of_birth: "2010-01-01", height_cm: null }, [], ["minor", "safety_unknown"]);
  c("no date of birth and no height", { date_of_birth: null, height_cm: null }, [], ["age_unknown", "safety_unknown"]);

  // Height and weight.
  for (const cm of [99, 99.9, 250.1, 251, 0, -170, null, "170"]) {
    c(`height ${JSON.stringify(cm)}`, { height_cm: cm }, [], ["safety_unknown"]);
  }
  c("height 100", { height_cm: 100 }, [], []);
  c("height 250, underweight at 80 kg", { height_cm: 250, target_weight_kg: null }, [], ["underweight_now"]);
  for (const kg of [null, 0, -80, "80"]) c(`profile weight ${JSON.stringify(kg)}, no weigh-in`, { current_weight_kg: kg }, [], ["safety_unknown"]);
  c("no profile weight, a weigh-in", { current_weight_kg: null }, [[ago(3), 80]], []);
  for (const cm of [102, 151, 163, 170, 170.5, 188]) {
    const at = { height_cm: cm, target_weight_kg: null };
    c(`at the line, ${cm} cm`, { ...at, current_weight_kg: line(cm) }, [], []);
    c(`a hair under the line, ${cm} cm`, { ...at, current_weight_kg: line(cm) - 1e-9 }, [], ["underweight_now"]);
  }

  // Which weight counts.
  const thin = 50; // 170 cm: the line is 53.465
  c("the last weigh-in, not the profile", { current_weight_kg: 80 }, [[ago(30), 81], [ago(20), thin]], ["underweight_now"]);
  c("the last weigh-in, not the profile, the other way", { current_weight_kg: thin }, [[ago(20), 80]], []);
  c("a weigh-in 27 days old counts", { current_weight_kg: thin }, [[ago(27), 80]], []);
  c("a weigh-in 28 days old does not", { current_weight_kg: thin }, [[ago(28), 80]], ["underweight_now"]);
  c("a weigh-in 28 days old does not, with no profile weight either", { current_weight_kg: null }, [[ago(28), 80]], ["safety_unknown"]);
  c("a weigh-in of tomorrow does not count", { current_weight_kg: thin }, [[ago(-1), 80]], ["underweight_now"]);
  c("a weigh-in of today counts", { current_weight_kg: thin }, [[ago(0), 80]], []);
  c("two on one day: the last one", {}, [[ago(2), 80], [ago(2), thin]], ["underweight_now"]);
  c("a weigh-in that is no weight is none", { current_weight_kg: thin }, [[ago(2), 80], [ago(1), "80"], [ago(0), 0]], []);

  // The target weight.
  for (
    const [goal, flagged] of [
      ["lose_fat", true], ["general_fitness", true], ["recompose", true], [null, true], ["", true], ["lose_weight", true],
      [7, true], ["build_muscle", false], ["strength", false],
    ] as [unknown, boolean][]
  ) {
    c(`an underweight target, goal ${JSON.stringify(goal)}`, { target_weight_kg: thin, primary_goal: goal }, [], flagged ? ["underweight_target"] : []);
  }
  c("a target at the line", { target_weight_kg: line(170) }, [], []);
  c("a target a hair under the line", { target_weight_kg: line(170) - 1e-9 }, [], ["underweight_target"]);
  for (const t of [null, 0, -50, "50"]) c(`target ${JSON.stringify(t)}`, { target_weight_kg: t }, [], []);
  c("an underweight target, without a height", { target_weight_kg: thin, height_cm: null }, [], ["safety_unknown"]);
  c("everything at once", { date_of_birth: "2010-01-01", current_weight_kg: thin, target_weight_kg: 45 }, [], [
    "minor", "underweight_now", "underweight_target",
  ]);

  return { today: TODAY, cases, trends: trends(), days: DAYS };
}

/**
 * `goal_changed_at` and its IST day, null = none can be read. No text without a zone is here: the column always writes
 * one, and the app reads such a text (the coach's old line wrote it) in the phone's own time.
 */
const DAYS: [unknown, string | null][] = [
  ["2026-12-24T04:30:00+00:00", "2026-12-24"],
  ["2026-12-24T04:30:00Z", "2026-12-24"],
  ["2026-12-24T04:30:00.123456+00:00", "2026-12-24"],
  ["2026-12-23T18:29:59+00:00", "2026-12-23"],
  ["2026-12-23T18:30:00+00:00", "2026-12-24"],
  ["2026-12-24T01:00:00+05:30", "2026-12-24"],
  ["2026-12-31T20:00:00+00:00", "2027-01-01"],
  ["2027-12-24T04:30:00+00:00", "2027-12-24"], // a wrong clock's: the rule sets it aside, not the reader
  ["9998-12-31T23:59:59+00:00", "9999-01-01"],
  ["9999-01-01T00:00:00+00:00", null],
  ["2026-12-24", null],
  ["not a time at all", null],
  ["", null],
  [null, null],
  [5, null],
];

interface Trend {
  name: string;
  weigh: [string, number][];
  since: string | null;
  /** null = no rate at all. */
  kgPerWeek: number | null;
  movement: string;
  /** Whether `rapid_loss` stands for an adult with these weigh-ins. */
  rapidLoss: boolean;
}

function trends(): Trend[] {
  const out: Trend[] = [];
  const t = (name: string, weigh: [string, number][], kgPerWeek: number | null, movement: string, rapidLoss: boolean, since: string | null = null) =>
    out.push({ name, weigh, since, kgPerWeek, movement, rapidLoss });
  /** `early` on days 25, 23, 21, 19 and `late` on days 11, 9, 7, 5 before today: 14 days between the middles. */
  const two = (early: number[], late: number[]): [string, number][] => [
    ...early.map((kg, i): [string, number] => [ago(25 - 2 * i), kg]),
    ...late.map((kg, i): [string, number] => [ago(11 - 2 * i), kg]),
  ];
  const same = (kg: number, n = 4) => Array<number>(n).fill(kg);

  t("no weigh-ins", [], null, "unknown", false);
  t("steady", two(same(80), same(80)), 0, "steady", false);
  t("0.1 kg a week is no movement", two(same(80.2), same(80)), -0.1, "steady", false);
  t("0.101 kg a week is one", two(same(80.202), same(80)), -0.101, "down", false);
  t("down", two(same(81.6), same(80)), -0.8, "down", false);
  t("up", two(same(80), same(81.6)), 0.8, "up", false);
  t("exactly 1.5% a week", two(same(82.4), same(80)), -1.2, "down", false);
  t("just over 1.5% a week", two(same(82.402), same(80)), -1.201, "fastDown", true);
  t("a fast gain", two(same(80), same(82.6)), 1.3, "fastUp", false);
  t("a rate half way between two thousandths goes away from zero", two(same(80.125), same(80)), -0.063, "steady", false);
  t("half way, up", two(same(80), same(80.125)), 0.063, "steady", false);
  t("weights of two and three digits", two([104, 103, 102, 101], [100, 99.5, 95, 99]), -1.625, "fastDown", true);
  t("the present weight stays inside the later half", two(same(82.4), [80, 80, 80, 80]), -1.2, "down", false);
  t("3 weigh-ins in a half: no usable trend", two(same(84), same(80)).slice(1), -2.154, "unknown", false);
  t("two on one day count once", [...two(same(84), same(80)).slice(1), [ago(5), 80]], -2.154, "unknown", false);
  t("the last weigh-in 7 days old", [
    [ago(27), 90], [ago(25), 90], [ago(23), 90], [ago(21), 90], [ago(13), 85], [ago(11), 85], [ago(9), 85], [ago(7), 85],
  ], -2.5, "fastDown", true);
  t("the last weigh-in 8 days old", [
    [ago(27), 90], [ago(25), 90], [ago(23), 90], [ago(21), 90], [ago(13), 85], [ago(11), 85], [ago(9), 85], [ago(8), 85],
  ], -2.5, "unknown", false);
  t("the halves' middles 9 days apart", [
    [ago(20), 84], [ago(19), 84], [ago(18), 84], [ago(17), 84], [ago(11), 80], [ago(10), 80], [ago(9), 80], [ago(7), 80],
  ], -3.111, "unknown", true);
  t("a weigh-in of tomorrow and one 28 days old are not in it", [[ago(28), 120], ...two(same(80), same(80)), [ago(-1), 40]], 0, "steady", false);
  // Gained until 21 days ago, changed the goal, and loses fast since then.
  const turned: [string, number][] = [
    [ago(27), 70], [ago(26), 70], [ago(25), 70], [ago(23), 70], [ago(20), 84], [ago(16), 84], [ago(14), 84], [ago(12), 84],
    [ago(8), 80], [ago(6), 80], [ago(4), 80], [ago(1), 80],
  ];
  t("the trend starts again at a goal change", turned, -2.8, "fastDown", true, ago(20));
  t("the same weigh-ins without the day of the change: missed (OI-306)", turned, 4.118, "fastUp", false);
  // 8.5 days between the middles: a rate, but no usable one.
  const short: [string, number][] = [13, 12, 11, 10, 5, 4, 2, 1].map((n) => [ago(n), n > 9 ? 82.4 : 80]);
  t("a goal change 13 days ago: just long enough", short, -1.976, "unknown", false, ago(13));
  t("a goal change 12 days ago: too short", short, null, "unknown", false, ago(12));
  t("a goal change today", two(same(82.402), same(80)), null, "unknown", false, ago(0));
  t("a goal change of tomorrow is a wrong clock's: the safety rule looks at all 28 days", two(same(82.402), same(80)), null, "unknown", true, ago(-1));
  t("a goal change on a day that is none: set aside", turned, 4.118, "fastUp", false, "2026-13-04");

  // The drop, for people who weigh themselves too seldom for a trend.
  const d = (name: string, weigh: [string, number][], flagged: boolean) => t(`drop: ${name}`, weigh, null, "unknown", flagged);
  d("exactly 3% in 10 days", [[ago(12), 100], [ago(2), 97]], false);
  d("just over 3% in 10 days", [[ago(12), 100], [ago(2), 96.9]], true);
  d("4 days apart", [[ago(6), 100], [ago(2), 95]], false);
  d("5 days apart", [[ago(7), 100], [ago(2), 95]], true);
  d("14 days apart", [[ago(16), 100], [ago(2), 95]], true);
  d("15 days apart", [[ago(17), 100], [ago(2), 95]], false);
  d("the last weigh-in 7 days old", [[ago(17), 100], [ago(7), 95]], true);
  d("the last weigh-in 8 days old", [[ago(18), 100], [ago(8), 95]], false);
  d("a gain", [[ago(12), 95], [ago(2), 100]], false);
  d("one weigh-in", [[ago(2), 95]], false);
  // Counted from the newest weigh-in, not from today.
  d("13 days before the newest, 20 before today", [[ago(20), 100], [ago(7), 95]], true);
  d("one day before the newest, 8 before today", [[ago(8), 100], [ago(7), 95]], false);
  // The middle one of the days before.
  const before = (kgs: number[], now: number): [string, number][] => [...kgs.map((kg, i): [string, number] => [ago(15 - 3 * i), kg]), [ago(2), now]];
  d("one heavy day before", before([104, 100, 100], 97.5), false);
  d("one light day before", before([100, 100, 90], 96.9), true);
  d("15 kg too much typed once", before([80, 95, 80], 79.5), false);
  d("two days before: their mean, 2.8% under", before([102, 98], 97.2), false);
  d("two days before: their mean, 3.1% under", before([102, 98], 96.9), true);
  d("10 kg too little typed today: flagged until the next weigh-in", before([80, 80], 70), true);
  return out;
}

if (import.meta.main) {
  await Deno.writeTextFile(new URL("./review_safety_fixture.json", import.meta.url), JSON.stringify(buildFixture(), null, 1) + "\n");
}
