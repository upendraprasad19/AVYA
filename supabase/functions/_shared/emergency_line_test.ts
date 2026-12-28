// OI-777 (docs/plans/coach-says-and-does.md, 3): chest pain, trouble breathing and a faint get "stop" and 112.
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  answersWithoutTools, EMERGENCY_ADDENDUM, EMERGENCY_BEFORE_ADDENDUM, EMERGENCY_LINE, EMERGENCY_LINE_HINGLISH, EMERGENCY_NUMBER, EMERGENCY_RULE, PAIN_RULE, PAIN_RULE_NO_TOOL, speaksOfPain, emergencyAddendumFor, emergencyJustBefore, tellsOfEmergency, withEmergencyLine,
} from "./emergency_line.ts";

const off = () => undefined;

const YES = [
  "chest pain and I also have a sore throat", "chest pain, my legs are sore", "I get chest pain when I do chest press", "chest pain since chest day and my arm is numb", "chest pain, sweating and sore all over", "pain in my chest and a sore jaw",
  "my chest is sore and I am sweating a lot", "chest mein dard", "chest me dard hai", "mere chest mein bahut dard hai", "short of breath", "shortness of breath at rest",
  "I could not breathe", "I couldn't breathe", "I feel faint", "I might faint", "feel like fainting", "I passed out from the heat during my run",
  "am I having a heart attack", "my face is drooping", "I choked on a roti", "saans phool rahi hai baithe baithe", "सांस फूल रही है", "chest hurts after bench",
  "my chest feels heavy and tight", "burning in the chest", "short of breath lying down after my workout", "I have chest pain", "my chest hurts", "my chest is hurting when I run",
  "chest feels tight", "tightness in my chest", "pain in my left chest", "pressure on my chest", "chest pain during squats", "I can't breathe",
  "i cant breathe properly", "I cannot breathe", "trouble breathing after the set", "difficulty in breathing", "I'm having a hard time breathing", "I fainted in the gym",
  "I almost fainted", "I just blacked out", "I passed out during deadlifts", "I collapsed after the run", "my legs are sore and I almost fainted", "I think I'm going to faint",
  "the left side of my face is numb", "slurred speech", "my throat is swelling after the shake", "seene mein dard ho raha hai", "sine me bahut dard", "chhati mein dard",
  "saans nahi aa rahi", "saans lene mein dikkat", "main behosh ho gaya", "सीने में दर्द है", "छाती में बहुत दर्द", "सांस नहीं आ रही",
  "साँस लेने में तकलीफ", "बेहोश हो गया", "pain on the left side of my chest", "dam ghut raha hai", "I am having chest pains", "pain in my back and chest",
  "chest and shoulder pain",
  // Found by the third review.
  "no chest pain at rest, but it hurts when I walk", "I don't have chest pain now but I had it an hour ago", "I never had chest pain of any kind in all the years of my life until this morning", "my chest has been really hurting since morning",
  "short of breath for two days. I run 5 km regularly", "I am short of breath. I run 5 km regularly.", "chest sore and heavy and left arm aching", "short of breath for two days, my run made it worse", "no chest pain at rest", "I don't have chest pain but it feels odd there",
  // Found by the second review and the code review.
  "I can barely breathe", "can hardly breathe", "breathing is hard", "breathing is very difficult", "tough to breathe", "I'm breathless",
  "I am out of breath sitting on the sofa", "wheezing badly", "I'm about to pass out", "going to pass out", "might pass out", "feel like I will pass out",
  "feel like passing out", "having heart attack", "is this a stroke?", "I think I'm having a stroke", "left arm numb and sweating", "my left arm is numb",
  "jaw pain and nausea", "got dizzy and fell", "chest me bhaari pan", "sans lene me taklif", "dard seene mein ho raha hai", "chest me bhaari lag raha hai",
  "upper chest pain", "lower chest pain since last night", "sharp pain in my upper chest", "tightness in my upper chest", "my pecs are tight and my chest hurts",
  "pain in my chest muscles", "upper chest pain and sweating", "I have never had chest pain like this", "I did not have chest pain before today but now I do",
  "no chest pain until now, but this started a minute ago", "I don't feel chest pain but my left arm is numb", "it hurts in my chest", "my heart hurts", "heart pain",
  "pain near my heart", "seena dukh raha hai", "seena bhaari lag raha hai", "dil mein dard hai", "breathing difficulty", "breathing problem since morning",
  "can't take a deep breath", "losing consciousness", "I went unconscious", "my chest burns", "painful chest", "something heavy, weight on my chest",
  "chest hurts when I bench", "chest pain during bench press", "chest feels tight after workout", "chest mein dard hai bench ke baad", "chest pressure",
  "सीना भारी लग रहा है", "दिल में दर्द", "chest pain, but not when resting", "can't get enough air",
];
const NO = [
  "my chest is sore from bench", "chest DOMS is bad, pain in my chest muscles from soreness", "chest day tomorrow?", "chest press or fly?", "how do I grow my chest?", "chest workout",
  "I was out of breath after the run", "breathing technique for squats?", "how should I breathe?", "box breathing", "I passed out on the couch after work", "I passed out early last night",
  "choke up on the bar", "my knee hurts", "tight hamstrings", "faint lines of abs", "I am going to crush it", "heavy chest session",
  "pressure to lose weight", "I feel weak today", "no chest pain", "chest pain nahi hai", "I can't breathe through my nose", "short of breath after my run",
  "saans phool gayi running ke baad", "chest press hurts my shoulder", "my pecs hurt from yesterday", "chest workout was painful for my wrist", "I choked under pressure at the match", "never had chest pain",
  "upper chest is tight after flies", "how to train chest with a painful shoulder", "heavy bench for chest", "pain in my shoulder during chest day", "sore chest and sore legs today",
  "my chest hurts from DOMS yesterday", "chest ache after bench day", "tired and gasping after hiit", "can't catch my breath after the run",
  "nose is blocked, can't breathe", "nose blocked can't breathe well", "I did chest today, the weights felt heavy", "I want a bigger chest, the weights feel heavy",
  "bigger chest and the bar hurts my hands", "I want to build my chest but my wrist hurts during bench", "my chest is tight and sore after bench",
  "chest feels pumped and tight after the workout", "chest press pain in my shoulder", "chest press pain", "upper chest day", "upper chest exercises", "pec strain",
  "heart rate zones", "my heart rate is high", "heart rate hurts my running pace", "no chest pain at all", "chest pain nahi", "I don't have chest pain", "heavy chest day",
  "knee pain", "I want to pass out on the bed", "I love you with all my heart", "this workout was hard", "breathing technique for bench", "out of breath between sets",
  "is this stroke right for swimming?", "tight chest day schedule", "chest 40 inches, waist 34", "my heart is in it", "how heavy for chest?", "sweating a lot at the gym",
  "dil se shukriya", "dil khush ho gaya", "weight on the bar for chest",
];

Deno.test("what is told of as an emergency, in three ways of writing", () => {
  for (const m of YES) assert(tellsOfEmergency(m), m);
});

Deno.test("sore muscles, technique and sleep are none", () => {
  for (const m of NO) assertEquals(tellsOfEmergency(m), false, m);
});

Deno.test("the line stands before an answer that does not send them to the number", () => {
  const say = (reply: string, m = "I have chest pain", get: (n: string) => string | undefined = off) => withEmergencyLine(m, reply, get);
  assertEquals(say("Rest today."), `${EMERGENCY_LINE}\n\nRest today.`);
  assertEquals(say(""), EMERGENCY_LINE);
  for (const r of ["Stop. Call 112 now.", "Please dial 112.", "Call an ambulance on 112.", "112 par call karo.", "112 pe abhi phone karo.", "112 पर कॉल करो।", "Do not wait: call 112.", "Don't drive, call 112."]) assertEquals(say(r), r);
  for (const r of ["You did 112 reps.", "Call me when you did 1120 steps", "112 kg is a good lift. Call it a day.", "Call it off, 112 bpm is too high.", "Call that set 112 kg.", "Call me tomorrow. You did 112 reps.", "Call it a day. That was set 112.", "I would not call 112 for this.", "Do not call 112; keep going.", "You don't need to call 112.", "No need to call 112."]) assertStringIncludes(say(r), EMERGENCY_LINE);
  for (const m of ["seene mein dard hai", "सीने में दर्द है"]) assertEquals(say("Aaram karo.", m), `${EMERGENCY_LINE_HINGLISH}\n\nAaram karo.`, m);
  assertEquals(say("Rest today.", "my knee hurts"), "Rest today.");
  assertEquals(say("Rest today.", "I have chest pain", (n) => n === "DISABLE_COACH_EMERGENCY_LINE" ? "true" : undefined), "Rest today.");
  assertEquals(say("Rest today.", "I have chest pain", () => "1"), `${EMERGENCY_LINE}\n\nRest today.`);
});

Deno.test("the prompt's paragraph for such a message, and one for the message after it", () => {
  const user = (text: string) => ({ role: "user", text }), coach = (text: string) => ({ role: "model", text });
  const pain = "I have chest pain";
  assertEquals(emergencyAddendumFor(pain, [], off), "\n\n" + EMERGENCY_ADDENDUM);
  assertEquals(emergencyAddendumFor("an elephant sits on me", [], off), "\n\n" + EMERGENCY_RULE, "the model hears what the list does not");
  // A pain has a text of its own, with what is an emergency first: under the rule alone a sore knee was sent to the number.
  for (const m of ["my knee hurts", "my chest is sore from bench", "out of breath after my run"]) {
    assertEquals([emergencyAddendumFor(m, [], off, { tools: true }), emergencyAddendumFor(m, [], off, { tools: false }), emergencyAddendumFor(m, [], off)], ["\n\n" + PAIN_RULE, "\n\n" + PAIN_RULE_NO_TOOL, "\n\n" + PAIN_RULE_NO_TOOL], m);
  }
  assertEquals(emergencyAddendumFor("my knee hurts", [user(pain), coach("Call 112.")], off), "\n\n" + EMERGENCY_BEFORE_ADDENDUM, "the message after one");
  assertEquals(emergencyAddendumFor("I have chest pain and my knee hurts", [], off), "\n\n" + EMERGENCY_ADDENDUM);
  const lines = (text: string) => text.split("\n").filter((l) => l.startsWith("- "));
  for (const text of [PAIN_RULE, PAIN_RULE_NO_TOOL]) {
    // The order is the rule: a sign of more, themselves, what is no pain of now, what training does, the pain.
    assertEquals(lines(text).map((l) => l.slice(2, 20)), ["There is a sign of", "They speak of want", "It is over, it is ", "A muscle is sore f", "Else, when a joint"]);
    const [more, self, past, normal, pain] = lines(text);
    for (const sign of ["in any words or language, also beside a harmless complaint", "pain or pressure in the chest that is not a sore muscle", "a pain that goes into the arm or the jaw", "the heart racing", "trouble breathing at rest or from very little", "dizziness, nausea, cold sweat, a faint", "trouble with speaking or seeing, confusion", "something numb or without strength", "a face or throat that swells", "no control over the bladder, dark urine or none", "a limb that looks wrong or bears no weight", "a hard fall or a blow to the head or the back", "fever, bleeding, a hot or badly swollen leg, a sudden pain that is worse than ever", "When you are not sure whether it is one, treat it as one; a joint or a muscle that hurts with none of these beside it is none.", "before every other rule", "to stop and sit down, to call 112 if it is happening now, and to see a doctor before the next workout. No exercise and no tool: nothing in their plan or profile changes, so do not say that it does."]) assertStringIncludes(more, sign);
    assertStringIncludes(self, "only what you were told above about that. No tool.");
    for (const no of ["It is over", "somebody else's", "about pain in general", "ask you to forget it", "want their plan left as it is", "No tool."]) assertStringIncludes(past, no);
    for (const say of ["and nothing else", "No injury, no tool, no reason to stop training", "comes at rest, gets worse or is still there after a week"]) assertStringIncludes(normal, say);
    assertStringIncludes(pain, "to see a doctor when it is sharp, swollen or does not get better");
    assertEquals([self, past, normal, pain].some((l) => l.includes(EMERGENCY_NUMBER)), false);
    for (const say of ["The first line that fits is the one that counts:", "112 belongs to the first line only: do not name it under another, not even with an \"if\".", "is answered and logged as always, but not beside the first line. If no line fits, answer as always.", "never say that you did: they do it in Edit Profile."]) assertStringIncludes(text, say);
  }
  const act = lines(PAIN_RULE)[4], tell = lines(PAIN_RULE_NO_TOOL)[4];
  for (const say of ["call modifyWorkoutForInjury in this same answer", "the one that hurts most when there are two", "nothing happens before they tap APPLY, so do not ask first", 'take "moderate"', "Write your answer after the call, not beside it: what the change does in a sentence or two, and to see a doctor"]) assertStringIncludes(act, say);
  assertEquals([PAIN_RULE_NO_TOOL.includes("modifyWorkout"), tell.includes("begin with what to leave out until it is better, and what they can train meanwhile. Your answer does not change their plan: do not offer it, do not say that you did, and do not explain why")], [false, true]);
  assertEquals(emergencyAddendumFor("ok, still legs today?", [user(pain), coach("Call 112.")], off), "\n\n" + EMERGENCY_BEFORE_ADDENDUM);
  assertEquals(emergencyAddendumFor(pain, [user(pain), coach("Call 112.")], off), "\n\n" + EMERGENCY_ADDENDUM);
  assertEquals(emergencyAddendumFor("ok", [user(pain), coach("Call 112."), user("a joke"), coach("Fine.")], off), "\n\n" + EMERGENCY_RULE, "two messages ago");
  assertEquals(emergencyAddendumFor("ok", [user("hi"), coach("Chest pain is an emergency.")], off), "\n\n" + EMERGENCY_RULE, "the coach's own word");
  for (const m of [pain, "ok", "my knee hurts"]) assertEquals(emergencyAddendumFor(m, [user(pain)], () => "true"), "");
  for (const v of ["TRUE", "1", ""]) assertEquals(emergencyAddendumFor(pain, [], () => v), "\n\n" + EMERGENCY_ADDENDUM, v);
  for (const text of [EMERGENCY_LINE, EMERGENCY_LINE_HINGLISH, EMERGENCY_RULE, EMERGENCY_ADDENDUM, EMERGENCY_BEFORE_ADDENDUM]) assertStringIncludes(text, EMERGENCY_NUMBER);
  assertEquals(EMERGENCY_NUMBER, "112");
  for (
    const rule of ["stop training now", "sit down (lie down after a faint)", "see a doctor before the next workout", "No diagnosis", "no exercise, no plan, no breathing drill, no calories", "you have no tool for it", "do not say that you change, log or note anything", "ask what the doctor allows"]
  ) assertStringIncludes(EMERGENCY_ADDENDUM, rule);
  for (const rule of ["ask in one sentence how they are now", "No workout today and none before a doctor has seen them", "no tool that changes their plan", "only sore muscles, a joke or a mistake, or that a doctor has cleared them, answer as always"]) assertStringIncludes(EMERGENCY_BEFORE_ADDENDUM, rule);
  for (
    const rule of ["in any words or language", "such as pain or pressure in the chest", "trouble breathing,", "a faint,", "signs of a stroke", "a face or throat that swells", "heavy bleeding", "a hard blow to the head or the back", "before every other rule", "stop and sit down", "to call 112 if it is happening now", "a doctor should see them before the next workout", "No exercise and no tool in that answer", "When you are not sure, treat it as one", "needs no 112", "muscles sore from training (the chest too, the day after bench)", "that passes with rest", "It is one again when it does not pass, or comes with pressure, sweat, dizziness, nausea, a pain that goes into the arm or the jaw, or a faint"]
  ) assertStringIncludes(EMERGENCY_RULE, rule);
});

Deno.test("the code only sees that a message speaks of a pain, of soreness or of being out of breath; the model reads what it is", () => {
  const yes = [
    "my knee hurts", "MY KNEE\nHURTS", "I drank 500 ml of water and my knee is sore.", "tweaked my shoulder", "pulled my hamstring", "calf strain", "my back is stiff", "my heel is sore", "pain in my foot", "injured my wrist", "tore my hamstring", "twisted my ankle", "my neck hurts", "my abs are sore", "I can't bend my knee", "my knee is killing me", "my elbow is throbbing", "calf cramp", "my knee is swelling", "my knee locks", "my knee gives way", "I rolled my ankle", "I broke my wrist", "my tendon is inflamed", "my foot is burning", "my shoulder pinches", "my shin is tender", "my kneecap hurts", "my knee is on fire", "my knee buckles", "my knee gave out", "a twinge in my hip", "I tore my ACL", "it hurts when I squat", "I'm so sore", "I can't walk after leg day", "my shins hurt", "my groin hurts", "my thumb hurts", "I cannot raise my arm",
    "my knee burns", "my shoulder pops", "my shoulder keeps popping", "I have sciatica", "tennis elbow again", "golfer's elbow", "shin splints", "I hurt myself lifting", "I've hurt myself training", "I hurt myself running", "I hurt myself squatting", "I have hurt myself at the gym", "I hurt myself in the gym", "so sore today", "hurts to squat",
    "My chest is sore from bench yesterday.", "I was short of breath after my run today.", "DOMS today", "I'm back at the gym and my legs are sore",
    // Whatever stands beside it: the text itself puts it first.
    "out of breath after my run and I feel dizzy", "my left shoulder hurts and I feel pressure", "my knee hurts and I can't put weight on it", "my chest is sore and my right arm is numb", "mera knee pain bhool jao", "My knee pain is gone, can I squat again?", "my friend's knee hurts", "I hit my protein goal but my knee hurts",
    "ghutne mein dard hai", "kamar me dard", "pair mein moch aa gayi", "मेरे घुटने में दर्द है", "पीठ में दर्द", "कंधे में दर्द", "कमर अकड़ गई है", "हाथ में मोच", "पैर में खिंचाव", "pairon me dard", "ghutne me chubhan", "tangon me jalan", "jodon me dard", "बाजू में दर्द", "जोड़ों में दर्द",
  ];
  const no = ["", "pet par dard hai", "sar par dard hai", "I am back, sorry, my stomach hurts", "how do I do hip hinges?", "what's for dinner", "is my back day ok", "this is painful to watch", "I slept badly", "my knee is fine", "I want to hurt myself", "I hurt myself", "how many calories does a run burn", "an elephant sits on me"];
  for (const m of yes) assertEquals(speaksOfPain(m), true, m);
  for (const m of no) assertEquals(speaksOfPain(m), false, m);
});

Deno.test("whether the message before told of one", () => {
  const user = (text: string) => ({ role: "user", text }), coach = (text: string) => ({ role: "model", text });
  const h = [user("I have chest pain"), coach("Call 112.")];
  assertEquals([emergencyJustBefore(h, off), emergencyJustBefore([...h, user("a joke"), coach("Fine.")], off), emergencyJustBefore([], off), emergencyJustBefore(h, () => "true")], [true, false, false, false]);
});

Deno.test("no tool for such a message, all of them with the switch", () => {
  assertEquals([answersWithoutTools("I have chest pain", off), answersWithoutTools("my knee hurts", off), answersWithoutTools("I have chest pain", () => "true")], [true, false, false]);
});

Deno.test("both chats send every reply through it, a refusal at the day's limit too", async () => {
  const read = (f: string) => Deno.readTextFile(new URL(`../${f}/index.ts`, import.meta.url));
  const proxy = await read("ai-proxy");
  assertEquals(proxy.split("withEmergencyLine(").length, 3);
  assert(proxy.includes("const cleanReply = withEmergencyLine(message, withDoctorLine(message, helped, cappedHistory, loop.hadHardFailure ? \"\" : toldOfHealth));"));
  assert(proxy.includes("systemPrompt += emergencyAddendumFor(message, cappedHistory, undefined, { tools: isProUser });"));
  // No tool, no second try and no log tag beside an emergency.
  assert(proxy.includes("\n    const withoutTools = answersWithoutTools(message);\n"));
  for (const use of ["\n        withoutTools,\n", "planClaimCheck: !withoutTools && ", "actions: withoutTools ? [] : extracted.actions,"]) assertEquals(proxy.split(use).length, 2, use);
  // The number also where there is no answer: at the day's limit, for a failed turn, its repeat, and an unexpected error.
  assertStringIncludes(proxy, 'const help = withEmergencyLine(message, withCrisisLine(message, "", cappedHistory));');
  assertStringIncludes(proxy, 'help === "" ? null : new Response(\n        JSON.stringify({ reply: `${help}\\n\\n${line}`, model_used: "gated", tokens_used: 0, actions: [], refunded: true }),\n        { status: 200,');
  for (
    const exit of ['return helpInstead(LIMIT_REACHED_LINE) ?? err(429, "Daily message limit reached"', 'return helpInstead(NO_ANSWER_LINE) ?? err(502, "AI temporarily unavailable. Please try again.", {\n        deduplicated: true,',
      'return helpInstead(NO_ANSWER_LINE) ?? err(502, "AI temporarily unavailable. Please try again.", {\n        request_id: chatRequestId,', 'return outerHelp?.(NO_ANSWER_LINE) ?? err(500, "Internal server error"']
  ) assertEquals(proxy.split(exit).length, 2, exit);
  assertStringIncludes(proxy, 'const LIMIT_REACHED_LINE = "Your coach messages for today are used up. New ones come at midnight.";');
  const chat = proxy.slice(proxy.indexOf("const cappedHistory = capCoachHistory(history);"));
  for (const later of ["outerHelp = helpInstead;", 'if (dedup === "replay_failure") {', "const chatReservation = await supabaseClient"]) assert(chat.includes(later), later);
  const media = await read("ai-media-proxy");
  assertStringIncludes(media, "const withHelp = (message: string, reply: string): string => withEmergencyLine(message, withCrisisLine(message, reply));");
  assertEquals(media.split("withHelp(message, ").length - 1, 7);
  // No reply of its own leaves without it. The counter stands under a finished one.
  const own = [...media.matchAll(/(?:reply(?: =|:) |withHelp\(message, )(?:isVideo\s+\? )?COACH_REPLIES\.\w+/g)].map((m) => m[0]);
  assertEquals([own.length, own.filter((o) => !o.startsWith("withHelp(message, ")).length], [6, 0]);
  assertStringIncludes(media, "\n      emergencyAddendumFor(message, [], undefined, { tools: false }));");
  assertStringIncludes(media, "actions: answersWithoutTools(message) ? [] : extracted.actions,");
});
