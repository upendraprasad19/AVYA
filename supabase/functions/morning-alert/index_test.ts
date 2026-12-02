import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { generateFreeAlert, generateProLightAlert } from "./message.ts";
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

Deno.test("generateFreeAlert: recent PR with weight", () => {
  const msg = generateFreeAlert("Rahul", { recent_pr_exercise: "Bench Press", recent_pr_weight: 82.5 });
  assertStringIncludes(msg, "You hit a new PR on Bench Press (82.5kg) recently!");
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
