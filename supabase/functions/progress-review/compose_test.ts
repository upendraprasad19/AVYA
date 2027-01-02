import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { composeReview } from "./compose.ts";
import { CATALOGUE, type Finding } from "./contract.ts";

const f = (code: string, values: Record<string, unknown> = {}): Finding => ({ code, values });
const lift = (code: string, name: string) => f(code, { lift: name, from: { kg: 40, reps: 8 }, to: { kg: 45, reps: 8 } });
const full = { reduced: false };

Deno.test("the catalogue decides the order; three wins, three watch-outs, four notes", () => {
  const review = composeReview([
    f("usual_steps", { steps: 8000, days: 20 }),
    f("usual_sleep", { minutes: 400, nights: 20 }),
    f("weight_steady"),
    lift("lift_steady", "C"),
    f("logging_good", { good_days: 20, window_days: 28 }),
    f("protein_even"),
    f("training_days", { days: [1] }),
    lift("lift_up", "B"),
    lift("lift_up", "A"),
    f("goal_held"),
  ], full)!;
  const codes = (list: { finding_id: string }[]) =>
    list.map((l) => {
      const x = review.findings.find((y) => y.id === l.finding_id)!;
      return x.values.lift ? `${x.code} ${x.values.lift}` : x.code;
    });
  assertEquals(codes(review.wins), ["goal_held", "lift_up B", "lift_up A"], "the app's own order inside one code");
  assertEquals(codes(review.notes), ["lift_steady C", "weight_steady", "usual_sleep", "usual_steps"]);
  assertEquals(review.watchouts, []);
  assertEquals(codes([review.headline]), ["goal_held"]);
  assertEquals(review.findings.map((x) => x.id), ["f1", "f2", "f3", "f4", "f5", "f6", "f7"], "the shown ones only");
  assertEquals(review.findings.map((x) => x.kind), ["win", "win", "win", "note", "note", "note", "note"]);
  assertEquals([review.numbers_from, review.doctor_line, review.source, review.contract_version, review.reduced], [
    "device",
    true,
    "template",
    1,
    false,
  ]);
});

Deno.test("next steps: watch-outs first, at most three, each with the finding it belongs to", () => {
  const review = composeReview([
    lift("lift_up", "A"),
    f("training_days", { days: [1] }),
    f("logging_thin", { good_days: 1, window_days: 28 }),
    f("protein_short", { slot: "lunch" }),
  ], full)!;
  assertEquals(review.next_four_weeks, [
    { finding_id: "f3", text: CATALOGUE.protein_short.next! },
    { finding_id: "f4", text: CATALOGUE.logging_thin.next! },
    { finding_id: "f1", text: CATALOGUE.lift_up.next! },
  ]);
  assertEquals(composeReview([f("protein_even")], full)!.next_four_weeks, []);
});

Deno.test("without a win the first watch-out is the headline; notes alone are no review", () => {
  const review = composeReview([f("weight_steady"), f("protein_short", { slot: "lunch" })], full)!;
  assertEquals(review.headline, { finding_id: "f1", text: CATALOGUE.protein_short.text });
  assertEquals(composeReview([f("weight_steady"), lift("lift_steady", "A")], full), null);
  assertEquals(composeReview([], full), null);
});

Deno.test("the sentence without a date when the app sent none, in both wordings", () => {
  for (const [wording, words] of [[undefined, CATALOGUE.goal_behind], ["other", CATALOGUE.goal_behind.other]] as const) {
    const review = (values: Record<string, unknown>) => composeReview([f("goal_behind", values)], { reduced: false, wording })!;
    assertEquals(review({ date: "2027-06-01" }).headline.text, words.text);
    assertEquals(review({}).headline.text, words.text_without);
    assertEquals([review({}).wording, review({}).next_four_weeks[0].text], [wording, words.next]);
  }
});

Deno.test("reduced: nothing about goal, weight, food or logging is left anywhere", () => {
  for (const [code, spec] of Object.entries(CATALOGUE)) {
    const review = composeReview([f(code), f("training_days", { days: [1] })], { reduced: true })!;
    const gone = ["goal", "weight", "logging", "protein"].includes(spec.group);
    assertEquals(review.findings.some((x) => x.code === code), !gone, code);
    assertEquals(review.reduced, true);
  }
  assertEquals(composeReview([f("goal_held")], { reduced: true }), null);
});

Deno.test("at most three watch-outs and four notes", () => {
  const review = composeReview([
    f("goal_not_moving"),
    ...["A", "B", "C", "D"].map((n) => lift("lift_down", n)),
    ...["E", "F", "G", "H"].map((n) => lift("lift_steady", n)),
    f("weight_steady"),
  ], full)!;
  assertEquals([review.watchouts.length, review.notes.length, review.findings.length], [3, 4, 7]);
});
