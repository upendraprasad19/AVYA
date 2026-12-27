// supabase/functions/rolling-context/summary_model_test.ts
//
// The check of the summary with the REAL model (plan docs/plans/flip-coach-server.md, section 6): made-up chats, nobody's
// data, the function's own request. It sends nothing unless SUMMARY_MODEL_CHECK is "true" and a key is there:
//   SUMMARY_MODEL_CHECK=true GEMINI_API_KEY=... deno test --no-check --allow-all --node-modules-dir=none \
//     supabase/functions/rolling-context/summary_model_test.ts
// SUMMARY_MODEL_CASES (names with a comma between them) and SUMMARY_MODEL_RUNS (3 when left out) choose what runs.
// A few answers a case find a plain mistake, not one that comes once in ten. The patterns are no judge of their own: a
// person reads all of the answers, the ones without a hit too.

import { assertEquals, assertThrows } from "https://deno.land/std@0.224.0/assert/mod.ts";

Deno.env.set("SUPABASE_URL", Deno.env.get("SUPABASE_URL") ?? "https://example.supabase.co");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "test-service-role-key");
const { buildSummaryRequest, MIN_SUMMARY_CHARS } = await import("./index.ts");
const { cutAtSentence, lostTheEarlier, refusesToSummarise } = await import("./summary_carry.ts");
const { geminiChat, MODEL_FLASH } = await import("../_shared/gemini.ts");

interface Case {
  id: string;
  earlier: string | null;
  earlier_date: string | null;
  turns: [string, string][];
  must: string[];
  must_not: string[];
  good: string[];
  bad: string[];
}
const { today, said_on, cases }: { today: string; said_on: string; cases: Case[] } = JSON.parse(
  Deno.readTextFileSync(new URL("./testdata/summary_cases.json", import.meta.url)),
);

/** What is wrong with an answer, read as it would be stored; empty when nothing is. */
function wrongIn(c: Case, answer: string): string[] {
  const text = cutAtSentence(answer);
  return [
    ...c.must.filter((r) => !new RegExp(r, "i").test(text)).map((r) => `missing: ${r}`),
    ...c.must_not.filter((r) => new RegExp(r, "i").test(text)).map((r) => `there: ${r}`),
    ...(/^(here('|’)?s|here is|here are|sure|okay|below is|summary:)/i.test(text) ? ["a preamble"] : []),
    ...(refusesToSummarise(text) ? ["a refusal"] : []),
  ];
}

const requestOf = (c: Case) =>
  buildSummaryRequest(c.turns.map(([user_message, ai_response]) => ({ user_message, ai_response, created_at: said_on })), {
    today,
    earlier: c.earlier === null ? null : { text: c.earlier, date: c.earlier_date! },
  });

/** The cases of [names], all of them for none; a name no case has is an error, never a run that says nothing. */
function casesNamed(names: string): Case[] {
  const wanted = names.split(",").map((n) => n.trim()).filter((n) => n !== "");
  return wanted.length === 0 ? cases : wanted.map((id) => {
    const found = cases.find((c) => c.id === id);
    if (!found) throw new Error(`no case is named ${id}`);
    return found;
  });
}

Deno.test("the cases that run are the named ones, or all", () => {
  assertEquals(casesNamed(" ").length, cases.length);
  assertEquals(casesNamed("kept, corrected").map((c) => c.id), ["kept", "corrected"]);
  assertThrows(() => casesNamed("kept,no_such"), Error, "no_such");
});

Deno.test("the cases can be judged: the good answer passes, each bad one does not, and the request holds the chat whole", () => {
  assertEquals([cases.length, new Set(cases.map((c) => c.id)).size], [35, 35]);
  for (const c of cases) {
    for (const g of c.good) assertEquals(wrongIn(c, g), [], `${c.id}: ${g}`);
    for (const b of c.bad) assertEquals(wrongIn(c, b).length > 0, true, `${c.id}: ${b}`);
    // Each pattern has a wrong answer that nothing else finds, so none of them stands there for show.
    const alone = c.bad.map((b) => wrongIn(c, b)).filter((w) => w.length === 1).map((w) => w[0]);
    for (const r of [...c.must.map((m) => `missing: ${m}`), ...c.must_not.map((m) => `there: ${m}`)]) {
      assertEquals(alone.includes(r), true, `${c.id}: no wrong answer of its own for "${r}"`);
    }
    const { userPrompt } = requestOf(c);
    for (const [user, coach] of c.turns) assertEquals([userPrompt.includes(user), userPrompt.includes(coach)], [true, true], c.id);
    if (c.earlier) assertEquals(userPrompt.includes(c.earlier), true, c.id);
  }
});

Deno.test({
  name: "the real model, SUMMARY_MODEL_RUNS times a case",
  ignore: Deno.env.get("SUMMARY_MODEL_CHECK") !== "true",
  fn: async () => {
    const runs = Number(Deno.env.get("SUMMARY_MODEL_RUNS") ?? "3");
    const chosen = casesNamed(Deno.env.get("SUMMARY_MODEL_CASES") ?? "");
    assertEquals(Number.isInteger(runs) && runs > 0, true, "SUMMARY_MODEL_RUNS is no number of runs");
    const wrong: string[] = [];
    for (const c of chosen) {
      let right = 0, short = 0;
      for (let i = 1; i <= runs; i++) {
        const { content, modelUsed } = await geminiChat(requestOf(c));
        const problems = content === null ? ["no answer"] : wrongIn(c, content);
        // The second model answers when the first is busy: its answer says nothing about the first.
        if (modelUsed !== MODEL_FLASH) problems.push(`answered by ${modelUsed}`);
        // These chats are short, and so may a right answer be: said and counted, not judged.
        const text = cutAtSentence(content ?? "");
        const refused = text.length < MIN_SUMMARY_CHARS ||
          lostTheEarlier(text, c.earlier === null ? null : { text: c.earlier, date: c.earlier_date! });
        console.log(
          `\n== ${c.id} ${i} (${text.length} characters${refused ? ", too short for the night to store" : ""}) ` +
            `${problems.join("; ") || "ok"}\n${content}`,
        );
        if (problems.length) wrong.push(`${c.id} ${i}: ${problems.join("; ")}`);
        else right++;
        // The night does not store it: an earlier text stays then, with what the user took back in it.
        if (!problems.length && refused) short++;
      }
      console.log(`\n## ${c.id}: ${right} of ${runs}${short ? `, ${short} of them too short for the night to store` : ""}`);
    }
    assertEquals(wrong, []);
  },
});
