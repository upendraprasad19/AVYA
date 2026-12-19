// OI-650 (docs/plans/coach-one-rule-batch5.md, PR 2): which whole messages are a clear meal ask, and
// when the first tool round is made to call suggestMeal.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  forcedFirstToolFor,
  isClearMealAsk,
  isSuggestMealForceDisabled,
  MEAL_ASK_MAX_CHARS,
  remainingKcalOf,
} from "./meal_ask.ts";

const fixture: { rows: Array<{ text: string; ask: boolean }> } = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/meal_ask_fixture.json", import.meta.url)),
);

Deno.test("meal ask: every fixture message is classified as the fixture says, twice in a row", () => {
  assertEquals(fixture.rows.length >= 120, true);
  // Twice: a regex with the `g` flag would answer differently on the second call.
  for (const pass of [1, 2]) {
    const wrong = fixture.rows.filter((r) => isClearMealAsk(r.text) !== r.ask).map((r) => `${r.ask}: ${r.text.slice(0, 70)}`);
    assertEquals(wrong, [], `pass ${pass}`);
  }
  assertEquals(fixture.rows.filter((r) => r.ask).length >= 60, true);
  assertEquals(fixture.rows.filter((r) => !r.ask).length >= 50, true);
});

Deno.test("meal ask: the fixture holds the rows each rule needs", () => {
  const has = (text: string, ask: boolean) => fixture.rows.some((r) => r.text === text && r.ask === ask);
  // the founder's message of OI-650
  assertEquals(has("Suggest a high protein dinner now again", true), true);
  // the curly apostrophe (U+2019), built from its code so this file stays ASCII
  assertEquals(has(`what${String.fromCharCode(0x2019)}s a good dinner`, true), true);
  // the length bound: a clear ask of exactly 160 characters and the same one of 161
  const at = fixture.rows.filter((r) => r.text.length === MEAL_ASK_MAX_CHARS);
  const over = fixture.rows.filter((r) => r.text.length === MEAL_ASK_MAX_CHARS + 1);
  assertEquals(at.map((r) => r.ask), [true]);
  assertEquals(over.map((r) => r.ask), [false]);
  assertEquals(over[0].text.startsWith(at[0].text), true);
  // anchored at both ends: a lead-in and a trailing second request
  assertEquals(has("i ate dal, what should i eat for dinner", false), true);
  assertEquals(has("what should i eat for dinner and log it", false), true);
  // each mandatory "for <meal>"
  for (const t of ["what should I have today", "what should i have", "what do i eat", "what can I eat", "suggest something", "what do you suggest", "any ideas", "suggestions"]) {
    assertEquals(has(t, false), true, t);
  }
});

Deno.test("meal ask: a non-string is never an ask", () => {
  for (const v of [null, undefined, 5, {}, ["what should i eat"]]) assertEquals(isClearMealAsk(v), false);
});

const snap = (target: unknown, logged: unknown, extra: Record<string, unknown> = {}) => ({
  daily_targets: { calories: target },
  today_nutrition: { calories_logged: logged },
  ...extra,
});

Deno.test("meal ask: the remaining calories are the target minus what is logged, or unknown", () => {
  assertEquals(remainingKcalOf(snap(2000, 1400)), 600);
  assertEquals(remainingKcalOf(snap(1400, 2000)), -600);
  assertEquals(remainingKcalOf(snap(2000, 0)), 2000);
  // the app sends null targets with the flag; a snapshot that still carries numbers is not trusted either
  assertEquals(remainingKcalOf(snap(2000, 1400, { targets_are_default: true })), null);
  assertEquals(remainingKcalOf(snap(2000, 1400, { targets_are_default: false })), 600);
  assertEquals(remainingKcalOf({ daily_targets: null, today_nutrition: { calories_logged: 100 } }), null);
  assertEquals(remainingKcalOf({ daily_targets: { calories: 2000 } }), null);
  // B-pass finding 4: a targets object with no calories is unknown, never a default
  assertEquals(remainingKcalOf({ daily_targets: {}, today_nutrition: { calories_logged: 100 } }), null);
  assertEquals(remainingKcalOf({ daily_targets: { calories: null }, today_nutrition: { calories_logged: 100 } }), null);
  assertEquals(remainingKcalOf({ daily_targets: { calories: 2000 }, today_nutrition: {} }), null);
  assertEquals(remainingKcalOf({ today_nutrition: { calories_logged: 100 } }), null);
  assertEquals(remainingKcalOf(snap("2000", 1400)), null);
  assertEquals(remainingKcalOf(snap(2000, "1400")), null);
  assertEquals(remainingKcalOf(snap(NaN, 1400)), null);
  assertEquals(remainingKcalOf(snap(2000, Infinity)), null);
  for (const v of [null, undefined, "{}", 7, [], [snap(2000, 100)]]) assertEquals(remainingKcalOf(v), null);
});

Deno.test("meal ask: the tool is forced only for a PRO caller, a clear ask, a known budget of 50 to 3000, and the switch off", () => {
  const ask = "what should I eat for dinner?";
  const base = { message: ask, snapshot: snap(2000, 1400), isPro: true, off: false };
  assertEquals(forcedFirstToolFor(base), "suggestMeal");
  assertEquals(forcedFirstToolFor({ ...base, isPro: false }), null);
  assertEquals(forcedFirstToolFor({ ...base, off: true }), null);
  assertEquals(forcedFirstToolFor({ ...base, message: "is paneer a good dinner" }), null);
  assertEquals(forcedFirstToolFor({ ...base, snapshot: null }), null);
  assertEquals(forcedFirstToolFor({ ...base, snapshot: snap(2000, 1400, { targets_are_default: true }) }), null);
  for (const [left, want] of [[49, null], [50, "suggestMeal"], [3000, "suggestMeal"], [3001, null], [-200, null], [0, null]] as const) {
    assertEquals(forcedFirstToolFor({ ...base, snapshot: snap(5000, 5000 - left) }), want, String(left));
  }
});

Deno.test("meal ask: the switch is exactly the string true", () => {
  const env = (v: string | undefined) => (_: string) => v;
  assertEquals(isSuggestMealForceDisabled(env("true")), true);
  for (const v of ["TRUE", "1", "false", "", undefined]) assertEquals(isSuggestMealForceDisabled(env(v)), false, String(v));
  const seen: string[] = [];
  isSuggestMealForceDisabled((n) => (seen.push(n), undefined));
  assertEquals(seen, ["DISABLE_SUGGEST_MEAL_FORCE"]);
});
