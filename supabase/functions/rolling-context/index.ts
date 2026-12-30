import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { getEmbedding } from "../_shared/embeddings.ts";
import { geminiChat, MODEL_FLASH } from "../_shared/gemini.ts";
import { reportGeminiExhaustion } from "../_shared/gemini_failure_alert.ts";
import { freeAiEnded } from "../_shared/ai_access.ts";
import { logCronStart, logCronEnd } from "../_shared/cron_telemetry.ts";
import { fetchAllPages } from "../_shared/paged_fetch.ts";
import { mergeSnapshotJson } from "../_shared/snapshot_merge.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { istDateStr } from "../_shared/ist_date.ts";
import {
  asAuthoredPrompt, fenceAsData, sanitizeBlock
} from "../_shared/sanitize_for_prompt.ts";

import {
  carryInstruction, cutAtSentence, type EarlierSummary, lostTheEarlier, type NightsBefore, proseInstruction, readSummarySoFar,
  refusesToSummarise
} from "./summary_carry.ts";
import { factsAfter, type HealthFact, healthInstruction, healthListOff, listed, speaksOfAllergy, withHealthLine } from "./health_facts.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

// Summary model = MODEL_FLASH (gemini-3.1-flash-lite since 2026-10-01); a
// summary of about 200 words (at most 1,200 tokens) sits well within Gemini quota.

/**
 * `ai_coach_interactions.model_used` of a hard-failure turn. Mirrors ai-proxy's
 * exported MODEL_USED_LOOP_THREW_SENTINEL (its module calls serve() at import, so
 * it cannot be imported here); gemini3_callsites_test.ts pins the two equal.
 */
const MODEL_USED_FAILED = "failed";

const MESSAGE_THRESHOLD = 50;
const KEEP_RECENT = 10;

// AS6b-2a (plan docs/plans/athlete-state-as6b2a-chat-archive.md, diagnose
// b2a7e4): what one night archives must fit the summary's own limit
// (sanitizeBlock's maxLen below) whole, or the newest of it is cut and deleted.
export const BATCH_MAX_CHARS = 28_000;
/** A shorter text is a fragment, not a summary: it never replaces one. */
export const MIN_SUMMARY_CHARS = 200;
/** The embedding model reads 2,048 tokens; this much fits in any script. */
const EMBED_HEAD_CHARS = 1_500;

export interface CoachRow {
  id: string;
  user_message: string;
  ai_response: string;
  created_at: string;
  model_used: string | null;
}

export type ArchiveState =
  | "archived"
  | "skipped"
  | "read_failed"
  | "earlier_read_failed"
  | "no_answer"
  | "answer_blocked"
  | "health_unread"
  | "summary_refused"
  | "store_failed"
  | "threw";

export interface ArchiveResult {
  state: ArchiveState;
  /** Rows summarised but not kept in memory_embeddings, so not deleted. */
  embedFailed: number;
  /** Delete batches the database refused; their rows are met again. */
  deleteFailed: number;
  /** No model would read the turns for health facts: the list stayed as it was. */
  healthBlocked?: true;
  /** The answer on the health facts named one in words the list does not have, twice; the rest of it counted. */
  healthGuessed?: true;
}

/** An error for the log. Never the whole object: Postgres puts the refused row,
 * a user's words, into its `details`. */
function brief(e: unknown): string {
  const { code, message } = (e ?? {}) as { code?: string; message?: string };
  return [code, message ?? String(e)].filter(Boolean).join(" ");
}

/** One turn as the summary reads it. The batch is measured in this text. */
function renderRow(m: { user_message: string; ai_response: string; created_at: string }): string {
  return `[${m.created_at}]\nUser: ${m.user_message}\nCoach: ${m.ai_response}`;
}

/** One turn as memory_embeddings holds it; ai-proxy writes the same text live. */
function memoryText(m: { user_message: string; ai_response: string }): string {
  return `User: ${m.user_message}\nCoach: ${m.ai_response}`;
}

/**
 * The longest run of [rows], oldest first, whose rendered text fits
 * [BATCH_MAX_CHARS] together; at least one rendered row. A failed reply is never
 * rendered, so it costs nothing and goes with the run it stands in.
 */
export function batchOf(rows: CoachRow[]): CoachRow[] {
  let size = 0;
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].model_used === MODEL_USED_FAILED) continue;
    const next = size + (size === 0 ? 0 : 2) + renderRow(rows[i]).length;
    if (size > 0 && next > BATCH_MAX_CHARS) return rows.slice(0, i);
    size = next;
  }
  return rows;
}

/**
 * Returns yesterday's date string in IST (UTC+5:30) as YYYY-MM-DD.
 */
function getYesterdayIST(): string {
  const now = new Date();
  const istOffset = 330 * 60 * 1000;
  const istDate = new Date(now.getTime() + istOffset);
  istDate.setDate(istDate.getDate() - 1);
  return istDate.toISOString().split("T")[0];
}

/**
 * Returns today's date string in IST (UTC+5:30) as YYYY-MM-DD.
 */
function getTodayIST(): string {
  const now = new Date();
  const istOffset = 330 * 60 * 1000;
  const istDate = new Date(now.getTime() + istOffset);
  return istDate.toISOString().split("T")[0];
}

type Turns = { user_message: string; ai_response: string; created_at: string }[];

/** The turns as every request of the night holds them: IST dates, cleaned, fenced. */
function conversationOf(messages: Turns) {
  const conversationText = messages
    .map((m) => renderRow({ ...m, created_at: istDateStr(new Date(m.created_at)) }))
    .join("\n\n");
  // OI-47 / e7b3c5. `conversationText` is raw user_message + ai_response text.
  // The summary it produces is stored and fed to later coach prompts, so an
  // injected instruction here persists past the one conversation that carried
  // it. Sanitised for the structural lever, fenced for the part sanitising
  // cannot cover.
  // maxLen from the same measurement as daily-snapshot (see its comment):
  // 47 user-days, max 5,668 chars, p95 1,801, none above 8,000. This site is
  // the LARGER of the two -- it summarises everything older than the keep
  // window rather than one day -- so [batchOf] keeps the text under it.
  // Truncating would silently shrink the history that becomes the stored
  // summary, and that summary feeds later coach prompts.
  return fenceAsData(
    sanitizeBlock(conversationText, { maxLen: 32000 }),
    "CONVERSATION",
  );
}

const listOf = (facts: HealthFact[]) => fenceAsData(sanitizeBlock(listed(facts), { maxLen: 8000 }), "HEALTH_FACTS");

/**
 * OI-764: the request for the health facts. It holds the list and the turns and nothing of an earlier summary: what an
 * old text says of a body is not what the user says. summary_model_test.ts sends the same one to the real model.
 */
export function buildHealthRequest(messages: Turns, facts: HealthFact[], today: string): Parameters<typeof geminiChat>[0] {
  const conversation = conversationOf(messages), list = listOf(facts);
  return {
    model: MODEL_FLASH,
    systemPrompt: asAuthoredPrompt(healthInstruction(today, list, conversation)),
    userPrompt: `The list:\n\n${list.text}\n\nThe conversation:\n\n${conversation.text}`,
    // A record, not a chat: 0.7 is the default.
    temperature: 0.2,
    // An answer that is cut cannot be read, tonight and every night.
    maxTokens: 4_000,
    timeoutMs: 15_000,
    jsonMode: true,
    retries: 1,
  };
}

/** The whole request for one summary. summary_model_test.ts sends the same one to the real model. */
export function buildSummaryRequest(
  messages: Turns,
  // AS6b-2b: the last summary to carry on from, and today's IST date. OI-764: with [facts] the text beside the list.
  carry: { earlier: EarlierSummary | null; today: string; facts?: HealthFact[] },
): Parameters<typeof geminiChat>[0] {
  const conversation = conversationOf(messages);
  const list = carry.facts === undefined ? null : listOf(carry.facts);
  const earlier = carry.earlier
    ? {
      fence: fenceAsData(sanitizeBlock(carry.earlier.text, { maxLen: 4000 }), "EARLIER_SUMMARY"),
      date: carry.earlier.date,
    }
    : null;

  const before = earlier
    ? `The earlier summary, written on ${earlier.date}:\n\n${earlier.fence.text}\n\n`
    : "";

  const systemPrompt = asAuthoredPrompt(
    list === null
      ? carryInstruction(carry.today, conversation, earlier)
      : proseInstruction(carry.today, conversation, list, earlier),
  );

  return {
    model: MODEL_FLASH,
    systemPrompt,
    userPrompt: `${before}${list === null ? "" : `The health facts:\n\n${list.text}\n\n`}Summarize this fitness coaching conversation:\n\n${conversation.text}`,
    ...(list === null ? {} : { temperature: 0.2 }),
    // Room for the 1,600 characters that are stored, in Hindi's own script too: it takes more tokens a character than
    // Latin letters (an estimate), and an answer the limit cuts comes back as if it were whole.
    maxTokens: 1_200,
    timeoutMs: 15_000,
    // Hermes L21 F3 (2026-09-21): this call sits inside a per-user loop with
    // no other retry on the path (f7a2c9), so its worst case multiplies by
    // every active user in one nightly run — at retries:2 that was up to
    // (2+1 passes) x 2 models = 6 Gemini calls per user, all against the
    // SAME shared quota ai-proxy's live user-facing chat depends on, and
    // heaviest exactly when Gemini is already degraded (every pass failing
    // is what triggers the next one). Halved to 1 retry (4 calls/user worst
    // case; with the health facts, OI-764, 8, and 12 when their first answer cannot be read) — still one extra pass beyond the immediate Lite fallback for a
    // genuine transient blip, without doubling this cron's contribution to
    // quota pressure during a real outage.
    retries: 1,
  };
}

/** What came back: a text; "blocked", every model refused to read it, which is the same tomorrow; or nothing. */
type Answer = { text: string } | "blocked" | "none";

/** Asks the model for one text of the night. No answer at all raises an alert; a refusal of the content is no outage. */
async function ask(
  request: Parameters<typeof geminiChat>[0],
  supabase: SupabaseClient,
  geminiChatFn: typeof geminiChat,
): Promise<Answer> {
  const reply = await geminiChatFn(request);
  const { content, lastError, attemptStatuses, refusedByAll } = reply;

  if (!content && refusedByAll) return "blocked";
  if (!content) {
    // OI-238 (sibling of A5/OI-226): DELIBERATELY a DIFFERENT dedup source
    // from ai-proxy/tool-loop.ts's "ai_proxy_gemini_exhausted" — this is the
    // one cron-dispatched call site among the 5, running nightly inside a
    // per-user loop over every user with >50 messages. A real Gemini outage
    // during one run could fail dozens of users back-to-back in minutes; if
    // it shared the live-traffic dedup source, that burst would suppress a
    // genuine same-day ai-proxy alert to "warn" for the rest of the 30-min
    // window while users are actively hitting errors. A separate source
    // keeps this nightly job's own dedup self-contained (still one alert
    // per run, not one per user) without masking live-traffic signal or
    // vice versa.
    await reportGeminiExhaustion(
      supabase,
      "rolling_context_gemini_exhausted",
      lastError ?? null,
      "rolling_context_summarize",
      undefined,
      attemptStatuses,
    );
    return "none";
  }

  return { text: content };
}

/** The conversation memories a batch may already be in: by turn id and by text. */
async function keptAlready(
  client: SupabaseClient,
  userId: string,
  since: string,
): Promise<(m: CoachRow) => boolean> {
  const rows = await fetchAllPages<{
    content: string | null;
    metadata: Record<string, unknown> | null;
  }>(
    () =>
      client
        .from("memory_embeddings")
        .select("id, content, metadata")
        .eq("user_id", userId)
        .eq("source_type", "conversation")
        .gte("created_at", since),
    { orderBy: "id", label: "rolling-context kept-memories" },
  );
  const ids = new Set(rows.map((r) => r.metadata?.original_interaction_id));
  // ai-proxy embeds each turn when it happens, with " [queued: ...]" behind the
  // reply when the coach queued something (memoryIntentSummary). Whatever follows,
  // a memory that begins with the turn's whole text holds the turn's words.
  const texts = rows.map((r) => r.content ?? "");
  const whole = new Set(texts);
  return (m) => {
    const text = memoryText(m);
    return ids.has(m.id) || whole.has(text) ||
      texts.some((t) => t.startsWith(text + " ["));
  };
}

/**
 * One user's night: keep the oldest turns in memory_embeddings, summarise them,
 * store the summary, delete them. A turn is deleted only when it is in
 * memory_embeddings (this run, an earlier one, or ai-proxy's live copy), or when
 * its reply was the hard-coded apology. Every other end deletes nothing.
 */
export async function archiveUser(
  supabaseClient: SupabaseClient,
  userId: string,
  snapshotDate: string,
  deps: { embed: typeof getEmbedding; chat: typeof geminiChat } = { embed: getEmbedding, chat: geminiChat },
): Promise<ArchiveResult> {
  const result: Omit<ArchiveResult, "state"> = { embedFailed: 0, deleteFailed: 0 };
  const end = (state: ArchiveState): ArchiveResult => ({ state, ...result });

  // Fetch all messages ordered by created_at ascending.
  // OI-79: paged. This is per-user, but "all messages ever" for a heavy
  // user is exactly the unbounded shape — and this function only runs for
  // users with >50 messages, i.e. the ones most likely to exceed 1000. A
  // truncated history produces a rolling-context summary built from a
  // fraction of the conversation, with no error. `created_at` is not
  // unique (a user can send two messages in the same instant), so `id` is
  // the tiebreaker; ascending order is preserved for the summarizer.
  let allMessages: CoachRow[];
  try {
    allMessages = await fetchAllPages<CoachRow>(
      () =>
        supabaseClient
          .from("ai_coach_interactions")
          .select("id, user_message, ai_response, created_at, model_used")
          .eq("user_id", userId)
          // Analytics rows are NOT conversation. Without this filter they
          // are summarized like chat turns and then DELETED, which breaks
          // two things at once (Hermes P1-E / P1-F, 2026-08-20):
          //
          //   * they were being embedded into memory_embeddings as
          //     source_type='conversation' — 92 of 598 rows (15.4%),
          //     e.g. "User: {event: phase_1_cycle_repeat_started}\nCoach: "
          //     — and ai-proxy concatenates retrieval into the SYSTEM
          //     prompt, so app_event text was reaching the model as if a
          //     user had said it;
          //   * the delete below then removed the rows that migration
          //     120's holds_started_* / holders_total count over, making
          //     an all-time metric silently lossy (91 of 92 comparable
          //     rows were already gone when measured).
          //
          // Excluded by CHANNEL rather than restricted to the three
          // _coachChatChannels deliberately: an allowlist would silently
          // stop summarizing any future conversational channel, which
          // fails in the direction of losing real history.
          .neq("channel", "app_event"),
      {
        orderBy: [
          { column: "created_at", ascending: true },
          { column: "id", ascending: true },
        ],
        label: "rolling-context user-messages",
      },
    );
  } catch (e) {
    console.error("[rolling-context] message read failed:", brief(e));
    return end("read_failed");
  }
  if (allMessages.length < MESSAGE_THRESHOLD) return end("skipped");

  const toArchive = allMessages.slice(0, allMessages.length - KEEP_RECENT);
  const toSummarize = batchOf(toArchive);

  // Hard-failure apology rows (model_used = "failed", a5c8e2) are still
  // DELETED with the rest, but never embedded into memory or fed to the
  // summary: their "Coach:" text is the hardcoded apology, not the model.
  // A run of nothing else stays where it is: without a summary nothing is deleted.
  const forMemory = toSummarize.filter((m) => m.model_used !== MODEL_USED_FAILED);
  if (forMemory.length === 0) return end("skipped");

  let earlier: NightsBefore | null;
  try {
    earlier = await readSummarySoFar(supabaseClient, userId, snapshotDate);
  } catch (e) {
    console.error("[rolling-context]", brief(e));
    return end("earlier_read_failed");
  }

  let kept: (m: CoachRow) => boolean = () => false;
  try {
    kept = await keptAlready(supabaseClient, userId, toSummarize[0].created_at);
  } catch (e) {
    // Better a second copy than a lost turn: embed them all.
    console.error("[rolling-context] kept-memories read failed:", brief(e));
  }

  const notKept = new Set<string>();
  const thisRun = new Set<string>();
  for (const msg of forMemory) {
    const content = memoryText(msg);
    if (thisRun.has(content) || kept(msg)) continue;
    try {
      // A turn too long for the model is found by its beginning; its whole text is
      // kept. Without this one long turn would stay in the chat for ever.
      const embedding = await deps.embed(content, "RETRIEVAL_DOCUMENT") ??
        (content.length > EMBED_HEAD_CHARS
          // Never half a character at the cut.
          ? await deps.embed(content.slice(0, EMBED_HEAD_CHARS).replace(/[\uD800-\uDBFF]$/, ""), "RETRIEVAL_DOCUMENT")
          : null);
      if (!embedding) throw new Error("no embedding");
      const { error } = await supabaseClient.from("memory_embeddings").insert({
        user_id: userId,
        embedding,
        content,
        source_type: "conversation",
        metadata: {
          original_interaction_id: msg.id,
          date: istDateStr(new Date(msg.created_at)),
          archived_by: "rolling-context",
        },
        // The coach is shown this day beside the memory: the day it was said.
        created_at: msg.created_at,
      });
      if (error) throw error;
      thisRun.add(content);
    } catch (embErr) {
      console.error(`[rolling-context] Embed failed for msg ${msg.id}:`, brief(embErr));
      notKept.add(msg.id);
    }
  }
  result.embedFailed = notKept.size;

  const idsToDelete = toSummarize.filter((m) => !notKept.has(m.id)).map((m) => m.id);
  const deleteKept = async () => {
    // Delete in batches of 100 to avoid query size limits.
    const batchSize = 100;
    for (let i = 0; i < idsToDelete.length; i += batchSize) {
      const { error: deleteError } = await supabaseClient
        .from("ai_coach_interactions")
        .delete()
        .in("id", idsToDelete.slice(i, i + batchSize));
      if (deleteError) {
        // Their turns are kept; the next run meets the rows again.
        // Nor are the later ones deleted: "it hurts" would stay without "it healed".
        console.error("[rolling-context] delete batch failed:", brief(deleteError));
        result.deleteFailed++;
        return;
      }
    }
  };

  // OI-764: the health facts first. An answer that cannot be read stores and deletes nothing: the next night asks again.
  let facts: HealthFact[] | undefined, before: EarlierSummary | null = earlier;
  if (!healthListOff()) {
    facts = earlier?.facts ?? [];
    before = earlier !== null && earlier.prose !== "" ? { text: earlier.prose, date: earlier.date } : null;
    const last = istDateStr(new Date(forMemory[forMemory.length - 1].created_at));
    // Asked twice for an answer that can be read: the same turns every night would be a chat that grows for ever.
    for (let i = 0, read = false; !read; i++) {
      if (i === 2) return end("health_unread");
      const said = await ask(buildHealthRequest(forMemory, facts, snapshotDate), supabaseClient, deps.chat);
      if (said === "none") return end("no_answer");
      if (said === "blocked") {
        // Nobody has read what they say of health, so they stay, unless the batch is full (as below).
        result.healthBlocked = true;
        if (toSummarize.length === toArchive.length) return end("answer_blocked");
        break;
      }
      // Words of a fact that were copied wrong: once more, then what can be understood counts.
      const day = { today: snapshotDate, last, allergy: speaksOfAllergy(forMemory) }, after = factsAfter(said.text, facts, day, i === 0);
      if (i === 1 && after !== null && factsAfter(said.text, facts, day, true) === null) result.healthGuessed = true;
      if (after !== null) facts = after;
      read = after !== null;
    }
  }

  /** Stores the night in the day's row; false when the database refused. */
  const store = async (text: string, goes = true): Promise<boolean> => {
    // The day's row holds everything else of that day: a read that failed is not
    // "no row", or the write below would replace the day by these keys.
    const { data: existingSnapshot, error: readError } = await supabaseClient
      .from("user_daily_snapshots")
      .select("id, snapshot_json")
      .eq("user_id", userId)
      .eq("snapshot_date", snapshotDate)
      .maybeSingle();
    if (readError) {
      console.error("[rolling-context] snapshot read failed:", brief(readError));
      return false;
    }

    const { error: upsertError } = await supabaseClient
      .from("user_daily_snapshots")
      .upsert(
        {
          user_id: userId,
          snapshot_date: snapshotDate,
          snapshot_json: mergeSnapshotJson(existingSnapshot?.snapshot_json, {
            fitness_summary: facts === undefined ? text : withHealthLine(facts, text),
            ...(facts === undefined ? {} : { health_facts: facts, fitness_prose: text }),
            fitness_summary_updated_at: new Date().toISOString(),
            messages_summarized: toSummarize.length,
            messages_kept: allMessages.length - (goes ? idsToDelete.length : 0),
          }),
          created_at: new Date().toISOString(),
        },
        { onConflict: "user_id,snapshot_date" },
      );
    if (upsertError) {
      console.error("[rolling-context] summary store failed:", brief(upsertError));
      return false;
    }
    return true;
  };

  const answer = await ask(
    buildSummaryRequest(forMemory, { earlier: before, today: snapshotDate, ...(facts === undefined ? {} : { facts }) }),
    supabaseClient,
    deps.chat,
  );
  if (answer === "none") return end("no_answer");
  const summary = answer === "blocked" ? null : cutAtSentence(answer.text);
  if (
    summary === null || summary.length < MIN_SUMMARY_CHARS || refusesToSummarise(summary) ||
    lostTheEarlier(summary, before)
  ) {
    // The stored text stays; what the turns say of health is stored beside it. Tomorrow's batch has the new turns too,
    // unless this one was full: then it would be the same one every night, so its turns go (they are in memory_embeddings).
    const full = toSummarize.length < toArchive.length;
    if (facts !== undefined && JSON.stringify(facts) !== JSON.stringify(earlier?.facts ?? []) && !await store(before?.text ?? "", full)) {
      return end("store_failed");
    }
    if (full) await deleteKept();
    return end(summary === null ? "answer_blocked" : "summary_refused");
  }

  if (!await store(summary)) return end("store_failed");
  await deleteKept();
  console.log(
    `User ${userId}: summarized ${toSummarize.length} messages, deleted ${idsToDelete.length}`,
  );
  return end("archived");
}

/**
 * The users of a night, one after another; what one of them throws keeps nobody else from theirs. The longest chat
 * first: what a stopped run leaves out are the short ones, whose oldest turns are the least urgent to fold in.
 */
export async function archiveAll(
  users: { user_id: string; msg_count: number }[],
  archive: (userId: string) => Promise<ArchiveResult>,
): Promise<ArchiveResult[]> {
  const results: ArchiveResult[] = [];
  for (const { user_id: userId } of [...users].sort((a, b) => b.msg_count - a.msg_count)) {
    try {
      results.push(await archive(userId));
    } catch (userErr) {
      console.error(`Error processing user ${userId}:`, userErr);
      results.push({ state: "threw", embedFailed: 0, deleteFailed: 0 });
    }
  }
  return results;
}

/**
 * One user of the night. A free account whose AI has ended is "skipped", the state that is neither trouble nor an
 * error, and nothing of its chat is deleted: with PRO a later night sums it up.
 */
export async function archiveUnlessEnded(
  userId: string,
  ended: (userId: string) => Promise<boolean>,
  archive: (userId: string) => Promise<ArchiveResult>,
  onEnded: () => void,
): Promise<ArchiveResult> {
  if (!await ended(userId)) return await archive(userId);
  onEnded();
  return { state: "skipped", embedFailed: 0, deleteFailed: 0 };
}

/**
 * The database refused something for every user of the night, or nobody's health facts could be read: the shape of the
 * answers is another one. What the model says or does not say is no fault of it.
 */
export function isFailedNight(results: ArchiveResult[]): boolean {
  const faults: ArchiveState[] = ["read_failed", "earlier_read_failed", "health_unread", "store_failed", "threw"];
  return results.length > 0 && results.every((r) => faults.includes(r.state) || r.deleteFailed > 0);
}

/**
 * What went wrong over all users, by kind, for cron_call_log; undefined for a
 * clean run. Counts only: no id and no text of a user.
 */
export function troubleOf(results: ArchiveResult[]): string | undefined {
  const count = new Map<string, number>();
  const add = (k: string, n: number) => {
    if (n > 0) count.set(k, (count.get(k) ?? 0) + n);
  };
  for (const r of results) {
    if (r.state !== "archived" && r.state !== "skipped") add(r.state, 1);
    add("embed_failed", r.embedFailed);
    add("delete_failed", r.deleteFailed);
    add("health_blocked", r.healthBlocked ? 1 : 0);
    add("health_guessed", r.healthGuessed ? 1 : 0);
  }
  if (count.size === 0) return undefined;
  return [...count].map(([k, n]) => `${k} ${n}`).join(", ") +
    ` (${results.length} users)`;
}

async function handler(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  // OI-31 (audit-2026-05-17 Hermes F6) — cron-only function. Public POST
  // pre-fix could trigger expensive Gemini summarization fan-out across
  // every user with >50 messages — both a cost vector AND a DoS vector
  // (one POST burns Gemini quota for the whole user base).
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[cron-auth-gate] rolling-context unauthorized; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const logId = await logCronStart("rolling-context");

  try {
    // Auth verified above (OI-31). Service role key is safe to use here.
    const supabaseClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // Find users with >50 messages in ai_coach_interactions
    // Use a raw count query grouped by user_id
    // OI-79: paged.
    let userCounts: { user_id: string; msg_count: number }[] | null = null;
    let countError: { message?: string } | null = null;
    try {
      userCounts = await fetchAllPages<{ user_id: string; msg_count: number }>(
        () =>
          supabaseClient.rpc("get_users_with_message_count", {
            min_count: MESSAGE_THRESHOLD,
          }),
        { orderBy: "user_id", label: "rolling-context user-counts" },
      );
    } catch (e) {
      countError = e as { message?: string };
    }

    // Fallback: if RPC doesn't exist, query all users and count manually
    let usersToProcess: { user_id: string; msg_count: number }[] = [];

    if (countError || !userCounts) {
      console.log(
        "RPC not available, falling back to manual count. Error:",
        countError?.message,
      );

      // Get distinct user_ids from ai_coach_interactions.
      //
      // OI-79 — the `.limit(10000)` this replaces was UNREACHABLE. PostgREST
      // caps any response at db-max-rows (1000), so the code asked for 10000,
      // silently received at most 1000, and computed its "users with >= 50
      // messages" set from a fraction of the table with no error. Paged now, so
      // the intent the 10000 expressed is actually achieved.
      let distinctUsers: { user_id: string }[] | null = null;
      let distinctError: unknown = null;
      try {
        distinctUsers = await fetchAllPages<{ user_id: string }>(
          () =>
            supabaseClient
              .from("ai_coach_interactions")
              .select("user_id")
              // Same app_event exclusion as the per-user fetch below. Both
              // candidate queries must agree with it or the threshold means
              // something different from what is actually summarized: a user
              // with 50 analytics events and no conversation would be selected
              // and then fetched with nothing to summarize.
              .neq("channel", "app_event"),
          { orderBy: "id", label: "rolling-context distinct-users" },
        );
      } catch (e) {
        distinctError = e;
      }

      if (distinctError || !distinctUsers) {
        console.error("Failed to fetch users:", distinctError);
        await logCronEnd(logId, "failed", {
          httpStatus: 500,
          errorSummary: `fetch users failed: ${String(distinctError)}`,
        });
        return new Response(
          JSON.stringify({ error: "Failed to fetch users for processing" }),
          {
            status: 500,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        );
      }

      // Count messages per user
      const userMsgCounts: Record<string, number> = {};
      for (const row of distinctUsers) {
        userMsgCounts[row.user_id] =
          (userMsgCounts[row.user_id] ?? 0) + 1;
      }

      // Filter users with >= threshold
      // Note: The distinct query above doesn't give actual counts per user.
      // We need to do individual counts for each unique user.
      const uniqueUserIds = [...new Set(distinctUsers.map((r) => r.user_id))];

      for (const uid of uniqueUserIds) {
        const { count, error: cErr } = await supabaseClient
          .from("ai_coach_interactions")
          .select("id", { count: "exact", head: true })
          .eq("user_id", uid)
          .neq("channel", "app_event");

        if (!cErr && (count ?? 0) >= MESSAGE_THRESHOLD) {
          usersToProcess.push({ user_id: uid, msg_count: count ?? 0 });
        }
      }
    } else {
      // The RPC path. get_users_with_message_count (migration 010:76-83) is
      // `where summarized = false group by user_id having count(*) >= min_count`
      // — NO channel predicate, and `summarized` is never written true anywhere
      // in the codebase (only ADD COLUMN ... DEFAULT false at 010:69), so that
      // WHERE is a permanent no-op and the count is over EVERY row, app_event
      // included.
      //
      // This path is the one that actually runs: the RPC exists live and has no
      // reason to throw, so the manual branch above is fallback-only. Filtering
      // the manual branch alone therefore changed nothing in production — the
      // B-pass caught exactly that, after this diff's first version claimed
      // "all three reads now exclude app_event". They do; two of the three are
      // simply not on the live path.
      //
      // Re-validating here rather than adding a channel predicate to the RPC:
      // changing the RPC is a migration apply, which needs its own §4.3
      // authorization. This is a code-only fix inside the function already
      // authorized for redeploy, and it makes the threshold mean the same thing
      // on BOTH paths — which is the property that was actually wanted.
      const rpcCandidates = userCounts as {
        user_id: string;
        msg_count: number;
      }[];
      usersToProcess = [];
      for (const cand of rpcCandidates) {
        const { count, error: recountErr } = await supabaseClient
          .from("ai_coach_interactions")
          .select("id", { count: "exact", head: true })
          .eq("user_id", cand.user_id)
          .neq("channel", "app_event");

        if (recountErr) {
          // Fail OPEN: a transient count error must not silently drop a user
          // from summarization forever. Worst case is the pre-fix behaviour —
          // one wasted fetch that the length check below already handles.
          console.error(
            `recount failed for ${cand.user_id}, keeping candidate:`,
            recountErr,
          );
          usersToProcess.push(cand);
          continue;
        }
        if ((count ?? 0) >= MESSAGE_THRESHOLD) {
          usersToProcess.push({ user_id: cand.user_id, msg_count: count ?? 0 });
        }
      }
      const dropped = rpcCandidates.length - usersToProcess.length;
      if (dropped > 0) {
        // Deliberately logged rather than silent: this number is the size of the
        // wasted-work problem the RPC's unfiltered count was creating nightly.
        console.log(
          `rolling-context: dropped ${dropped} RPC candidate(s) whose count was app_event-only`,
        );
      }
    }

    if (usersToProcess.length === 0) {
      await logCronEnd(logId, "success", { httpStatus: 200 });
      return new Response(
        JSON.stringify({
          status: "success",
          users_processed: 0,
          message: "No users with enough messages to summarize",
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const snapshotDate = getTodayIST();
    let endedUsers = 0;
    const results = await archiveAll(usersToProcess, (id) =>
      archiveUnlessEnded(
        id,
        (uid) => freeAiEnded(supabaseClient, uid),
        (uid) => archiveUser(supabaseClient, uid, snapshotDate),
        () => endedUsers++,
      ));
    if (endedUsers > 0) console.log(`[rolling-context] ended free accounts skipped: ${endedUsers}`);
    const processed = results.filter((r) => r.state === "archived").length;
    const skipped = results.filter((r) => r.state === "skipped").length;
    // As in the other jobs with a list of users: some failed is a success with a summary, all of them is an alert.
    await logCronEnd(logId, isFailedNight(results) ? "failed" : "success", {
      httpStatus: 200,
      errorSummary: troubleOf(results),
    });
    return new Response(
      JSON.stringify({
        status: "success",
        users_processed: processed,
        users_skipped: skipped,
        errors: results.length - processed - skipped,
        total_eligible: usersToProcess.length,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Sanitised 5xx: never leak raw exception / SQL text.
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[rolling-context] request_id=${requestId}`, err);
    await logCronEnd(logId, "failed", {
      httpStatus: 500,
      requestId,
      errorSummary: String(err),
    });
    return new Response(
      JSON.stringify({ error: "Internal server error", request_id: requestId }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
}

if (import.meta.main) {
  serve(handler);
}
