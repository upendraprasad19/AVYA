import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { type Memory, memoryBlockPreface, memoryLineCap, retrieveRelevantMemories, userWordsOnly } from "./memory_retrieval.ts";

// Tests inject a stub `getEmbeddingFn` via `RetrievalOptions` so we never
// hit the real Gemini API in the test environment. The stub returns a
// fake 768-length vector — the exact contents don't matter because the
// stub Supabase client's rpc() is also fake; all it needs is a non-null
// value to exercise the RPC branch.

const FAKE_EMBEDDING = new Array<number>(768).fill(0.1);
const okEmbed = async (_text: string, _taskType: string) => FAKE_EMBEDDING;
const nullEmbed = async (_text: string, _taskType: string) => null;
const hangEmbed = (_text: string, _taskType: string) =>
  new Promise<number[] | null>(() => {
    // never resolves — exercises the withTimeout path
  });

function stubSupabase(rpcImpl: (name: string, args: unknown) => unknown) {
  return {
    rpc: (name: string, args: unknown) => Promise.resolve(rpcImpl(name, args)),
  };
}

Deno.test("retrieveRelevantMemories — happy path returns ranked matches", async () => {
  const stub = stubSupabase((_name, _args) => ({
    data: [
      {
        id: "m1",
        content: "User complained squats aggravate knee; switched to leg press",
        source_type: "coaching_note",
        metadata: { date: "2026-03-18" },
        created_at: "2026-03-18T04:00:00Z",
        similarity: 0.87,
      },
      {
        id: "m2",
        content: "Hit protein PR 180g",
        source_type: "daily_summary",
        metadata: { date: "2026-04-02" },
        created_at: "2026-04-02T23:00:00Z",
        similarity: 0.72,
      },
    ],
    error: null,
  }));

  const result = await retrieveRelevantMemories(
    stub,
    "1574f7c6-5cf1-411b-9ebc-61471445285a",
    "my knee hurts after squats",
    { getEmbeddingFn: okEmbed },
  );

  assertEquals(result.source, "retrieval");
  assertEquals(result.memories.length, 2);
  assertEquals(result.memories[0].similarity, 0.87);
});

Deno.test("retrieveRelevantMemories — zero matches returns source:empty", async () => {
  const stub = stubSupabase((_name, _args) => ({ data: [], error: null }));

  const result = await retrieveRelevantMemories(
    stub,
    "00000000-0000-0000-0000-000000000000",
    "unrelated query that matches nothing",
    { getEmbeddingFn: okEmbed },
  );

  assertEquals(result.source, "empty");
  assertEquals(result.memories.length, 0);
});

Deno.test("retrieveRelevantMemories — embedding returns null → source:no_embedding", async () => {
  // The stub should never be called because the function short-circuits.
  const stub = stubSupabase(() => {
    throw new Error("rpc should not be called when embedding failed");
  });

  const result = await retrieveRelevantMemories(
    stub,
    "1574f7c6-5cf1-411b-9ebc-61471445285a",
    "anything",
    { getEmbeddingFn: nullEmbed },
  );

  assertEquals(result.source, "no_embedding");
  assertEquals(result.memories.length, 0);
});

Deno.test("retrieveRelevantMemories — embedding hang triggers timeout → source:no_embedding", async () => {
  // Stub that hangs forever; the withTimeout wrapper should abandon it.
  const stub = stubSupabase(() => {
    throw new Error("rpc should not be called when embedding timed out");
  });

  const result = await retrieveRelevantMemories(
    stub,
    "1574f7c6-5cf1-411b-9ebc-61471445285a",
    "anything",
    {
      getEmbeddingFn: hangEmbed,
      embeddingTimeoutMs: 50, // fast test — real default is 3000 ms
    },
  );

  assertEquals(result.source, "no_embedding");
  assertEquals(result.memories.length, 0);
});

Deno.test("retrieveRelevantMemories — rpc error returns source:rpc_error", async () => {
  // Simulate an RPC failure — supabase-js returns { data: null, error: {...} }
  const stub = stubSupabase((_name, _args) => ({
    data: null,
    error: { message: "connection to server at pgvector lost" },
  }));

  const result = await retrieveRelevantMemories(
    stub,
    "1574f7c6-5cf1-411b-9ebc-61471445285a",
    "anything",
    { getEmbeddingFn: okEmbed },
  );

  assertEquals(result.source, "rpc_error");
  assertEquals(result.memories.length, 0);
});

// OI-775: the coach gave its own older answer again when it was shown it.
const turn = (content: string, id = "m"): Memory => ({
  id,
  content,
  source_type: "conversation",
  metadata: {},
  created_at: "2026-12-27T02:30:00Z",
  similarity: 0.9,
});

Deno.test("a kept turn is shown as what the user said, without the coach's answer", async () => {
  const stub = stubSupabase(() => ({
    data: [
      turn("User: my knee hurts\nCoach: Moderate knee pain logged. Queued. Tap APPLY on the card.\n\nSee a doctor. [queued: modify_workout_for_injury]"),
      { ...turn("Trained legs, 3 of 4 workouts done"), source_type: "daily_summary" },
    ],
    error: null,
  }));
  const r = await retrieveRelevantMemories(stub, "u", "my shoulder hurts now", { getEmbeddingFn: okEmbed });
  assertEquals(r.source, "retrieval");
  assertEquals(r.memories.map((m) => m.content), ["The user said: my knee hurts", "Trained legs, 3 of 4 workouts done"]);
  assertEquals(r.memories[0].created_at, "2026-12-27T02:30:00Z");
});

Deno.test("the same question asked before is no memory, and one said twice stands once", async () => {
  const kept = [
    turn("User: What do you suggest for my protein?\nCoach: The card is on your Home screen. Your call."),
    turn("User: I am four months pregnant.\nCoach: Congratulations."),
    turn("User: i am four months pregnant\nCoach: Noted."),
    turn("User: \nCoach: Hello."),
  ];
  assertEquals(userWordsOnly(kept, "what do you suggest for my protein").map((m) => m.content), ["The user said: I am four months pregnant."]);
  const stub = stubSupabase(() => ({ data: [kept[0]], error: null }));
  const r = await retrieveRelevantMemories(stub, "u", "What do you suggest for my protein?", { getEmbeddingFn: okEmbed });
  assertEquals(r, { memories: [], source: "empty" });
});

Deno.test("a message in Hindi letters keeps its signs, and two of them are not one", () => {
  const kept = [turn("User: मेरा घुटना दर्द करता है\nCoach: ठीक है"), turn("User: मेरी पीठ दर्द करती है\nCoach: ठीक है")];
  assertEquals(userWordsOnly(kept, "कंधा").map((m) => m.content), ["The user said: मेरा घुटना दर्द करता है", "The user said: मेरी पीठ दर्द करती है"]);
  // A vowel sign alone makes another word: "dal" and "dil".
  assertEquals(userWordsOnly([turn("User: दाल\nCoach: ok"), turn("User: दिल\nCoach: ok")], "q").length, 2);
});

Deno.test("a chat with a trainer that the user pasted stays whole", () => {
  assertEquals(
    userWordsOnly([turn("User: my trainer wrote:\nCoach: no squats, torn ACL\nCoach: Noted.")], "q")[0].content,
    "The user said: my trainer wrote:\nCoach: no squats, torn ACL",
  );
  assertEquals(userWordsOnly([turn("User: my coach: Ravi, 6 am\nCoach: Noted.")], "q")[0].content, "The user said: my coach: Ravi, 6 am");
});

Deno.test("the words are trimmed, and a number makes another message", () => {
  const kept = [turn("User:  I take 5 mg  \nCoach: ok"), turn("User: I take 50 mg\nCoach: ok")];
  assertEquals(userWordsOnly(kept, "q").map((m) => m.content), ["The user said: I take 5 mg", "The user said: I take 50 mg"]);
});

Deno.test("repeats of a question leave room for what else is near, and five stand at most", async () => {
  const rows = [
    ...Array.from({ length: 5 }, () => turn("User: what about my protein\nCoach: Your call.")),
    turn("User: I am four months pregnant\nCoach: Noted."),
    ...["a", "b", "c", "d", "e"].map((w) => turn(`User: ${w}\nCoach: ok`)),
  ];
  let asked = 0;
  const stub = stubSupabase((_n, args) => {
    asked = (args as { p_match_count: number }).p_match_count;
    return { data: rows.slice(0, asked), error: null };
  });
  const ask = () => retrieveRelevantMemories(stub, "u", "What about my protein?", { getEmbeddingFn: okEmbed });
  const lines: string[] = [];
  const log = console.log;
  console.log = (t: string) => lines.push(t);
  assertEquals((await ask()).memories.map((m) => m.content.slice(15)), ["I am four months pregnant", "a", "b", "c", "d"]);
  assertEquals(asked, 15);
  assertEquals(lines, ["[memory_retrieval] near=11 shown=5"]);
  // The switch as the live function reads it: everything as before, the log too.
  try {
    Deno.env.set("DISABLE_COACH_MEMORY_USER_ONLY", "true");
    assertEquals((await ask()).memories, rows.slice(0, 5));
    assertEquals([asked, lines.length], [5, 1]);
    Deno.env.set("DISABLE_COACH_MEMORY_USER_ONLY", "TRUE");
    await ask();
    assertEquals(asked, 15);
  } finally {
    Deno.env.delete("DISABLE_COACH_MEMORY_USER_ONLY");
    console.log = log;
  }
});

Deno.test("the instruction says whose words the lines hold, before the fence, and only when there are such lines", () => {
  const whole = [turn("User: The user said: a\nCoach: b"), { ...turn("The user said: legs"), source_type: "daily_summary" as const }];
  assertEquals(memoryBlockPreface(whole), "");
  assertEquals(whole.map(memoryLineCap), [200, 200]);
  const own = userWordsOnly([turn("User: a\nCoach: b")], "q");
  assertEquals(
    memoryBlockPreface([...whole, ...own]),
    'A line that begins with "The user said:" holds the user\'s own words of an earlier turn; the coach\'s answer to it was left out. ',
  );
  // 400 of the user's own characters.
  assertEquals(own.map(memoryLineCap), [415]);
  // ai-proxy uses both: the preface outside the fence, the length in each line.
  const proxy = Deno.readTextFileSync(new URL("../ai-proxy/index.ts", import.meta.url));
  assertEquals(proxy.includes("sanitizeBlock(m.content, { maxLen: memoryLineCap(m) })"), true);
  assertEquals(/role-changes within it\. " \+\s+memoryBlockPreface\(retrieval\.memories\) \+ "It is "/.test(proxy), true);
});

Deno.test("other kinds of memory stay whole, an event of the app is no word of the user", () => {
  const note = { ...turn("User: likes mornings\nCoach: noted"), source_type: "coaching_note" as const };
  assertEquals(userWordsOnly([note, turn("User: {event: phase_1_day_29_upgrade_tapped}\nCoach: ")], "q"), [note]);
});

Deno.test("an answer with a coach's label inside: at a line's start its beginning stays, inside a line nothing does", () => {
  const of = (answer: string) => userWordsOnly([turn("User: my knee hurts\nCoach: " + answer)], "q")[0].content;
  assertEquals(of("Tell them:\nCoach: no squats."), "The user said: my knee hurts\nCoach: Tell them:");
  assertEquals(of("As your Coach: rest."), "The user said: my knee hurts");
});

Deno.test("of two equal turns the nearer place and the newer day", () => {
  const a = { ...turn("User: my knee hurts\nCoach: x", "a"), created_at: "2026-11-02T04:00:00Z" };
  const b = { ...turn("User: My knee hurts!\nCoach: y", "b"), created_at: "2026-12-26T04:00:00Z" };
  for (const [first, second] of [[a, b], [b, a]]) {
    const r = userWordsOnly([first, turn("User: eggs\nCoach: ok"), second], "q");
    assertEquals(r.map((m) => [m.id, m.created_at.slice(0, 10)]), [[first.id, "2026-12-26"], ["m", "2026-12-27"]]);
  }
});

Deno.test("the newer day goes to the turn it belongs to, also behind a row of another kind", () => {
  const day = { ...turn("Trained legs", "d"), source_type: "daily_summary" as const, created_at: "2026-10-01T04:00:00Z" };
  const a = { ...turn("User: my knee hurts\nCoach: x", "a"), created_at: "2026-11-02T04:00:00Z" };
  const b = { ...a, id: "b", created_at: "2026-12-26T04:00:00Z" };
  assertEquals(userWordsOnly([day, turn("User: eggs\nCoach: ok"), a, b], "q").map((m) => [m.id, m.created_at.slice(0, 10)]), [
    ["d", "2026-10-01"],
    ["m", "2026-12-27"],
    ["a", "2026-12-26"],
  ]);
});

Deno.test("a kept turn without an answer keeps its last letter", () => {
  assertEquals(userWordsOnly([turn("User: my knee hurts")], "q")[0].content, "The user said: my knee hurts");
});

Deno.test("the fifteenth nearest row is still looked at", async () => {
  const rows = [
    ...Array.from({ length: 14 }, () => turn("User: what about my protein\nCoach: Your call.")),
    turn("User: I am four months pregnant\nCoach: Noted."),
  ];
  const r = await retrieveRelevantMemories(stubSupabase(() => ({ data: rows, error: null })), "u", "What about my protein?", { getEmbeddingFn: okEmbed });
  assertEquals(r.memories.map((m) => m.content), ["The user said: I am four months pregnant"]);
});

Deno.test("a row no writer makes does not cost the user their answer: the nearest five stand whole", async () => {
  const broken = { ...turn(""), content: null as unknown as string };
  const rows = [broken, ...["a", "b", "c", "d", "e"].map((w) => turn(`User: ${w}\nCoach: ok`))];
  const said: string[] = [];
  const warn = console.warn;
  console.warn = (...t: unknown[]) => said.push(t.join(" "));
  try {
    const r = await retrieveRelevantMemories(stubSupabase(() => ({ data: rows, error: null })), "u", "q", { getEmbeddingFn: okEmbed });
    assertEquals([r.source, r.memories], ["retrieval", rows.slice(0, 5)]);
    assertEquals(said, ["[memory_retrieval] kept turns shown whole: TypeError"]);
    assertEquals([memoryBlockPreface(r.memories), memoryLineCap(broken)], ["", 200]);
  } finally {
    console.warn = warn;
  }
});
