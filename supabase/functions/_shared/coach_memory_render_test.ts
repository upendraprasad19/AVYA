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

// B-pass seat B F1: a line re-added behind another threshold or label. Every score from 0 to 1 in steps of 0.01
// (0.5 and 0.7 were the old thresholds) renders the same block as no score at all.
Deno.test("no plateau score from 0 to 1 changes the block", () => {
  const none = renderCoachMemoryBlock(memory({ dropout_risk_score: 0.9 }));
  for (let i = 0; i <= 100; i++) {
    const score = i / 100;
    const block = renderCoachMemoryBlock(memory({ dropout_risk_score: 0.9, plateau_risk_score: score }));
    assertEquals(block, none, `plateau score ${score} changed the block`);
  }
});

Deno.test("a dropout score of 0.9 still renders its line beside a plateau score", () => {
  const block = renderCoachMemoryBlock(memory({ dropout_risk_score: 0.9, plateau_risk_score: 0.9 }));
  assert(block.includes("- Risk: dropout_risk=0.90 (be encouraging, do not pile on demands)."), block);
  assert(!/plateau/i.test(block), `plateau text in the prompt: ${block}`);
});

Deno.test("the renderer source never reads plateau_risk", async () => {
  const src = await Deno.readTextFile(new URL("./coach_memory.ts", import.meta.url));
  // Comments out (block, whole-line and trailing), so a comment that names the field is not a read (seat B F1c).
  const code = src
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .split("\n")
    .map((l) => l.replace(/(^|[^:"'`])\/\/.*$/, "$1"))
    .join("\n");
  const body = code.slice(code.indexOf("export function renderCoachMemoryBlock"));
  // `plateau_risk`, not the whole name: a split key (`"plateau_risk" + "_score"`) still names it (seat B F1b).
  assert(!body.includes("plateau_risk"), "renderCoachMemoryBlock reads plateau_risk again");
});
