// i-see-you-callout calls serve() at module scope, so the handler cannot be
// imported; the shared rule is behaviourally tested in _shared/recent_prs_test.ts.
// These pins keep the wiring (L1b B1/B2/B3) from regressing.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
const pr = src.slice(src.indexOf("async function checkPRAfterBadSleep"), src.indexOf("async function checkPreDawnWorkout"));

Deno.test("PR-after-bad-sleep reads ALL last-24h rows (no is_pr filter) and routes through recentLivePrs", () => {
  assert(!pr.includes('.eq("is_pr", true)'), "is_pr must not be filtered server-side (dedupe first)");
  assert(pr.includes("recentLivePrs("), "must dedupe + recency-day via recentLivePrs");
  assert(pr.includes('.is("deleted_at", null)'));
  assert(pr.includes(".limit(1000)"));
});

Deno.test("PR-after-bad-sleep never renders `weight × N reps` from the cumulative field", () => {
  assertEquals(pr.includes('.join(" × ")'), false);
  assertEquals(pr.includes("×"), false, "no weight × reps rendering at all");
  assertEquals(pr.includes("${pr.reps} reps"), false, "cumulative reps are never a per-set count");
});

// OI-538 Landing 4e-i-a + B-pass (behaviour in pr_moment_test.ts): the moment, its sleep date, name and value all
// come from prAfterBadSleep; the row's weight / reps are never the value.
Deno.test("PR-after-bad-sleep takes the whole moment from prAfterBadSleep, never the row's weight or reps", () => {
  assert(pr.includes("const moment = await prAfterBadSleep("), "the moment comes from pr_moment.ts");
  assert(pr.includes("if (moment === null) return null;"), "no moment -> nothing");
  assert(pr.includes("text: moment.message,"));
  // B-pass C3, OI-727 (behaviour in pr_moment_test.ts): the hours come from the tested reader, and index.ts has no
  // read of the table and no rule of its own.
  assert(pr.includes("    sleepHoursReader(supabase, userId),\n  );"));
  assertEquals(src.includes('"sleep_logs"'), false, "the night is read in pr_moment.ts only");
  assertEquals(/sleepHoursOf|duration_hrs/.test(src), false, "no second copy of the row rule");
  assertEquals(pr.includes("prs[0]"), false, "no row is picked outside pr_moment.ts");
  assertEquals(pr.includes("pr.weight_kg"), false);
  assertEquals(pr.includes("total reps"), false);
});

// The Saturday callout (OI-492 gate, OI-538 Landing 4a copy) lives in ./saturday.ts since the 4a B-pass (seat C F6):
// importable, so saturday_test.ts tests it behaviourally. index.ts only calls it.
const sat = await Deno.readTextFile(new URL("./saturday.ts", import.meta.url));

Deno.test("index.ts calls the Saturday check from saturday.ts and keeps no copy of it", () => {
  assert(src.includes('import { checkFirstInStreakSaturday } from "./saturday.ts";'));
  assert(src.includes("await checkFirstInStreakSaturday(supabase, userId)"));
  assertEquals(src.includes("async function checkFirstInStreakSaturday"), false);
  assertEquals(/"[^"\n]*two weeks of consistent work[^"\n]*"/.test(src + sat), false, "no string promises a streak");
});

Deno.test("saturday.ts gates on readDeepStreak by default and keeps no row-count gate on logged_at", async () => {
  assert(sat.includes('import { readDeepStreak } from "./streak_gate.ts";'));
  assert(sat.includes("const readDeep = opts.readDeep ?? readDeepStreak;"), "the real gate is the default");
  assertEquals(sat.includes("since28d"), false, "the 28-day ISO-timestamp window is retired");
  assertEquals(/head:\s*true[\s\S]{0,200}?\.gte\("logged_at", since/.test(sat), false);
  const gate = await Deno.readTextFile(new URL("./streak_gate.ts", import.meta.url));
  assert(/export const DEEP_STREAK_MIN_DAYS = 14;/.test(gate), "the copy's 14 is the gate's 14");
});
