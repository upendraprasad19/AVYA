// OI-538 Landing 4d-i (diagnose 65d0a1): the coach prompt has no plateau line.
// The old plateau_risk_score was flat body weight + calories over target, not the app's lift plateau
// (founder ruling (g)). OI-606 removed the column and the type's field; an object that still carries the key
// (an old row or bundle, cast past the type: `withStray`) must render exactly as without it.
// The dropout line just above it must survive the removal (an over-deletion reddens the second test).

/** A memory object that still carries the retired key, as an old row would (the type no longer lists it). */
function withStray(m: CoachMemory, score: unknown): CoachMemory {
  return { ...m, plateau_risk_score: score } as unknown as CoachMemory;
}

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
  const block = renderCoachMemoryBlock(withStray(memory({}), 0.9));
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
    const block = renderCoachMemoryBlock(withStray(full({}), score));
    assertEquals(block, none, `plateau score ${score} changed the block`);
  }
  // Across other fields' values too (hermes HD F1: a line gated on dropout < 0.5 never fired at 0.9).
  for (const dropout of [null, 0, 0.3, 0.49, 0.5, 0.9]) {
    for (const style of [null, "gentle", "tough_love", "data_driven"] as const) {
      const base = renderCoachMemoryBlock(full({ dropout_risk_score: dropout, motivation_style: style }));
      for (const score of [0, 0.5, 0.7, 0.9, 1]) {
        const block = renderCoachMemoryBlock(
          withStray(full({ dropout_risk_score: dropout, motivation_style: style }), score),
        );
        assertEquals(block, base, `plateau ${score} changed the block at dropout ${dropout}, style ${style}`);
      }
    }
  }
  for (const bad of [Number.NaN, Number.POSITIVE_INFINITY, "0.9"]) {
    assertEquals(renderCoachMemoryBlock(withStray(full({}), bad)), none, `score ${String(bad)}`);
  }
});

Deno.test("a dropout score of 0.9 still renders its line beside a plateau score", () => {
  const block = renderCoachMemoryBlock(withStray(memory({ dropout_risk_score: 0.9 }), 0.9));
  assert(block.includes("- Risk: dropout_risk=0.90 (be encouraging, do not pile on demands)."), block);
  assert(!/plateau/i.test(block), `plateau text in the prompt: ${block}`);
});

Deno.test("the renderer names no plateau field", async () => {
  const src = await Deno.readTextFile(new URL("./coach_memory.ts", import.meta.url));
  const body = src.slice(src.indexOf("export function renderCoachMemoryBlock"));
  // Code only: whole-line `//` comments dropped (a strip of trailing comments could eat code, hermes HB F6).
  const code = body.split("\n").filter((l) => !/^\s*\/\//.test(l)).join("\n");
  assertEquals(code.match(/plateau/gi)?.length ?? 0, 0, "plateau named again in the renderer");
  // And the whole module names it in no code line (the type lost the field, OI-606).
  const all = src.split("\n").filter((l) => !/^\s*(\/\/|\*|\/\*)/.test(l)).join("\n");
  assertEquals(all.match(/plateau_risk_score/g)?.length ?? 0, 0, "the retired field is back in coach_memory.ts");
});
