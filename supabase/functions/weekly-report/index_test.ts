// supabase/functions/weekly-report/index_test.ts
//
// OI-238 (sibling of A5/OI-226, f7a2c9) — weekly-report's own geminiChat()
// call had no reportGeminiExhaustion wiring at all: `lastError` was never
// even destructured from GeminiResult, so the !aiContent branch structurally
// could not alert on total Gemini exhaustion.
//
// index.ts calls `serve(...)` at module scope with no `import.meta.main`
// guard (same shape as assess-body-composition/index.ts and
// rolling-context/index.ts — see either file's own index_test.ts header;
// daily-snapshot/index.ts GAINED this guard in the single-owner-a2a batch,
// 2026-09-27, so it is no longer a same-shaped sibling here), so importing
// this file directly would boot a real HTTP server. This is a SOURCE-GREP
// wiring test, position-scoped to the
// `!aiContent` branch and comment-stripped before any `.includes()` check —
// the exact discipline `gemini_retry_coverage_lib.dart`'s `stripComments()`
// and this same batch's sibling diagnose-doc (f7a2c9) both document, after a
// raw `.contains()` check was found to stay falsely green against a
// commented-out (not deleted) call.
//
// Run:
//   deno test --no-check --allow-all --node-modules-dir=none supabase/functions/weekly-report/

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

const source = Deno.readTextFileSync(
  new URL("./index.ts", import.meta.url),
);

function stripComments(s: string): string {
  return s.replace(/\/\*[\s\S]*?\*\//g, " ").replace(/\/\/[^\n]*/g, " ");
}

Deno.test("weekly-report imports reportGeminiExhaustion", () => {
  assert(
    source.includes(
      'import { reportGeminiExhaustion } from "../_shared/gemini_failure_alert.ts";',
    ),
    "index.ts must import reportGeminiExhaustion",
  );
});

Deno.test("weekly-report destructures lastError from its geminiChat call (OI-238)", () => {
  const callIdx = source.indexOf("await geminiChat({");
  assert(callIdx >= 0, "geminiChat call not found");
  const destructureLine = source.slice(Math.max(0, callIdx - 200), callIdx);
  assert(
    destructureLine.includes("lastError"),
    `expected the geminiChat destructure to include lastError, got: ${destructureLine}`,
  );
});

Deno.test(
  "weekly-report reports Gemini exhaustion on the !aiContent branch, BEFORE the 502 return (OI-238)",
  () => {
    const branchIdx = source.indexOf("if (!aiContent?.trim())");
    assert(branchIdx >= 0, "!aiContent branch not found");
    const nextFnEnd = source.indexOf("\n    }\n", branchIdx);
    assert(nextFnEnd >= 0, "could not bound the !aiContent block");
    const rawBlock = source.slice(branchIdx, nextFnEnd);
    const block = stripComments(rawBlock);

    assert(
      block.includes("reportGeminiExhaustion("),
      "the !aiContent branch must call reportGeminiExhaustion",
    );
    assert(
      block.includes('"ai_proxy_gemini_exhausted"'),
      "must reuse the shared ai-proxy dedup source (live user traffic, same quota)",
    );
    assert(
      block.includes('"weekly_report"'),
      'must tag this call site with endpoint "weekly_report"',
    );
    assert(
      block.includes("lastError ?? null"),
      "must forward the real lastError (or null), not a fabricated value",
    );

    const reportIdx = block.indexOf("reportGeminiExhaustion(");
    const answerIdx = block.indexOf("return emptyAnswer();");
    assert(
      reportIdx >= 0 && answerIdx >= 0 && reportIdx < answerIdx,
      "the alert must fire BEFORE the 502 is returned",
    );
    assertEquals(
      source.split('return jsonResponse({ error: "Empty response from AI. Please try again." }, 502);').length,
      2,
      "emptyAnswer() is the 502",
    );
  },
);

// Unit 3b-3 B-pass seat A finding 2: the report reads the strategy (behind the
// manual switch) and puts the line right under the protein target. The line's
// own text is tested on weeklyReportDietStrategyLine (_shared/diet_strategies_test.ts).
Deno.test("weekly-report reads diet_strategy; the line only with the switch on", () => {
  const code = stripComments(source);
  assert(
    code.includes("const dietStrategyOn = !dietStrategyManualRulesOff();"),
    "the switch is read once",
  );
  assert(
    /\.from\("user_profile"\)\s*\.select\(\s*"[^"]*, diet_strategy",/.test(code),
    "the profile read selects diet_strategy",
  );
  assert(
    code.includes("const dietStrategyLine = dietStrategyOn\n      ? weeklyReportDietStrategyLine(userProfile?.diet_strategy, Boolean(hasPro))\n      : \"\";"),
    "the line uses the stored strategy and the PRO answer, empty with the switch off",
  );
});

// 3b-3 B-pass seat D finding 1: these tests run with --no-check and read the
// source as text, so a deleted import would stay green here; pin both.
Deno.test("weekly-report imports the strategy line and its switch", () => {
  const code = stripComments(source);
  assert(
    /import \{[^}]*\bdietStrategyManualRulesOff\b[^}]*\} from "\.\.\/_shared\/captain_manual\.ts";/
      .test(code),
    "dietStrategyManualRulesOff is imported from the captain manual",
  );
  assert(
    code.includes(
      'import { weeklyReportDietStrategyLine } from "../_shared/diet_strategies.ts";',
    ),
    "weeklyReportDietStrategyLine is imported",
  );
});

Deno.test("weekly-report puts the strategy line under the protein target", () => {
  const code = stripComments(source);
  // OI-538 4c: the target texts come from weeklyNutritionBlock; the week section follows the strategy line.
  const at = code.indexOf("- Daily protein target: ${nutrition.proteinTargetText}${dietStrategyLine ? `\\n${dietStrategyLine}` : \"\"}\n\n${nutrition.weekSection}");
  assert(at >= 0, "the line sits right after the protein target, nothing when empty");
  assert(code.indexOf("const dietStrategyLine =") < at, "computed before the message");
});

// Diet plan Unit 4 (B-pass seat C finding 6): the weekly report bundles the
// captain manual, whose SUPPLEMENTS passage is conditional on
// snapshot.profile.diet_supplements. The report sends no snapshot, so the
// passage is inert here ONLY while nothing in this function mentions the key.
// Presence-only pin: a later edit that adds the key to the weekly message
// must also decide the gate on purpose.
Deno.test("weekly-report never sends diet_supplements (the manual passage stays inert here)", () => {
  assert(!stripComments(source).includes("diet_supplements"));
});

// Programme step 6d-iii: the manual's unknown-value sentence names
// snapshot.meals_today rows. The report sends no snapshot, so the sentence is
// inert here ONLY while nothing in this function mentions the key.
Deno.test("weekly-report never reads meals_today (the manual's unknown-value sentence stays inert here)", () => {
  assert(!stripComments(source).includes("meals_today"));
});

// ── Unit 3D-a (OI-175 / FOB-4): the hold week line ─────────────────────────────
// The behavioural proof is `_shared/hold_week_test.ts` (the pure builders, the fail-closed phase filter and the
// never-throwing read against a stub client). These pins (presence only) prove this file calls them the way the
// plan says: today's IST date as both bounds, the phase filter on the progress row, and the built line in the prompt.

Deno.test("weekly-report builds the week line with reportWeekLineFor for today (B-pass F2: end to end)", () => {
  const code = stripComments(source);
  assert(
    code.includes('import { reportWeekLineFor } from "../_shared/hold_week.ts";'),
    "index.ts must import the hold helper",
  );
  assert(
    code.includes("const weekLine = await reportWeekLineFor(supabase, targetUserId, userProgress, todayStr);"),
    "the week line must come from reportWeekLineFor with the user's progress row and today's IST date",
  );
});

Deno.test("weekly-report's prompt prints the built week line, not the raw current_week", () => {
  const code = stripComments(source);
  // Batch 4 B-pass F1: the built line goes through progressLines (week_facts.ts), which keeps it unless the
  // stored week is missing or the read failed (behaviour: week_facts_test.ts).
  assert(
    code.includes('${progressLines(userProgress, progressFailed, weekLine).join("\\n")}'),
    "the prompt must print the built week line",
  );
  assert(
    !code.includes("- Current week: ${userProgress?.current_week ?? 1}"),
    "the raw current_week line must be gone from the prompt",
  );
});

// B-pass seat B F3: the handler hands its OWN {data, error} pairs to the tested mapping (presence; the mapping itself is
// behavioural in nutrition_block_test.ts).
Deno.test("weekly-report passes both reads with their errors to weeklyNutritionReadsOf", () => {
  assert(
    stripComments(source).includes(
      "weeklyNutritionReadsOf({ data: nutritionLogs, error: nutritionError }, { data: userProfile, error: profileError })",
    ),
    "the nutrition block's input comes from weeklyNutritionReadsOf over the two reads",
  );
  assert(stripComments(source).includes("const { data: nutritionLogs, error: nutritionError } = await supabase"), "the nutrition read");
  assert(stripComments(source).includes("const { data: userProfile, error: profileError } = await supabase"), "the profile read");
});

// OI-538 Landing 4e-ii-a2-i: the weight line by the app's rule. weight_block.ts holds both reads (its behavioral
// tests are in weight_block_test.ts); these pins prove index.ts uses it and no longer has the old 14-row read.
Deno.test("weekly-report reads weight only through weight_block.ts (the app's rule)", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assert(src.includes('import { readWeekWeights, weeklyWeightLine } from "./weight_block.ts";'));
  assert(src.includes("readWeekWeights(supabase, targetUserId, sevenDaysAgoStr, todayStr)"));
  assert(src.includes("weeklyWeightLine({ ...weekWeights, from: sevenDaysAgoStr, to: todayStr })"));
  assert(!src.includes('from("weight_logs")'), "no weight read outside weight_block.ts");
  assert(!src.includes("entries`"), "the old 'over N entries' line is gone");
  assert(!src.includes(".limit(14)"), "the old 14-row read is gone");
});
