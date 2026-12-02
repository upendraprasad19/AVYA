// OI-538 Landing 4d-i (diagnose 65d0a1): the coach prompt has no plateau line.
// The stored plateau_risk_score was flat body weight + calories over target, not the app's lift plateau
// (founder ruling (g)); migration 197 stores NULL, and the renderer no longer reads the field at all, so an old
// non-null score (a row the migration has not reached, a stale read) cannot put it back into the prompt.
// The dropout line just above it must survive the removal (an over-deletion reddens the second test).

import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { type CoachMemory, renderCoachMemoryBlock } from "./coach_memory.ts";

function memory(over: Partial<CoachMemory>): CoachMemory {
  return {
    user_id: "00000000-0000-0000-0000-000000000001",
    preferred_name: null,
    communication_style: null,
    humor_tolerance: null,
    depth_preference: null,
    motivation_style: null,
    injuries: [],
    food_preferences: {},
    equipment_notes: null,
    excuse_patterns: [],
    lifestyle: {},
    supplement_stack: [],
    peak_activity_hour: null,
    weak_day: null,
    cheat_day_pattern: null,
    dropout_risk_score: null,
    plateau_risk_score: null,
    pro_upgrade_probability: null,
    signals_computed_at: null,
    last_proactive_type: null,
    last_extraction_at: null,
    consent_version: "v1",
    private_mode: false,
    coach_notes: null,
    locked_field_conflicts: {},
    updated_at: "2026-12-02T00:00:00Z",
    ...over,
  };
}

Deno.test("a plateau score of 0.9 renders no plateau text", () => {
  const block = renderCoachMemoryBlock(memory({ plateau_risk_score: 0.9 }));
  assert(!/plateau/i.test(block), `plateau text in the prompt: ${block}`);
  // Nothing else in this memory renders, so the block is empty.
  assertEquals(block, "");
});

// Every field the renderer can read, populated (hermes HB F2: a line gated behind another field, e.g.
// `motivation_style`, passed a sweep over a mostly-empty memory).
function full(over: Partial<CoachMemory>): CoachMemory {
  return memory({
    preferred_name: "Asha",
    communication_style: "hinglish",
    humor_tolerance: "high",
    depth_preference: "explanation_seeker",
    motivation_style: "tough_love",
    injuries: ["knee"],
    food_preferences: { likes: ["paneer"] },
    equipment_notes: "home dumbbells",
    excuse_patterns: ["busy"],
    lifestyle: { shift: "night" },
    supplement_stack: ["whey"],
    peak_activity_hour: 7,
    weak_day: "monday",
    cheat_day_pattern: "sunday",
    dropout_risk_score: 0.9,
    pro_upgrade_probability: 0.66,
    signals_computed_at: "2026-12-02T00:00:00Z",
    last_proactive_type: "streak_guardian",
    last_extraction_at: "2026-12-01T00:00:00Z",
    coach_notes: "prefers short replies",
    ...over,
  });
}

// B-pass seat B F1 + hermes HB F2: a line re-added behind another threshold, label or field. Over a FULLY populated
// memory, every score from -1 to 2 in steps of 0.01 (0.5 and 0.7 were the old thresholds) renders the same block as
// no score at all, and the block never says plateau.
Deno.test("no plateau score changes a fully populated block", () => {
  const none = renderCoachMemoryBlock(full({}));
  assert(none.length > 0, "the populated memory renders lines");
  assert(!/plateau/i.test(none), none);
  for (let i = -100; i <= 200; i++) {
    const score = i / 100;
    const block = renderCoachMemoryBlock(full({ plateau_risk_score: score }));
    assertEquals(block, none, `plateau score ${score} changed the block`);
  }
  for (const bad of [Number.NaN, Number.POSITIVE_INFINITY, "0.9" as unknown as number]) {
    assertEquals(renderCoachMemoryBlock(full({ plateau_risk_score: bad })), none, `score ${String(bad)}`);
  }
});

Deno.test("a dropout score of 0.9 still renders its line beside a plateau score", () => {
  const block = renderCoachMemoryBlock(memory({ dropout_risk_score: 0.9, plateau_risk_score: 0.9 }));
  assert(block.includes("- Risk: dropout_risk=0.90 (be encouraging, do not pile on demands)."), block);
  assert(!/plateau/i.test(block), `plateau text in the prompt: ${block}`);
});

Deno.test("the renderer source never says plateau", async () => {
  const src = await Deno.readTextFile(new URL("./coach_memory.ts", import.meta.url));
  const body = src.slice(src.indexOf("export function renderCoachMemoryBlock"));
  // Only WHOLE-LINE `//` comments are dropped (the one that explains the removal), so the strip can never eat code
  // (hermes HB F6: a trailing-comment strip cut a template literal holding " // "). Any other "plateau" in the
  // renderer, in code, a string, a split key ("plateau" + "_risk_score") or a trailing comment, fails: it is
  // conservative on purpose (seat B F1b / F1c).
  const code = body.split("\n").filter((l) => !/^\s*\/\//.test(l)).join("\n");
  assert(!/plateau/i.test(code), "renderCoachMemoryBlock names plateau again");
});
