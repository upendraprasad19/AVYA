// The six sections of a Progress Review (OI-793; docs/plans/progress-review-six-sections.md).
//   ~/.deno/bin/deno test --no-check --allow-all --node-modules-dir=none supabase/functions/progress-review/sections_test.ts
import { assert, assertEquals, assertMatch, assertStrictEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { composeReview, type Review } from "./compose.ts";
import { CATALOGUE, type Finding } from "./contract.ts";
import {
  composeSections,
  MAX_REVIEW_BYTES,
  MAX_SECTION_LINES,
  MISSING,
  MUSCLE_GROUPS,
  parseSections,
  SECTION_CATALOGUE,
  SECTION_IDS,
  type SectionLine,
  SECTIONS_WHEN_REDUCED,
  storedBytes,
  TAPE_SITES,
  withSections,
} from "./sections.ts";

const TODAY = "2026-12-24";
const FIXTURE = new URL("../_shared/testdata/progress_review_sections.json", import.meta.url);

export const VALID: Record<string, Record<string, unknown>> = {
  train_done: { done: 19, planned: 24, weeks: 8 },
  train_best_week: { monday: "2026-11-30", done: 4, planned: 4 },
  train_missed_day: { weekday: 5, missed: 5, planned: 8 },
  strength_lift: { lift: "Bench Press", from: { kg: 60, reps: 8 }, to: { kg: 65, reps: 8 }, record: 70, record_day: "2026-12-10" },
  muscle_sets: { groups: [{ group: "Chest", done: 11, planned: 12 }, { group: "Calves", done: 0, planned: 6 }] },
  muscle_behind: { group: "Calves", done: 2, planned: 6 },
  muscle_unknown: { sets: 9 },
  body_weight: { from_kg: 80.4, from_day: "2026-11-01", to_kg: 78.9, to_day: "2026-12-23" },
  body_fat: { percent: 22.5, day: "2026-12-03", source: "tape" },
  body_tape: { site: "waist", from_cm: 92.5, from_day: "2026-08-01", to_cm: 88, to_day: "2026-12-20" },
  body_photos: {
    then_id: "11111111-1111-4111-8111-111111111111",
    then_day: "2026-07-01",
    now_id: "22222222-2222-4222-8222-222222222222",
    now_day: "2026-12-20",
  },
  food_kcal: { kcal: 2010, full_days: 21, target_kcal: 2100 },
  food_protein: { grams: 104, target_grams: 120 },
  food_weekend: { weekday_kcal: 1950, weekend_kcal: 2300 },
};
const line = (code: string, over: Record<string, unknown> = {}) => ({ code, values: { ...VALID[code], ...over } });
const all = () => Object.keys(VALID).map((code) => line(code));
const kept = (raw: unknown) => parseSections(raw, TODAY);
/** The stored values of one line, or null when it was left out. */
const one = (code: string, values: unknown) => kept([{ code, values }]).lines?.[0]?.values ?? null;

const f = (code: string, values: Record<string, unknown> = {}): Finding => ({ code, values });
const review = (findings: Finding[], reduced = false): Review => composeReview(findings, { reduced })!;
const FINDINGS = [
  f("protein_short", { slot: "dinner" }),
  f("lift_up", { lift: "Bench Press", from: { kg: 60, reps: 8 }, to: { kg: 65, reps: 8 } }),
  f("training_days", { days: [1, 3] }),
];
const ids = (r: Review) => r.sections!.map((s) => s.id);
const section = (r: Review, id: string) => r.sections!.find((s) => s.id === id)!.lines;

Deno.test("every line is accepted with its values, and kept as sent", () => {
  assertEquals(Object.keys(VALID), Object.keys(SECTION_CATALOGUE));
  assertEquals(kept(all()), { lines: all(), dropped: 0 });
});

Deno.test("a missing, extra or mistyped value leaves the line out, and only that line", () => {
  for (const [code, spec] of Object.entries(SECTION_CATALOGUE)) {
    assertEquals(one(code, { ...VALID[code], more: 1 }), null, code);
    for (const name of Object.keys(spec.values)) {
      const { [name]: _, ...without } = VALID[code];
      const optional = ["record", "record_day", "target_kcal", "target_grams"].includes(name);
      assertEquals(one(code, without) === null, !optional, `${code} without ${name}`);
      for (const bad of [null, true, {}, [], "", ...(name === "lift" ? [] : ["x"]), -1, NaN, 1e9]) {
        assertEquals(one(code, { ...VALID[code], [name]: bad }), null, `${code}.${name} = ${bad}`);
      }
    }
  }
  assertEquals(kept([line("train_done", { done: "19" }), line("body_fat")]), { lines: [line("body_fat")], dropped: 1 });
  for (const junk of [null, 7, "x", [], {}, { code: "nope", values: {} }, { code: "toString", values: {} }, { code: "food_kcal" }]) {
    assertEquals(kept([junk]), { lines: null, dropped: 1 });
  }
});

Deno.test("limits that belong together", () => {
  assertEquals(kept([]), { lines: [], dropped: 0 }); // sent, and nothing to say
  assertEquals(one("train_done", { done: 25, planned: 24, weeks: 8 }), null);
  assertEquals(one("train_missed_day", { weekday: 5, missed: 6, planned: 5 }), null);
  // Sets are no share: somebody can do more than the plan has.
  assert(one("muscle_behind", { group: "Chest", done: 7, planned: 12 }));
  assert(!one("muscle_behind", { group: "Chest", done: 12, planned: 12 }));
  assertEquals(one("body_weight", { ...VALID.body_weight, from_day: "2026-12-23" }), null);
  assertEquals(one("body_tape", { ...VALID.body_tape, to_day: "2026-07-01" }), null);
  assertEquals(one("body_photos", { ...VALID.body_photos, now_id: VALID.body_photos.then_id }), null);
  assertEquals(one("body_photos", { ...VALID.body_photos, then_day: "2026-12-21" }), null);
  assert(one("body_photos", { ...VALID.body_photos, then_day: "2026-12-20" }), "two photos of one day");
  const day = (d: string) => one("body_fat", { ...VALID.body_fat, day: d }) !== null;
  assertEquals(["2026-12-25", "2026-12-26", "2026-02-30", "2016-12-24", "2015-12-24", "24-12-2026"].map(day), [true, false, false, true, false, false]);
  const groups = (g: unknown) => one("muscle_sets", { groups: g }) !== null;
  const g = { group: "Chest", done: 1, planned: 2 };
  assertEquals([[g], [g, g], [], [{ ...g, group: "Neck" }], [{ ...g, done: 1.5 }], [{ ...g, x: 1 }], [{ ...g, done: 101 }]].map(groups), [
    true, false, false, false, false, false, false,
  ]);
});

Deno.test("a name cannot look like one of our places", () => {
  assertEquals(one("strength_lift", { ...VALID.strength_lift, lift: "Row {{kcal}}" })!.lift, "Row kcal");
});

Deno.test("each line once; at most eight lifts and five tape sites", () => {
  assertEquals(kept([line("food_kcal"), line("food_kcal")]).dropped, 1);
  assertEquals(kept([line("strength_lift"), line("strength_lift", { lift: "BENCH press" })]).dropped, 1);
  const lifts = Array.from({ length: 9 }, (_, i) => line("strength_lift", { lift: `Lift ${i}` }));
  assertEquals([kept(lifts).lines!.length, kept(lifts).dropped], [8, 1]);
  assertEquals(kept(TAPE_SITES.map((site) => line("body_tape", { site }))).lines!.length, 5);
});

Deno.test("no key = no sections; what is no list, or too long, counts as none", () => {
  assertEquals(kept(undefined), { lines: null, dropped: 0 });
  for (const bad of [null, {}, "x", 7, Array(MAX_SECTION_LINES + 1).fill(line("body_fat"))]) {
    assertEquals(kept(bad), { lines: null, dropped: 1 });
  }
  const r = review(FINDINGS);
  assertStrictEquals(withSections(r, null), r);
});

Deno.test("all six, in their order, each line in its own; an empty one says what is missing", () => {
  const full = withSections(review(FINDINGS), kept(all().reverse()).lines);
  assertEquals(ids(full), [...SECTION_IDS]);
  for (const id of SECTION_IDS.slice(0, 5)) {
    const codes = Object.keys(SECTION_CATALOGUE).filter((c) => SECTION_CATALOGUE[c].section === id);
    assertEquals(section(full, id).map((l) => l.code), codes, id);
  }
  const empty = withSections(review([f("lift_steady", VALID.strength_lift), f("logging_good", { good_days: 20, window_days: 28 })]), []);
  assertEquals(empty.sections, SECTION_IDS.map((id) => ({ id, lines: [{ code: `${id}_missing`, values: {}, text: MISSING[id] }] })));
});

Deno.test("without its optional values a line uses the shorter sentence", () => {
  const { record: _r, record_day: _d, ...lift } = VALID.strength_lift;
  const lines = kept([{ code: "strength_lift", values: lift }, { code: "food_kcal", values: { kcal: 2000, full_days: 9 } }]).lines;
  const r = withSections(review(FINDINGS), lines);
  assertEquals(section(r, "strength")[0].text, SECTION_CATALOGUE.strength_lift.text_without);
  assertEquals(section(r, "food")[0].text, SECTION_CATALOGUE.food_kcal.text_without);
  // Half of a record is none.
  const half = kept([{ code: "strength_lift", values: { ...lift, record: 70 } }]).lines;
  assertEquals(section(withSections(review(FINDINGS), half), "strength")[0].text, SECTION_CATALOGUE.strength_lift.text_without);
});

Deno.test("the steps: what to watch, what the sections found, what goes well; three at most, each with its reason", () => {
  const lines = kept(all()).lines!;
  const steps = (findings: Finding[], l = lines) => section(withSections(review(findings), l), "next");
  assertEquals(steps(FINDINGS).map((s) => s.code), ["protein_short", "train_missed_day", "muscle_behind"]);
  assertEquals(steps(FINDINGS, []).map((s) => s.code), ["protein_short", "lift_up", "training_days"]);
  const [first, second] = steps(FINDINGS);
  assertEquals(first, { code: "protein_short", values: { slot: "dinner" }, text: CATALOGUE.protein_short.next!, why: CATALOGUE.protein_short.text });
  assertEquals([second.values, second.text, second.why], [VALID.train_missed_day, SECTION_CATALOGUE.train_missed_day.next, SECTION_CATALOGUE.train_missed_day.text]);
});

Deno.test("reduced for safety: only the allowed sections, the others are not even named, and no step speaks of food", () => {
  const r = withSections(review([...FINDINGS, f("goal_not_moving"), f("logging_thin", { good_days: 3, window_days: 28 })], true), kept(all()).lines);
  assertEquals(ids(r), [...SECTIONS_WHEN_REDUCED]);
  assertEquals(SECTIONS_WHEN_REDUCED.includes("body") || SECTIONS_WHEN_REDUCED.includes("food"), false);
  const said = JSON.stringify(r.sections);
  for (const secret of ["80.4", "78.9", "22.5", "92.5", "2010", "104", "1950", "11111111", "body", "food", "protein", "goal_", "logging", "dinner"]) {
    assert(!said.includes(secret), secret);
  }
  assertEquals(section(r, "next").map((s) => s.code), ["train_missed_day", "muscle_behind", "lift_up"]);
});

Deno.test("a section nobody allowed is hidden when reduced", () => {
  SECTION_CATALOGUE.new_line = { section: "later" as "body", values: {}, text: "Later.", next: "Do it." };
  try {
    const r = withSections(review(FINDINGS, true), kept([{ code: "new_line", values: {} }]).lines);
    assert(!JSON.stringify(r).includes("Later") && !JSON.stringify(r).includes("Do it"));
  } finally {
    delete SECTION_CATALOGUE.new_line;
  }
});

/** The longest value every type takes; a type that is not here fails the test. */
function longest(spec: { type: string; max?: number; of?: readonly string[] }, i: number): unknown {
  const wide = "क्ष".repeat(20).slice(0, 58) + String(i).padStart(2, "0");
  const by: Record<string, () => unknown> = {
    int: () => spec.max,
    int_optional: () => spec.max,
    decimal: () => spec.max! - 0.1,
    kg: () => 499.99 - i,
    kg_optional: () => 499.99,
    set: () => ({ kg: 499.99, reps: 1000 }),
    lift: () => wide,
    one_of: () => spec.of![i] ?? spec.of![0],
    uuid: () => `${i}1111111-1111-4111-8111-11111111111${i}`,
    past_day: () => TODAY,
    groups: () => MUSCLE_GROUPS.map((group) => ({ group, done: 100, planned: 100 })),
    date: () => "2027-12-24",
    weekdays: () => [1, 2, 3, 4, 5, 6, 7],
    slot: () => "breakfast",
  };
  return by[spec.type]();
}

export function largest(): Review {
  const lines = Object.entries(SECTION_CATALOGUE).flatMap(([code, spec]) =>
    Array.from({ length: spec.max ?? 1 }, (_, i) => ({
      code,
      values: Object.fromEntries(Object.entries(spec.values).map(([n, s], j) => [n, longest(s, n === "now_id" ? j : i)])),
    }))
  ) as SectionLine[];
  for (const l of lines) for (const n of ["from_day", "then_day"]) if (l.values[n]) l.values[n] = "2026-12-23";
  lines.find((l) => l.code === "muscle_behind")!.values.done = 99; // under the planned 100
  const { lines: taken, dropped } = kept(lines);
  assertEquals(dropped, 0, "the largest values are all accepted");
  const groups = new Map(Object.entries(CATALOGUE).toSorted(([, a], [, b]) => a.text.length - b.text.length).map(([code, s]) => [s.group, code]));
  const findings = [...groups.values()].flatMap((code) =>
    Array.from({ length: CATALOGUE[code].group === "lifts" ? 3 : 1 }, (_, i) => f(code, Object.fromEntries(Object.entries(CATALOGUE[code].values).map(([n, s]) => [n, longest(s, i)]))))
  );
  const since = { day: TODAY, lines: Array.from({ length: 5 }, (_, i) => ({ code: "since_lift", text: "x".repeat(140), values: { lift: longest({ type: "lift" }, i), before: { kg: 499.99, reps: 1000 }, now: { kg: 499.99, reps: 1000 } } })) };
  const r = { ...review(findings), since } as unknown as Review;
  return { ...r, sections: composeSections(taken!, r) };
}

Deno.test("the largest review there can be fits into the table", () => {
  const bytes = storedBytes(largest());
  assert(bytes <= MAX_REVIEW_BYTES, `${bytes}`);
  if (Deno.env.get("LARGEST_REVIEW")) Deno.writeTextFileSync(Deno.env.get("LARGEST_REVIEW")!, JSON.stringify({ bytes, review: largest() }));
});

Deno.test("a review that would not fit is stored without its sections", () => {
  const r = { ...review(FINDINGS), pad: "x".repeat(MAX_REVIEW_BYTES - 3000) } as Review;
  assertEquals(withSections(r, kept(all()).lines).sections, undefined);
  assert(withSections(review(FINDINGS), kept(all()).lines).sections);
});

const NUMBERS =
  /\d|\b(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|twenty|thirty|hundred|once|twice|double|half|percent|dozen|couple|none|zero|third|quarter)\b/i;
const SENSITIVE = /\b(weigh\w*|weight|kilos?|kg|fat|slim|lose|goals?|target|calories?|kcal|diet|deficit|eat|eating|meals?|food)\b/i;
const places = (text: string) => [...text.matchAll(/\{\{(\w+)\}\}/g)].map((m) => m[1]);

Deno.test("our sentences: every place is a value of the line, no number, and no body or food talk in what stays when reduced", () => {
  for (const [code, spec] of Object.entries(SECTION_CATALOGUE)) {
    const names = Object.keys(spec.values);
    const optional = names.filter((n) => ["kg_optional", "int_optional"].includes(spec.values[n].type) || "optional" in spec.values[n]);
    const hidden = code === "body_photos" ? ["then_id", "now_id"] : [];
    assertEquals(places(spec.text).toSorted(), names.filter((n) => !hidden.includes(n)).toSorted(), `${code} says all`);
    assertEquals(spec.text_without !== undefined, optional.length > 0, code);
    for (const text of [spec.text, spec.text_without, spec.next]) {
      if (text === undefined) continue;
      for (const n of places(text)) assert(names.includes(n) && !(text !== spec.text && optional.includes(n)), `${code}: ${n}`);
      check(text, code, spec.section);
    }
  }
  for (const id of SECTION_IDS) check(MISSING[id], id, id);
  function check(text: string, code: string, id: string) {
    const bare = text.replace(/\{\{\w+\}\}/g, "X");
    assertMatch(bare, /^[A-Za-z][A-Za-z ,.:]*\.$/, code);
    assert(!NUMBERS.test(bare), `${code}: a number in "${text}"`);
    // "Lifts with weight" is about the bar.
    if (SECTIONS_WHEN_REDUCED.includes(id as "next")) assert(!SENSITIVE.test(bare.replace("lifts with weight", "")), `${code}: "${text}"`);
  }
});

Deno.test("the shared fixture is this catalogue (RECORD_PROGRESS_REVIEW_CONTRACT=1 writes it)", async () => {
  const text = JSON.stringify({
    today: TODAY,
    max_lines: MAX_SECTION_LINES,
    sections: SECTION_IDS,
    when_reduced: SECTIONS_WHEN_REDUCED,
    codes: SECTION_CATALOGUE,
    missing: MISSING,
    examples: VALID,
  }, null, 2) + "\n";
  if (Deno.env.get("RECORD_PROGRESS_REVIEW_CONTRACT") === "1") await Deno.writeTextFile(FIXTURE, text);
  assertEquals(JSON.parse(await Deno.readTextFile(FIXTURE)), JSON.parse(text));
});
