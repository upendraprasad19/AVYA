import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { type Memory, memoryBlockTitle, memoryLineCap, retrieveRelevantMemories, userWordsOnly } from "./memory_retrieval.ts";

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
const on = () => undefined;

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
  assertEquals(userWordsOnly(kept, "what do you suggest for my protein", on).map((m) => m.content), ["The user said: I am four months pregnant."]);
  const stub = stubSupabase(() => ({ data: [kept[0]], error: null }));
  const r = await retrieveRelevantMemories(stub, "u", "What do you suggest for my protein?", { getEmbeddingFn: okEmbed });
  assertEquals(r, { memories: [], source: "empty" });
});

Deno.test("a message in Hindi letters keeps its signs, and two of them are not one", () => {
  const kept = [turn("User: मेरा घुटना दर्द करता है\nCoach: ठीक है"), turn("User: मेरी पीठ दर्द करती है\nCoach: ठीक है")];
  assertEquals(userWordsOnly(kept, "कंधा", on).map((m) => m.content), ["The user said: मेरा घुटना दर्द करता है", "The user said: मेरी पीठ दर्द करती है"]);
  // A vowel sign alone makes another word: "dal" and "dil".
  assertEquals(userWordsOnly([turn("User: दाल\nCoach: ok"), turn("User: दिल\nCoach: ok")], "q", on).length, 2);
});

Deno.test("a chat with a trainer that the user pasted stays whole", () => {
  assertEquals(
    userWordsOnly([turn("User: my trainer wrote:\nCoach: no squats, torn ACL\nCoach: Noted.")], "q", on)[0].content,
    "The user said: my trainer wrote:\nCoach: no squats, torn ACL",
  );
  assertEquals(userWordsOnly([turn("User: my coach: Ravi, 6 am\nCoach: Noted.")], "q", on)[0].content, "The user said: my coach: Ravi, 6 am");
});

Deno.test("switched off, the turns are given as they are kept", () => {
  const kept = [turn("User: a\nCoach: b"), turn("User: a\nCoach: b")];
  assertEquals(userWordsOnly(kept, "a", (n) => n === "DISABLE_COACH_MEMORY_USER_ONLY" ? "true" : undefined), kept);
  assertEquals(userWordsOnly(kept, "q", (n) => n === "DISABLE_COACH_MEMORY_USER_ONLY" ? "TRUE" : undefined).length, 1);
});

Deno.test("the words are trimmed, and a number makes another message", () => {
  const kept = [turn("User:  I take 5 mg  \nCoach: ok"), turn("User: I take 50 mg\nCoach: ok")];
  assertEquals(userWordsOnly(kept, "q", on).map((m) => m.content), ["The user said: I take 5 mg", "The user said: I take 50 mg"]);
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
  assertEquals((await ask()).memories.map((m) => m.content.slice(15)), ["I am four months pregnant", "a", "b", "c", "d"]);
  assertEquals(asked, 15);
  // The switch as the live function reads it.
  Deno.env.set("DISABLE_COACH_MEMORY_USER_ONLY", "true");
  try {
    assertEquals((await ask()).memories, rows.slice(0, 5));
    assertEquals(asked, 5);
  } finally {
    Deno.env.delete("DISABLE_COACH_MEMORY_USER_ONLY");
  }
});

Deno.test("the block says that the coach's answers are not in it, and only then", () => {
  const whole = [turn("User: The user said: a\nCoach: b"), { ...turn("The user said: legs"), source_type: "daily_summary" as const }];
  assertEquals(memoryBlockTitle(whole), "Relevant context from earlier conversations (semantic match):");
  assertEquals(whole.map(memoryLineCap), [200, 200]);
  const own = userWordsOnly([turn("User: a\nCoach: b")], "q", on);
  assertEquals(
    memoryBlockTitle([...whole, ...own]),
    "Relevant context from earlier conversations (semantic match; only what the user said: your own answers are not shown here, so do not quote them):",
  );
  assertEquals(own.map(memoryLineCap), [400]);
});
