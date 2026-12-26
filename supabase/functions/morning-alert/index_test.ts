import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { generateFreeAlert, generateProLightAlert, recentPrLine } from "./message.ts";
import { type MorningFacts, NO_FACTS } from "./today_facts.ts";

// OI-538 Landing 4c: the streak and today's workout come from the facts (today_facts.ts), never the snapshot.
const facts = (over: Partial<MorningFacts>): MorningFacts => ({ ...NO_FACTS, ...over });

Deno.test("generateFreeAlert: 7-day streak milestone", () => {
  const msg = generateFreeAlert("Rahul", null, facts({ streakDays: 7, today: { kind: "workout", name: "Push Day" } }));
  assertStringIncludes(msg, "Rahul, you just hit 7 DAYS straight!");
  assertStringIncludes(msg, "Push Day is up today.");
});

Deno.test("generateFreeAlert: 30-day streak milestone", () => {
  const msg = generateFreeAlert("Rahul", null, facts({ streakDays: 30 }));
  assertStringIncludes(msg, "30 DAYS, Rahul!");
});

Deno.test("generateFreeAlert: 100 total workouts milestone", () => {
  const msg = generateFreeAlert("Rahul", { total_workouts_done: 100 });
  assertStringIncludes(msg, "100 WORKOUTS, Rahul!");
});

// OI-538 Landing 4e-i-b2a-ii (S7): the PR line reads pr_timeline_summary.recent_prs[0] (one value under the
// day's key-by-key merge), within the 7 days ending yesterday (IST).
const YDAY = "2026-12-02";
const prSnap = (entry: unknown, extra: Record<string, unknown> = {}) => ({
  pr_timeline_summary: { total_prs: 1, recent_prs: [entry] },
  ...extra,
});
const bench = (setDate: unknown, over: Record<string, unknown> = {}) => ({
  exercise: "Bench Press", set_date: setDate, text: "82.5 kg", pr_value: 82.5, pr_unit: "kg", weight: 82.5, reps: 5,
  ...over,
});

Deno.test("generateFreeAlert: recent PR names the exercise and the PR list text", () => {
  const msg = generateFreeAlert("Rahul", prSnap(bench(YDAY)), NO_FACTS, YDAY);
  assertStringIncludes(msg, "You hit a new PR on Bench Press (82.5 kg) recently!");
});

Deno.test("recentPrLine: both window edges are in, one day outside each is out", () => {
  assertEquals(recentPrLine(prSnap(bench(YDAY)), YDAY), { exercise: "Bench Press", text: "82.5 kg" });
  assertEquals(recentPrLine(prSnap(bench("2026-11-26")), YDAY)?.exercise, "Bench Press");
  assertEquals(recentPrLine(prSnap(bench("2026-11-25")), YDAY), null);
  assertEquals(recentPrLine(prSnap(bench("2026-12-03")), YDAY), null);
});

Deno.test("recentPrLine: a timed and a cardio PR print their text", () => {
  assertEquals(recentPrLine(prSnap(bench(YDAY, { exercise: "Plank", text: "2m 30s" })), YDAY)?.text, "2m 30s");
  assertEquals(recentPrLine(prSnap(bench(YDAY, { exercise: "Run", text: "5.0 km" })), YDAY)?.text, "5.0 km");
});

Deno.test("recentPrLine: no line for a missing, malformed or impossible field", () => {
  const cases: unknown[] = [
    {},
    { pr_timeline_summary: null },
    { pr_timeline_summary: "x" },
    { pr_timeline_summary: [] },
    { pr_timeline_summary: { recent_prs: "x" } },
    { pr_timeline_summary: { recent_prs: [] } },
    prSnap(null),
    prSnap([bench(YDAY)]),
    prSnap(bench(YDAY, { exercise: 42 })),
    prSnap(bench(YDAY, { text: null })),
    prSnap(bench(YDAY, { text: "" })),
    prSnap(bench(YDAY, { text: "\u0000\u0001" })),
    prSnap(bench(YDAY, { exercise: "   " })),
    prSnap(bench(undefined)),
    prSnap(bench("2026-12-99")),
    prSnap(bench("2026-11-31")),
    prSnap(bench("2026-12-2")),
  ];
  for (const c of cases) {
    assertEquals(recentPrLine(c as Record<string, unknown>, YDAY), null, JSON.stringify(c));
  }
});

Deno.test("recentPrLine: an absent or invalid yesterdayIST gives no line", () => {
  assertEquals(recentPrLine(prSnap(bench(YDAY))), null);
  assertEquals(recentPrLine(prSnap(bench(YDAY)), "2026-02-30"), null);
  assertEquals(recentPrLine(prSnap(bench(YDAY)), "yesterday"), null);
});

Deno.test("generateFreeAlert: the old top-level PR keys and an old-build summary give no PR line", () => {
  const old = generateFreeAlert("Rahul", { recent_pr_exercise: "Bench Press", recent_pr_weight: 82.5 }, NO_FACTS, YDAY);
  assertEquals(old.includes("new PR"), false);
  const oldBuild = generateFreeAlert(
    "Rahul",
    prSnap({ exercise: "Bench Press", weight: 82.5, reps: 5, set_date: YDAY }),
    NO_FACTS,
    YDAY,
  );
  assertEquals(oldBuild.includes("new PR"), false);
  // The 2- and 3-argument calls (no yesterdayIST) never name a PR.
  assertEquals(generateFreeAlert("Rahul", prSnap(bench(YDAY))).includes("new PR"), false);
  assertEquals(generateFreeAlert("Rahul", prSnap(bench(YDAY)), NO_FACTS).includes("new PR"), false);
});

Deno.test("recentPrLine: the exercise is cleaned and capped", () => {
  const long = "A".repeat(80);
  assertEquals(recentPrLine(prSnap(bench(YDAY, { exercise: long })), YDAY)?.exercise.length, 60);
  assertEquals(recentPrLine(prSnap(bench(YDAY, { exercise: "Bench\nPress" })), YDAY)?.exercise, "Bench Press");
});

Deno.test("recentPrLine: the text is capped at 40 characters", () => {
  const long = "9".repeat(100);
  assertEquals(recentPrLine(prSnap(bench(YDAY, { text: long })), YDAY)?.text, "9".repeat(40));
});

Deno.test("recentPrLine: the FIRST entry (the newest PR) is named, never a later one", () => {
  const two = (first: unknown, second: unknown) => ({ pr_timeline_summary: { total_prs: 2, recent_prs: [first, second] } });
  // Both valid: the first is named.
  assertEquals(
    recentPrLine(two(bench(YDAY), bench("2026-11-28", { exercise: "Squat", text: "100 kg" })), YDAY)?.exercise,
    "Bench Press",
  );
  // The first outside the window, a later one inside: no line (the push never reaches past the newest).
  assertEquals(recentPrLine(two(bench("2026-11-20"), bench(YDAY, { exercise: "Squat" })), YDAY), null);
});

Deno.test("generateFreeAlert: near goal weight", () => {
  const msg = generateFreeAlert("Rahul", { current_weight_kg: 70, target_weight_kg: 71 });
  assertStringIncludes(msg, "you're within 2kg of your goal weight!");
});

Deno.test("generateFreeAlert: default path with no milestone still returns a full greeting", () => {
  const msg = generateFreeAlert("Rahul", null);
  assertStringIncludes(msg, "Good morning Rahul!");
  assertStringIncludes(msg, "Ready to crush your goals today?");
});

Deno.test("generateProLightAlert: build_muscle goal", () => {
  const msg = generateProLightAlert("Rahul", "build_muscle");
  assertStringIncludes(msg, "Muscle is built one rep at a time");
});

Deno.test("generateProLightAlert: unrecognised goal falls back to the generic line", () => {
  const msg = generateProLightAlert("Rahul", "something_unrecognised");
  assertStringIncludes(msg, "Today is another opportunity to show up for the goals you set.");
});

Deno.test("morning-alert no longer calls generateProAlert or Gemini", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (src.includes("generateProAlert")) {
    throw new Error("expected generateProAlert to be fully removed from morning-alert/index.ts");
  }
  if (src.includes("geminiChat(")) {
    throw new Error("expected geminiChat( to be gone from morning-alert/index.ts");
  }
  if (src.includes("aiSucceeded") || src.includes("proAlerts")) {
    throw new Error("expected the dead aiSucceeded/proAlerts bookkeeping to be removed, not left at a permanent 0/false");
  }
});

Deno.test("4c: yesterday's snapshot never supplies today's workout, the streak or the nutrition win", () => {
  const stale = {
    current_streak_days: 7,
    current_streak_weeks: 3,
    today_workout_name: "Leg Day",
    yesterday_calories: 2000,
    daily_calorie_target: 2010,
  };
  const msg = generateFreeAlert("Rahul", stale);
  assertEquals(msg.includes("Leg Day"), false);
  assertEquals(/streak|DAYS straight/.test(msg), false);
  assertEquals(msg.includes("nailed"), false);
  assertEquals(msg.includes("on target"), false);
  assertStringIncludes(msg, "Ready to crush your goals today?");
  // A rest day comes only from the facts too (B-pass seat C F5).
  for (const name of ["Rest", "rest", "Rest Day"]) {
    const restMsg = generateFreeAlert("Rahul", { ...stale, today_workout_name: name });
    assertEquals(restMsg.includes("Rest day today"), false, name);
  }
});

Deno.test("4c: today's line: a planned workout is named, a rest day says so, nothing otherwise", () => {
  assertStringIncludes(generateFreeAlert("Rahul", null, facts({ today: { kind: "workout", name: "Push" } })), "Push is scheduled today.");
  assertStringIncludes(generateFreeAlert("Rahul", null, facts({ today: { kind: "rest" } })), "Rest day today.");
  assertStringIncludes(generateFreeAlert("Rahul", null, facts({})), "Ready to crush your goals today?");
});

Deno.test("4c: the streak line only from the facts; no week fallback", () => {
  assertStringIncludes(generateFreeAlert("Rahul", null, facts({ streakDays: 12 })), "12-day streak going strong!");
  assertEquals(generateFreeAlert("Rahul", { current_streak_weeks: 4 }, facts({})).includes("week streak"), false);
});

Deno.test("4c: yesterday on target (the app's rule) says so; otherwise not", () => {
  assertStringIncludes(
    generateFreeAlert("Rahul", null, facts({ yesterdayOnTarget: true, today: { kind: "workout", name: "Pull" } })),
    "Yesterday you were on target. Pull today.",
  );
  assertEquals(generateFreeAlert("Rahul", null, facts({ yesterdayOnTarget: false })).includes("on target"), false);
});

// OI-638 unit 2: the near-goal line is never sent to a user whose target already counts as reached by the app's
// one rule (`_shared/target_reached.ts`); the goal is read from the snapshot's `profile.primary_goal`.
const NEAR = "you're within 2kg of your goal weight!";
const nearSnap = (weight: number, target: number, goal?: unknown, extra: Record<string, unknown> = {}) => ({
  current_weight_kg: weight,
  target_weight_kg: target,
  ...(goal === undefined ? {} : { profile: { primary_goal: goal } }),
  ...extra,
});

Deno.test("generateFreeAlert near goal: a Cut past or within 0.5 kg of its target gets no near-goal line; short of it, the line", () => {
  for (const [w, sent] of [[77, false], [76.1, false], [78, false], [78.5, false], [78.6, true], [79, true], [79.9, true]] as const) {
    const msg = generateFreeAlert("Rahul", nearSnap(w, 78, "lose_fat"));
    assertEquals(msg.includes(NEAR), sent, `Cut at ${w} against 78`);
  }
});

Deno.test("generateFreeAlert near goal: a Build mirrored", () => {
  for (const [w, sent] of [[76, false], [75, false], [74.5, false], [74.4, true], [74, true], [73.1, true]] as const) {
    const msg = generateFreeAlert("Rahul", nearSnap(w, 75, "build_muscle"));
    assertEquals(msg.includes(NEAR), sent, `Build at ${w} against 75`);
  }
});

Deno.test("generateFreeAlert near goal: no goal, Maintain or a legacy key: skipped only within 0.5 kg on either side", () => {
  for (const goal of [undefined, "", "general_fitness", "strength", null, 7]) {
    for (const [w, sent] of [[78.4, false], [77.6, false], [78.5, false], [77.5, false], [78.6, true], [77.4, true], [77, true], [79, true]] as const) {
      const msg = generateFreeAlert("Rahul", nearSnap(w, 78, goal));
      assertEquals(msg.includes(NEAR), sent, `goal ${String(goal)} at ${w} against 78`);
    }
  }
});

Deno.test("generateFreeAlert near goal: the goal is read from profile.primary_goal, never from a top-level key", () => {
  // A Cut 1 kg PAST its target. With the goal only at the top level the server sees no goal: 1 kg away, line sent.
  const top = generateFreeAlert("Rahul", { current_weight_kg: 77, target_weight_kg: 78, primary_goal: "lose_fat" });
  assertEquals(top.includes(NEAR), true);
  const nested = generateFreeAlert("Rahul", nearSnap(77, 78, "lose_fat"));
  assertEquals(nested.includes(NEAR), false);
});

Deno.test("generateFreeAlert near goal: a skipped user falls through to a full greeting", () => {
  const msg = generateFreeAlert("Rahul", nearSnap(77, 78, "lose_fat"));
  assertStringIncludes(msg, "Rahul");
  assertEquals(msg.includes("goal weight"), false);
});
