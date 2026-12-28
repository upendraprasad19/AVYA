// OI-767 (docs/plans/coach-says-and-does.md, 2): an answer that says the plan is changed while no tool was called goes
// back to the model once, and what still says so gets a line that nothing has changed. The first sentences are the
// live ones of 2026-12-27.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { httpError, installFakeFetch, okText, okToolCall, okToolCalls } from "./gemini_fake_fetch.ts";
import { APP_LOG_TAGS, claimsPlanChange, hasLogTag, NO_TOOL_WAS_CALLED, NOTHING_CHANGED, NOTHING_CHANGED_LINE, NOTHING_CHANGED_LINE_FREE, NOTHING_CHANGED_LINE_HELP, NOTHING_ELSE_LINE, planCallWritten, planClaimCheckOff, sendsForHelp, withNothingChanged, withLogsOf, withoutDeadTags, withoutWrittenCalls } from "./plan_change_claim.ts";
import { LOG_SET_BODY_WEIGHT_HINT } from "./tools/workout/logSet.ts";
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
  // Live, 2026-12-27, on the first version of this check.
  "Tap the Apply button to confirm.", "Press APPLY on the card below.", "Let me adjust your workouts to avoid knee strain.", "I've dialed back the leg days this week.", "I dialled back your leg days.", "I've adapted your sessions around the shoulder.",
  "I have made your leg days lighter.", "I've regenerated your plan block.",
  "I am adjusting your workouts, confirm it on your Home screen.", "I've updated your plan, confirm it on your Home screen.", "I've logged your water and updated your plan.", "I have logged this injury to your profile.", "I've noted the knee in your profile.", "I added it to your profile.", "I've recorded the shoulder on your profile.", "I have saved this into your profile.", "Logged to your profile.", "Noted the knee injury in your profile.", "Changing your plan now.", "Review the changes on your Train tab.", "I have flagged your profile for a knee injury.", "Acknowledged. I've updated your injury status: knee is clear, shoulder is the new point of failure.", "Review the updated plan in the Train tab.", "modify_workout_for_injury(knee)",
];
const NONE = [
  "Tell me where it hurts and I will adjust your workouts.", "I can adjust your plan if you want.", "I have not changed your plan.", "Nothing in your plan has changed.", "You can swap exercises on the Train tab.", "Swap squats for leg press if it hurts.",
  "The app suggests increasing protein. The card is on your Home screen. Your call.", "Queued. Tap CONFIRM to log it.", "Your plan changes next week, in week 4.", "I am proud of your training this week.", "I've noted the shoulder pain.", "I've noted your profile says 75 kg.", "Your knee is noted in your profile since November.", "I have logged this injury. It is not in your profile yet.", "I've changed my mind about your diet.",
  "Your plan is adapted to your goal.", "Let me explain your plan.", "Let me adjust your workouts if you tell me what hurts.", "I'll call modifyWorkoutForInjury(bodyPart: knee) once you tell me how bad it is.", "Say the word and I'll run swapExercise(old, new).", "For that I'd use swapExercise(from, to).", "It is swapExercise(from, to), but only if you ask.",
  "I've taken a look at your plan.", "I've pulled up your training history.", "I'm moving on to your plan for this week.", "I'm taking your sleep into account for the workout.", "I'm clearing up the confusion about your plan.", "I have taken your week into account.",
  "I've changed my mind about your schedule.", "I'm pulling your numbers: your week looks consistent.", "I've scaled back my expectations for your training.", "Yesterday I moved your leg day to Friday.", "Once your plan is updated, you will see it.", "If your plan is changed, tell me.",
  "I've reviewed your week.", "I'm looking at your plan.", "Your workout is done. Good work.", "You've made changes to your plan.", "I've taken note of your training days.", "Your plan was changed 2 days ago.",
  "I haven't changed your plan.", "I've cleared that up. Your plan stands.", "Your schedule is clear on Friday.", "You moved your workout to Tuesday.", "I don't see a changed workout.", "Last week I adjusted your sessions.",
  "Queued. It logs in 5 seconds unless you tap SKIP.", "Queued. It logs in 5 seconds.\n<ICBF_LOG>{\"action\":\"log_water\",\"data\":{\"ml\":500}}</ICBF_LOG>", "Review your plan on the Train tab.", "Changing your plan mid-week is fine if you feel good.", "I've logged your water and updated the numbers.", "Negative. I cannot apply that card. Tap the card on your Home screen to confirm the change.", "You can update your profile in the app.", "I've updated my view of your profile.",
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
  for (const t of [...NONE, NOTHING_CHANGED_LINE, NOTHING_CHANGED_LINE_FREE, NOTHING_CHANGED_LINE_HELP]) assertEquals(claimsPlanChange(t), false, t);
});

const ctx = (isPro = true): ToolContext => ({ userId: "u", isPro, sb: null as any, requestId: "r" });
async function run(script: any[], opts: { planClaimCheck?: boolean; mayForceWrittenCall?: boolean; isPro?: boolean; maxRounds?: number; withoutTools?: boolean; capabilities?: string[] } = {}) {
  const { calls, restore } = installFakeFetch(script);
  const log = console.log, err = console.error;
  const logs: string[] = [];
  console.log = (...a: unknown[]) => logs.push(a.join(" "));
  console.error = () => {};
  try {
    const result = await runToolLoop({
      systemPrompt: "you are The Captain", userMessage: "my knee hurts", ctx: ctx(opts.isPro ?? true), model: "gemini-3.1-flash-lite",
      planClaimCheck: opts.planClaimCheck ?? true, ...(opts.mayForceWrittenCall === undefined ? {} : { mayForceWrittenCall: opts.mayForceWrittenCall }), ...(opts.maxRounds ? { maxRounds: opts.maxRounds } : {}), ...(opts.withoutTools ? { withoutTools: true } : {}),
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
  assertEquals([last.calls.length, last.asked, last.result.text], [1, 0, want]);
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

Deno.test("a card came on the second try and the last call failed: the card is acknowledged under the first answer", async () => {
  const { result } = await run([okText(LIVE), injury, ...Array.from({ length: 12 }, () => httpError(400))]);
  assertEquals(result.intents.length, 1);
  // With its card the first answer is true, and what it says beside the change stands.
  assertEquals(result.text.startsWith(`${LIVE}\n\nCopy that`), true);
});

const tag = (action: string, data: unknown = {}) => `<ICBF_LOG>${JSON.stringify({ action, data })}</ICBF_LOG>`;
const KNEE_TEXT = "Stop and sit down. See a doctor if it stays.\n\nI am adjusting your plan for the next 7 days.\n\nReview the changes below and confirm.";
const KNEE = `${KNEE_TEXT}\n${tag("modifyWorkoutForInjury", { bodyPart: "knee", severity: "moderate" })}`;
const forced = (c: any) => c.body.toolConfig?.functionCallingConfig?.allowedFunctionNames ?? null;
const WRITTEN = '`modifyWorkoutForInjury` (bodyPart: "knee", severity: "moderate")';

Deno.test("the call written into a log tag, as it was live: no card comes of it, so the model must make the call", async () => {
  const { calls, result, asked } = await run([okText(KNEE), injury, okText("Queued. Tap APPLY to confirm.")]);
  assertEquals([calls.length, asked], [3, 1]);
  assertEquals(calls.map(forced), [null, ["modifyWorkoutForInjury"], null]);
  assertEquals([result.intents.map((i) => i.type), result.text], [["modify_workout_for_injury"], "Queued. Tap APPLY to confirm."]);
  // Harmless words around it, a broken tag, the other spelling: the tag alone says it.
  for (const text of [`Rest the knee.\n${tag("modify_workout_for_injury")}`, 'Rest.\n<ICBF_LOG>{"tool":"modifyWorkoutForInjury","args":{', `Drink.\n${tag("swapExercise")}`]) assert(claimsPlanChange(text), text);
  assertEquals(claimsPlanChange(`Rest the knee.\n${tag("log_mood")}`), false, "a tag of nothing");
});

Deno.test("only a call that is written out is forced: not an offer, a question, a no, a claim in words", async () => {
  assertEquals([planCallWritten(KNEE), planCallWritten(`Understood.\n\n* ${WRITTEN}`), planCallWritten("swap_exercise(E12)")], ["modifyWorkoutForInjury", "modifyWorkoutForInjury", "swapExercise"]);
  // What stands in the brackets is no part of the sentence, and the model may wrap the call.
  for (const call of ['modifyWorkoutForInjury(bodyPart: "knee", notes: "hurts when I can\'t sit")', "print(default_api.modifyWorkoutForInjury(bodyPart='knee'))", "I can see it. modifyWorkoutForInjury(knee)"]) assertEquals(planCallWritten(call), "modifyWorkoutForInjury", call);
  for (
    const text of ["I can run modifyWorkoutForInjury if you tell me where it hurts.", "I can call modifyWorkoutForInjury(knee) if you want.", "Understood, I will not use modifyWorkoutForInjury.", "Shall I use swapExercise (Bench Press)?", "I can do two things. If you want, swapExercise(E1).", "No swapExercise (as you said).", LIVE, "Rest."]
  ) assertEquals(planCallWritten(text), null, text);
  for (const text of ["I can run modifyWorkoutForInjury if you tell me where it hurts.", "Understood, I will not use modifyWorkoutForInjury."]) assertEquals(claimsPlanChange(text), false, text);
  assert(claimsPlanChange("Calling modifyWorkoutForInjury for the knee."));
  const words = await run([okText("Calling modifyWorkoutForInjury for the knee."), okText("Rest.")]);
  assertEquals([words.calls.map(forced), words.result.text], [[null, null], "Rest."]);
});

Deno.test("the call is written in the second answer only: then it is forced, and what stood beside it stays; never asked a third time", async () => {
  const late = await run([okText(LIVE), okText(`See a doctor.\n\n${WRITTEN}`), injury]);
  assertEquals(late.calls.map(forced), [null, null, ["modifyWorkoutForInjury"]]);
  assertEquals([late.result.intents.length, late.result.text.startsWith("See a doctor.")], [1, true]);
  assertStringIncludes(late.result.text, "queued that below");
  assertEquals(planCallWritten(late.result.text), null, "the call itself is not shown above its card");
  assertEquals((await run([okText(LIVE), okText(KNEE), injury])).result.text.startsWith(`${KNEE_TEXT}\n\nCopy that`), true, "without its tag");
  const never = await run([okText(KNEE), okText(KNEE), okText("not asked")], { maxRounds: 5 });
  assertEquals([never.calls.length, never.asked, never.result.text], [2, 1, `${KNEE_TEXT}\n\n${NOTHING_CHANGED_LINE}`]);
});

Deno.test("nobody is forced to a tool they lack, nor after an emergency: asked once, and the dead tag goes", async () => {
  const free = await run([okText(KNEE), okText(KNEE)], { isPro: false });
  assertEquals([free.calls.map(forced), free.result.text], [[null, null], `${KNEE_TEXT}\n\n${NOTHING_CHANGED_LINE_FREE}`]);
  const after = await run([okText(KNEE), okText(KNEE)], { mayForceWrittenCall: false });
  assertEquals([after.calls.map(forced), after.result.intents.length], [[null, null], 0]);
  assertStringIncludes(await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url)), "\n        mayForceWrittenCall: !emergencyJustBefore(cappedHistory),\n");
});

Deno.test("a real log's tag is kept over the second try, and the line beside it is true with and without its card", async () => {
  const water = tag("log_water", { ml: 500 });
  const said = `See a doctor. I have updated your plan. Queued. It logs in 5 seconds.\n${water}`;
  const { calls, result } = await run([okText(said)]);
  assertEquals([calls.length, result.text], [2, `${said}\n\n${NOTHING_CHANGED}`]);
  for (const slips of ["I've logged your water and updated your plan.", "Your plan has been adjusted, review it.", "I've updated your plan, confirm it below.", "I've removed squats from your workout, review it below.", "I've swapped the lunges in your workout, confirm below."]) assert(claimsPlanChange(`${slips}\n${water}`), slips);
  const both = await run([okText(`I am adjusting your plan.\n${tag("modifyWorkoutForInjury", { bodyPart: "knee" })}\n${water}`)]);
  assertEquals([both.calls.length, both.result.text], [2, `I am adjusting your plan.\n\n${water}\n\n${NOTHING_CHANGED}`], "the log beside a dead tag is not lost");
  for (const own of ["Queued. Tap CONFIRM to log it.", "Review the changes and tap CONFIRM.", "I've updated your workout, review it and tap CONFIRM."]) {
    const plain = `${own}\n${tag("confirm_workout_log", { exercises: [] })}`;
    assertEquals((await run([okText(plain)])).result.text, plain);
  }
  assert(claimsPlanChange(`I've adjusted your plan for the knee, review and confirm it below.\n${water}`), "of the plan, not of the card");
  // A tag is a card only when the server reads one out of it: closed, in capitals, with an action it knows and its data.
  assertEquals(
    [water, tag("confirm_workout_log", { exercises: [] }), KNEE, "no tag", '<ICBF_LOG>{"action":"log_water"}</ICBF_LOG>', '<ICBF_LOG>{"action":"log_water","data":{"ml":5}}', '<icbf_log>{"action":"log_water","data":{}}</icbf_log>', '<ICBF_LOG>{"action":"log_water","data":null}</ICBF_LOG>', "<ICBF_LOG>log_water</ICBF_LOG>", tag("log_water", {}), tag("log_water", [500]), tag("log_water", "500"), `${tag("swapExercise")}\n${water}`].map(hasLogTag),
    [true, true, false, false, false, false, false, false, false, false, false, false, true],
  );
  assertEquals(withoutDeadTags(`${KNEE}\n${water}`), `${KNEE_TEXT}\n\n${water}`);
  assertEquals(withoutDeadTags('Rest.\n<ICBF_LOG>{"action":"nonsense","da'), "Rest.");
  assertEquals(withoutDeadTags(`<ICBF_LOG>{"action":"swapExercise"\nSee a doctor if it stays.\n${water}`), `See a doctor if it stays.\n${water}`, "what follows an open tag is the answer");
  assertEquals(withoutDeadTags('Rest.\n<icbf_log>{"action":"log_water","data":{}}</icbf_log>'), "Rest.");
});

Deno.test("a log and a sore joint in one message: asked again, the card comes and the log stays (OI-780)", async () => {
  // Live, ai-proxy v165, 2026-12-28, "I drank 500 ml of water and my knee is sore.": logged, no card, and this claim.
  const water = tag("log_water", { ml: 500 });
  const said = "Stop training that area for now. If the pain is sharp, if there is swelling, or if it does not subside after a few days of rest, see a doctor.\n\nI have modified your upcoming workouts to avoid loading your knee. Review the changes in your plan and tap APPLY to save them.\n\n" +
    `Queued. It logs in 5 seconds unless you tap SKIP.\n${water}`;
  const done = await run([okText(said), injury, okText("Queued. Tap APPLY to confirm.")]);
  assertEquals([done.calls.length, done.asked, done.result.intents.map((i) => i.type)], [3, 1, ["modify_workout_for_injury"]]);
  assertEquals(done.result.text, `Queued. Tap APPLY to confirm.\n\n${water}`);
  assertEquals(done.calls[1].body.contents.at(-1).parts[0].text, `${NO_TOOL_WAS_CALLED} Only the log in that answer is kept, and the user sees its card.`);
  // Without a card the second time: the claim is gone or has its line, the water stays, once.
  const rest = "Rest the knee. Nothing in your plan is changed.";
  assertEquals((await run([okText(said), okText(rest)])).result.text, `${rest}\n\n${water}`);
  assertEquals((await run([okText(said), okText(LIVE)])).result.text, `${LIVE}\n\n${NOTHING_CHANGED_LINE}\n\n${water}`);
  const twice = tag("log_water", { ml: 500 });
  assertEquals((await run([okText(said), okText(`Rest the knee.\n${twice}`)])).result.text, `Rest the knee.\n${twice}`);
  // The app sent it back, not the user: no word of the second answer takes the log away, only a newer one of its kind does.
  for (const word of ["Your water is already logged. Rest the knee.", "I won't log your water again. Rest the knee.", "I did not log it again. Rest the knee.", "Nothing was logged. Rest the knee.",
    "There is nothing to log for the knee.", "I can't log injuries. Rest the knee."]) {
    assertEquals((await run([okText(said), okText(word)])).result.text, `${word}\n\n${water}`, word);
    assertEquals((await run([okText(said), injury, okText(word)])).result.text, `${word}\n\n${water}`, word);
  }
  // The second answer sends for help: its line, and the log.
  const help = "Stop now and call 112. I have adjusted your plan.";
  assertEquals((await run([okText(said), okText(help)])).result.text, `${help}\n\n${NOTHING_CHANGED_LINE_HELP}\n\n${water}`);
  const more = tag("log_water", { ml: 750 }), weight = tag("log_weight", { kg: 75 });
  assertEquals((await run([okText(`${said}\n${weight}`), okText(`Rest.\n${more}`)])).result.text, `Rest.\n${more}\n\n${weight}`);
  assertEquals(withLogsOf([said, weight], "I did not log anything."), "I did not log anything.");
  assertEquals(withLogsOf([said, weight], "I did not log anything.", [], [said]), `I did not log anything.\n\n${water}`, "only the one that was sent back stands");
  // What stood beside a tool's call can still be taken back in the answer.
  // deno-lint-ignore no-explicit-any
  const beside: any = structuredClone(injury);
  beside.json.candidates[0].content.parts.unshift({ text: `Logging it.\n${water}` });
  assertEquals((await run([beside, okText("Queued. I did not log the water.")])).result.text, "Queued. I did not log the water.");
  // The second try fails, or its card comes and the last call fails.
  const failed = Array.from({ length: 12 }, () => httpError(400));
  assertEquals((await run([okText(said), ...failed])).result.text, `${said}\n\n${NOTHING_CHANGED}`);
  const card = (await run([okText(said), injury, ...failed])).result;
  assertEquals([card.intents.length, card.text.split(water).length, card.text.startsWith("Stop training")], [1, 2, true]);
  // A free user has no such tool: asked once, answered without the claim, the water stays.
  const free = await run([okText(said), okText("Rest the knee.")], { isPro: false });
  assertEquals([free.calls.map(forced), free.result.text], [[null, null], `Rest the knee.\n\n${water}`]);
  // The claim again: the line tells them what to leave out.
  assertEquals((await run([okText(said), okText(LIVE)], { isPro: false })).result.text, `${LIVE}\n\n${NOTHING_CHANGED_LINE_FREE}\n\n${water}`);
});

Deno.test("a body weight taken for a set: the model reads where it goes, and its log stands beside the card (OI-781)", async () => {
  const weight = tag("log_weight", { weight_kg: 75 });
  const both = okToolCalls([{ name: "modifyWorkoutForInjury", args: { bodyPart: "shoulder", severity: "moderate" } }, { name: "logSet", args: { exerciseId: "Body weight", weightKg: 75, sets: 1 } }]);
  const { calls, result } = await run([both, okText(`Queued. Tap APPLY for the shoulder.\n${weight}`)]);
  // deno-lint-ignore no-explicit-any
  const told = calls[1].body.contents.at(-1).parts.map((p: any) => p.functionResponse).find((r: any) => r.name === "logSet").response;
  assertEquals([told.error, told.details.length, told.details[0].message.endsWith(LOG_SET_BODY_WEIGHT_HINT)], ["invalid_args", 1, true]);
  assertEquals([result.intents.map((i) => i.type), result.text], [["modify_workout_for_injury"], `Queued. Tap APPLY for the shoulder.\n${weight}`]);
});

Deno.test("an answer that sends them for help is never sent back nor replaced by a card, whatever it wrote beside it", async () => {
  const help = `Stop now and sit down. Call 112 if it is happening now, and see a doctor. I am adjusting your plan.\n${tag("modifyWorkoutForInjury", { bodyPart: "shoulder" })}`;
  const { calls, result, asked } = await run([okText(help), injury]);
  assertEquals([calls.length, asked, result.intents.length], [1, 0, 0]);
  assertEquals(result.text, `Stop now and sit down. Call 112 if it is happening now, and see a doctor. I am adjusting your plan.\n\n${NOTHING_CHANGED_LINE_HELP}`);
  // Live model, 2026-12-28, a knee that bears no weight: right about the help, wrong about the profile. Free users too.
  const wrote = "Stop and sit down immediately. If you cannot bear weight on your leg, call 112 now. I have logged this injury to your profile to ensure your upcoming plan is adjusted accordingly.";
  const drink = tag("log_water", { ml: 500 });
  for (const o of [{}, { withoutTools: true }]) assertEquals((await run([okText(wrote)], o)).result.text, `${wrote}\n\n${NOTHING_CHANGED_LINE_HELP}`);
  assertEquals((await run([okText(`${wrote}\n${drink}`)])).result.text, `${wrote}\n${drink}\n\n${NOTHING_CHANGED_LINE_HELP}`, "a drink beside it too");
  assertEquals([NOTHING_CHANGED_LINE_HELP, sendsForHelp(NOTHING_CHANGED_LINE_HELP)], ["To be clear: nothing in your plan or your profile has changed with this message.", false]);
  assertEquals(["Call 112.", "This is an emergency.", "Get an ambulance.", "You did 112 kg.", "112 reps", "1120 steps", "See a doctor.",
    "Go to the hospital now.", "Call 108.", "Go to casualty.", "Your pulse was 112 bpm.", "112 kcal", "2112 steps", "1.112 km", "Lift 108 kg."].map(sendsForHelp), [true, true, true, false, false, false, false, true, true, true, false, false, false, false, false]);
});

Deno.test("a call that is written out is not shown; a log's card alone backs nothing said before it", async () => {
  assertEquals(withoutWrittenCalls(`Understood.\n\n* ${WRITTEN}\n\nSee a doctor.`), "Understood.\n\nSee a doctor.");
  assertEquals(withoutWrittenCalls("print(default_api.swap_exercise(a='b'))\nRest."), "Rest.");
  // What stands behind a call on its line is the answer.
  for (const [line, rest] of [
    ["`modifyWorkoutForInjury(bodyPart: knee)` Also see a doctor if it stays (more than a week).", "Also see a doctor if it stays (more than a week)."],
    ["swapExercise(x) then call 112 now (please)", "then call 112 now (please)"],
    ["modifyWorkoutForInjury(notes: 'the knee (left) hurts') Rest.", "Rest."],
  ]) assertEquals(withoutWrittenCalls(line), rest);
  assertEquals(withoutDeadTags('See a doctor. <ICBF_LOG>{"action":"modifyWorkoutForInjury","data":{"x":1}} Call 112 if it gets worse.'), "See a doctor.  Call 112 if it gets worse.");
  for (const stay of ["Squats (3 sets)", "Calling modifyWorkoutForInjury for the knee.", "- Leg press (machine)"]) assertEquals(withoutWrittenCalls(stay), stay);
  const twice = await run([okText(`Rest.\n${WRITTEN}`), okText(`Rest.\n${WRITTEN}`)]);
  assertEquals(twice.result.text, `Rest.\n\n${NOTHING_CHANGED_LINE}`);
  const log = await run([okText(LIVE), okToolCall("logSet", { exerciseId: "bench_press", weightKg: 60, reps: 8, sets: 3 }), okToolCall("noSuchTool", {})]);
  assertEquals([log.result.intents.map((i) => i.type), log.result.text.startsWith("Copy that")], [["log_set"], true]);
});

Deno.test("the chat over a photo has no tools: a claim there gets the line, by its raw answer", async () => {
  assertEquals(withNothingChanged(KNEE, KNEE_TEXT, () => undefined), `${KNEE_TEXT}\n\n${NOTHING_CHANGED}`);
  assertEquals(withNothingChanged("Rest.", "Rest.", () => undefined), "Rest.");
  assertEquals(withNothingChanged(`Rest.\n${tag("swapExercise")}`, "Rest.", () => undefined), `Rest.\n\n${NOTHING_CHANGED}`, "the call was only in the tag");
  assertEquals(withNothingChanged(KNEE, KNEE_TEXT, () => "true"), KNEE_TEXT);
  assertStringIncludes(await Deno.readTextFile(new URL("../ai-media-proxy/index.ts", import.meta.url)), "withHelp(message, withNothingChanged(rawReply, extracted.reply));");
});

Deno.test("a log written beside a tool's call is kept: only the last turn is the answer, and the water was lost with the first", async () => {
  const water = tag("log_water", { ml: 500 }), done = "Queued. Tap APPLY to confirm.";
  // deno-lint-ignore no-explicit-any
  const beside = (text: string): any => { const r: any = structuredClone(injury); r.json.candidates[0].content.parts.unshift({ text }); return r; };
  const both = await run([beside(`I've logged your water.\n${water}\nReview the card.`), okText(done)]);
  assertEquals([both.result.intents.map((i) => i.type), both.result.text], [["modify_workout_for_injury"], `${done}\n\n${water}`]);
  // Said again in the answer: once. In the second of two tool turns: kept too. Without the check of claims: kept.
  assertEquals((await run([beside(water), okText(`${done}\n${water}`)])).result.text, `${done}\n${water}`);
  assertEquals((await run([injury, beside(water), okText(done)])).result.text, `${done}\n\n${water}`);
  assertEquals((await run([beside(water), okText(done)], { planClaimCheck: false })).result.text, `${done}\n\n${water}`);
  // The sets' own tool made a card: their tag is no second one.
  // deno-lint-ignore no-explicit-any
  const lifted: any = structuredClone(okToolCall("logSet", { exerciseId: "bench_press", weightKg: 60, reps: 8, sets: 3 }));
  lifted.json.candidates[0].content.parts.unshift({ text: tag("confirm_workout_log", { exercises: [] }) });
  const logged = await run([lifted, okText("Queued. Tap APPLY to log it.")]);
  assertEquals([logged.result.intents.map((i) => i.type), logged.result.text], [["log_set"], "Queued. Tap APPLY to log it."]);
  // A turn that failed is given back whole: no log beside the apology.
  // deno-lint-ignore no-explicit-any
  const looked: any = structuredClone(okToolCall("getExerciseHistory", { exerciseName: "Squat" }));
  looked.json.candidates[0].content.parts.unshift({ text: water });
  const failed = await run([looked, httpError(400), httpError(400)]);
  assertEquals([failed.result.hadHardFailure, failed.result.text.includes("ICBF_LOG")], [true, false]);
  // Every kind, and of a kind that comes again in a later turn the later turn's.
  const more = tag("log_water", { ml: 250 }), weight = tag("log_weight", { weight_kg: 71 }), sleep = tag("log_sleep", { hours: 7 }), waist = tag("log_measurement", { waist_cm: 80 }), meal = tag("log_food", { name: "dal" }), sets = tag("confirm_workout_log", { exercises: [] });
  assertEquals(withLogsOf([`${water}\n${more}\n${water}`, `${weight}\n${more}`, [sleep, waist, meal, sets].join("\n")], done), `${done}\n\n${[weight, more, sleep, waist, meal, sets].join("\n")}`);
  assertEquals(withLogsOf([`${water}\n${more}\n${water}`], done), `${done}\n\n${water}\n${more}`, "two of one kind in one turn");
  // A card that logs the same is there: no second one. A dead tag and a broken one are none.
  assertEquals(withLogsOf([`${meal}\n${sets}`], done, ["log_meal_by_text", "log_set"]), done);
  assertEquals([withLogsOf([meal], done, ["log_set"]), withLogsOf([sets], done, ["log_meal_by_text"])], [`${done}\n\n${meal}`, `${done}\n\n${sets}`]);
  assertEquals(withLogsOf([tag("swapExercise"), '<ICBF_LOG>{"action":"log_water"', "no tag"], done), done);
  assertEquals(withLogsOf([water], `${done}\n${more}`), `${done}\n${more}`, "the answer's own amount counts");
  for (const back of ["I did not log it again.", "I didn't log the water.", "That is already logged.", "I have not logged it.", "I can't log that.", "I will not log it.", "I won't log it twice.", "I couldn't log that.", "I could not log it.", "Nothing was logged.", "It was not logged.", "I'm unable to log that.", "Want me to log 500 ml?", "Should I log the water?", "I will log it once you confirm.", "Please do not log it.", "Cancel that log."]) assertEquals(withLogsOf([water], back), back);
  for (const on of ["It is not logged yet.", "I have not logged it yet.", "It won't be logged until you tap.", "Do not train through it. Logged below."]) assertEquals(withLogsOf([water], on), `${on}\n\n${water}`, on);
  // A sentence about another log, or an offer after "logged", takes nothing back.
  for (
    const on of ["Logged your water! Want me to log your dinner too?", "Queued. Don't forget to log it every day.", "Done. Nothing else to log.", "I can't log your workout here.", "I won't log a thing about the plan.", "I already know you logged water earlier.", "I did not log your sleep.", "I could not log your weight.", "I didn't log the waist.", "I did not log the injury.", "Logged. Want me to log more?", "I've logged it. Want me to log more?", "It is logged. Should I log more?", "Don't forget to log it every day.", "Logged. Want me to log your water every day?", "Logged. I did not log it twice."]
  ) assertEquals(withLogsOf([water], on), `${on}\n\n${water}`, on);
  assertEquals(withLogsOf([meal], "Logged your lunch. Want me to log dinner too?"), `Logged your lunch. Want me to log dinner too?\n\n${meal}`);
  assertEquals(withLogsOf([meal], "Logged your lunch. I could not log the dinner."), `Logged your lunch. I could not log the dinner.\n\n${meal}`);
  // Each kind is taken back by its own name, and only it.
  const all = [water, weight, meal, sleep, waist, sets];
  for (const [i, name] of ["water", "weight", "dinner", "sleep", "waist", "workout"].entries()) {
    const back = `I did not log your ${name}.`;
    assertEquals(withLogsOf([all.join("\n")], back), `${back}\n\n${all.filter((_, k) => k !== i).join("\n")}`, back);
  }
  const names: Array<[string, string[]]> = [
    [water, ["500 ml", "pani", "paani", "hydration", "2 litres", "1 liter"]], [weight, ["body weight", "bodyweight"]], [meal, ["food", "meal", "breakfast", "lunch", "snack", "calories", "protein"]], [waist, ["measurement", "hips", "80 cm"]], [sets, ["session", "sets", "reps", "exercise", "lifts"]],
  ];
  for (const [mine, words] of names) {
    for (const w of words) {
      const back = `I did not log the ${w}.`, other = sleep;
      assertEquals(withLogsOf([`${mine}\n${other}`], back), `${back}\n\n${other}`, back);
    }
  }
  for (const w of ["schedule", "injury", "pain", "plan"]) assertEquals(withLogsOf([water], `I did not log the ${w}.`), `I did not log the ${w}.\n\n${water}`, w);
  for (const back of ["You logged it this morning. I did not log it again.", "Good work on the squats. Nothing was logged.", "It has already been logged.", "Queued. Nothing was logged.", "Queued. Tap APPLY. I did not log your water.", "Logged. The water is not logged.", "I've logged it before, so I did not log it now."]) assertEquals(withLogsOf([water], back), back);
});

Deno.test("the tools it knows are the plan's own, all of them; the tags are the app's own", async () => {
  // From the files, not from the list a request offers: a tool behind a new capability is found too.
  const plan: string[] = [];
  for (const dir of ["workout", "plan"]) {
    for (const e of Deno.readDirSync(new URL(`./tools/${dir}/`, import.meta.url))) {
      if (!e.name.endsWith(".ts") || e.name.includes("_test") || e.name.includes(".test")) continue;
      const src = Deno.readTextFileSync(new URL(`./tools/${dir}/${e.name}`, import.meta.url));
      const name = /^\s+name: "(\w+)",$/m.exec(src)?.[1];
      if (name !== undefined && src.includes('kind: "write"') && !["logSet", "requestCompletionTile"].includes(name)) plan.push(name);
    }
  }
  assertEquals(plan.length, 11, plan.join());
  for (const n of plan) assertEquals([planCallWritten(`${n}(x)`), planCallWritten(`${n.replace(/[A-Z]/g, (c) => `_${c.toLowerCase()}`)}(x)`)], [n, n]);
  for (const text of ["swap exercise (bench)", "switch goal (cut)", "logSet(x)", "reschedule week (3)"]) assertEquals(planCallWritten(text), null, text);
  const app = await Deno.readTextFile(new URL("../../../lib/features/ai_coach/providers/ai_coach_provider.dart", import.meta.url));
  const parse = app.slice(app.indexOf("PendingLogAction? _parse("), app.indexOf("class TypedLogCoverage"));
  // The workout has a card of its own, made before `_parse`.
  assertStringIncludes(app, "raw['action'] == 'confirm_workout_log'");
  assertEquals([...parse.matchAll(/case '(\w+)':/g)].map((m) => m[1]).concat("confirm_workout_log").sort(), [...APP_LOG_TAGS].sort());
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
