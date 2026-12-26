// supabase/functions/rolling-context/summary_model_test.ts
//
// The check of the summary with the REAL model (plan docs/plans/flip-coach-server.md, section 6): made-up chats, nobody's
// data, the function's own request. It sends nothing unless SUMMARY_MODEL_CHECK is "true" and a key is there:
//   SUMMARY_MODEL_CHECK=true GEMINI_API_KEY=... deno test --no-check --allow-all --node-modules-dir=none \
//     supabase/functions/rolling-context/summary_model_test.ts
// Three answers a case find a plain mistake, not one that comes once in ten. The patterns are no judge of their own: a
// person reads all of the answers, the ones without a hit too.

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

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

Deno.test("the cases can be judged: the good answer passes, each bad one does not, and the request holds the chat whole", () => {
  assertEquals([cases.length, new Set(cases.map((c) => c.id)).size], [16, 16]);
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
  name: "the real model, three times a case",
  ignore: Deno.env.get("SUMMARY_MODEL_CHECK") !== "true",
  fn: async () => {
    const wrong: string[] = [];
    for (const c of cases) {
      for (let i = 1; i <= 3; i++) {
        const { content, modelUsed } = await geminiChat(requestOf(c));
        const problems = content === null ? ["no answer"] : wrongIn(c, content);
        // The second model answers when the first is busy: its answer says nothing about the first.
        if (modelUsed !== MODEL_FLASH) problems.push(`answered by ${modelUsed}`);
        // These chats are short, and so may a right answer be: said, not judged.
        const text = cutAtSentence(content ?? "");
        const refused = text.length < MIN_SUMMARY_CHARS ||
          lostTheEarlier(text, c.earlier === null ? null : { text: c.earlier, date: c.earlier_date! });
        console.log(
          `\n== ${c.id} ${i} (${text.length} characters${refused ? ", too short for the night to store" : ""}) ` +
            `${problems.join("; ") || "ok"}\n${content}`,
        );
        if (problems.length) wrong.push(`${c.id} ${i}: ${problems.join("; ")}`);
      }
    }
    assertEquals(wrong, []);
  },
});
