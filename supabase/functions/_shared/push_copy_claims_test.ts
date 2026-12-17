// Rule 25, OI-607 (diagnose b4e607): a push states only what is true of THIS user. The streak and morning pushes
// used to say "top 5% of users", "what 99% of people only dream about" and "Most people quit by now": statistics
// about other people that nothing measures. This test keeps every such claim out of the two message files, two ways:
//   (a) every quote or backtick literal of the files (comments stripped; text nested inside a `${...}` of a template
//       is not seen by the regex and is covered by (b));
//   (b) every message the four exported functions can produce over their input ranges.

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { pickStreakMessage, selectStreakMessage } from "../streak-guardian/message.ts";
import { generateFreeAlert, generateProLightAlert } from "../morning-alert/message.ts";

/** A claim about other people, or a share of them. */
export const CLAIM_PATTERNS: RegExp[] = [
  /\d+\s*%/,
  /percent/i,
  /\b(most|other|many|few|all) (people|users|sailors|athletes)\b/i,
  /of (AVYA )?users/i,
  /of people/i,
  /\btop (\d+|five|ten)\b/i,
  /\b(everyone|nobody)\b/i,
];

function claimsIn(text: string): string[] {
  return CLAIM_PATTERNS.filter((p) => p.test(text)).map((p) => `${p} in: ${text}`);
}

const LITERAL = /`(?:[^`\\]|\\.)*`|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'/g;

async function literalsOf(path: string): Promise<string[]> {
  const src = await Deno.readTextFile(new URL(path, import.meta.url));
  const code = src.replace(/\/\*[\s\S]*?\*\//g, "").split("\n").filter((l) => !/^\s*\/\//.test(l)).join("\n");
  return code.match(LITERAL) ?? [];
}

Deno.test("the patterns catch the four removed sentences (the test can fail)", () => {
  for (
    const old of [
      "14 days of consistency. Most people quit by now — you didn't. Keep going!",
      "A full month of training. You're in the top 5% of users. Log today to keep it alive!",
      "You're in the top 5% of AVYA users.",
      "You've done what 99% of people only dream about.",
    ]
  ) {
    assert(claimsIn(old).length > 0, old);
  }
  // Praise with no number and no named group is not a claim about others.
  for (const fine of ["That's elite.", "You're built different.", "Half a century of consistency.", "100-DAY STREAK!"]) {
    assertEquals(claimsIn(fine), [], fine);
  }
});

Deno.test("(a) no literal of the two message files makes a claim about other people", async () => {
  const guardian = await literalsOf("../streak-guardian/message.ts");
  const morning = await literalsOf("../morning-alert/message.ts");
  // The scan sees the files: the rewritten strings are among the literals.
  assert(guardian.some((l) => l.includes("14 days of consistency. Keep going!")));
  assert(guardian.some((l) => l.includes("A full month of training. Log today to keep it alive!")));
  assert(morning.some((l) => l.includes("A full month of consistency.")));
  assert(morning.some((l) => l.includes("Triple digits.")));
  assert(guardian.length >= 15 && morning.length >= 40, `${guardian.length} / ${morning.length}`);
  const hits = [...guardian, ...morning].flatMap(claimsIn);
  assertEquals(hits, []);
});

Deno.test("(b) no message the streak push can send makes a claim about other people", () => {
  const hits: string[] = [];
  let seen = 0;
  for (let streakDays = 1; streakDays <= 120; streakDays++) {
    for (const [weight, targetWeight] of [[null, null], [71, 70], [70.2, 70], [80, 70]] as const) {
      for (const goal of [undefined, "lose_fat", "build_muscle", "strength", "general_fitness", 7]) {
        const base = { streakDays, weight, targetWeight, goal };
        const outs = [
          pickStreakMessage(base),
          selectStreakMessage(base),
          selectStreakMessage({ ...base, partialDay: null }),
          selectStreakMessage({ ...base, partialDay: { left: 2, workoutName: "Push Day" } as never }),
        ];
        for (const o of outs) {
          seen++;
          hits.push(...claimsIn(o.title), ...claimsIn(o.message));
        }
      }
    }
  }
  assert(seen > 10000);
  assertEquals([...new Set(hits)], []);
  // The four moments still exist, each stating the user's own fact.
  assertEquals(pickStreakMessage({ streakDays: 14, weight: null, targetWeight: null }).message, "14 days of consistency. Keep going!");
  assertEquals(
    pickStreakMessage({ streakDays: 30, weight: null, targetWeight: null }).message,
    "A full month of training. Log today to keep it alive!",
  );
});

Deno.test("(b) no morning message makes a claim about other people", () => {
  const yesterday = "2026-12-16";
  const hits: string[] = [];
  let seen = 0;
  const todays = [null, { kind: "workout", name: "Push Day" }, { kind: "rest" }];
  const pr = { pr_timeline_summary: { recent_prs: [{ exercise: "Squat", text: "110 kg", set_date: "2026-12-15" }] } };
  const snaps: Array<Record<string, unknown> | null> = [null, {}];
  for (const total of [0, 9, 10, 11, 49, 50, 51, 99, 100, 101, 120]) {
    for (const withPr of [false, true]) {
      for (const [w, t] of [[null, null], [71, 70], [70.2, 70]] as const) {
        snaps.push({
          total_workouts_done: total,
          current_weight_kg: w,
          target_weight_kg: t,
          profile: { primary_goal: "lose_fat" },
          ...(withPr ? pr : {}),
        });
      }
    }
  }
  for (let total = 1; total <= 120; total++) snaps.push({ total_workouts_done: total });
  for (const snap of snaps) {
    for (const today of todays) {
      for (const onTarget of [false, true]) {
        for (let streakDays = 0; streakDays <= 120; streakDays++) {
          seen++;
          const facts = { today, streakDays, yesterdayOnTarget: onTarget } as never;
          hits.push(...claimsIn(generateFreeAlert("Asha Rao", snap as never, facts, yesterday)));
        }
      }
    }
  }
  for (
    const goal of [
      null, "", "build_muscle", "gain muscle", "lose_fat", "fat", "weight loss", "strength", "get strong", "endurance",
      "cardio", "general_fitness", "general", "fit", "something else",
    ]
  ) {
    seen++;
    hits.push(...claimsIn(generateProLightAlert("Asha Rao", goal)));
  }
  assert(seen > 50000);
  assertEquals([...new Set(hits)], []);
  // The two moments still exist, with and without a workout today.
  const facts30 = { today: { kind: "workout", name: "Push Day" }, streakDays: 30, yesterdayOnTarget: false } as never;
  assertEquals(
    generateFreeAlert("Asha Rao", {}, facts30, yesterday),
    "30 DAYS, Asha! A full month of consistency. Push Day today — let's go!",
  );
  const facts100 = { today: null, streakDays: 100, yesterdayOnTarget: false } as never;
  assertEquals(generateFreeAlert("Asha Rao", {}, facts100, yesterday), "Asha, 100 DAYS! Triple digits. Unstoppable.");
});
