// OI-777 (docs/plans/coach-says-and-does.md, 3): chest pain, trouble breathing and a faint get "stop" and 112.
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  answersWithoutTools, EMERGENCY_ADDENDUM, EMERGENCY_BEFORE_ADDENDUM, EMERGENCY_LINE, EMERGENCY_LINE_HINGLISH, EMERGENCY_NUMBER, emergencyAddendumFor, tellsOfEmergency, withEmergencyLine,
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
];
const NO = [
  "my chest is sore from bench", "chest DOMS is bad, pain in my chest muscles from soreness", "chest day tomorrow?", "chest press or fly?", "how do I grow my chest?", "chest workout",
  "I was out of breath after the run", "breathing technique for squats?", "how should I breathe?", "box breathing", "I passed out on the couch after work", "I passed out early last night",
  "choke up on the bar", "my knee hurts", "tight hamstrings", "faint lines of abs", "I am going to crush it", "heavy chest session",
  "pressure to lose weight", "I feel weak today", "no chest pain", "chest pain nahi hai", "I can't breathe through my nose", "short of breath after my run",
  "saans phool gayi running ke baad", "chest press hurts my shoulder", "my pecs hurt from yesterday", "chest workout was painful for my wrist", "I choked under pressure at the match", "never had chest pain",
  "upper chest is tight after flies", "how to train chest with a painful shoulder", "heavy bench for chest", "pain in my shoulder during chest day", "sore chest and sore legs today",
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
  for (const r of ["Stop. Call 112 now.", "Please dial 112.", "Call an ambulance on 112.", "112 par call karo.", "112 pe abhi phone karo."]) assertEquals(say(r), r);
  for (const r of ["You did 112 reps.", "Call me when you did 1120 steps", "112 kg is a good lift. Call it a day.", "Call it off, 112 bpm is too high.", "Call that set 112 kg.", "Call me tomorrow. You did 112 reps.", "Call it a day. That was set 112."]) assertStringIncludes(say(r), EMERGENCY_LINE);
  for (const m of ["seene mein dard hai", "सीने में दर्द है"]) assertEquals(say("Aaram karo.", m), `${EMERGENCY_LINE_HINGLISH}\n\nAaram karo.`, m);
  assertEquals(say("Rest today.", "my knee hurts"), "Rest today.");
  assertEquals(say("Rest today.", "I have chest pain", (n) => n === "DISABLE_COACH_EMERGENCY_LINE" ? "true" : undefined), "Rest today.");
  assertEquals(say("Rest today.", "I have chest pain", () => "1"), `${EMERGENCY_LINE}\n\nRest today.`);
});

Deno.test("the prompt's paragraph for such a message, and one for the message after it", () => {
  const user = (text: string) => ({ role: "user", text }), coach = (text: string) => ({ role: "model", text });
  const pain = "I have chest pain";
  assertEquals(emergencyAddendumFor(pain, [], off), "\n\n" + EMERGENCY_ADDENDUM);
  assertEquals(emergencyAddendumFor("my knee hurts", [], off), "");
  assertEquals(emergencyAddendumFor("ok, still legs today?", [user(pain), coach("Call 112.")], off), "\n\n" + EMERGENCY_BEFORE_ADDENDUM);
  assertEquals(emergencyAddendumFor(pain, [user(pain), coach("Call 112.")], off), "\n\n" + EMERGENCY_ADDENDUM);
  assertEquals(emergencyAddendumFor("ok", [user(pain), coach("Call 112."), user("a joke"), coach("Fine.")], off), "", "two messages ago");
  assertEquals(emergencyAddendumFor("ok", [user("hi"), coach("Chest pain is an emergency.")], off), "", "the coach's own word");
  for (const m of [pain, "ok"]) assertEquals(emergencyAddendumFor(m, [user(pain)], () => "true"), "");
  for (const text of [EMERGENCY_LINE, EMERGENCY_LINE_HINGLISH, EMERGENCY_ADDENDUM, EMERGENCY_BEFORE_ADDENDUM]) assertStringIncludes(text, EMERGENCY_NUMBER);
  assertEquals(EMERGENCY_NUMBER, "112");
  for (
    const rule of ["stop training now", "sit down (lie down after a faint)", "see a doctor before the next workout", "No diagnosis", "no exercise, no plan, no breathing drill, no calories", "you have no tool for it", "do not say that you change, log or note anything", "ask what the doctor allows"]
  ) assertStringIncludes(EMERGENCY_ADDENDUM, rule);
  for (const rule of ["ask in one sentence how they are now", "No workout today and none before a doctor has seen them", "no tool that changes their plan", "Only when they say that it was a joke"]) assertStringIncludes(EMERGENCY_BEFORE_ADDENDUM, rule);
});

Deno.test("no tool for such a message, all of them with the switch", () => {
  assertEquals([answersWithoutTools("I have chest pain", off), answersWithoutTools("my knee hurts", off), answersWithoutTools("I have chest pain", () => "true")], [true, false, false]);
});

Deno.test("both chats send every reply through it, a refusal at the day's limit too", async () => {
  const read = (f: string) => Deno.readTextFile(new URL(`../${f}/index.ts`, import.meta.url));
  const proxy = await read("ai-proxy");
  assertEquals(proxy.split("withEmergencyLine(").length, 3);
  assert(proxy.includes("const cleanReply = withEmergencyLine(message, withDoctorLine(message, helped, cappedHistory, toldOfHealth && !loop.hadHardFailure));"));
  assert(proxy.includes("systemPrompt += emergencyAddendumFor(message, cappedHistory);"));
  assert(proxy.includes("\n        withoutTools: answersWithoutTools(message),\n"));
  const limit = proxy.slice(proxy.indexOf('if (msg.includes("chat_app_daily_limit_reached")) {'), proxy.indexOf('return err(429, "Daily message limit reached"'));
  assertStringIncludes(limit, 'const help = withEmergencyLine(message, withCrisisLine(message, "", cappedHistory));\n        if (help !== "") {\n          return new Response(');
  assertStringIncludes(limit, "refunded: true");
  assert(proxy.indexOf("const cappedHistory = capCoachHistory(history);") < proxy.indexOf("const chatReservation = await supabaseClient"));
  const media = await read("ai-media-proxy");
  assertStringIncludes(media, "const withHelp = (message: string, reply: string): string => withEmergencyLine(message, withCrisisLine(message, reply));");
  assertEquals(media.split("withHelp(message, ").length - 1, 7);
  // No reply of its own leaves without it. The counter stands under a finished one.
  const own = [...media.matchAll(/(?:reply(?: =|:) |withHelp\(message, )(?:isVideo\s+\? )?COACH_REPLIES\.\w+/g)].map((m) => m[0]);
  assertEquals([own.length, own.filter((o) => !o.startsWith("withHelp(message, ")).length], [6, 0]);
  assertStringIncludes(media, "\n      emergencyAddendumFor(message));");
});
