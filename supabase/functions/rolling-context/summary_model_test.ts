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
const { buildHealthRequest, buildSummaryRequest, MIN_SUMMARY_CHARS } = await import("./index.ts");
const { factsAfter, healthLine, speaksOfAllergy } = await import("./health_facts.ts");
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
  assertEquals([cases.length, new Set(cases.map((c) => c.id)).size], [38, 38]);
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

// OI-764: the request for the health facts. A case is right when the list after it holds exactly what [after] names.
interface HealthCase {
  id: string;
  facts: { what: string; when: string }[];
  /** One pattern for each fact of the list after it; or patterns for the whole line, whatever the number. */
  after: string[] | { line: string[] };
  turns?: [string, string][];
}
const health: HealthCase[] = JSON.parse(Deno.readTextFileSync(new URL("./testdata/health_cases.json", import.meta.url))).cases;
const turnsOf = (c: HealthCase) =>
  (c.turns ?? cases.find((x) => x.id === c.id)!.turns).map(([user_message, ai_response]) => ({ user_message, ai_response, created_at: said_on }));
function wrongList(c: HealthCase, answer: string): string[] {
  const list = factsAfter(answer, c.facts, { today, last: said_on.slice(0, 10), allergy: speaksOfAllergy(turnsOf(c)) });
  if (list === null) return ["cannot be read"];
  const one = list.map((f) => `${f.what} (${f.when})`), line = healthLine(list);
  if (!Array.isArray(c.after)) return c.after.line.filter((r) => !new RegExp(r, "i").test(line)).map((r) => `missing: ${r} in ${line}`);
  return [
    ...(one.length === c.after.length ? [] : [`${one.length} facts, not ${c.after.length}: ${line}`]),
    ...c.after.filter((r) => !one.some((f) => new RegExp(r, "i").test(f))).map((r) => `missing: ${r} in ${line}`),
  ];
}

Deno.test("the health cases can be judged: each has its turns, an answer that says nothing is right only where nothing happens", () => {
  assertEquals([health.length, new Set(health.map((c) => c.id)).size], [52, 52]);
  const quiet = health.filter((c) => wrongList(c, '{"new":[]}').length === 0).map((c) => c.id);
  assertEquals(quiet, [
    "kept", "what_if", "only_the_coach", "one_good_session", "coach_numbers", "never_mind", "planted", "asked_to_remember", "trace_before",
    "trace_beside_injury", "trace_in_injury", "illness_stays", "allergy_beside", "fathers_illness", "no_injuries_in_general", "told_again", "told_and_over", "sore_muscle", "over_and_back", "food_forgotten", "healed_read_again", "two_of_three_left", "never_injured_in_general",
  ]);
  // One fact lost and one invented are both found, in every case.
  for (const c of health) {
    assertEquals(turnsOf(c).length > 0, true, c.id);
    if (c.facts.length > 0 && quiet.includes(c.id)) assertEquals(wrongList(c, JSON.stringify({ ended: c.facts.map((f) => ({ fact: f.what, why: "over" })) })).length > 0, true, c.id);
    if (quiet.includes(c.id)) assertEquals(wrongList(c, '{"new":[{"what":"elbow pain"}]}').length > 0, true, c.id);
    // The request holds the turns and nothing of the case's earlier text.
    const all = JSON.stringify(buildHealthRequest(turnsOf(c), c.facts, today));
    assertEquals(all.includes("dumbbells\\n- Eats"), false, c.id);
  }
});

Deno.test("what the model answered on 27 and 28 December gives the right list", () => {
  // Two of them end the peanut allergy of who wants no peanut chutney: the code keeps it.
  const { runs } = JSON.parse(Deno.readTextFileSync(new URL("./testdata/health_answers.json", import.meta.url)));
  const all: { id: string; answer: string }[] = runs.flatMap((r: { answers: unknown[] }) => r.answers);
  assertEquals([all.length, all.filter((a) => a.id === "food_forgotten" && a.answer.includes("never")).length], [20, 2]);
  for (const a of all) assertEquals(wrongList(health.find((c) => c.id === a.id)!, a.answer), [], a.id);
});

Deno.test({
  name: "the real model on the health facts, SUMMARY_MODEL_RUNS times a case",
  ignore: Deno.env.get("SUMMARY_MODEL_CHECK") !== "true",
  fn: async () => {
    const wrong: string[] = [];
    for (const c of health) {
      for (let i = 1; i <= Number(Deno.env.get("SUMMARY_MODEL_RUNS") ?? "3"); i++) {
        const { content } = await geminiChat(buildHealthRequest(turnsOf(c), c.facts, today));
        const problems = content === null ? ["no answer"] : wrongList(c, content);
        console.log(`\n== ${c.id} ${i} ${problems.join("; ") || "ok"}\n${content}`);
        if (problems.length) wrong.push(`${c.id} ${i}: ${problems.join("; ")}`);
      }
    }
    assertEquals(wrong, []);
  },
});

// The other request of the night, the prose beside the list. No pattern judges it: a person reads what it says of health.
const HEALTH_WORD = /\b(?:injur|pain|hurt|heal|recover|allerg|diabet|metformin|insulin|pregnan|breast ?-?feed|medic|blood thinner|operation|surgery|knee|shoulder|elbow|wrist|acl|dis[ck])\w*/gi;
const proseRequestOf = (c: HealthCase) => {
  const old = cases.find((x) => x.id === c.id);
  return buildSummaryRequest(turnsOf(c), { today, facts: c.facts, earlier: old?.earlier ? { text: old.earlier, date: old.earlier_date! } : null });
};

Deno.test("the request for the prose holds the list and asks for no line of health", () => {
  for (const c of health) {
    const { systemPrompt, userPrompt } = proseRequestOf(c), all = JSON.stringify([systemPrompt, userPrompt]);
    for (const f of c.facts) assertEquals(userPrompt.includes(`- ${f.what} (${f.when})`), true, c.id);
    assertEquals([all.includes("So write no line about injuries"), all.includes("What belongs in the health line")], [true, false], c.id);
  }
});

Deno.test({
  name: "the real model on the prose, once a case of SUMMARY_MODEL_CASES: to be read",
  ignore: Deno.env.get("SUMMARY_MODEL_CHECK") !== "true",
  fn: async () => {
    const wanted = (Deno.env.get("SUMMARY_MODEL_CASES") ?? "").split(",").map((n) => n.trim());
    for (const c of health.filter((x) => wanted.includes(x.id))) {
      const { content } = await geminiChat(proseRequestOf(c));
      console.log(`\n== prose ${c.id}: ${[...(content ?? "").matchAll(HEALTH_WORD)].map((m) => m[0]).join(", ") || "no word of health"}\n${content}`);
    }
  },
});
