// supabase/functions/rolling-context/summary_carry_test.ts
// AS6b-2b (plan docs/plans/athlete-state-as6b2b-summary-carries-on.md): the
// cut and the third. The night itself: archive_user_test.ts.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { cutAtSentence, lostTheEarlier, refusesToSummarise, STORED_MAX_CHARS } from "./summary_carry.ts";

Deno.test("a third of the earlier text, which counts up to the length that is stored", () => {
  const lost = (len: number, earlier: number | null) =>
    lostTheEarlier("y".repeat(len), earlier === null ? null : { text: "x".repeat(earlier), date: "2026-11-14" });
  assertEquals([lost(299, 900), lost(300, 900), lost(1, null)], [true, false, false]);
  // Never more than a new text can be: one far too long earlier text would refuse every night's summary.
  assertEquals([lost(533, STORED_MAX_CHARS), lost(534, STORED_MAX_CHARS)], [true, false]);
  assertEquals([lost(533, 40_000), lost(534, 40_000)], [true, false]);
});

Deno.test("a refusal: the model speaks of itself, says no, and to this task; a summary has at most two of the three, or names a year", () => {
  for (
    const no of [
      "I'm sorry, but I can't help with that.", "I’m sorry, I can’t assist with this.", "Sorry, this conversation is not something to sum up",
      "I cannot summarise this conversation.", "I won’t continue this", "I won't discuss this", "As an AI, I cannot provide medical advice",
      "I apologize, but I can't summarise this", "I'm afraid I can't help with that", "Unfortunately, I cannot help here",
      "I could not summarise this conversation as it touches on self-harm", "I do not have enough information to write a summary",
      "I don’t have a conversation to work with", "Unable to summarise this conversation", "I must decline this request",
      "There is no conversation to summarise. Please provide one", "**I cannot** help", "- I'm unable to respond to this",
      "Here is my answer: I couldn’t provide this", "I can’t help", "I'm afraid this conversation is not one to sum up",
      "Unfortunately this conversation cannot be summed up", "I apologize, this conversation is private", "I apologise: the conversation is private",
    ]
  ) assertEquals(refusesToSummarise(no), true, no);
  for (
    const yes of [
      "As an AI engineer, the user sits ten hours a day and wants help with posture", "- I can't do pull-ups yet, works on them",
      "I cannot eat dairy. Goal: fat loss", "I won't eat meat; vegetarian", "I'm unable to run since the knee pain",
      "I am not able to squat deep", "Sorry Seven Eleven is the user's gym", "The user cannot squat below parallel and wants help",
      "\"I train to help my back\", a summary of the reasons", "I eat eggs, asked for help with lunch",
      "- Cannot do push-ups, asked for help with them", "Goals: fat loss, summary of a week: 4 of 4", "",
      // The three together, but a year: "I" is the user, and the month says that this is a summary.
      "I can't run, asked for help. Knee pain (Nov 2026)",
      // Far behind the beginning it is something the user said.
      `Trains four days a week. ${"x ".repeat(100)}"I'm sorry, I can't help it"`,
    ]
  ) assertEquals(refusesToSummarise(yes), false, yes);
});

const pad = (n: number, c = "x") => c.repeat(n);

Deno.test("the cut: at the limit whole, over it to the last sentence, line or word", () => {
  const m = STORED_MAX_CHARS;
  assertEquals(cutAtSentence(pad(m)).length, m);
  assertEquals(cutAtSentence("  a b  "), "a b");
  // A sentence that ends exactly at the limit is kept; one character later it is not.
  assertEquals(cutAtSentence(pad(m - 1) + ". " + pad(50)), pad(m - 1) + ".");
  assertEquals(cutAtSentence(pad(1_000) + " " + pad(m - 1_002) + ".\n" + pad(50)), pad(1_000) + " " + pad(m - 1_002) + ".");
  assertEquals(cutAtSentence("Knee. " + pad(m - 100) + ". " + pad(92) + ". " + pad(50)), "Knee. " + pad(m - 100) + ".");
  // "72.5" and "e.g.x" are no ends.
  assertEquals(cutAtSentence(pad(1_000) + ". Weight 72.5 " + pad(900)), pad(1_000) + ".");
  // A list without full stops ends at a line.
  const list = Array.from({ length: 100 }, (_, i) => `- item number ${100 + i} is here`).join("\n");
  const cut = cutAtSentence(list);
  assertEquals(cut.length <= m && list.startsWith(cut + "\n"), true);
  // Hindi's full stop.
  assertEquals(cutAtSentence(pad(1_200, "क") + "। " + "ख ".repeat(450)), pad(1_200, "क") + "।");
  // The only end stands early: a cut there would throw most of the text away.
  assertEquals(cutAtSentence(pad(500) + ". " + "word ".repeat(400)).length, 1_596);
  // No end in the second half: the last word.
  assertEquals(cutAtSentence("Knee. " + pad(1_500) + " " + pad(300)), "Knee. " + pad(1_500));
});

Deno.test("the cut never leaves half a character", () => {
  const cut = cutAtSentence(pad(STORED_MAX_CHARS - 1) + "💪".repeat(20));
  assertEquals(cut, pad(STORED_MAX_CHARS - 1));
});
