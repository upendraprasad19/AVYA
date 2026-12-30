// OI-591 (root CLAUDE.md rule 25): the coach's water sizes are the app's.
//
// Run: ~/.deno/bin/deno test --node-modules-dir=none --allow-read --allow-env \
//      supabase/functions/_shared/water_sizes_test.ts

import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { WATER_QUICK_SIZES, waterSizesLine } from "./water_sizes.ts";
import { chatLeadParts } from "./ai_proxy_prompt_parts.ts";
import {
  icbfLogInstructions,
  mediaIcbfLogInstructions,
  WATER_LINE_OLD,
} from "./write_claim_prompt.ts";

const draftTypes = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/draft_logging_types_fixture.json", import.meta.url)),
) as { types: string[]; not_named: string[] };

// The fixture test/contracts/water_sizes_parity_test.dart reads against the app's kWaterQuickSizes.
const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/water_sizes_fixture.json", import.meta.url)),
) as { sizes: Array<{ key: string; ml: number }>; line: string };

Deno.test("WATER_QUICK_SIZES equals the fixture, in order", () => {
  assertEquals(WATER_QUICK_SIZES.map((s) => ({ key: s.key, ml: s.ml })), fixture.sizes);
  assertEquals(new Set(WATER_QUICK_SIZES.map((s) => s.word)).size, WATER_QUICK_SIZES.length);
});

Deno.test("waterSizesLine: each named size beside its ml, built from the table", () => {
  const line = waterSizesLine();
  assertEquals(line, fixture.line);
  for (const s of WATER_QUICK_SIZES) assertStringIncludes(line, `1 ${s.word}=${s.ml}ml`);
  // The defect: a plain "bottle" was 750 ml while the app's BOTTLE button logs 500.
  assertStringIncludes(line, "1 bottle=500ml");
  assert(!line.includes("1 bottle=750ml"));
  assert(!line.includes("2 glasses"));
});

const ALL = [true, false];

Deno.test("both blocks: with waterSizes the app's line replaces the old one, once; without it the bytes are today's", () => {
  for (const enabled of ALL) {
    for (const mealItems of ALL) {
      for (const workoutAsk of ALL) {
        for (const build of [icbfLogInstructions, mediaIcbfLogInstructions]) {
          const base = build(enabled, { mealItems, workoutAsk });
          const on = build(enabled, { mealItems, workoutAsk, waterSizes: true });
          const off = build(enabled, { mealItems, workoutAsk, waterSizes: false });
          assertEquals(off, base);
          assertEquals(base.split(WATER_LINE_OLD).length - 1, 1);
          assertEquals(on, base.replace(WATER_LINE_OLD, waterSizesLine()));
          assertEquals(on.split(waterSizesLine()).length - 1, 1);
          assert(!on.includes("750ml") || on.includes("1 large bottle=750ml"));
          assert(!on.includes(WATER_LINE_OLD));
        }
      }
    }
  }
});

// OI-693 / OI-694: the draft saves a cardio exercise's distance again, so the type sentence and the
// example are the same text with the opt-in on or off (the OI-604 swap is gone).
const TYPES_SENTENCE_RE = /logging_type: [^\n]*?\(time\/distance\)\./;

Deno.test("the type sentence names each type the draft saves, and no other; the cardio example carries its distance", () => {
  for (const waterSizes of ALL) {
    for (const build of [icbfLogInstructions, mediaIcbfLogInstructions]) {
      const text = build(true, { waterSizes });
      const sentence = text.match(TYPES_SENTENCE_RE)?.[0] ?? "";
      // Type TOKENS, never substrings: "distance" occurs inside "cardio (time/distance)".
      const named = [...sentence.matchAll(/([a-z_]+) \(/g)].map((m) => m[1]);
      assertEquals(named, draftTypes.types);
      for (const t of draftTypes.not_named) assert(!named.includes(t), t);
      assertEquals(text.split('"logging_type":"cardio","duration_mins":30,"distance_km":5}').length - 1, 1);
    }
  }
  // The example carries one exercise per saved type.
  const on = mediaIcbfLogInstructions(true, { waterSizes: true });
  for (const t of draftTypes.types) assertEquals(on.split(`"logging_type":"${t}"`).length - 1, 1, t);
});

Deno.test("chatLeadParts: the parity switch carries the app's sizes into ai-proxy's ICBF block", () => {
  const o = { chatSuffixOff: false, isChatChannel: true, writeClaimRule: true, mealItems: true };
  assertStringIncludes(chatLeadParts({ ...o, parityTextRules: true })[1], waterSizesLine());
  assertStringIncludes(chatLeadParts({ ...o, parityTextRules: false })[1], WATER_LINE_OLD);
  assertStringIncludes(chatLeadParts(o)[1], WATER_LINE_OLD);
});

Deno.test("production passes the switch: ai-proxy and ai-media-proxy call sites", async () => {
  const proxy = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  const media = await Deno.readTextFile(new URL("../ai-media-proxy/index.ts", import.meta.url));
  assertEquals(proxy.split("parityTextRules: parityTextOn,\n    });").length - 1, 1);
  assertEquals(media.split("waterSizes: mediaParityTextOn, neck: true }) +").length - 1, 1);
  assertEquals(media.split("const mediaParityTextOn = !isParityTextRulesDisabled();").length - 1, 1);
});
