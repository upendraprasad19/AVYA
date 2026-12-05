// Programme step 6d-iii (docs/plans/coach-unknown-marker.md): the manual's one
// sentence about an unknown value in a logged meal (`meals_today` rows carry
// `unknown_fields`). A parity pair with an empty OFF text, so the OFF bytes
// (DISABLE_COACH_PARITY_TEXT_RULES) are the pre-6d-iii golden: that is proven by
// parity_text_rules_test.ts. This file pins WHERE the sentence sits and WHAT it
// says. The key phrases are hard-coded on purpose: reading them from
// PARITY_MANUAL_NEW would make an emptied sentence pass.

import {
  assert,
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { captainManual, DIET_STRATEGY_MANUAL_PASSAGE, DIET_SUPPLEMENTS_MANUAL_PASSAGE, PARITY_MANUAL_NEW, PARITY_MANUAL_PAIRS } =
  await import("./captain_manual.ts");
const { PARITY_MANUAL_OLD } = await import("./parity_text_legacy.ts");

const golden = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/parity_texts_pre_3d_iii.json", import.meta.url)),
);
const SWITCHES = golden.switches as string[];
const FLAG = "DISABLE_COACH_PARITY_TEXT_RULES";
const MASKS = Object.keys(golden.manual);

function withEnv<T>(mask: string, parityOff: boolean, f: () => T): T {
  const names = [...SWITCHES, FLAG];
  const saved = names.map((n) => Deno.env.get(n));
  try {
    SWITCHES.forEach((n, i) => (mask[i] === "1" ? Deno.env.set(n, "true") : Deno.env.delete(n)));
    if (parityOff) Deno.env.set(FLAG, "true");
    else Deno.env.delete(FLAG);
    return f();
  } finally {
    names.forEach((n, i) => (saved[i] === undefined ? Deno.env.delete(n) : Deno.env.set(n, saved[i]!)));
  }
}

function count(hay: string, needle: string): number {
  return hay.split(needle).length - 1;
}

// The bare sentence (the pair's value minus its own surrounding newlines).
const SENTENCE = PARITY_MANUAL_NEW.unknownValues.replace(/^\n/, "").replace(/\n$/, "");

Deno.test("the pair exists, is a pure addition (old is empty) and is wrapped in exactly one newline each side", () => {
  const pair = PARITY_MANUAL_PAIRS.find((p) => p.key === "unknownValues");
  assert(pair !== undefined);
  assertEquals(pair!.old, "");
  assertEquals(PARITY_MANUAL_OLD.unknownValues, "");
  assert(pair!.new.startsWith("\n") && pair!.new.endsWith("\n"));
  assert(!pair!.new.startsWith("\n\n") && !pair!.new.endsWith("\n\n"));
});

Deno.test("ON: the bare sentence appears exactly once in every served variant, in the right place", () => {
  assert(SENTENCE.length > 200);
  for (const m of MASKS) {
    const on = withEnv(m, false, captainManual);
    assertEquals(count(on, SENTENCE), 1, `variant ${m}`);
    const at = on.indexOf(SENTENCE);
    const past = on.indexOf("NOT in your snapshot.");
    const sends = on.indexOf("## What the app sends");
    const section = on.indexOf("## Today's nutrition");
    assert(section >= 0 && past >= 0 && sends >= 0, `anchors in variant ${m}`);
    assert(section < past && past < at && at < sends, `order in variant ${m}`);
    // Inside the Today's nutrition section: no later `## ` heading before the sentence.
    assert(!on.slice(section, at).includes("\n## "), `no heading between the section and the sentence, variant ${m}`);
    // One blank line before and after the sentence.
    assertEquals(on.slice(past, at), "NOT in your snapshot.\n\n", `lead-in in variant ${m}`);
    assertEquals(on.slice(at + SENTENCE.length, sends), "\n\n", `lead-out in variant ${m}`);
  }
});

Deno.test("ON: the sentence says what the model must and must not do (phrases hard-coded)", () => {
  const on = withEnv("000", false, captainManual);
  for (
    const phrase of [
      "snapshot.meals_today[].items[].unknown_fields",
      "a list naming protein, carbs or fat",
      "counts only the foods in the meal with a known value",
      "(it is 0 when no food has one)",
      "Never quote it as a measured amount",
      "never say the meal has none",
      "When a row carries it, today_nutrition and the slot totals leave that value out the same way",
      "say today's total of it may be higher than shown",
      "The tool answers for past dates (a day's totals and its status) carry no such marker: do not add the caveat to them.",
    ]
  ) assertStringIncludes(on, phrase);
});

Deno.test("OFF: none of the sentence is served, in any variant", () => {
  for (const m of MASKS) {
    const off = withEnv(m, true, captainManual);
    assertEquals(count(off, "unknown_fields"), 0, `variant ${m}`);
    assertEquals(count(off, "a measured amount"), 0, `variant ${m}`);
    assertEquals(off, golden.manual[m].text, `variant ${m}`);
  }
});

Deno.test("the sentence lies in no passage an older switch removes", () => {
  assert(!DIET_STRATEGY_MANUAL_PASSAGE.includes("unknown_fields"));
  assert(!DIET_SUPPLEMENTS_MANUAL_PASSAGE.includes("unknown_fields"));
});
