import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { getNutritionHistoryTool, LOGS_TRUNCATED_NOTE, MAX_JUDGED_DAYS } from "../nutrition/getNutritionHistory.ts";
import { fakeSb } from "./fake_sb.ts";
import { istDateStr } from "../../ist_date.ts";

// deno-lint-ignore no-explicit-any
const mkCtx = (sb: any) => ({ userId: "u1", isPro: false, sb, requestId: "t" });
const dayStr = (i: number) => istDateStr(new Date(Date.UTC(2026, 0, 1 + i)));
const logs = (n: number) =>
  Array.from({ length: n }, (_, i) => ({
    id: `l${i}`, user_id: "u1", date: dayStr(i), rev: 1, entries: null, total_calories: 100, total_protein: 10,
    total_carbs: 1, total_fat: 1, total_fiber: 1, meal_type: "lunch",
  }));
const items = (n: number) =>
  Array.from({ length: n }, (_, i) => ({
    id: i + 1, log_id: `l${i}`, food_name: "rice", calories: 1, protein: 1, carbs: 1, fat: 1,
  }));

Deno.test("getNutritionHistory — per_day over 31 days: totals, NO items, note (default call never fails)", async () => {
  const { sb, calls } = fakeSb({ nutrition_logs: logs(60), nutrition_log_items: items(60) });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), {
    date_from: dayStr(0), date_to: dayStr(59), aggregation: "per_day",
  });
  assertEquals(r.days!.length, 60);
  assertEquals(r.days!.every((d) => d.items.length === 0), true);
  assertEquals(r.note, "items omitted for ranges over 31 days");
  assertEquals(calls.some((c) => c.table === "nutrition_log_items"), false);
});

Deno.test("getNutritionHistory — per_day within 31 days attaches items", async () => {
  const { sb } = fakeSb({ nutrition_logs: logs(10), nutrition_log_items: items(10) });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), {
    date_from: dayStr(0), date_to: dayStr(9), aggregation: "per_day",
  });
  assertEquals(r.days!.every((d) => d.items.length === 1), true);
  assertEquals(r.note, undefined);
});

Deno.test("getNutritionHistory — total never reads items", async () => {
  const { sb, calls } = fakeSb({ nutrition_logs: logs(10), nutrition_log_items: items(10) });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), {
    date_from: dayStr(0), date_to: dayStr(9), aggregation: "total",
  });
  assertEquals(r.summary.days_with_logs, 10);
  assertEquals(calls.some((c) => c.table === "nutrition_log_items"), false);
});

Deno.test("getNutritionHistory — 1,200 log rows are all read (paging past the 1,000 cap)", async () => {
  const many = Array.from({ length: 1200 }, (_, i) => ({
    id: `l${String(i).padStart(5, "0")}`, user_id: "u1", date: dayStr(i % 300), total_calories: 1,
    total_protein: 0, total_carbs: 0, total_fat: 0, total_fiber: 0, meal_type: "x",
  }));
  const { sb } = fakeSb({ nutrition_logs: many });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), {
    date_from: dayStr(0), date_to: dayStr(299), aggregation: "total",
  });
  assertEquals(r.total!.meal_count, 1200);
});

Deno.test("getNutritionHistory — 31-day boundary attaches items, 32 does not", async () => {
  const { sb } = fakeSb({ nutrition_logs: logs(32), nutrition_log_items: items(32) });
  const r31 = await getNutritionHistoryTool.handler!(mkCtx(sb), {
    date_from: dayStr(0), date_to: dayStr(30), aggregation: "per_day",
  });
  assertEquals(r31.note, undefined);
  const r32 = await getNutritionHistoryTool.handler!(mkCtx(sb), {
    date_from: dayStr(0), date_to: dayStr(31), aggregation: "per_day",
  });
  assertEquals(r32.note, "items omitted for ranges over 31 days");
});

// ── OI-538 Landing 4c (founder decision 3): the app's Nutrition History rule ────────────────────────────────────

const slot = (id: string, date: string, meal_type: string, kcal: number, protein: number, rev = 1) => ({
  id, user_id: "u1", date, rev, meal_type, entries: null,
  total_calories: kcal, total_protein: protein, total_carbs: 100, total_fat: 40, total_fiber: 5,
});
const profile = (history: unknown) => ({ user_profile: [{ user_id: "u1", target_history: history }] });
const T2000 = [{ from: "2025-01-01", calories: 2000, protein: 150, carbs: 200, fat: 60, strategy: "balanced", at_ms: 1 }];
const D = (i: number) => istDateStr(new Date(Date.UTC(2026, 0, 10 + i)));

Deno.test("4c: per-day status, averages over COMPLETE days only, on-target count", async () => {
  const { sb } = fakeSb({
    ...profile(T2000),
    nutrition_logs: [
      slot("a", D(0), "lunch", 2000, 150), // on target
      slot("b", D(1), "lunch", 2100, 120), // low protein
      slot("c", D(2), "lunch", 300, 20), // partial (< 25 % of 2000): never averaged
      slot("d", D(3), "breakfast", 1200, 80),
      slot("e", D(3), "dinner", 1200, 80), // 2400: over
    ],
  });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: D(0), date_to: D(3), aggregation: "per_day" });
  assertEquals(r.days!.map((d) => [d.date, d.status, d.total_calories]), [
    [D(0), "onTarget", 2000], [D(1), "lowProtein", 2100], [D(2), "partial", 300], [D(3), "over", 2400],
  ]);
  assertEquals(r.days![3].meal_count, 2);
  assertEquals(r.summary.days_with_logs, 4);
  assertEquals(r.summary.complete_days, 3);
  assertEquals(r.summary.averages_over_complete_days!.calories, 2166.7);
  assertEquals(r.summary.averages_over_complete_days!.protein, 143.3); // (150 + 120 + 160) / 3
  assertEquals(r.summary.on_target, { days: 1, judged: 3 });
  assertEquals(r.summary.targets_unavailable, undefined);
});

Deno.test("4c: the later rev of a slot wins (the app's totals), meal_count stays the raw row count", async () => {
  const { sb } = fakeSb({
    ...profile(T2000),
    nutrition_logs: [slot("a", D(0), "lunch", 900, 50, 1), slot("b", D(0), "lunch", 2000, 150, 2)],
  });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: D(0), date_to: D(0), aggregation: "total" });
  assertEquals(r.total!.total_calories, 2000);
  assertEquals(r.total!.meal_count, 2);
  assertEquals(r.summary.on_target, { days: 1, judged: 1 });
});

Deno.test("4c: no target -> complete days averaged, nothing judged; a failed target read -> targets_unavailable", async () => {
  const rows = [slot("a", D(0), "lunch", 1500, 90), slot("b", D(1), "lunch", 250, 10)];
  const none = await getNutritionHistoryTool.handler!(mkCtx(fakeSb({ nutrition_logs: rows }).sb), {
    date_from: D(0), date_to: D(1), aggregation: "per_day",
  });
  assertEquals(none.days!.map((d) => d.status), ["logged", "partial"]);
  assertEquals(none.summary.complete_days, 1);
  assertEquals(none.summary.averages_over_complete_days!.calories, 1500);
  assertEquals(none.summary.on_target, null);

  const failed = await getNutritionHistoryTool.handler!(
    mkCtx(fakeSb({ nutrition_logs: rows }, { failTables: ["user_profile"] }).sb),
    { date_from: D(0), date_to: D(1), aggregation: "per_day" },
  );
  assertEquals(failed.summary.targets_unavailable, true);
  assertEquals(failed.days!.map((d) => [d.status, d.total_calories]), [[null, 1500], [null, 250]]);
  assertEquals(failed.summary.complete_days, null);
  assertEquals(failed.summary.averages_over_complete_days, null);
  assertEquals(failed.summary.on_target, null);
  assertEquals(failed.summary.days_with_logs, 2);
});

Deno.test("4c: logged days but none complete -> no averages (never an object of nulls), nothing judged", async () => {
  const { sb } = fakeSb({ ...profile(T2000), nutrition_logs: [slot("a", D(0), "lunch", 300, 20)] });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: D(0), date_to: D(0), aggregation: "per_day" });
  assertEquals(r.summary.days_with_logs, 1);
  assertEquals(r.summary.complete_days, 0);
  assertEquals(r.summary.averages_over_complete_days, null);
  assertEquals(r.summary.on_target, null);
});

Deno.test("4c: a day judged against the target in force on it", async () => {
  const hist = [...T2000, { from: D(1), calories: 1600, protein: 120, carbs: 150, fat: 50, strategy: "balanced", at_ms: 2 }];
  const { sb } = fakeSb({ ...profile(hist), nutrition_logs: [slot("a", D(0), "lunch", 2000, 150), slot("b", D(1), "lunch", 2000, 150)] });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: D(0), date_to: D(1), aggregation: "per_day" });
  assertEquals(r.days!.map((d) => d.status), ["onTarget", "over"]);
});

Deno.test("4c: the description says complete-day averages; the switch OFF restores the old words", async () => {
  const { applyParityDeclarations } = await import("../../parity_declarations.ts");
  const { toolToFunctionDeclaration } = await import("../zodToGemini.ts");
  const decl = toolToFunctionDeclaration(getNutritionHistoryTool as any);
  if (!decl.description.includes("averages over complete days only")) throw new Error("ON text missing");
  const off = applyParityDeclarations([decl], false)[0];
  if (!off.description.startsWith("Returns aggregated nutrition data for a PAST date range.")) throw new Error("OFF text wrong");
});

Deno.test("4c B-pass F4: a range longer than ten years judges only its last MAX_JUDGED_DAYS days, and says so", async () => {
  // A row before the floor (2010) is never read: it neither fills the page budget nor counts in meal_count (hermes 4c).
  const { sb } = fakeSb({
    ...profile(T2000),
    nutrition_logs: [slot("old", "2010-06-01", "lunch", 900, 40), slot("a", D(0), "lunch", 2000, 150)],
  });
  const t0 = performance.now();
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: "0001-01-01", date_to: D(5), aggregation: "total" });
  assert(performance.now() - t0 < 2000, "bounded work");
  assertEquals(r.summary.judged_from, istDateStr(new Date(Date.UTC(2026, 0, 15) - (MAX_JUDGED_DAYS - 1) * 86_400_000)));
  assertEquals(r.summary.on_target, { days: 1, judged: 1 });
  assertEquals(r.total!.meal_count, 1);
  assertEquals(r.total!.total_calories, 2000);
  // A range inside the bound names no judged_from.
  const short = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: D(0), date_to: D(5), aggregation: "total" });
  assertEquals(short.summary.judged_from, undefined);
});

Deno.test("round 2 R2B F6: a log read cut by its page budget judges nothing (totals stay, a lower bound)", async () => {
  const rows = Array.from({ length: 12 }, (_, i) => slot(`c${i}`, D(i), "lunch", 2000, 150));
  const { sb } = fakeSb({ ...profile(T2000), nutrition_logs: rows }, { pageCap: 1 });
  const r = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: D(0), date_to: D(11), aggregation: "per_day" });
  assertEquals(r.truncated, true);
  assertEquals(r.summary.logs_truncated, true);
  assertEquals(r.summary.targets_unavailable, undefined);
  assertEquals([r.summary.complete_days, r.summary.averages_over_complete_days, r.summary.on_target], [null, null, null]);
  assert(r.days!.every((d) => d.status === null));
  assertEquals(r.note, LOGS_TRUNCATED_NOTE); // the model is told why (staged review F2)
  const tot = await getNutritionHistoryTool.handler!(mkCtx(sb), { date_from: D(0), date_to: D(11), aggregation: "total" });
  assertEquals(tot.note, LOGS_TRUNCATED_NOTE);
  // Not cut: judged as usual, no flag.
  const ok = await getNutritionHistoryTool.handler!(mkCtx(fakeSb({ ...profile(T2000), nutrition_logs: rows.slice(0, 3) }).sb), {
    date_from: D(0), date_to: D(2), aggregation: "per_day",
  });
  assertEquals(ok.summary.logs_truncated, undefined);
  assertEquals(ok.note, undefined);
  assertEquals(ok.summary.on_target, { days: 3, judged: 3 });
});
