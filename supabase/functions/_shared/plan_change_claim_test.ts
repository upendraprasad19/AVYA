// OI-767 (docs/plans/coach-says-and-does.md, 2): an answer that says the plan is changed while no tool was called goes
// back to the model once, and what still says so gets a line that nothing has changed. The first sentences are the
// live ones of 2026-12-27.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { httpError, installFakeFetch, okText, okToolCall, okToolCalls } from "./gemini_fake_fetch.ts";
import { claimsPlanChange, NO_TOOL_WAS_CALLED, NOTHING_CHANGED_LINE, NOTHING_CHANGED_LINE_FREE, planClaimCheckOff, NOTHING_ELSE_LINE } from "./plan_change_claim.ts";
import type { ToolContext } from "./tools/types.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { runToolLoop, HARD_FAILURE_APOLOGY_ROUNDS_EXHAUSTED } = await import("./tool-loop.ts");

const LIVE = "Negative, Recruit. I cannot diagnose or treat injuries.\n\nI am modifying your upcoming scheduled workouts to work around your knee. I will swap exercises that load the joint for safe substitutes. Review the changes in your plan.";

const CLAIMS = [
  "I'm modifying your upcoming scheduled workouts to work around this.", "Review the diff on the Train tab.", "I am adjusting your upcoming scheduled workouts to avoid loading your shoulder. Here is the new lay:", "Confirm this change to apply it to your schedule.", "Review the changes below and confirm.", "Acknowledged. I've adjusted your upcoming workouts to protect your shoulder.",
  "Queued. Tap APPLY to confirm.", "I’ve swapped out overhead movements so you do not load the joint.", "Your plan has been updated.", "I have now moved your sessions to Tuesday.", "I adjusted your plan for the shoulder.", "I swapped bench for a machine press in your workout.",
  "Plan updated.", "Your plan is now updated.", "Your plan is updated.", "I made the changes to your plan.", "I've made a change to your workout.", "Changes applied to your plan.",
  "I've queued the change.", "Sit tight while I modify your workout.", "I'm moving your leg day to Thursday.", "Done, I've moved your leg day.", "Maine aapka plan badal diya hai.", "I've taken the overhead press out of your workout.",
  "I am pulling the squats from your plan for now.", "I've lowered your training volume, so your workouts are lighter.", "I've moved Thursday's session to Friday.", "I'm scaling back your sessions this week.", "(I am calling modifyWorkoutForInjury for the knee)", "Queued. Tap **APPLY** to confirm.",
  "`modifyWorkoutForInjury(bodyPart='shoulder', severity='moderate')`",
  // Found by the second review and the code review.
  "I swapped squats for the leg press in your workout, so eat enough protein.",
  "Modifying your upcoming workouts now.", "Adjusting your plan to keep the shoulder safe.", "I've gone ahead and modified your workouts.",
  "I've gone ahead and rescheduled your leg day.", "I'll modify your upcoming workouts so the shoulder gets a break.", "I will now modify your plan.",
  "Here's the updated plan:", "I've dropped the overhead press from your workout.", "I have dropped squats from this week's training.", "I've put leg day on Friday.",
  "Your workout is now lighter.", "Your session is now lighter.", "Done! I swapped the overhead press for lateral raises.",
  "Your workout was adjusted to protect your knee.", "I've cut your sessions this week.", "I've set today's workout to light.",
  "I've cut the overhead work from your plan.",
];
const NONE = [
  "Tell me where it hurts and I will adjust your workouts.", "I can adjust your plan if you want.", "I have not changed your plan.", "Nothing in your plan has changed.", "You can swap exercises on the Train tab.", "Swap squats for leg press if it hurts.",
  "The app suggests increasing protein. The card is on your Home screen. Your call.", "Queued. Tap CONFIRM to log it.", "Your plan changes next week, in week 4.", "I am proud of your training this week.", "I've noted the shoulder pain.", "I've changed my mind about your diet.",
  "I've taken a look at your plan.", "I've pulled up your training history.", "I'm moving on to your plan for this week.", "I'm taking your sleep into account for the workout.", "I'm clearing up the confusion about your plan.", "I have taken your week into account.",
  "I've changed my mind about your schedule.", "I'm pulling your numbers: your week looks consistent.", "I've scaled back my expectations for your training.", "Yesterday I moved your leg day to Friday.", "Once your plan is updated, you will see it.", "If your plan is changed, tell me.",
  "I've reviewed your week.", "I'm looking at your plan.", "Your workout is done. Good work.", "You've made changes to your plan.", "I've taken note of your training days.", "Your plan was changed 2 days ago.",
  "I haven't changed your plan.", "I've cleared that up. Your plan stands.", "Your schedule is clear on Friday.", "You moved your workout to Tuesday.", "I don't see a changed workout.", "Last week I adjusted your sessions.",
  "Queued. It logs in 5 seconds unless you tap SKIP.", "<ICBF_LOG>{\"action\":\"log_water\"}</ICBF_LOG> I have updated your plan.",
  "I've swapped the rice for quinoa to match your training days.", "I adjusted the portion sizes so they fit your workout days, a lighter dinner.",
  "I modified the recipe so it works for your week.", "I updated your protein target based on your training.",
  "I have removed the dairy from this meal, good for your training days.", "I updated my notes on your sleep plan.", "I've updated my recommendation for your training.",
  "I've replaced that with a simpler idea for your week.", "I swapped the order of my suggestions for your day.", "Yes, I adjusted your plan on Monday.",
  "On Tuesday I adjusted your workout for your knee.", "Great question! I changed your workout earlier today.", "I changed nothing in your plan.",
  "Tell me where it hurts, and I will adjust your workouts.", "I will adjust your workouts once you tell me where it hurts.", "I'll adjust your plan if you want.",
  "You can make your workouts shorter.", "Swapped rice for roti? Good.", "I'll keep your plan as it is.", "Your next workout is on Friday.",
  "Your plan is updated every Sunday based on your progress.", "Your workouts are adjusted each phase.", "Review the changes in your sleep this week.", "Your plan was updated on Monday after your injury.", "I've updated my understanding of your schedule.", "I've made some changes to my approach.",
];

Deno.test("claims, a tool's name and the live answer too", () => {
  for (const t of [LIVE, ...CLAIMS]) assert(claimsPlanChange(t), t);
});

Deno.test("no claims: an offer, a refusal, advice, another day, a thought, the app's own card, a log", () => {
  for (const t of [...NONE, NOTHING_CHANGED_LINE, NOTHING_CHANGED_LINE_FREE]) assertEquals(claimsPlanChange(t), false, t);
});

const ctx = (isPro = true): ToolContext => ({ userId: "u", isPro, sb: null as any, requestId: "r" });
async function run(script: any[], opts: { planClaimCheck?: boolean; isPro?: boolean; maxRounds?: number; withoutTools?: boolean; capabilities?: string[] } = {}) {
  const { calls, restore } = installFakeFetch(script);
  const log = console.log, err = console.error;
  const logs: string[] = [];
  console.log = (...a: unknown[]) => logs.push(a.join(" "));
  console.error = () => {};
  try {
    const result = await runToolLoop({
      systemPrompt: "you are The Captain", userMessage: "my knee hurts", ctx: ctx(opts.isPro ?? true), model: "gemini-3.1-flash-lite",
      planClaimCheck: opts.planClaimCheck ?? true, ...(opts.maxRounds ? { maxRounds: opts.maxRounds } : {}), ...(opts.withoutTools ? { withoutTools: true } : {}),
      ...(opts.capabilities ? { capabilities: new Set(opts.capabilities) } : {}),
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

Deno.test("who has no tool for an injury is not told to ask for one", async () => {
  const { calls, result } = await run([okText(LIVE), okText("I've adjusted your plan.")], { isPro: false });
  assertEquals(calls.length, 2);
  assertEquals(result.text, `I've adjusted your plan.\n\n${NOTHING_CHANGED_LINE_FREE}`);
});

Deno.test("without tools the request names none; with them it does", async () => {
  const none = await run([okText("Call 112.")], { withoutTools: true });
  assertEquals([none.calls[0].body.tools, none.result.text], [undefined, "Call 112."]);
  const all = await run([okText("Rest.")]);
  assert(all.calls[0].body.tools[0].functionDeclarations.length > 5);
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

Deno.test("the finish-workout tile is a card too: no second try, and no line under it", async () => {
  const said = "I've updated your workout. Tap APPLY to finish it.";
  const { calls, result, asked } = await run(
    [okToolCall("requestCompletionTile", { trigger: "user_says_done" }), okText(said)],
    { capabilities: ["request_completion_tile"] },
  );
  assertEquals([calls.length, asked, result.text], [2, 0, said]);
  assertEquals(result.intents.length, 1);
});

Deno.test("a log's card backs a log, not a changed plan", async () => {
  const set = okToolCall("logSet", { exerciseId: "bench_press", weightKg: 60, reps: 8, sets: 3 });
  const said = "Queued. Tap APPLY to log it. I've also adjusted your upcoming workouts for the shoulder.";
  const both = await run([set, okText(said)]);
  assertEquals([both.result.intents.map((i) => i.type), both.asked, both.result.text], [["log_set"], 0, `${said}\n\n${NOTHING_ELSE_LINE}`]);
  for (const plain of ["Queued. Tap APPLY to log it.", "I've logged your set for today's workout. Review the change and tap APPLY."]) {
    assertEquals((await run([set, okText(plain)])).result.text, plain);
  }
  assertEquals((await run([set, okText(said)], { planClaimCheck: false })).result.text, said);
  // A plan's card beside the log's: the plan does wait for a tap.
  const two = await run([okToolCalls([{ name: "logSet", args: { exerciseId: "bench_press", weightKg: 60, reps: 8, sets: 3 } }, { name: "modifyWorkoutForInjury", args: { bodyPart: "knee", severity: "moderate" } }]), okText(said)]);
  assertEquals([two.result.intents.length, two.result.text], [2, said]);
});

Deno.test("a card came on the second try and the last call failed: the card is acknowledged, not the first claim", async () => {
  const { result } = await run([okText(LIVE), injury, ...Array.from({ length: 12 }, () => httpError(400))]);
  assertEquals(result.intents.length, 1);
  assertStringIncludes(result.text, "queued that below");
  assertEquals(result.text.includes("I am modifying"), false);
});

Deno.test("a list is read line by line", () => {
  assert(claimsPlanChange("Two things:\n- If it hurts, stop\n- I've adjusted your workouts"));
  assertEquals(claimsPlanChange("Two things:\n- Rest today\n- If your plan is updated\n- you will see it"), false);
});

Deno.test("a PRO user in a turn without tools is not told to ask for one", async () => {
  const { result } = await run([okText(LIVE), okText("I've adjusted your plan.")], { withoutTools: true });
  assertEquals(result.text, `I've adjusted your plan.\n\n${NOTHING_CHANGED_LINE_FREE}`);
});

Deno.test("the switch, and ai-proxy's one use of it", async () => {
  assertEquals(planClaimCheckOff((n) => n === "DISABLE_COACH_PLAN_CLAIM_CHECK" ? "true" : undefined), true);
  for (const v of [undefined, "", "TRUE", "1"]) assertEquals(planClaimCheckOff(() => v), false);
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertStringIncludes(src, "\n        planClaimCheck: !withoutTools && !planClaimCheckOff(),\n");
});
