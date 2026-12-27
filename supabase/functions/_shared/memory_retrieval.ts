// _shared/memory_retrieval.ts
//
// Phase B of the semantic-memory system: retrieves the top-N most
// semantically similar past memories for a user, given a query string.
//
// Phase A (accumulation) has been running since migration
// 20260331000001_add_pgvector_memory.sql — every chat turn and nightly
// summary embeds its content and inserts into memory_embeddings.
// This module reads from that table via the pgvector `match_memories`
// RPC and hands ranked matches back to the caller.
//
// Design spec: docs/superpowers/specs/2026-04-24-semantic-retrieval-design.md

import { getEmbedding } from "./embeddings.ts";

export type MemorySourceType =
  | "conversation"
  | "daily_summary"
  | "coaching_note"
  | "pattern_insight";

export type Memory = {
  id: string;
  content: string;
  source_type: MemorySourceType;
  metadata: Record<string, unknown>;
  created_at: string;
  similarity: number;
};

export type RetrievalSource =
  | "retrieval"      // success with >= 1 match
  | "empty"          // RPC returned [] (no user embeddings OR nothing above threshold)
  | "no_embedding"   // getEmbedding returned null (Gemini error)
  | "rpc_error";     // pgvector / network error

export type RetrievalResult = {
  memories: Memory[];
  source: RetrievalSource;
};

export type GetEmbeddingFn = (
  text: string,
  taskType: string,
) => Promise<number[] | null>;

export type RetrievalOptions = {
  matchCount?: number;
  threshold?: number;
  /** Hard cap on the embedding network call (ms). Defaults to 3000.
   * On expiry, the function returns `{ memories: [], source: 'no_embedding' }`
   * — the never-throw contract holds. Prevents a Gemini embedding-service
   * degradation from hanging chat responses indefinitely. */
  embeddingTimeoutMs?: number;
  /** Test seam — defaults to the real `getEmbedding` from `./embeddings.ts`.
   * Unit tests inject a stub that returns a fake 768-length vector so the
   * RPC branch can be exercised without a live Gemini API call. */
  getEmbeddingFn?: GetEmbeddingFn;
};

/**
 * OI-775: of a kept turn ("User: ...\nCoach: ...", written by ai-proxy and rolling-context) only what the USER said. Shown
 * its own older answer, the model gave it again: a suggestion card to a user who had just said that she is pregnant, and
 * "Queued. Tap APPLY" with no tool called. The first "\nCoach: " ends the user's part, so a line a user writes that way
 * only makes their own part shorter. A turn that asks [query] again says nothing new and goes, and so does a second equal
 * one. Every other kind of memory stays as it is.
 * Kill switch DISABLE_COACH_MEMORY_USER_ONLY (exactly "true" gives the turns as they are kept).
 */
export function userWordsOnly(
  memories: Memory[],
  query: string,
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
): Memory[] {
  if (get("DISABLE_COACH_MEMORY_USER_ONLY") === "true") return memories;
  const same = (t: string) => t.toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, " ").trim();
  const seen = new Set([same(query)]);
  const out: Memory[] = [];
  for (const m of memories) {
    if (m.source_type !== "conversation") {
      out.push(m);
      continue;
    }
    const said = m.content.split("\nCoach: ", 1)[0].replace(/^User: /, "").trim();
    if (same(said) === "" || seen.has(same(said))) continue;
    seen.add(same(said));
    out.push({ ...m, content: `The user said: ${said}` });
  }
  return out;
}

/** Hard-cap the embedding call. Resolves `null` on timeout so the never-throw
 * contract of [retrieveRelevantMemories] holds. */
async function withTimeout<T>(
  promise: Promise<T>,
  ms: number,
): Promise<T | null> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race<T | null>([
      promise,
      new Promise<null>((resolve) => {
        timer = setTimeout(() => resolve(null), ms);
      }),
    ]);
  } finally {
    if (timer) clearTimeout(timer);
  }
}

/**
 * Retrieve the most semantically relevant past memories for this user.
 *
 * Never throws. All failure modes return `{ memories: [], source: <code> }`
 * so the caller can unconditionally proceed to fallback behavior.
 */
export async function retrieveRelevantMemories(
  // deno-lint-ignore no-explicit-any
  supabaseClient: any,
  userId: string,
  query: string,
  options: RetrievalOptions = {},
): Promise<RetrievalResult> {
  const matchCount = options.matchCount ?? 5;
  const threshold = options.threshold ?? 0.65;
  const timeoutMs = options.embeddingTimeoutMs ?? 3000;
  const embed = options.getEmbeddingFn ?? getEmbedding;

  // 1. Embed the query — RETRIEVAL_QUERY task type is critical for Gemini's
  //    asymmetric embedding model. Phase A writes use RETRIEVAL_DOCUMENT;
  //    mixing them degrades recall significantly.
  //
  //    Timeout wraps the network call so an upstream Gemini degradation
  //    can't hang the chat response.
  const queryEmbedding = await withTimeout(
    embed(query, "RETRIEVAL_QUERY"),
    timeoutMs,
  );
  if (!queryEmbedding) {
    return { memories: [], source: "no_embedding" };
  }

  // 2. Call the existing RPC — match_memories filters by user_id then uses
  //    the IVFFlat index on embedding column. Fast even on large corpora.
  // oi79-ok: bounded by its own `p_match_count` argument (a top-K vector
  // search, callers pass single digits). The RPC cannot return more than
  // matchCount rows, so PostgREST's 1000-row cap is unreachable here.
  const { data, error } = await supabaseClient.rpc("match_memories", {
    p_user_id: userId,
    p_query_embedding: queryEmbedding,
    p_match_count: matchCount,
    p_similarity_threshold: threshold,
  });

  if (error) {
    console.warn(
      "[memory_retrieval] rpc_error",
      JSON.stringify({ user_id: userId, error: error.message ?? error }),
    );
    return { memories: [], source: "rpc_error" };
  }

  const memories = userWordsOnly((data ?? []) as Memory[], query);
  return {
    memories,
    source: memories.length > 0 ? "retrieval" : "empty",
  };
}
