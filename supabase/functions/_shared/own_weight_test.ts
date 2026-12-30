// OI-781 (`b3c95e`, docs/plans/coach-own-weight.md): what the user says they weigh is no set of a lift.
// deno-lint-ignore-file no-explicit-any
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { installFakeFetch, okText, okToolCall, okToolCalls } from "./gemini_fake_fetch.ts";
import { isOwnWeightAsSet, OWN_WEIGHT_IS_NO_SET, ownWeightIn } from "./own_weight.ts";
import type { ToolContext } from "./tools/types.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { runToolLoop } = await import("./tool-loop.ts");

const LIVE = "I weigh 75 kg today and my shoulder hurts when I press.";

Deno.test("what they weigh: their own words and their number", () => {
  const said: [string, number][] = [
    [LIVE, 75], ["i weighed 74.5 this morning, knee is sore", 74.5], ["I weighed myself, 80 kg", 80], ["I weighed in at 81", 81], ["I now weigh 92 kg", 92], ["I currently weigh about 105", 105], ["I just weighed 68", 68],
    ["My weight is 74,5 kg", 74.5], ["my body weight: 75", 75], ["My bodyweight today 75", 75], ["my current weight = 75", 75], ["My weight went down to 73", 73], ["My weight dropped to 73.2", 73.2], ["my weight - 75", 75],
    ["My weight this morning: 75", 75], ["My weight right now is 75", 75], ["My weight went up to 76", 76],
    ["Mera weight aaj 75 kg hai, kandha dukh raha hai", 75], ["mera vajan 75", 75], ["mera wajan abhi 75", 75], ["mera wazan 75", 75], ["mera vazan 75", 75], ["Meri weight 75", 75],
    ["मेरा वज़न आज 75 किलो है", 75], ["मेरा वजन 75, कलाई में दर्द", 75], ["मेरा वजन 75", 75], ["मेरी वेट अभी 75", 75],
    ["I weigh 75 kg, and my lower back hurts", 75], ["I weigh 75, बारिश हो रही है", 75], ["मेरा वजन 75, थाली छोटी थी", 75], ["I weigh 75 kg, my stomach hurts", 75], ["मेरा वजन 75, कंधा तथा कलाई में दर्द", 75], ["मेरा वजन 75, आज अखबार पढ़ा", 75],
  ];
  for (const [message, kg] of said) assertEquals(ownWeightIn(message), kg, message);
});

Deno.test("no weight of theirs: a lift, a goal, another day, somebody else, a number said twice", () => {
  for (
    const message of ["deadlifted 140 today", "I did one set of bench at 60 kg", "I hit 100 kg", "75 kg", "I'm at 100 kg on bench", "My weight goal is 70 kg", "my weight should be 70", "I want to weigh 70 kg",
      "I weigh too much. I benched 80", "My weights today: 60 and 70", "My wife weighs 60 kg", "मेरा वजनदार डम्बल 75", "मेरी वेटिंग 75", "Weighted pull up 20 kg", "I weighed 90 kg last year", "I weighed 80 two months ago", "Yesterday I weighed 75", "I used to say I weigh 75",
      "mera weight kal 75 tha", "Kal mera weight 75 tha", "Back then my weight was fine. I weigh 75", "pichle mahine mera weight 75", "पिछले महीने मेरा वजन 75", "मेरा वजन 75 कल", "I weigh 75 kg and benched 75", "I weigh 7500", "I weigh 5", "my weight is 1750", "",
      "hi weigh 75", "I weigh 165 lbs today", "I weigh 175 lb", "I weigh 165 pounds", "I weigh 165 pound", "I weigh 12 stone 5", "I weigh 12 st", "I weighed 80 two months back", "I weighed 80 a week back", "I weighed 80 days back", "I weighed 80 a year back", "Earlier I weighed 90", "I weighed 80 in March, I weigh 75 now",
      "pichhle mahine mera weight 75", "kal mera weight 75 dikha", "aaj mera weight 60 kg tha", "मेरा वजन 75 था", "my weight today 60 for 1 rep", "I weigh 80, 3 reps", "I weigh 80 and did a set", "I weigh 80, two sets", "I weigh 80 kg and benched my bodyweight once", "I weigh 80 and did a single", "I weigh 80, ek baar pull up", "मेरा वजन 80, एक रेप", "मेरा वजन 80, एक सेट", "मेरा वजन 80, एक बार",
    ]
  ) assertEquals(ownWeightIn(message), null, message);
});

Deno.test("the call is theirs only with that number and no more than one repetition", () => {
  const both = "My weight is 75 and I did bench 60 for 8";
  for (const args of [{ weightKg: 75 }, { weightKg: 75, reps: 0 }, { weightKg: 75, reps: null }, { weightKg: 75, reps: 1, sets: 1 }]) assertEquals(isOwnWeightAsSet(both, args), true, JSON.stringify(args));
  for (const args of [{ weightKg: 60 }, { weightKg: 60, reps: 8 }, { weightKg: 75, reps: 8 }, { weightKg: 75, reps: 2 }, { weightKg: 74 }, { weightKg: 75.5 }, {}]) assertEquals(isOwnWeightAsSet(both, args), false, JSON.stringify(args));
  assertEquals(isOwnWeightAsSet("deadlifted 140 today", { weightKg: 140 }), false);
  assertEquals([74.5, 74, 75, 74.4].map((weightKg) => isOwnWeightAsSet("I weigh 74.5 kg", { weightKg })), [true, false, false, false]);
});

Deno.test("a walk, a hold and a lift they told of stay what they are; repetitions nobody named do not make a lift", () => {
  const walk = "I weigh 75 kg today, went for a walk";
  assertEquals([{}, { distanceKm: 0, durationSeconds: 0 }, { distanceKm: 5 }, { distanceKm: 0.04 }, { durationSeconds: 60 }, { durationSeconds: 1 }].map((a) => isOwnWeightAsSet(walk, { exerciseId: "Body weight", weightKg: 75, ...a })), [true, true, false, false, false, false]);
  const cases: [string, string, number, number, boolean][] = [
    [LIVE, "Shoulder Press", 75, 0, true], [LIVE, "Body weight", 75, 5, true], [LIVE, "Bodyweight", 75, 1, true], [LIVE, "Bench Press", 75, 5, false], ["I weigh 75 kg today, slept 7 hours", "Body weight", 75, 7, false],
    ["My weight is 60 on lat pulldown", "Lat Pulldown", 60, 0, false], ["Today my weight is 60 on the cable", "Seated Cable Row", 60, 0, false], ["mera weight 60 lat pulldown mein", "Lat Pulldown", 60, 0, false], ["mera weight 60 cable pe", "Cable Row", 60, 0, false], ["Meri weight 60 cable pe", "Cable Row", 60, 0, false], ["मेरा वजन 60, cable", "Cable Row", 60, 0, false],
    ["My body weight is 75, my shoulder hurts", "Shoulder Press", 75, 0, true], ["my current weight is 75, shoulder hurts", "Shoulder Press", 75, 0, true], ["My weight is 75, my whole body hurts", "Body weight", 75, 0, true], ["My bodyweight is 75", "Bodyweight", 75, 0, true],
    ["I weigh 80 kg and did a Pull-Up", "Pull Up", 80, 1, false], ["I weigh 80 kg, then a Lat-Pulldown", "lat pulldown", 80, 0, false], ["I weigh 80 kg and did pullups", "Pull Up", 80, 5, false], ["I weigh 80 kg, then one arm row", "Row", 80, 0, false], ["I weigh 60, फिर स्क्वाट", "स्क्वाट", 60, 0, false],
    // The exercise in other words than the model's: after "my weight" it is the load.
    ["My weight is 60 for biceps", "Dumbbell Curl", 60, 0, false], ["mera weight 20 biceps pe", "Dumbbell Curl", 20, 0, false], ["my weight today is 40, felt heavy", "Leg Press", 40, 0, false], ["My weight is 60 on chest day", "Bench Press", 60, 1, false],
    ["My weight is 75, my knee hurts", "Weigh-in", 75, 0, true],
    // The name the model gave live on 2026-12-28 (ai-proxy v167).
    [LIVE, "log_weight", 75, 0, true], ["My weight is 75 kg and my shoulder hurts", "log_weight", 75, 0, true], ["Mera weight aaj 75 kg hai, kandha dukh raha hai", "log_weight", 75, 0, true], ["My weight is 60 on the log press", "Log Press", 60, 0, false], ["My weight is 75, my knee hurts", "Current weight", 75, 0, true], ["My weight is 75, my knee hurts", "Morning Weight", 75, 0, true], ["My weight is 75, my knee hurts", "Weight today", 75, 0, true], ["My weight is 75, my knee hurts", "Body weight", 75, 5, true],
  ];
  for (const [message, exerciseId, weightKg, reps, own] of cases) assertEquals(isOwnWeightAsSet(message, { exerciseId, weightKg, reps, sets: 1 }), own, `${message} | ${exerciseId} ${reps}`);
});

async function run(userMessage: string, script: any[]) {
  const { calls, restore } = installFakeFetch(script);
  try {
    const ctx: ToolContext = { userId: "u", isPro: true, sb: null as any, requestId: "r" };
    const result = await runToolLoop({ systemPrompt: "s", userMessage, ctx, model: "gemini-3.1-flash-lite", planClaimCheck: true });
    const told = calls[1]?.body.contents.at(-1).parts.map((p: any) => p.functionResponse).find((r: any) => r?.name === "logSet")?.response;
    return { result, told };
  } finally {
    restore();
  }
}
const set = (args: Record<string, unknown>) => ({ name: "logSet", args: { exerciseId: "Body weight", sets: 1, ...args } });

Deno.test("the whole turn: the model reads where a body weight goes, its card stands beside the shoulder's, and no set is queued", async () => {
  const tag = '<ICBF_LOG>{"action":"log_weight","data":{"weight_kg":75}}</ICBF_LOG>', answer = `Queued. Tap APPLY for the shoulder.\n${tag}`;
  const shoulder = { name: "modifyWorkoutForInjury", args: { bodyPart: "shoulder", severity: "moderate" } };
  // A repetition made up to get past the refusal does not make it a lift.
  for (const args of [{ weightKg: 75 }, { weightKg: 75, reps: 1 }, { weightKg: 75, reps: 5 }]) {
    const { result, told } = await run(LIVE, [okToolCalls([shoulder, set(args)]), okText(answer)]);
    assertEquals(told, { error: "invalid_args", details: [{ path: "weightKg", message: OWN_WEIGHT_IS_NO_SET }] });
    assertEquals([result.intents.map((i) => i.type), result.text, result.toolCallsLog.map((c) => c.status)], [["modify_workout_for_injury"], answer, ["queued", "invalid_args"]]);
    assertEquals(result.toolCallsLog[1].args, set(args).args);
  }
  assertEquals(OWN_WEIGHT_IS_NO_SET, "This is what the user weighs, not a lift: no set was logged. Log it with the ICBF_LOG tag of log_weight in your answer, and do not ask for sets or reps.");
});

Deno.test("a lift is asked for its repetitions as before, and logged as before", async () => {
  const { told } = await run("deadlifted 140 today", [okToolCall("logSet", { exerciseId: "Deadlift", weightKg: 140, sets: 1 }), okText("How many reps?")]);
  assertEquals(told, { error: "invalid_args", details: [{ path: "", message: "Reps must be at least 1 per set." }] });
  const both = await run("My weight is 75 and I did one set of bench, 60 for 8", [okToolCall("logSet", { exerciseId: "Bench Press", weightKg: 60, reps: 8, sets: 1 }), okText("Queued.")]);
  assertEquals(both.result.intents.map((i) => i.type), ["log_set"]);
  const walk = await run("I weigh 75 kg today, walked 5 km", [okToolCall("logSet", { exerciseId: "Walk", weightKg: 75, sets: 1, distanceKm: 5 }), okText("Queued.")]);
  assertEquals(walk.result.intents.map((i) => i.type), ["log_set"]);
  const other = await run(LIVE, [okToolCall("modifyWorkoutForInjury", { bodyPart: "shoulder", severity: "moderate", weightKg: 75 }), okText("Queued.")]);
  assertEquals(other.result.intents.length, 1, "only logSet is looked at");
  const { calls, restore } = installFakeFetch([okToolCall("logMealByText", { weightKg: 75 }), okText("What did you eat?")]);
  try {
    await runToolLoop({ systemPrompt: "s", userMessage: LIVE, ctx: { userId: "u", isPro: true, sb: null as any, requestId: "r" }, model: "gemini-3.1-flash-lite" });
    const meal = calls[1].body.contents.at(-1).parts[0].functionResponse.response;
    assertEquals([meal.error, JSON.stringify(meal).includes(OWN_WEIGHT_IS_NO_SET)], ["invalid_args", false]);
  } finally {
    restore();
  }
});
