// supabase/functions/rolling-context/summary_carry_test.ts
// AS6b-2b (plan docs/plans/athlete-state-as6b2b-summary-carries-on.md): the
// switch and the cut. The night itself: archive_user_test.ts.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  CUMULATIVE_SUMMARY_ON, cutAtSentence, isCumulativeSummaryOn, STORED_MAX_CHARS
} from "./summary_carry.ts";

const env = (v?: string) => (n: string) => n === "DISABLE_CUMULATIVE_CHAT_SUMMARY" ? v : undefined;

Deno.test("dark: the constant is false; on, only exactly \"true\" switches it off", () => {
  assertEquals(CUMULATIVE_SUMMARY_ON, false);
  assertEquals(isCumulativeSummaryOn(env()), false);
  assertEquals(isCumulativeSummaryOn(env(), true), true);
  assertEquals(isCumulativeSummaryOn(env("true"), true), false);
  for (const v of ["", "TRUE", "1", "false"]) assertEquals(isCumulativeSummaryOn(env(v), true), true, v);
});

Deno.test("rolling-context asks the switch once, where archiveUser takes its defaults (source)", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(src.split("carry: isCumulativeSummaryOn(),").length - 1, 1);
  assertEquals(src.split("isCumulativeSummaryOn(").length - 1, 1);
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
  // No end in the second half: the last word.
  assertEquals(cutAtSentence("Knee. " + pad(1_500) + " " + pad(300)), "Knee. " + pad(1_500));
});

Deno.test("the cut never leaves half a character", () => {
  const cut = cutAtSentence(pad(STORED_MAX_CHARS - 1) + "💪".repeat(20));
  assertEquals(cut, pad(STORED_MAX_CHARS - 1));
});
