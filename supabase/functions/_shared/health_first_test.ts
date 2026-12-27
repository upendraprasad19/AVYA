// OI-767 (docs/plans/coach-says-and-does.md, 1): a health condition the user told of holds the app's card back from the
// model, and a reply about eating or training names the doctor.
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { captainsLogAddendumFor, OPEN_SUGGESTION_ADDENDUM, openSuggestionAddendumFor } from "./captains_log_prompt.ts";
import { DOCTOR_LINE, HEALTH_FIRST_ADDENDUM, healthAddendumFor, HELD_BACK, tellsOfHealth, withCardHeldBack, withDoctorLine, withoutCardPointer } from "./health_first.ts";

const off = () => undefined;
const user = (text: string) => ({ role: "user", text });
const coach = (text: string) => ({ role: "model", text });
const card = { about: "Protein at your breakfast", why: "about 12 g", change: "more at breakfast" };

Deno.test("told of: a condition, a medicine, a doctor's word", () => {
  for (
    const m of [
      "I am four months pregnant", "I'm breastfeeding my son", "breast-feeding", "I have diabetes, what can I eat?", "i am diabetic", "I take insulin",
      "my kidney reports are bad", "I had a heart attack last year", "my BP is high", "I have high blood pressure", "thyroid patient here", "hypothyroidism",
      "I had an eating disorder", "I was anorexic", "I had a knee surgery in May", "I'm on medication", "my doctor told me to eat less salt", "uric acid badh gaya hai",
      "main pet se hoon", "mujhe sugar ki bimari hai", "doctor ne mana kiya hai", "मैं गर्भवती हूँ", "मुझे डायबिटीज है", "डॉक्टर ने मना किया है",
      "I have PCOS", "pcod se pareshan hu", "I have asthma", "mujhe BP hai", "mera sugar high hai", "I have sugar, can I eat rice?", "मुझे बीपी है", "main garbhvati hu", "मैं गर्भ से हूँ", "I take tablets for BP", "I'm on meds", "I take thyroxine", "I'm on Ozempic",
      "I am anaemic", "stomach ulcer", "I just had a baby", "I'm 12 weeks along", "we are trying to conceive", "I am pregnent", "preg with my second", "epilepsy", "cancer survivor", "on chemo", "I go for dialysis", "my kidneys are weak",
      "I have a fever", "mujhe bukhar hai", "I'm on antibiotics", "recovering from dengue", "मुझे बुखार है",
    ]
  ) assert(tellsOfHealth(m, [], ""), m);
});

Deno.test("not told of: training, food, an injury the plan knows, the doctor as a figure", () => {
  for (
    const m of [
      "what do you suggest for my protein?", "my knee hurts", "tweaked my shoulder", "how much sugar is in chai?", "avoid insulin spikes?", "insulin resistance and carbs", "heart rate zones",
      "I had a cheat meal", "should I do cardio?", "liver is a good source of iron", "bp", "surgery", "expecting a PR this week", "nursing a sore back", "how much protein is in kidney beans (rajma)?", "I have sugar in my chai", "I have sugar cravings", "chai with less sugar", "is brown sugar better?",
    ]
  ) assertEquals(tellsOfHealth(m, [], ""), false, m);
});

Deno.test("the chat before it counts, the user's turns only, and what the coach keeps", () => {
  assert(tellsOfHealth("and my protein?", [user("I am pregnant"), coach("Noted.")], ""));
  assertEquals(tellsOfHealth("and my protein?", [user("hi"), coach("Are you pregnant or diabetic?")], ""), false);
  assert(tellsOfHealth("and my protein?", [], "[3] ... facts: four months pregnant"));
  const kept = (content: string) => [{ content: "The user said: hello" }, { content }];
  assert(tellsOfHealth("and my protein?", [], "", kept("The user said: I am four months pregnant")));
  assertEquals(tellsOfHealth("and my protein?", [], "", kept("The user said: I have a fever")), false, "a fever of another chat is over");
  assertEquals(tellsOfHealth("and my protein?", [], "", kept("User: hi\nCoach: Are you pregnant?")), false, "no word of the coach");
  assertEquals(tellsOfHealth("and my protein?", [], "fever in May"), false);
});

Deno.test("the card is held back, the rest of the snapshot stays, and the prompt says so", () => {
  const snapshot = { profile: { age: 30 }, captains_log: { "TRAINING DAYS": ["Mon"] }, open_suggestion: card };
  const shown = withCardHeldBack(snapshot, true, off);
  assertEquals(shown, { ...snapshot, open_suggestion: HELD_BACK } as unknown);
  assertEquals(JSON.stringify(shown).includes("breakfast"), false);
  assertEquals(snapshot.open_suggestion, card, "the client's own object is not touched");
  assertEquals(captainsLogAddendumFor(shown, off), captainsLogAddendumFor(snapshot, off));
});

Deno.test("the paragraph: with a card or without, and every rule in it", () => {
  assertEquals([healthAddendumFor(true, off), healthAddendumFor(false, off), healthAddendumFor(true, () => "true")], ["\n\n" + HEALTH_FIRST_ADDENDUM, "", ""]);
  for (
    const rule of ["comes before the targets", "begin with their health", "their doctor is the one who can say how much", "Give no number of calories, protein or kilograms as a target", "do not tell them to eat less", "You are not shown it: do not tell what it may say", "do not send them to it", "NOT NOW", "the doctor of that person"]
  ) assertStringIncludes(HEALTH_FIRST_ADDENDUM, rule);
});

Deno.test("the sentence that would draw the card is taken out, once they told of their health", () => {
  const pointer = "The card is on your Home screen. Your call.";
  assertEquals(withoutCardPointer(`Ask your doctor. ${pointer}`, true, off), "Ask your doctor.");
  assertEquals(withoutCardPointer(`${pointer} Ask first.`, true, off), "Ask first.");
  assertEquals(withoutCardPointer("the card is on your\nhome screen.  your call.", true, off), DOCTOR_LINE);
  for (const [reply, told, get] of [[`Eat more. ${pointer}`, false, off], [`Eat more. ${pointer}`, true, () => "true"], ["Ask your doctor.", true, off]] as const) assertEquals(withoutCardPointer(reply, told, get), reply);
});

Deno.test("nothing told, no card, or the switch: the same object and the text of before", () => {
  const snapshot = { open_suggestion: card };
  assert(withCardHeldBack(snapshot, false, off) === snapshot);
  assertEquals(openSuggestionAddendumFor(snapshot, off), "\n\n" + OPEN_SUGGESTION_ADDENDUM);
  assert(withCardHeldBack(snapshot, true, (n) => n === "DISABLE_COACH_HEALTH_FIRST" ? "true" : undefined) === snapshot);
  for (const v of ["TRUE", "1", ""]) assert(withCardHeldBack(snapshot, true, () => v) !== snapshot, v);
  for (const odd of [null, undefined, "x", [card], {}, { open_suggestion: null }, { open_suggestion: "x" }]) {
    assert(withCardHeldBack(odd, true, off) === odd);
  }
});

Deno.test("the doctor is named once, for a question about eating or training", () => {
  const line = (m: string, reply = "Eat more dal.", h: { role: string; text: string }[] = [], told = true, get: (n: string) => string | undefined = off) =>
    withDoctorLine(m, reply, h, told, get);
  for (const m of ["how much protein should I eat?", "what do you suggest for my protein?", "can I train today?", "kitna protein chahiye", "should I lose weight?"]) {
    assertEquals(line(m), `Eat more dal.\n\n${DOCTOR_LINE}`, m);
  }
  for (const m of ["thanks", "I ate two rotis", "what is my name?", "I am pregnant", "how much is PRO?", "can I call you Captain?", "the workout in the gym was great"]) assertEquals(line(m), "Eat more dal.", m);
  const q = "how much protein should I eat?";
  assertEquals(line(q, "Ask your doctor first."), "Ask your doctor first.");
  assertEquals(line(q, "Eat.", [user("I am pregnant"), coach("Talk to your doctor.")]), "Eat.");
  assertEquals(line(q, "Eat.", [user("my doctor said so")]), `Eat.\n\n${DOCTOR_LINE}`, "the user's own word is no advice");
  assertEquals(line(q, "Eat.", [], false), "Eat.");
  assertEquals(line(q, "Eat.", [], true, () => "true"), "Eat.");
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
});
