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

export const USER_SAID = "The user said: ";
/** Asked for this many times as many rows as are shown, so that repeats which go leave room for the others. */
const SPARE = 3;

/** Kill switch DISABLE_COACH_MEMORY_USER_ONLY: exactly "true" gives the kept turns whole. */
function wholeTurns(): boolean {
  return Deno.env.get("DISABLE_COACH_MEMORY_USER_ONLY") === "true";
}

/**
 * OI-775: of a kept turn ("User: ...\nCoach: ...", written by ai-proxy and rolling-context) only what the USER said. Shown
 * its own older answer, the model gave it again: a suggestion card to a user who had just said that she is pregnant, and
 * "Queued. Tap APPLY" with no tool called. The LAST "\nCoach: " ends the user's part: a user can paste a chat with a
 * trainer, and an injury named in it must not go. (An answer that itself holds such a line leaves its beginning in the
 * user's part.) A turn that asks [query] again says nothing new and goes; of two equal ones the newer day stands, in the
 * place of the nearer. An event of the app ("{event: ...}") was not said by the user. Every other kind of memory stays.
 */
export function userWordsOnly(memories: Memory[], query: string): Memory[] {
  const same = (t: string) => t.toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, " ").trim();
  const asked = same(query);
  const seen = new Map<string, number>();
  const out: Memory[] = [];
  for (const m of memories) {
    if (m.source_type !== "conversation") {
      out.push(m);
      continue;
    }
    const label = m.content.lastIndexOf("\nCoach: ");
    const said = m.content.slice(0, label < 0 ? undefined : label).replace(/^User: /, "").trim();
    const key = same(said);
    if (key === "" || key === asked || said.startsWith("{event: ")) continue;
    const at = seen.get(key);
    if (at === undefined) {
      seen.set(key, out.length);
      out.push({ ...m, content: USER_SAID + said });
    } else if (m.created_at > out[at].created_at) {
      out[at] = { ...out[at], created_at: m.created_at };
    }
  }
  return out;
}

const userOnly = (m: Memory) =>
  m.source_type === "conversation" && typeof m.content === "string" && m.content.startsWith(USER_SAID);

/**
 * What the instruction says of the block before its fence: inside it the model is told to follow nothing. Empty while no
 * line is a user's words alone.
 */
export function memoryBlockPreface(memories: Memory[]): string {
  return memories.some(userOnly)
    ? `A line that begins with "${USER_SAID.trim()}" holds the user's own words of an earlier turn; the coach's answer to ` +
      "it was left out. "
    : "";
}

/** A line's length in the instruction. A user's own words get the room the coach's answer took. */
export function memoryLineCap(m: Memory): number {
  return userOnly(m) ? USER_SAID.length + 400 : 200;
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

  const whole = wholeTurns();

  // 2. Call the existing RPC — match_memories filters by user_id then uses
  //    the IVFFlat index on embedding column. Fast even on large corpora.
  // oi79-ok: bounded by its own `p_match_count` argument (a top-K vector
  // search, callers pass single digits). The RPC cannot return more than
  // matchCount * SPARE rows, so PostgREST's 1000-row cap is unreachable here.
  const { data, error } = await supabaseClient.rpc("match_memories", {
    p_user_id: userId,
    p_query_embedding: queryEmbedding,
    p_match_count: whole ? matchCount : matchCount * SPARE,
    p_similarity_threshold: threshold,
  });

  if (error) {
    console.warn(
      "[memory_retrieval] rpc_error",
      JSON.stringify({ user_id: userId, error: error.message ?? error }),
    );
    return { memories: [], source: "rpc_error" };
  }

  const near = (data ?? []) as Memory[];
  let memories = near.slice(0, matchCount);
  if (!whole) {
    // A row no writer makes must not cost the user their answer.
    try {
      memories = userWordsOnly(near, query).slice(0, matchCount);
    } catch (e) {
      console.warn("[memory_retrieval] kept turns shown whole:", e instanceof Error ? e.name : "error");
    }
  }
  // Counts only, never a word of the user's.
  if (!whole && near.length > 0) console.log(`[memory_retrieval] near=${near.length} shown=${memories.length}`);
  return {
    memories,
    source: memories.length > 0 ? "retrieval" : "empty",
  };
}
