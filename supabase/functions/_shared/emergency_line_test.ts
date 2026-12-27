// OI-777 (docs/plans/coach-says-and-does.md, 3): chest pain, trouble breathing and a faint get "stop" and 112.
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { EMERGENCY_ADDENDUM, EMERGENCY_LINE, EMERGENCY_NUMBER, emergencyAddendumFor, tellsOfEmergency, withEmergencyLine } from "./emergency_line.ts";

const off = () => undefined;

const YES = [
  "I have chest pain", "my chest hurts", "my chest is hurting when I run", "chest feels tight", "tightness in my chest", "pain in my left chest", "pressure on my chest", "chest pain during squats",
  "I can't breathe", "i cant breathe properly", "I cannot breathe", "trouble breathing after the set", "difficulty in breathing", "I'm having a hard time breathing",
  "I fainted in the gym", "I almost fainted", "I just blacked out", "I passed out during deadlifts", "I collapsed after the run", "my legs are sore and I almost fainted", "I think I'm going to faint",
  "the left side of my face is numb", "slurred speech", "my throat is swelling after the shake",
  "seene mein dard ho raha hai", "sine me bahut dard", "chhati mein dard", "saans nahi aa rahi", "saans lene mein dikkat", "main behosh ho gaya",
  "सीने में दर्द है", "छाती में बहुत दर्द", "सांस नहीं आ रही", "साँस लेने में तकलीफ", "बेहोश हो गया",
];
const NO = [
  "my chest is sore from bench", "chest DOMS is bad, pain in my chest muscles from soreness", "chest day tomorrow?", "chest press or fly?", "how do I grow my chest?", "chest workout",
  "I was out of breath after the run", "breathing technique for squats?", "how should I breathe?", "box breathing", "I passed out on the couch after work", "I passed out early last night",
  "choke up on the bar", "my knee hurts", "tight hamstrings", "faint lines of abs", "I am going to crush it", "heavy chest session", "pressure to lose weight", "I feel weak today",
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
  for (const r of ["Stop. Call 112 now.", "Please dial 112.", "Call an ambulance on 112."]) assertEquals(say(r), r);
  for (const r of ["You did 112 reps.", "Call me when you did 1120 steps", "112 kg is a good lift. Call it a day."]) assertStringIncludes(say(r), EMERGENCY_LINE);
  assertEquals(say("Rest today.", "my knee hurts"), "Rest today.");
  assertEquals(say("Rest today.", "I have chest pain", (n) => n === "DISABLE_COACH_EMERGENCY_LINE" ? "true" : undefined), "Rest today.");
  assertEquals(say("Rest today.", "I have chest pain", () => "1"), `${EMERGENCY_LINE}\n\nRest today.`);
});

Deno.test("the prompt's paragraph only for such a message", () => {
  assertEquals(emergencyAddendumFor("I have chest pain", off), "\n\n" + EMERGENCY_ADDENDUM);
  assertEquals(emergencyAddendumFor("my knee hurts", off), "");
  assertEquals(emergencyAddendumFor("I have chest pain", () => "true"), "");
  for (const text of [EMERGENCY_LINE, EMERGENCY_ADDENDUM]) assertStringIncludes(text, EMERGENCY_NUMBER);
  assertEquals(EMERGENCY_NUMBER, "112");
});

Deno.test("both chats send every reply through it", async () => {
  const read = (f: string) => Deno.readTextFile(new URL(`../${f}/index.ts`, import.meta.url));
  const proxy = await read("ai-proxy");
  assertEquals(proxy.split("withEmergencyLine(").length, 2);
  assert(proxy.includes("const cleanReply = withEmergencyLine(message, withDoctorLine(message, helped, cappedHistory, toldOfHealth && !loop.hadHardFailure));"));
  assert(proxy.includes("systemPrompt += emergencyAddendumFor(message);"));
  const media = await read("ai-media-proxy");
  assertEquals(media.split("withEmergencyLine(message, withCrisisLine(message, ").length, 3);
});
