// OI-651 (docs/plans/coach-one-rule-batch5.md, PR 3b): the manual's one bullet
// that tells the model to name the diet strategy only by the label the app
// shows (snapshot.profile.diet_strategy_label). It is a line of the "What the
// app sends" list, a parity pair with an empty OFF text, so the OFF bytes are
// the golden's (parity_text_rules_test.ts). This file pins WHERE the bullet
// sits and WHAT it says, and the proxy's log word for the strategy. The
// bullet is hard-coded on purpose: reading it from PARITY_MANUAL_NEW would
// make an emptied or reworded bullet pass.

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { captainManual, DIET_STRATEGY_MANUAL_PASSAGE, DIET_SUPPLEMENTS_MANUAL_PASSAGE } = await import(
  "./captain_manual.ts"
);
const { snapshotStrategyLogValue } = await import("./diet_strategies.ts");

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

const BULLET =
  "- snapshot.profile.diet_strategy_label (chat snapshot): the user's diet strategy as the app shows it: Balanced, Low carb or Keto (snapshot.profile.diet_strategy is the same value as a key; a snapshot without the key = Balanced). Name the strategy only with this label; Low carb is not Keto, so never tell a Low carb user they are on Keto, whatever they eat. A vegan on Keto keeps the label Keto while the plan is a Low carb plan (a tool note that says Low carb for them names the plan, not the strategy); snapshot.daily_targets stays the Keto split. Where there is no snapshot at all (a report), the strategy is the one the prompt's own Diet strategy line names.";
const BEFORE = "- targets_are_default: true means";

Deno.test("the switch list still names the strategy, food-type and supplements switches", () => {
  // The masks below cover each of them ON, so the bullet is proven to survive them.
  assert(SWITCHES.includes("DISABLE_DIET_STRATEGY_MANUAL_RULES"), SWITCHES.join(","));
  assert(MASKS.length === 2 ** SWITCHES.length, `${MASKS.length} masks`);
});

Deno.test("ON: the bullet is served exactly once in every variant, as the line after targets_are_default", () => {
  for (const m of MASKS) {
    const lines = withEnv(m, false, captainManual).split("\n");
    const at = lines.flatMap((l, i) => (l === BULLET ? [i] : []));
    assertEquals(at.length, 1, `variant ${m}`);
    assert(lines[at[0] - 1].startsWith(BEFORE), `variant ${m}: the line before is ${lines[at[0] - 1].slice(0, 40)}`);
    assert(lines[at[0] + 1].startsWith("- Day names:"), `variant ${m}: the line after`);
    assertEquals(count(lines.join("\n"), "diet_strategy_label"), 1, `variant ${m}`);
  }
});

Deno.test("OFF: the parity switch removes the bullet in every variant", () => {
  for (const m of MASKS) {
    const off = withEnv(m, true, captainManual);
    assertEquals(count(off, "diet_strategy_label"), 0, `variant ${m}`);
    assertEquals(off, golden.manual[m].text, `variant ${m}`);
  }
});

Deno.test("the bullet lies in no passage an older switch removes", () => {
  assert(!DIET_STRATEGY_MANUAL_PASSAGE.includes("diet_strategy_label"));
  assert(!DIET_SUPPLEMENTS_MANUAL_PASSAGE.includes("diet_strategy_label"));
});

Deno.test("the log word: the snapshot's strategy, one of four fixed words", () => {
  const of = (v: unknown) => snapshotStrategyLogValue({ profile: { diet_strategy: v } });
  assertEquals(of("balanced"), "balanced");
  assertEquals(of("low_carb"), "low_carb");
  assertEquals(of("keto"), "keto");
  assertEquals(of("Low carb"), "low_carb");
});

Deno.test("the log word never echoes a value it cannot read", () => {
  const of = (v: unknown) => snapshotStrategyLogValue({ profile: { diet_strategy: v } });
  assertEquals(of("carnivore; user@example.com"), "balanced");
  assertEquals(of(""), "balanced");
});

Deno.test("the log word is absent, and nothing throws, for every snapshot without a string under the key", () => {
  const inputs: unknown[] = [
    undefined,
    null,
    "",
    '{"profile":{"diet_strategy":"keto"}}',
    7,
    true,
    [],
    [{ profile: { diet_strategy: "keto" } }],
    {},
    { profile: null },
    { profile: "keto" },
    { profile: ["keto"] },
    { profile: {} },
    { profile: { diet_strategy: null } },
    { profile: { diet_strategy: 3 } },
    { profile: { diet_strategy: ["keto"] } },
    { profile: { diet_strategy: { key: "keto" } } },
    { diet_strategy: "keto" },
  ];
  for (const s of inputs) assertEquals(snapshotStrategyLogValue(s), "absent", JSON.stringify(s));
});
