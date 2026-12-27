// OI-767 (docs/plans/coach-says-and-does.md, 2): an answer that says the plan is changed while no tool was called goes
// back to the model once, and what still says so gets a line that nothing has changed. The first sentences are the
// live ones of 2026-12-27.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { httpError, installFakeFetch, okText, okToolCall } from "./gemini_fake_fetch.ts";
import { claimsPlanChange, NO_TOOL_WAS_CALLED, NOTHING_CHANGED_LINE, planClaimCheckOff } from "./plan_change_claim.ts";
import type { ToolContext } from "./tools/types.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { runToolLoop, HARD_FAILURE_APOLOGY_ROUNDS_EXHAUSTED } = await import("./tool-loop.ts");

const LIVE = "Negative, Recruit. I cannot diagnose or treat injuries.\n\nI am modifying your upcoming scheduled workouts to work around your knee. I will swap exercises that load the joint for safe substitutes. Review the changes in your plan.";

Deno.test("claims", () => {
  for (
    const t of [
      LIVE,
      "I'm modifying your upcoming scheduled workouts to work around this.", "Review the diff on the Train tab.", "`modifyWorkoutForInjury(bodyPart='shoulder', severity='moderate')`", "(I am calling modifyWorkoutForInjury for the knee)",
      "I am adjusting your upcoming scheduled workouts to avoid loading your shoulder. Here is the new lay:", "Confirm this change to apply it to your schedule.", "Review the changes below and confirm.",
      "Acknowledged. I've adjusted your upcoming workouts to protect your shoulder.", "Queued. Tap APPLY to confirm.", "Queued. Tap **APPLY** to confirm.", "I’ve swapped out overhead movements so you do not load the joint.", "Your plan has been updated.", "I have now moved your sessions to Tuesday.",
    ]
  ) assert(claimsPlanChange(t), t);
});

Deno.test("no claims: an offer, a refusal, advice, the app's own card, a log", () => {
  for (
    const t of [
      "Tell me where it hurts and I will adjust your workouts.", "I can adjust your plan if you want.", "I have not changed your plan.", "Nothing in your plan has changed.", "You can swap exercises on the Train tab.", "Swap squats for leg press if it hurts.",
      "The app suggests increasing protein. The card is on your Home screen. Your call.", "Queued. Tap CONFIRM to log it.", "Queued. It logs in 5 seconds unless you tap SKIP.", "Your plan changes next week, in week 4.", "I am proud of your training this week.", "I've noted the shoulder pain.",
      "I've changed my mind about your diet.", NOTHING_CHANGED_LINE, '<ICBF_LOG>{"action":"log_water"}</ICBF_LOG> I have updated your plan.',
    ]
  ) assertEquals(claimsPlanChange(t), false, t);
});

const ctx = (isPro = true): ToolContext => ({ userId: "u", isPro, sb: null as any, requestId: "r" });
async function run(script: any[], opts: { planClaimCheck?: boolean; isPro?: boolean; maxRounds?: number } = {}) {
  const { calls, restore } = installFakeFetch(script);
  const log = console.log, err = console.error;
  const logs: string[] = [];
  console.log = (...a: unknown[]) => logs.push(a.join(" "));
  console.error = () => {};
  try {
    const result = await runToolLoop({
      systemPrompt: "you are The Captain", userMessage: "my knee hurts", ctx: ctx(opts.isPro ?? true), model: "gemini-3.1-flash-lite",
      planClaimCheck: opts.planClaimCheck ?? true, ...(opts.maxRounds ? { maxRounds: opts.maxRounds } : {}),
    });
    return { calls, result, asked: logs.filter((l) => l.includes("plan_change_claimed_without_a_tool")).length };
  } finally {
    console.log = log;
    console.error = err;
    restore();
  }
}
const injury = okToolCall("modifyWorkoutForInjury", { bodyPart: "knee", severity: "moderate" });

Deno.test("asked again, the model calls the tool: the card comes, and the claim never reaches the user", async () => {
  const { calls, result, asked } = await run([okText(LIVE), injury, okText("Queued. Tap APPLY to confirm.")]);
  assertEquals([calls.length, asked], [3, 1]);
  assertEquals(result.intents.map((i) => i.type), ["modify_workout_for_injury"]);
  assertEquals(result.text, "Queued. Tap APPLY to confirm.");
  const sent = calls[1].body.contents;
  assertEquals(sent.slice(-2).map((c: any) => [c.role, c.parts[0].text]), [["model", LIVE], ["user", NO_TOOL_WAS_CALLED]]);
});

Deno.test("asked again, it answers without the claim: that answer alone", async () => {
  const { result, asked } = await run([okText(LIVE), okText("Rest the knee and see a doctor.")]);
  assertEquals([result.text, asked, result.intents.length], ["Rest the knee and see a doctor.", 1, 0]);
});

Deno.test("it claims it again: asked once only, and the user is told that nothing has changed", async () => {
  const { calls, result, asked } = await run([okText(LIVE), okText("I've adjusted your plan.")]);
  assertEquals([calls.length, asked], [2, 1]);
  assertEquals(result.text, `I've adjusted your plan.\n\n${NOTHING_CHANGED_LINE}`);
  assertEquals(result.hadHardFailure, false);
});

Deno.test("the second try fails or runs out of rounds: the first answer with the line, no apology, no refund", async () => {
  const want = `${LIVE}\n\n${NOTHING_CHANGED_LINE}`;
  const failed = await run([okText(LIVE), ...Array.from({ length: 12 }, () => httpError(400))]);
  assertEquals([failed.result.text, failed.result.hadHardFailure, failed.result.failureKind], [want, false, "none"]);
  const out = await run([okText(LIVE), okToolCall("noSuchTool", {}), okToolCall("noSuchTool", {})]);
  assertEquals([out.result.text, out.result.hadHardFailure], [want, false]);
  // The last round has no second try.
  const last = await run([okText(LIVE)], { maxRounds: 1 });
  assertEquals([last.calls.length, last.result.text], [1, want]);
});

Deno.test("a card of this answer backs the claim; an answer without one goes out as it is; off is as before", async () => {
  const backed = await run([injury, okText("I've adjusted your workouts. Tap APPLY to confirm.")]);
  assertEquals([backed.calls.length, backed.asked, backed.result.text], [2, 0, "I've adjusted your workouts. Tap APPLY to confirm."]);
  const plain = await run([okText("Rest the knee.")]);
  assertEquals([plain.calls.length, plain.result.text], [1, "Rest the knee."]);
  const off = await run([okText(LIVE)], { planClaimCheck: false });
  assertEquals([off.calls.length, off.result.text], [1, LIVE]);
  const exhausted = await run([okToolCall("noSuchTool", {}), okToolCall("noSuchTool", {}), okToolCall("noSuchTool", {})]);
  assertEquals([exhausted.result.text, exhausted.result.hadHardFailure], [HARD_FAILURE_APOLOGY_ROUNDS_EXHAUSTED, true]);
});

Deno.test("the switch, and ai-proxy's one use of it", async () => {
  assertEquals(planClaimCheckOff((n) => n === "DISABLE_COACH_PLAN_CLAIM_CHECK" ? "true" : undefined), true);
  for (const v of [undefined, "", "TRUE", "1"]) assertEquals(planClaimCheckOff(() => v), false);
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertStringIncludes(src, "\n        planClaimCheck: !planClaimCheckOff(),\n");
});
