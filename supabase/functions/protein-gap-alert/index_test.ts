import { assert, assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { buildProteinGapMessage, pickQuickFix } from "./message.ts";

// Diet plan Unit 2b (2026-11-14, plan diet-food-type-server §2.3, T3): the
// whole 5 x 3 table, written out (not derived from message.ts), plus the
// legacy spellings every writer has stored.
const TABLE: Record<string, [string, string, string]> = {
  veg: [
    "Quick fix: 200g paneer + a glass of milk.",
    "Quick fix: 100g paneer or a scoop of whey.",
    "Quick fix: a glass of milk + 30g almonds.",
  ],
  eggetarian: [
    "Quick fix: 4 boiled eggs + 100g paneer.",
    "Quick fix: 3 boiled eggs + a glass of milk.",
    "Quick fix: 2 boiled eggs.",
  ],
  pescatarian: [
    "Quick fix: 200g fish (rohu, tuna) or 3 boiled eggs + a glass of milk.",
    "Quick fix: 100g fish + a glass of milk.",
    "Quick fix: 2 boiled eggs.",
  ],
  vegan: [
    "Quick fix: 200g firm tofu + a cup of soy milk, or 50g dry soya chunks.",
    "Quick fix: 50g dry soya chunks or a cup of roasted chana.",
    "Quick fix: 30g roasted peanuts + a cup of soy milk.",
  ],
  non_veg: [
    "Quick fix: 150g chicken breast or 4 boiled eggs.",
    "Quick fix: 100g chicken or 3 boiled eggs.",
    "Quick fix: 2 boiled eggs.",
  ],
};

Deno.test("pickQuickFix: the 5 x 3 table at each band edge", () => {
  for (const [key, cells] of Object.entries(TABLE)) {
    assertEquals(pickQuickFix(45, key), cells[0], `${key} >= 40`);
    assertEquals(pickQuickFix(40, key), cells[0], `${key} = 40`);
    assertEquals(pickQuickFix(39, key), cells[1], `${key} 39`);
    assertEquals(pickQuickFix(20, key), cells[1], `${key} = 20`);
    assertEquals(pickQuickFix(19, key), cells[2], `${key} 19`);
  }
});

Deno.test("pickQuickFix: legacy and unknown spellings read through the one normaliser", () => {
  // 'vegetarian' (Edit Profile) and 'veg ' with a space are Veg — the a2b-2
  // P1 regression stays pinned.
  assertEquals(pickQuickFix(45, "vegetarian"), TABLE.veg[0]);
  assertEquals(pickQuickFix(45, "veg "), TABLE.veg[0]);
  // keto (a strategy stored as a food type) and never-chosen are Non-veg.
  assertEquals(pickQuickFix(5, "keto"), TABLE.non_veg[2]);
  assertEquals(pickQuickFix(20, null), TABLE.non_veg[1]);
  // An unknown deliberate value is Veg: never chicken by mistake.
  assertEquals(pickQuickFix(45, "xyz"), TABLE.veg[0]);
});

Deno.test("pickQuickFix: vegan never gets an animal product; eggetarian/pescatarian never meat", () => {
  for (const gap of [45, 25, 5]) {
    const vegan = pickQuickFix(gap, "vegan").toLowerCase();
    for (const w of ["paneer", "a glass of milk", "whey", "egg", "chicken", "fish", "curd"]) {
      assertEquals(vegan.includes(w), false, `vegan ${gap}: ${w}`);
    }
    for (const k of ["eggetarian", "pescatarian"]) {
      const t = pickQuickFix(gap, k).toLowerCase();
      assertEquals(t.includes("chicken") || t.includes("mutton"), false, `${k} ${gap}`);
    }
    assertEquals(pickQuickFix(gap, "eggetarian").toLowerCase().includes("fish"), false);
  }
});

Deno.test("buildProteinGapMessage assembles greeting + gap + quick-fix + CTA", () => {
  const msg = buildProteinGapMessage("Rahul", 45, "veg");
  assertEquals(
    msg,
    "Rahul — 45g short on protein today. Quick fix: 200g paneer + a glass of milk. Want a dinner suggestion?",
  );
});

Deno.test("buildProteinGapMessage: null name omits greeting", () => {
  const msg = buildProteinGapMessage(null, 10, "non_veg");
  assertEquals(msg, "10g short on protein today. Quick fix: 2 boiled eggs. Want a dinner suggestion?");
});

Deno.test("protein-gap-alert no longer calls Gemini", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (src.includes("geminiChat(")) {
    throw new Error("expected geminiChat( to be gone from protein-gap-alert/index.ts");
  }
});

// Founder decision 4 (2026-12-01, OI-538 Landing 4c): the bar is 80 % of the day's target.
import { IN_DAY_PROTEIN_BAR, proteinGapNeeded } from "./message.ts";
Deno.test("decision 4: a push under 80 % of the target, none at or over it; no positive target never pushes", () => {
  assertEquals(IN_DAY_PROTEIN_BAR, 0.8);
  assertEquals(proteinGapNeeded(79, 100), true);
  assertEquals(proteinGapNeeded(79.9, 100), true);
  assertEquals(proteinGapNeeded(80, 100), false);
  assertEquals(proteinGapNeeded(120, 150), false); // exactly 80 %
  assertEquals(proteinGapNeeded(119, 150), true);
  assertEquals(proteinGapNeeded(65, 100), true, "between the old 60 % bar and the new one: now pushed");
  assertEquals(proteinGapNeeded(0, 0), false);
  assertEquals(proteinGapNeeded(0, -5), false);
  assertEquals(proteinGapNeeded(0, Number.NaN), false);
});

// ── OI-538 4c B-pass seat B F6: today's protein and target by the app's rules ─────────────────────────────────────
import { proteinTargetOf, todayProteinByUser } from "./message.ts";

const slotRow = (id: string, user_id: string, date: string, meal_type: string, entries: unknown[]) => ({
  id, user_id, date, rev: 1, meal_type, entries,
  total_calories: 0, total_protein: 999, total_carbs: 0, total_fat: 0, total_fiber: 0,
});

Deno.test("todayProteinByUser: one copy per entry, today only, the restore's clamp; never the raw total_protein", () => {
  const TODAY = "2026-12-02";
  const rows = [
    slotRow("l", "u", TODAY, "lunch", [{ id: "e1", la: "2026-12-02T06:00:00.000Z", t: { protein: 40.4 } }]),
    // The same meal moved to dinner later: counted once (the newer copy).
    slotRow("d", "u", TODAY, "dinner", [{ id: "e1", la: "2026-12-02T08:00:00.000Z", t: { protein: 50 } }]),
    slotRow("s", "u", TODAY, "snacks", [{ id: "e2", la: "2026-12-02T09:00:00.000Z", t: { protein: 2500 } }]), // clamp 2000
    slotRow("y", "u", "2026-12-01", "lunch", [{ id: "e3", t: { protein: 70 } }]), // yesterday
    slotRow("o", "v", TODAY, "lunch", [{ id: "e4", t: { protein: 12 } }]),
  ];
  const m = todayProteinByUser(rows, TODAY);
  assertEquals(m.get("u"), 2050);
  assertEquals(m.get("v"), 12);
});

Deno.test("proteinTargetOf: today's target_history entry; none, malformed or zero is no target", () => {
  const H = [
    { from: "2026-11-01", calories: 2000, protein: 150, carbs: 200, fat: 60, strategy: "balanced", at_ms: 1 },
    { from: "2026-12-02", calories: 1800, protein: 130, carbs: 180, fat: 55, strategy: "balanced", at_ms: 2 },
  ];
  assertEquals(proteinTargetOf(H, "2026-12-02"), 130);
  assertEquals(proteinTargetOf(H, "2026-12-01"), 150);
  assertEquals(proteinTargetOf(null, "2026-12-02"), null);
  assertEquals(proteinTargetOf("garbage", "2026-12-02"), null);
  assertEquals(proteinTargetOf([{ ...H[0], protein: 0 }], "2026-12-02"), null);
});

Deno.test("protein-gap-alert reads the target and intake through those two rules only (presence)", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  const code = src.replace(/\/\*[\s\S]*?\*\//g, " ").replace(/\/\/[^\n]*/g, " ");
  assert(code.includes("const proteinByUser = todayProteinByUser(nutritionRows ?? [], todayIST);"));
  assert(code.includes("const decision = proteinGapDecisionOf(profile.target_history, proteinByUser.get(userId), todayIST);"));
  assert(code.includes("buildProteinGapMessage(firstName, decision.gap, diet)"), "the message uses the decision's gap");
  assert(code.includes("const todayIST = istDateStr();"), "today is the shared IST helper");
  assert(!/proteinGapNeeded\(|consumed \/ target|getTodayIST|istOffset/.test(code), "no second copy of the bar or the IST offset");
  assert(!code.includes("protein_grams"), "no protein_grams target");
  assert(code.includes('.in("meal_type", [...NSLOT_MEAL_TYPES])'), "only the four slots are read (hermes 4c HA F3)");
  // Round 2 R2B F3 (the handler has no seam): today's rows, and each counter on its own branch.
  assert(code.includes('.eq("date", todayIST)'), "today's rows only");
  assert(/if \(decision\.kind === "no_target"\) \{\s*noTarget\+\+;/.test(code), "no target counts noTarget");
  assert(/if \(decision\.kind === "on_track"\) \{\s*onTrack\+\+;/.test(code), "on track counts onTrack");
  assert(!code.includes("daily_targets"), "no snapshot target");
  assert(!code.includes("user_daily_snapshots"), "no snapshot read");
  assert(
    code.includes('.select("id, user_id, date, rev, meal_type, entries, total_calories, total_protein, total_carbs, total_fat, total_fiber")'),
    "the intake read selects every field the restore reads",
  );
});

Deno.test("proteinGapDecisionOf (hermes 4c): no row today pushes the whole target; 79 % sends, 80 % is on track", async () => {
  const { proteinGapDecisionOf } = await import("./message.ts");
  const H = [{ from: "2026-11-01", calories: 2000, protein: 150, carbs: 200, fat: 60, strategy: "balanced", at_ms: 1 }];
  assertEquals(proteinGapDecisionOf(H, undefined, "2026-12-02"), { kind: "send", target: 150, consumed: 0, gap: 150 });
  assertEquals(proteinGapDecisionOf(H, 118.6, "2026-12-02"), { kind: "send", target: 150, consumed: 118.6, gap: 31 }); // rounded, not ceil
  assertEquals(proteinGapDecisionOf(H, 120, "2026-12-02"), { kind: "on_track" });
  assertEquals(proteinGapDecisionOf(null, 0, "2026-12-02"), { kind: "no_target" });
  assertEquals(proteinGapDecisionOf([{ ...H[0], protein: 0 }], 0, "2026-12-02"), { kind: "no_target" });
  // A target dated after today is not the app's yet (historyAsOf): no push.
  assertEquals(proteinGapDecisionOf([{ ...H[0], from: "2026-12-03" }], 0, "2026-12-02"), { kind: "no_target" });
});
