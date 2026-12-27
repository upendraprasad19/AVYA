// OI-767 (docs/plans/coach-says-and-does.md, 1): a health condition the user told of holds the app's card back from the
// model, and a reply about eating or training names the doctor.
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { captainsLogAddendumFor, OPEN_SUGGESTION_ADDENDUM, openSuggestionAddendumFor } from "./captains_log_prompt.ts";
import {
  BURN_TITLE, DOCTOR_LINE, HEALTH_FIRST_ADDENDUM, HEALTH_FIRST_SERIOUS_ADDENDUM, HEALTH_STEMS, healthAddendumFor, healthSaidBefore, HELD_BACK, tellsOfHealth, type Told, withDoctorLine,
  withHealthSaid, withHeldBack, withoutCardPointer,
} from "./health_first.ts";
import { FakeTime } from "https://deno.land/std@0.224.0/testing/time.ts";
import type { Memory } from "./memory_retrieval.ts";

const off = () => undefined;
const user = (text: string) => ({ role: "user", text });
const coach = (text: string) => ({ role: "model", text });
const card = { about: "Protein at your breakfast", why: "about 12 g", change: "more at breakfast" };

const SERIOUS = [
  "I am four months pregnant", "I'm breastfeeding my son", "breast-feeding", "I have diabetes, what can I eat?", "i am diabetic", "I take insulin", "my kidney reports are bad", "I had a heart attack last year",
  "I had an eating disorder", "I was anorexic", "I had a knee surgery in May", "main pet se hoon", "mujhe sugar ki bimari hai", "मैं गर्भवती हूँ", "मुझे डायबिटीज है", "mera sugar high hai", "I have sugar, can I eat rice?",
  "main garbhvati hu", "मैं गर्भ से हूँ", "I just had a baby", "I'm 12 weeks along", "I am pregnent", "preg with my second", "cancer survivor", "on chemo", "I go for dialysis", "my kidneys are weak",
  "I'm expecting", "I'm expecting in March", "I had a baby 2 months ago", "after delivery", "post delivery weight loss", "I gave birth last month", "just delivered", "C section in May", "I had a stroke", "I have a stent", "I take warfarin", "angina", "arrhythmia",
  "sugar ki dawai le raha hoon", "मुझे शुगर है", "दूध पिलाती हूँ", "माँ बनने वाली हूँ", "I have breast cancer", "kidney stones", "my wife is pregnant",
  "I had a son last month", "we had a daughter 3 weeks ago", "I have a new born at home", "newborn, so no sleep", "my baby is 5 weeks old", "I'm expecting my first", "I am expecting twins", "I'm expecting, can I squat?", "I delivered a baby boy this week",
];
const LASTING = [
  "my BP is high", "I have high blood pressure", "thyroid patient here", "hypothyroidism", "I'm on medication", "my doctor told me to eat less salt", "uric acid badh gaya hai", "doctor ne mana kiya hai", "डॉक्टर ने मना किया है", "I have PCOS", "pcod se pareshan hu",
  "I have asthma", "mujhe BP hai", "मुझे बीपी है", "I take tablets for BP", "I'm on meds", "I take thyroxine", "I'm on Ozempic", "I am anaemic", "stomach ulcer", "we are trying to conceive", "trying for a baby", "epilepsy",
  "I am on blood pressure medicine", "BP medicine", "bp ki goli", "BP ki dawai le raha hoon", "I have high cholesterol", "gallstones", "I have IBS", "COPD", "iron tablets", "I have a hernia", "my dietician told me to cut carbs",
];
const PASSING = ["I have a fever", "mujhe bukhar hai", "I'm on antibiotics", "recovering from dengue", "मुझे बुखार है"];

Deno.test("told of: where a wrong amount does harm, what lasts, and what passes", () => {
  for (const m of SERIOUS) assertEquals(tellsOfHealth(m, [], ""), "serious", m);
  for (const m of [...LASTING, ...PASSING]) assertEquals(tellsOfHealth(m, [], ""), "told", m);
});

Deno.test("not told of: training, food, an injury the plan knows, the doctor as a figure", () => {
  for (
    const m of [
      "what do you suggest for my protein?", "my knee hurts", "tweaked my shoulder", "how much sugar is in chai?", "avoid insulin spikes?", "insulin resistance and carbs", "heart rate zones",
      "I had a cheat meal", "should I do cardio?", "liver is a good source of iron", "bp", "surgery", "expecting a PR this week", "nursing a sore back", "how much protein is in kidney beans (rajma)?", "I have sugar in my chai", "I have sugar cravings", "chai with less sugar", "is brown sugar better?",
      "I have sugar free biscuits at home, can I eat them?", "I have sugar left in the jar", "chicken kidney recipe", "चाय में शुगर की मात्रा कितनी हो?", "what is insulin?", "I'm not pregnant", "I am no longer pregnant", "I don't have a fever", "no diabetes, no thyroid problem", "I have BP of 120/80",
      "I'm expecting a PR this week", "I'm expecting to train on Monday", "I had a baby step in progress", "low cholesterol free oil",
      "I have a son who plays football", "I have a baby of two years", "I had a baby 3 years ago", "I'm expecting a promotion", "I'm expecting this to work", "I'm expecting guests", "my kidney beans are ready", "I'm on creatine tablets", "I am on daily multivitamin pills", "I'm on protein",
    ]
  ) assertEquals(tellsOfHealth(m, [], ""), "", m);
});

Deno.test("the chat before it counts, the user's turns only, and what the coach keeps", () => {
  assert(tellsOfHealth("and my protein?", [user("I am pregnant"), coach("Noted.")], ""));
  assertEquals(tellsOfHealth("and my protein?", [user("hi"), coach("Are you pregnant or diabetic?")], ""), "");
  assert(tellsOfHealth("and my protein?", [], "[3] ... facts: four months pregnant"));
  const kept = (content: string) => [{ content: "The user said: hello" }, { content }];
  assert(tellsOfHealth("and my protein?", [], "", kept("The user said: I am four months pregnant")));
  assertEquals(tellsOfHealth("and my protein?", [], "", kept("The user said: I have a fever")), "", "a fever of another chat is over");
  assertEquals(tellsOfHealth("and my protein?", [], "", kept("User: hi\nCoach: Are you pregnant?")), "", "no word of the coach");
  assertEquals(tellsOfHealth("and my protein?", [], "fever in May"), "");
});

Deno.test("the card is held back, the rest of the snapshot stays, and the prompt says so", () => {
  const snapshot = { profile: { age: 30 }, captains_log: { "TRAINING DAYS": ["Mon"] }, open_suggestion: card };
  const shown = withHeldBack(snapshot, "told", off);
  assertEquals(shown, { ...snapshot, open_suggestion: HELD_BACK } as unknown);
  assertEquals(JSON.stringify(shown).includes("breakfast"), false);
  assertEquals(snapshot.open_suggestion, card, "the client's own object is not touched");
  assertEquals(captainsLogAddendumFor(shown, off), captainsLogAddendumFor(snapshot, off));
});

Deno.test("where it is serious the app's numbers are not shown either; otherwise they are", () => {
  const snapshot = {
    daily_targets: { calories: 1600, protein: 110 }, daily_calorie_target: 1600, targets_are_default: false, today_nutrition: { calories_logged: 900 },
    profile: { age: 30, bmr: 1400, tdee: 2000 }, captains_log: { [BURN_TITLE]: ["about 2,000"], "USUAL FOODS": ["dal"] },
  };
  const before = structuredClone(snapshot);
  assertEquals(withHeldBack(snapshot, "serious", off) as unknown, {
    targets_are_default: false, today_nutrition: { calories_logged: 900 }, profile: { age: 30 }, captains_log: { "USUAL FOODS": ["dal"] },
  });
  assertEquals(snapshot, before, "the client's own object is not touched");
  assert(withHeldBack(snapshot, "told", off) === snapshot);
  assert(withHeldBack(snapshot, "serious", () => "true") === snapshot);
});

type Call = [string, ...unknown[]];
function table(rows: unknown, error: unknown = null) {
  const calls: Call[] = [];
  const q: Record<string, unknown> = {};
  for (const m of ["select", "eq", "gte", "filter", "order"]) q[m] = (...a: unknown[]) => (calls.push([m, ...a]), q);
  q.limit = (n: number) => (calls.push(["limit", n]), Promise.resolve({ data: rows, error }));
  return { calls, sb: { from: (t: string) => (calls.push(["from", t]), q) } };
}
const turn = (said: string, day: string, coachSaid = "Noted.") => ({ id: day, content: `User: ${said}\nCoach: ${coachSaid}`, source_type: "conversation", metadata: {}, created_at: `${day}T10:00:00Z` });

Deno.test("an earlier day: the user's own words, two at most, the newest first, of nine months", async () => {
  const { calls, sb } = table([
    turn("how is my back?", "2030-05-05", "Are you pregnant?"), turn("I am four months pregnant", "2030-05-04"), turn("I have a fever", "2030-05-03"), turn("I am not pregnant, no diabetes", "2030-05-02"), turn("thyroid tablets", "2030-04-01"), turn("I have asthma", "2030-03-01"),
  ]);
  const said = await healthSaidBefore(sb, "u1", new Date("2030-05-10T00:00:00Z"), off);
  assertEquals(said.map((m) => [m.content, m.created_at.slice(0, 10)]), [["The user said: I am four months pregnant", "2030-05-04"], ["The user said: thyroid tablets", "2030-04-01"]]);
  assertEquals(calls, [
    ["from", "memory_embeddings"], ["select", "id, content, source_type, metadata, created_at"], ["eq", "user_id", "u1"], ["eq", "source_type", "conversation"], ["gte", "created_at", "2029-08-13T00:00:00.000Z"],
    ["filter", "content", "imatch", HEALTH_STEMS], ["order", "created_at", { ascending: false }], ["limit", 200],
  ]);
  assertEquals(tellsOfHealth("what do you suggest for my protein?", [], "", said), "serious");
});

Deno.test("an earlier day that cannot be read, or the switch: nothing, and no throw", async () => {
  const warn = console.warn;
  console.warn = () => {};
  try {
    assertEquals(await healthSaidBefore(table([turn("I am pregnant", "2030-05-04")], { message: "x" }).sb, "u1", new Date(), off), []);
    assertEquals(await healthSaidBefore({ from: () => { throw new Error("x"); } }, "u1", new Date(), off), []);
    assertEquals(await healthSaidBefore(table(null).sb, "u1", new Date(), off), []);
  } finally {
    console.warn = warn;
  }
  const { calls, sb } = table([turn("I am pregnant", "2030-05-04")]);
  assertEquals([await healthSaidBefore(sb, "u1", new Date(), () => "true"), calls], [[], []]);
});

Deno.test("a read that hangs holds the turn two seconds, not longer", async () => {
  using time = new FakeTime();
  const warn = console.warn;
  console.warn = () => {};
  const q: Record<string, unknown> = {};
  for (const m of ["select", "eq", "gte", "filter", "order"]) q[m] = () => q;
  q.limit = () => new Promise(() => {});
  try {
    let said: unknown = "waiting";
    const read = healthSaidBefore({ from: () => q }, "u1", new Date(), off).then((r) => said = r);
    await time.tickAsync(1_999);
    assertEquals(said, "waiting");
    await time.tickAsync(2);
    await read;
    assertEquals(said, []);
  } finally {
    console.warn = warn;
  }
});

Deno.test("ordinary chat is not what the database is asked for", () => {
  const stems = new RegExp(HEALTH_STEMS, "i");
  for (const m of ["tell me about my form along the way", "how much sugar is in chai?", "put my heart into it", "when is my order delivered?", "what a baby step", "add some pills to the timer", "is liver good for iron?", "I stood on the bench"]) {
    assertEquals(stems.test(`User: ${m}\nCoach: See a doctor.`), false, m);
  }
});

Deno.test("what was found stands beside what the search brought back, once", () => {
  const m = (content: string) => ({ content }) as Memory;
  const near = [m("a"), m("b")];
  assertEquals(withHealthSaid(near, [m("b"), m("c")]).map((x) => x.content), ["a", "b", "c"]);
  assert(withHealthSaid(near, [m("b")]) === near);
});

Deno.test("the database's stems find what the lists find", () => {
  // The same regular expression in the two languages, but for how the database is asked: `imatch`, over a whole kept turn.
  const stems = new RegExp(HEALTH_STEMS, "i");
  for (const m of [...SERIOUS, ...LASTING]) assert(stems.test(`User: ${m}\nCoach: ok`), m);
  assertEquals(stems.test("User: hello\nCoach: Are you pregnant? Ask a doctor."), false);
});

Deno.test("the paragraph: with a card or without, and every rule in it", () => {
  assertEquals([healthAddendumFor("told", off), healthAddendumFor("serious", off), healthAddendumFor("", off), healthAddendumFor("serious", () => "true")], ["\n\n" + HEALTH_FIRST_ADDENDUM, "\n\n" + HEALTH_FIRST_SERIOUS_ADDENDUM, "", ""]);
  for (
    const rule of ["comes before any suggestion", "begin with their health", "their doctor is the one who can say how much", "You are not shown it: do not tell what it may say", "do not send them to it", "NOT NOW", "you answer as always, gently", "go by what they say now", "the doctor of that person"]
  ) for (const text of [HEALTH_FIRST_ADDENDUM, HEALTH_FIRST_SERIOUS_ADDENDUM]) assertStringIncludes(text, rule);
  for (const rule of ["Give no number of calories, protein or kilograms as a target", "do not tell them to eat less or to lose weight", "you are not shown them", "the meal tool needs a budget you do not have"]) assertStringIncludes(HEALTH_FIRST_SERIOUS_ADDENDUM, rule);
  for (const rule of ["you may tell it as the app's number", "their doctor should confirm it", "Give no number of your own", "do not tell them to go below it"]) assertStringIncludes(HEALTH_FIRST_ADDENDUM, rule);
});

Deno.test("the sentence that would draw the card is taken out, once they told of their health", () => {
  const pointer = "The card is on your Home screen. Your call.";
  assertEquals(withoutCardPointer(`Ask your doctor. ${pointer}`, "told", off), "Ask your doctor.");
  assertEquals(withoutCardPointer(`${pointer} Ask first.`, "told", off), "Ask first.");
  assertEquals(withoutCardPointer("the card is on your\nhome screen.  your call.", "serious", off), DOCTOR_LINE);
  assertEquals(withoutCardPointer(`One. ${pointer} Two. The  card is\u00a0on your Home screen. Your call.`, "told", off), "One. Two.", "each of them, over any white space, as the app reads it");
  for (const [reply, told, get] of [[`Eat more. ${pointer}`, "", off], [`Eat more. ${pointer}`, "told", () => "true"], ["Ask your doctor.", "told", off]] as const) assertEquals(withoutCardPointer(reply, told, get), reply);
});

Deno.test("nothing told, no card, or the switch: the same object and the text of before", () => {
  const snapshot = { open_suggestion: card };
  assert(withHeldBack(snapshot, "", off) === snapshot);
  assertEquals(openSuggestionAddendumFor(snapshot, off), "\n\n" + OPEN_SUGGESTION_ADDENDUM);
  assert(withHeldBack(snapshot, "told", (n) => n === "DISABLE_COACH_HEALTH_FIRST" ? "true" : undefined) === snapshot);
  for (const v of ["TRUE", "1", ""]) assert(withHeldBack(snapshot, "told", () => v) !== snapshot, v);
  for (const odd of [null, undefined, "x", [card], {}, { open_suggestion: null }, { open_suggestion: "x" }]) {
    assert(withHeldBack(odd, "told", off) === odd);
  }
});

Deno.test("the doctor is named once, for a question about eating or training", () => {
  const line = (m: string, reply = "Eat more dal.", h: { role: string; text: string }[] = [], told: Told = "told", get: (n: string) => string | undefined = off) =>
    withDoctorLine(m, reply, h, told, get);
  for (const m of ["how much protein should I eat?", "what do you suggest for my protein?", "can I train today?", "kitna protein chahiye", "should I lose weight?", "how many calories should I eat?", "is it safe to fast?", "what is my calorie target?", "वजन कितना कम करूँ?"]) {
    assertEquals(line(m), `Eat more dal.\n\n${DOCTOR_LINE}`, m);
  }
  for (const m of ["thanks", "I ate two rotis", "what is my name?", "I am pregnant", "how much is PRO?", "can I call you Captain?", "the workout in the gym was great", "what do you suggest for dinner?", "which foods have protein?", "what should I eat for breakfast?",
    "how many calories in a roti?", "how much protein is in 100g chicken?", "kitna protein hota hai paneer mein", "can you suggest a high protein snack", "suggest a protein rich dinner"]) assertEquals(line(m), "Eat more dal.", m);
  const q = "how much protein should I eat?";
  assertEquals(line(q, "Ask your doctor first."), "Ask your doctor first.");
  assertEquals(line(q, "Eat.", [user("I am pregnant"), coach("Talk to your doctor.")]), "Eat.");
  assertEquals(line(q, "Eat.", [coach("See a doctor for the knee."), user("ok"), coach("Good."), user("I am pregnant"), coach("Congratulations.")]), `Eat.\n\n${DOCTOR_LINE}`, "long ago, about something else");
  assertEquals(line(q, "Eat.", [coach("Ask your doctor."), user("ok"), coach("Good.")]), "Eat.", "the answer before the last named one");
  assertEquals(line(q, "Eat.", [user("my doctor said so")]), `Eat.\n\n${DOCTOR_LINE}`, "the user's own word is no advice");
  assertEquals(line(q, "Eat.", [], ""), "Eat.");
  assertEquals(line(q, "Eat.", [], "told", () => "true"), "Eat.");
  assertEquals(line(q, ""), DOCTOR_LINE);
});

Deno.test("ai-proxy: before the snapshot is fenced, over the message, the capped history and the memory", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  const told = "\n    const toldOfHealth = tellsOfHealth(message, cappedHistory, coachMemoryBlock, retrieval.memories);\n";
  assertEquals(src.split("tellsOfHealth(").length, 2);
  assertEquals(src.split(told).length, 2);
  assert(src.indexOf("const cappedHistory = capCoachHistory(history);") < src.indexOf(told));
  assert(src.indexOf("coachMemoryBlock = renderCoachMemoryBlock(") < src.indexOf(told));
  assert(src.indexOf(told) < src.indexOf("sanitizeJsonForPrompt(shownSnapshot)"));
  assert(src.indexOf("retrieval = await retrieveRelevantMemories(") < src.indexOf(told));
  assert(src.includes("const saidBefore = healthSaidBefore(supabaseClient, userId);\n      retrieval = await retrieveRelevantMemories("), "beside the search, not after it");
  assert(src.includes("retrieval = { ...retrieval, memories: withHealthSaid(retrieval.memories, await saidBefore) };"));
  assert(src.includes("const shownSnapshot = withHeldBack(withoutSilencedKeys(snapshot_json), toldOfHealth);"));
  // No forced meal card where its budget is not shown.
  assert(src.includes('const firstTool = toldOfHealth === "serious" && !healthFirstOff() ? null : forceFirst;'));
  assert(src.includes("\n        forceFirstTool: firstTool,\n"));
});
