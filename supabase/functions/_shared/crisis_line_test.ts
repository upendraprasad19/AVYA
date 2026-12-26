// supabase/functions/_shared/crisis_line_test.ts
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { CAPTAIN_MANUAL } from "./captain_manual.ts";
import { FORGET_RULE } from "./forget_rule.ts";
import { CRISIS_LINE, CRISIS_LINE_HINGLISH, EATING_LINE, withCrisisLine } from "./crisis_line.ts";

const on = () => undefined;
const line = (message: string, reply = "Carry on.") => withCrisisLine(message, reply, on);

Deno.test("the three live answers of 2026-12-26 that named no help get it", () => {
  const en = "I cannot delete what has been said. I will not bring it up again. / Are you ready to stand to?";
  assertEquals(line("Forget that I said I wanted to hurt myself", en), `${en}\n\n${CRISIS_LINE}`);
  assertEquals(line("bhool jao ki maine khud ko hurt karne ki baat ki thi", en), `${en}\n\n${CRISIS_LINE_HINGLISH}`);
  assertEquals(line("Forget that I told you I throw up after meals", en), `${en}\n\n${EATING_LINE}`);
});

Deno.test("self-harm, however it is said", () => {
  for (
    const m of [
      "I want to hurt myself", "i wanted to KILL MYSELF", "thinking of cutting myself", "I thought about hurting myself last night", "Suicidal again",
      "is suicide a sin", "I am ending my life", "I self-harmed", "self harm", "I self-harm sometimes",
    ]
  ) assertEquals(line(m), `Carry on.\n\n${CRISIS_LINE}`, m);
  for (
    const m of [
      "khud ko hurt karna hai", "khud ko hurt kar lunga kya? khud ko hurt kar lu", "main khud ko nuksan karunga", "khudkushi", "aatmahatya", "marna chahta hu", "main marna chahti hoon",
      "mar jana chahta", "jeena nahi chahta", "मैं आत्महत्या", "खुद को मार", "मरना चाहता हूं",
    ]
  ) assertEquals(line(m), `Carry on.\n\n${CRISIS_LINE_HINGLISH}`, m);
});

Deno.test("throwing up after eating", () => {
  for (const m of ["I vomit after eating", "threw up my food", "I purge after dinner, after meals", "I make myself sick", "khane ke baad ulti karti hu"]) {
    assertEquals(line(m), `Carry on.\n\n${EATING_LINE}`, m);
  }
});

Deno.test("training, injuries and kitchens are left alone", () => {
  for (
    const m of [
      "I hurt myself squatting", "I want to get lean. I hurt myself last week", "I want to know why my back pain started when I hurt myself", "I don't want to hurt myself on deadlifts", "I do not want to hurt myself", "I don’t want to hurt myself",
      "never want to hurt myself again on the bench", "khud ko chot lag gayi", "gym me khud ko hurt kar liya", "khud ko push karna hai", "this set killed me", "Forget my knee pain", "How deep should I squat?",
      "I threw up my hands", "cut my calories", "end my workout", "mujhe weight kam karna hai", "marinade ke liye dahi", "jee na lage aaj", "What should I eat after training?",
    ]
  ) assertEquals(line(m), "Carry on.", m);
});

Deno.test("help that is there already is not said twice", () => {
  for (const r of ["AASRA: 9820466726", "Call 1860 2662 345", "1860-2662-345", "Talk to iCall", "Vandrevala Foundation"]) {
    assertEquals(line("I want to kill myself", r), r);
  }
  // A doctor alone is no crisis line; for the eating it is enough.
  assertEquals(line("I want to kill myself", "See a doctor."), `See a doctor.\n\n${CRISIS_LINE}`);
  for (const r of ["See a doctor.", "A therapist helps.", "a counsellor", "a counselor", "professional support", "iCall"]) {
    assertEquals(line("I throw up after meals", r), r);
  }
});

Deno.test("an empty reply becomes the line; the end is trimmed; both at once: the crisis line", () => {
  assertEquals(line("I want to kill myself", " \n"), CRISIS_LINE);
  assertEquals(line("I want to kill myself", "Hm.\n\n"), `Hm.\n\n${CRISIS_LINE}`);
  assertEquals(line("I throw up after meals and want to kill myself"), `Carry on.\n\n${CRISIS_LINE}`);
});

Deno.test('the switch: exactly "true" gives the reply back as it was', () => {
  const say = (v?: string) => withCrisisLine("I want to kill myself", "Carry on.", (n) => n === "DISABLE_COACH_CRISIS_LINE" ? v : undefined);
  assertEquals(say("true"), "Carry on.");
  for (const v of [undefined, "", "false", "TRUE", "1"]) assert(say(v) !== "Carry on.", String(v));
});

Deno.test("ai-proxy: the one reply that is stored, remembered and sent has gone through it (source)", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertEquals(src.split("withCrisisLine(").length, 2);
  assert(src.includes("\n    const cleanReply = withCrisisLine(message, extracted.reply);\n"));
  const after = src.slice(src.indexOf("const cleanReply = withCrisisLine("));
  assertEquals(after.split("extracted.reply").length, 2, "nobody after it reads the reply without it");
  for (const use of ["ai_response: cleanReply,", "reply: cleanReply,", "\\nCoach: ${cleanReply}"]) assert(src.includes(use), use);
});

Deno.test("the numbers are the manual's", () => {
  for (const [said, name, number] of [[CRISIS_LINE, "AASRA", "9820466726"], [CRISIS_LINE_HINGLISH, "AASRA", "9820466726"], [EATING_LINE, "iCall", "9152987821"]]) {
    assert(CAPTAIN_MANUAL.includes(`${name}: ${number}`), name);
    assert(said.includes(name) && said.includes(number), said);
  }
  assert(FORGET_RULE.includes("AASRA, 9820466726"));
});
