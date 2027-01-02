/**
 * Multi-round Gemini tool-calling orchestrator.
 *
 * Added 2026-04-19 as part of the AI Coach Tool-Calling project (Phase A.4).
 *
 * Algorithm (per docs/superpowers/specs/2026-04-18-ai-coach-tool-calling-design.md):
 *
 *   round = 0..MAX_ROUNDS-1:
 *     call geminiChatWithTools(messages, tools)
 *     if no functionCalls → break (final text response)
 *     for each functionCall:
 *       look up tool in registry
 *       if unknown:                  add `unknown` telemetry,
 *                                    feed back {error: "unknown_tool"}
 *       elif PRO-gated && !isPro:    add `pro_blocked` telemetry,
 *                                    feed back {error: "pro_required"}
 *       elif capability-gated &&
 *            caller lacks it:        add `capability_blocked` telemetry,
 *                                    feed back {error: "capability_required"}
 *                                    (execution-time re-check — the offer
 *                                    step already filters `visibleTools` by
 *                                    capability, but a hallucinated or
 *                                    history-recalled functionCall by name
 *                                    can reach execution without ever being
 *                                    offered)
 *       else validate args via Zod:
 *         if invalid:                add `invalid_args` telemetry,
 *                                    feed back trimmed details so the
 *                                    model can self-correct on the next round
 *         elif tool.kind === 'read': run handler with maxLatencyMs timeout,
 *                                    feed back the data (or error)
 *         elif requestCompletionTile: (coach workout parity S3) no intent
 *                                    in the loop; record the request (or
 *                                    "not_needed" when sets are logged this
 *                                    turn) and push ONE auto-run intent
 *                                    after the loop
 *         else (write):              build typed intent via tool.intentBuilder,
 *                                    push to intents[], feed back
 *                                    {status: "queued_for_user_confirmation"}
 *                                    so the model can compose narration
 *
 *     append model's last turn (parts) AND the function responses to messages
 *
 *   if loop ran out of rounds without a text break:
 *     finalText = "I started working on that but ran out of steps — try
 *                  again with a more specific request."
 *
 * Per-tool failure isolation: one tool's error never aborts the batch. Each
 * functionCall produces exactly one corresponding functionResponse part so the
 * model's next turn sees a 1:1 mapping (Gemini contract requirement).
 *
 * Caller (ai-proxy) is responsible for:
 *   - Building the system prompt (incl. coach_memory) before invoking us.
 *   - Persisting `toolCallsLog` into ai_coach_interactions.tool_calls.
 *   - Returning `intents` to the client for confirmation + Hive execution.
 */

import { allTools, byName } from "./tools/registry.ts";
import { toolToFunctionDeclaration } from "./tools/zodToGemini.ts";
import { applyParityDeclarations } from "./parity_declarations.ts";
import { nullAsAbsent } from "./tools/null_as_absent.ts";
import {
  applyWriteClaimDescriptions,
  QUEUED_NOTE,
} from "./write_claim_prompt.ts";
import type {
  ToolCallRecord,
  ToolContext,
  ToolIntent,
} from "./tools/types.ts";
import {
  fillMissingThoughtSignature,
  type GeminiContent,
  type GeminiPart,
  geminiChatWithTools,
  type GeminiToolsResult,
  refundableFailure,
} from "./gemini.ts";
import { type AttemptStatusLike, reportGeminiExhaustion } from "./gemini_failure_alert.ts";
import { isOwnWeightAsSet, OWN_WEIGHT_IS_NO_SET } from "./own_weight.ts";
import { claimsPlanChange, hasLogTag, LOG_CARDS, NO_TOOL_WAS_CALLED, NOTHING_CHANGED, NOTHING_CHANGED_LINE, NOTHING_CHANGED_LINE_FREE, NOTHING_CHANGED_LINE_HELP, NOTHING_ELSE_LINE, planCallWritten, sendsForHelp, withoutDeadTags, withoutWrittenCalls, withLogsOf, YOUR_LOG_STANDS } from "./plan_change_claim.ts";
import { timeLeftMs, TURN_DEADLINE_ALERT_SOURCE, withinTime } from "./chat_turn_limit.ts";
import {
  AUTO_RUN_INTENT_TYPES,
  COMPLETION_TILE_FC2_AUTO_TEXT,
  COMPLETION_TILE_NOT_NEEDED_NOTE,
  COMPLETION_TILE_SAME_RESPONSE_NOTE,
  REQUEST_COMPLETION_TILE_TOOL_NAME,
  TILE_SURFACING_TOOL_NAMES,
} from "./completion_tile_routing.ts";

const MAX_ROUNDS = 3;

/**
 * Hardcoded, non-model apology set when the Gemini call itself throws inside
 * the tool loop. Exported (not just a local literal) because `ai-proxy`'s
 * reservation-resolve UPDATE persists `ai_response` to the cloud
 * `ai_coach_interactions` row UNCONDITIONALLY — there is no cloud column for
 * `hadHardFailure` — so a cold restore of this exact row on another device
 * has no flag to read. The client-side mirror
 * (`kKnownHardFailureApologyTexts` in
 * lib/core/services/sync/sync_coach.dart) recognizes the restored row by its
 * exact text instead. Parity pinned by
 * test/contracts/hard_failure_apology_texts_parity_test.dart. Plan-review
 * round 1 finding, APK +43 obs 2, diagnose a1c6b9.
 */
export const HARD_FAILURE_APOLOGY_GEMINI_CALL_FAILED =
  "I had trouble reaching the model. Try again in a moment.";

/**
 * The OTHER hardcoded apology — set when MAX_ROUNDS exhausts with no
 * terminal text and no queued intents (B-pass finding, same diagnose). Same
 * cloud-persistence gap and same client-side mirror as
 * [HARD_FAILURE_APOLOGY_GEMINI_CALL_FAILED].
 */
export const HARD_FAILURE_APOLOGY_ROUNDS_EXHAUSTED =
  "Recruit — I had trouble pinning that down. Try asking again with a bit more specificity. If you want today's workout or your current plan, ask plainly: \"what's my workout today\" or \"what's my plan\" — I'll read the manifest directly.";

/**
 * What the model is told about a tool call whose arguments failed the zod
 * schema: the first three issues as {path, message}. Exported so the tool
 * tests pin the text the model actually sees (OI-538 Landing 3d-i).
 */
export function invalidArgsDetails(
  issues: ReadonlyArray<{ path: ReadonlyArray<string | number>; message: string }>,
): { path: string; message: string }[] {
  return issues.slice(0, 3).map((i) => ({
    path: i.path.join("."),
    message: i.message,
  }));
}

export interface ToolLoopOptions {
  /** System prompt — already assembled by caller (7-block layout incl. coach_memory). */
  systemPrompt: string;
  /** The user's message text. */
  userMessage: string;
  /**
   * Snapshot JSON for context — already inside systemPrompt; passed here
   * only if the loop needs to log it. Optional and currently unused by the
   * loop itself; kept on the API surface for telemetry callers.
   */
  snapshot?: Record<string, unknown>;
  /**
   * Unit 2 — coach short-term memory. Prior conversation turns (already
   * size-capped by the caller: ≤16 entries / ≤2000 chars each / ≤12000 total)
   * seeded into messages[] BEFORE the current user turn. Client-controlled and
   * therefore UNTRUSTED — alternation is REPAIRED here (see
   * repairHistoryAlternation) so a malformed history can never 400 Gemini.
   */
  history?: Array<{ role: string; text: string }>;
  /** Authentication + Supabase client + tier flag. */
  ctx: ToolContext;
  /**
   * Client-declared capability set, from the request's `client_capabilities`
   * field (parsed by `_shared/client_capabilities.ts`). Passed through to
   * `allTools()` so a tool with `requiresCapability` is offered only to a
   * client that declared it. Defaults to an empty set — every tool without
   * `requiresCapability` is unaffected either way.
   */
  capabilities?: Set<string>;
  /** Model — typically MODEL_FLASH from gemini.ts. */
  model: string;
  /** Optional override for max rounds (default MAX_ROUNDS=3). Used by tests. */
  maxRounds?: number;
  /**
   * coach-log-truth: the write-claim rule (DISABLE_WRITE_CLAIM_RULE read
   * once per request by the handler). `undefined` = enabled. When enabled a
   * queued tool's functionResponse carries a "NOT saved yet" note and the
   * meal/template tool descriptions stop claiming a save; when false both
   * are byte-identical to before.
   */
  writeClaimRule?: boolean;
  /**
   * OI-348 Landing 3b: the coach meal-items rule (DISABLE_COACH_MEAL_ITEMS_RULE,
   * read once per request by the handler). `undefined` = false (no change).
   * Only matters with `writeClaimRule` false: logMealByText's description
   * then stops promising a 5-second auto-confirm.
   */
  mealItemsRule?: boolean;
  /**
   * OI-538 Landing 3d-iii: the parity text rules (DISABLE_COACH_PARITY_TEXT_RULES,
   * read once per request by the handler). `undefined` = true: the tool texts
   * as the tool files hold them. Only an explicit `false` maps the texts that
   * name snapshot keys back to their pre-3d-iii bytes (applyParityDeclarations).
   */
  parityTextRules?: boolean;
  /**
   * OI-650: the tool the FIRST round must call (decided once per request by the
   * handler, `forcedFirstToolFor` in `_shared/meal_ask.ts`). Used only on round 0
   * and only when that tool is in the list this request offers; later rounds
   * are AUTO. Absent / null = every round AUTO, as before.
   */
  forceFirstTool?: string | null;
  /**
   * OI-767: an answer that says the plan is changed, with no tool called, goes back to the model once, and once more
   * when it wrote the call out instead of making it: then that call is forced. What still says so gets a line that
   * nothing has changed (`plan_change_claim.ts`). Absent = off, as before.
   */
  planClaimCheck?: boolean;
  /** 5e81c4: false = never force such a call (the message after an emergency). Absent = true. */
  mayForceWrittenCall?: boolean;
  /** OI-777: this turn offers the model no tool at all, so no card and no log can come of it. Absent = all, as before. */
  withoutTools?: boolean;
  /**
   * Scale 2c (`chatDeadlineAt`, _shared/chat_turn_limit.ts): epoch ms after
   * which no model call and no tool may run. Out of time is a failed model call
   * like any other (apology + refund, or the queued write's own text). Absent =
   * no limit, as before.
   */
  deadlineAtMs?: number;
}

export interface ToolLoopResult {
  /**
   * Final user-visible text from the model. Falls back to a generic apology
   * if MAX_ROUNDS is exhausted without a terminal response.
   */
  text: string;
  /** Typed write intents queued for client-side confirmation + execution. */
  intents: ToolIntent[];
  /** Per-tool-call telemetry record for ai_coach_interactions.tool_calls. */
  toolCallsLog: ToolCallRecord[];
  /** Total Gemini tokens consumed across all rounds. */
  tokensUsed: number;
  /** Whether at least one round used the fallback model. */
  usedFallback: boolean;
  /**
   * Slug of the model that produced the LAST successful round (null when no
   * round succeeded). The caller labels the row from this (`labelForModel`) —
   * it must not guess from `usedFallback` once every tier shares one slug.
   */
  modelUsed: string | null;
  /** Number of rounds executed (1..maxRounds). */
  roundsExecuted: number;
  /**
   * True when [text] is the hardcoded "I had trouble reaching the model"
   * string set below because every bounded Gemini retry pass genuinely
   * exhausted (diagnose a1c6b9, APK +43 obs 2) — as opposed to real model
   * output. The caller (ai-proxy) surfaces this to the client so the turn
   * can be excluded from `recentHistoryExchanges()` replay: without this,
   * a genuine quota-exhaustion apology gets fed back into the NEXT request's
   * `history`, and the model echoes the apology as if it were a normal
   * continuation — turning one transient outage into a self-perpetuating
   * "stuck" conversation that outlives the outage itself.
   */
  hadHardFailure: boolean;
  /**
   * Why a hard failure happened, for the quota refund decision (Part B):
   * `transport` = the Gemini call failed in a way the user cannot cause
   * (refundableFailure: 5xx / 429 / 404 / timeout / empty); `deterministic` =
   * a content block (SAFETY etc.) or a non-refundable 4xx; `rounds_exhausted` =
   * the model kept calling tools. `none` when `hadHardFailure` is false. Only
   * `transport` earns the unit back.
   */
  failureKind: "none" | "transport" | "deterministic" | "rounds_exhausted";
}

/**
 * Unit 2 — coach short-term memory. Repair a client-supplied conversation
 * history into a strictly alternating `user→model→…→model` sequence that is
 * safe to prepend before the current user turn. The client history is
 * UNTRUSTED (a hole in the client-side filter, a race, or a hand-crafted
 * request could produce empty turns, a leading model turn, or two same-role
 * turns in a row — any of which makes Gemini 400 on `contents`).
 *
 * SHRINK-ONLY — drops/keeps turns, never adds or reorders — so it preserves the
 * byte cap the caller already applied (truncation runs BEFORE repair):
 *  - drop entries with empty/whitespace text;
 *  - collapse consecutive same-role turns, keeping the LAST (most recent) of a run;
 *  - drop a leading `model` turn (history must open on a user turn);
 *  - drop a trailing `user` turn (history must end on a model turn so the
 *    current user turn that follows keeps the alternation valid).
 * Exported for the Deno unit test (`tool-loop.test.ts`).
 */
export function repairHistoryAlternation(
  history: Array<{ role: string; text: string }>,
): Array<{ role: "user" | "model"; text: string }> {
  const cleaned = (Array.isArray(history) ? history : [])
    .filter((h) => h && typeof h.text === "string" && h.text.trim().length > 0)
    .map((h) => ({
      role: (h.role === "model" ? "model" : "user") as "user" | "model",
      text: h.text,
    }));

  // Collapse consecutive same-role turns, keeping the last of each run.
  const alt: Array<{ role: "user" | "model"; text: string }> = [];
  for (const turn of cleaned) {
    if (alt.length > 0 && alt[alt.length - 1].role === turn.role) {
      alt[alt.length - 1] = turn;
    } else {
      alt.push(turn);
    }
  }

  // History must open on a user turn and close on a model turn.
  while (alt.length > 0 && alt[0].role === "model") alt.shift();
  while (alt.length > 0 && alt[alt.length - 1].role === "user") alt.pop();
  return alt;
}

/**
 * Unit 2 — coach short-term memory. Bound the CLIENT-CONTROLLED `history`
 * before it reaches the model (§4.4 rule 18, mirroring the message/snapshot
 * caps in ai-proxy). Normalizes entries to `{role, text}`, drops empties,
 * clamps each turn to `maxCharsPerEntry`, keeps the most-recent `maxEntries`,
 * and drops OLDEST-first until the total is ≤ `maxTotalChars`. Runs in the
 * CALLER, BEFORE runToolLoop; repairHistoryAlternation (shrink-only) then fixes
 * role alternation, so this cap's oldest-first truncation can never leave an
 * un-repaired break. Exported for the Deno unit test (`tool-loop.test.ts`).
 */
export function capCoachHistory(
  raw: unknown,
  opts: {
    maxEntries?: number;
    maxCharsPerEntry?: number;
    maxTotalChars?: number;
  } = {},
): Array<{ role: string; text: string }> {
  const maxEntries = opts.maxEntries ?? 16;
  const maxCharsPerEntry = opts.maxCharsPerEntry ?? 2000;
  const maxTotalChars = opts.maxTotalChars ?? 12000;
  if (!Array.isArray(raw)) return [];

  let entries = raw
    .filter((e) => e && typeof e === "object")
    .map((e) => {
      const rec = e as Record<string, unknown>;
      return {
        role: rec.role === "model" ? "model" : "user",
        text: typeof rec.text === "string" ? rec.text : "",
      };
    })
    .filter((e) => e.text.trim().length > 0)
    .map((e) => ({
      role: e.role,
      text: e.text.length > maxCharsPerEntry
        ? e.text.slice(0, maxCharsPerEntry)
        : e.text,
    }));

  // Keep the most-recent maxEntries.
  if (entries.length > maxEntries) {
    entries = entries.slice(entries.length - maxEntries);
  }

  // Drop OLDEST (front) until the total char budget is met.
  let total = entries.reduce((n, e) => n + e.text.length, 0);
  while (total > maxTotalChars && entries.length > 0) {
    total -= entries[0].text.length;
    entries.shift();
  }
  return entries;
}

export async function runToolLoop(opts: ToolLoopOptions): Promise<ToolLoopResult> {
  const maxRounds = opts.maxRounds ?? MAX_ROUNDS;

  // Unit 2 — coach short-term memory. Seed messages[] with the prior turns
  // (size-capped by the caller) BEFORE the current user turn. Client history is
  // UNTRUSTED → repair alternation first (shrink-only) so a malformed history
  // can never produce Gemini's consecutive-user 400.
  const messages: GeminiContent[] = [
    ...repairHistoryAlternation(opts.history ?? []).map((h) => ({
      role: h.role,
      parts: [{ text: h.text }],
    })),
    { role: "user", parts: [{ text: opts.userMessage }] },
  ];
  const intents: ToolIntent[] = [];
  const toolCallsLog: ToolCallRecord[] = [];
  let tokensUsed = 0;
  let usedFallback = false;
  let modelUsed: string | null = null;
  let finalText = "";
  let roundsExecuted = 0;
  let hadHardFailure = false;
  let failureKind: ToolLoopResult["failureKind"] = "none";
  // OI-767: the answer that claimed a change without a card. It is what the user gets if the second try fails.
  let unbacked: string | null = null;
  /** What the model wrote beside a tool's call, or in an answer that was sent back: no answer, but a log's tag in it is one (withLogsOf). */
  const saidBeside: string[] = [];
  /** OI-780: those of them that were an answer and were sent back by the check. */
  const sentBack: string[] = [];

  // Coach workout parity S3 (requestCompletionTile): the tile is never queued
  // inside the loop. A call only records the request; after the loop ONE
  // intent is pushed, and only when no log_set intent exists (the logged sets
  // surface the tile themselves once the user taps APPLY). `tileLogRecords`
  // are the toolCallsLog entries of the recorded requests, rewritten to
  // "not_needed" if a later round logs sets.
  let tileRequested = false;
  const tileLogRecords: ToolCallRecord[] = [];
  const tileWillPush = () =>
    tileRequested && !intents.some((i) => i.type === "log_set");

  // Tier-filtered tool list passed to the model. Pre-converted once
  // (registry is small; conversion is cheap; doing it once avoids
  // re-walking the Zod schemas every round).
  const writeClaimRule = opts.writeClaimRule ?? true;
  // OI-538 Landing 3d-iii: the parity texts are mapped back only on an
  // explicit `parityTextRules: false` (the tool files hold the ON text).
  const visibleTools = opts.withoutTools === true ? [] : applyParityDeclarations(
    applyWriteClaimDescriptions(
      allTools(opts.ctx.isPro, opts.capabilities),
      writeClaimRule,
      { mealItems: opts.mealItemsRule === true },
    ).map(toolToFunctionDeclaration),
    opts.parityTextRules !== false,
  );

  // OI-650: never name a tool the request does not carry (a free caller is not offered a PRO tool).
  const forcedFirst = typeof opts.forceFirstTool === "string" &&
      visibleTools.some((t) => t.name === opts.forceFirstTool)
    ? opts.forceFirstTool
    : undefined;

  /** OI-767: the plan tool the model named in its last answer instead of calling it. */
  let forcedNext: string | undefined;
  let namedAsked = false;

  for (let round = 0; round < maxRounds; round++) {
    roundsExecuted = round + 1;

    let resp: GeminiToolsResult;
    const forcedNow = round === 0 ? forcedFirst : forcedNext;
    forcedNext = undefined;
    try {
      resp = await geminiChatWithTools({
        model: opts.model,
        systemPrompt: opts.systemPrompt,
        messages,
        tools: visibleTools,
        // FC1 (diagnose 7fbe21): headroom for the visible answer now that
        // thinking is off by default (no `thinking` option passed here), so
        // hidden reasoning cannot consume the cap.
        // 1024 default → 2048 at the call site (coach is the only caller).
        maxTokens: 2048,
        requestId: opts.ctx.requestId,
        forcedFunction: forcedNow,
        deadlineAtMs: opts.deadlineAtMs,
      });
      if (round === 0 && forcedFirst !== undefined) {
        // What was SENT (ai-proxy's size line says what was asked).
        console.log(
          `[tool-loop] forced_first_tool=${resp.forcedApplied ? "applied" : "not_applied"} request_id=${opts.ctx.requestId}`,
        );
      }
    } catch (e) {
      // Hard Gemini failure — abandon the loop. Surface a generic apology
      // unless we already have partial text from an earlier round.
      console.error(
        `[tool-loop] gemini call failed round=${round} request_id=${opts.ctx.requestId}`,
        e,
      );
      // A5/OI-226 (f7a2c9): this path had ZERO telemetry for a terminal
      // Gemini failure — confirmed live via client_errors returning zero
      // rows across a fully-reproduced incident window. Reuses the SAME
      // dedup source as the 3 nutrition endpoints (ai-proxy/index.ts) so a
      // 30-minute window spans chat + nutrition together; endpoint:"chat"
      // keeps them distinguishable in the alert summary/context_json.
      // {status, geminiMessage} come from gemini.ts's geminiChatWithTools,
      // which now attaches them to the thrown Error (Object.assign) since
      // this catch block is the only production consumer of that shape.
      // Never throws (reportGeminiExhaustion's own documented contract).
      // Hermes L34 #4 (2026-09-21): `hadQueuedIntent` mirrors the SAME
      // `intents.length > 0` check the FC2 guard below uses for the
      // user-facing apology — the alert always fires (the Gemini failure is
      // equally real either way), but the founder reading it in Telegram
      // needs to know whether the user actually got their action done
      // (logSet etc. queued) or got nothing at all. Read BEFORE the FC2
      // block below so both consult the identical, un-mutated `intents`.
      // Coach workout parity S3: a tile request recorded in an earlier round
      // is pushed only after the loop, so it is counted here through
      // `tileWillPush()`; otherwise a throw in the summarisation round would
      // apologise and refund over a tile the user is about to see.
      const hadQueuedIntent = intents.length > 0 || tileWillPush();
      // Scale 2c: no attempt at all = the turn's time was up (a slow database, a
      // slow tool, earlier rounds), not a Gemini outage. Its own source, so it
      // neither reads as one nor hides one behind the 30-minute dedup.
      const noAttempt = (e as { deadlineHit?: boolean } | null)?.deadlineHit === true &&
        (e as { attemptStatuses?: AttemptStatusLike[] } | null)?.attemptStatuses?.length === 0;
      await reportGeminiExhaustion(
        opts.ctx.sb,
        noAttempt ? TURN_DEADLINE_ALERT_SOURCE : "ai_proxy_gemini_exhausted",
        {
          status: (e as { status?: number | null } | null)?.status ?? null,
          message: (e as { geminiMessage?: string } | null)?.geminiMessage ??
            (e instanceof Error ? e.message : String(e)),
        },
        "chat",
        { hadQueuedIntent },
        (e as { attemptStatuses?: AttemptStatusLike[] } | null)?.attemptStatuses,
      );
      if (unbacked !== null && !hadQueuedIntent) finalText = unbacked;
      // FC2 (diagnose 7fbe21): only apologize when NOTHING was queued. If an
      // earlier round already produced a write intent (queued for the APPLY
      // card), a failure of the SUMMARIZATION round must NOT surface as "I had
      // trouble reaching the model" over a working "Logged" card — the
      // loop-exit confirmation below handles the intents.length>0 case.
      if (!finalText && !hadQueuedIntent) {
        finalText = HARD_FAILURE_APOLOGY_GEMINI_CALL_FAILED;
        hadHardFailure = true;
        failureKind = refundableFailure({
            status: (e as { status?: number | null } | null)?.status ?? null,
            message: (e as { geminiMessage?: string; message?: string } | null)?.geminiMessage ??
              (e as { message?: string } | null)?.message ?? null,
            deterministicFailure:
              (e as { deterministicFailure?: boolean } | null)?.deterministicFailure ??
                false,
            blockSeen: (e as { blockSeen?: boolean } | null)?.blockSeen ?? false,
          })
          ? "transport"
          : "deterministic";
      }
      break;
    }

    tokensUsed += resp.tokensUsed;
    if (resp.usedFallback) usedFallback = true;
    modelUsed = resp.modelUsed;

    // No tool calls → terminal response. We're done.
    if (resp.functionCalls.length === 0) {
      // "Call 112" would be lost with the answer: that is put right after the loop. A log's tag is kept (saidBeside).
      const claims: boolean = opts.planClaimCheck === true && round < maxRounds - 1 && intents.length === 0 && !tileRequested &&
        !sendsForHelp(resp.text) && claimsPlanChange(resp.text);
      const written: string | null = claims && opts.mayForceWrittenCall !== false ? planCallWritten(resp.text) : null;
      const named: string | undefined = !namedAsked && written !== null && visibleTools.some((t) => t.name === written) ? written : undefined;
      if (claims && (unbacked === null || named !== undefined)) {
        console.log(`[tool-loop] plan_change_claimed_without_a_tool named=${named ?? "none"} request_id=${opts.ctx.requestId}`);
        unbacked = resp.text;
        // OI-780: "I drank 500 ml of water and my knee is sore" was logged, claimed a change and got no card (live, 2026-12-28).
        const logged = hasLogTag(resp.text);
        saidBeside.push(resp.text);
        sentBack.push(resp.text);
        forcedNext = named;
        namedAsked ||= named !== undefined;
        messages.push({ role: "model", parts: resp.parts });
        messages.push({ role: "user", parts: [{ text: logged ? `${NO_TOOL_WAS_CALLED} ${YOUR_LOG_STANDS}` : NO_TOOL_WAS_CALLED }] });
        continue;
      }
      finalText = resp.text;
      break;
    }

    // Append the model's turn to history before processing tool calls.
    // Gemini requires the model turn to precede the function-response turn.
    // Gemini 3 thought signatures: `resp.parts` are the RAW parts Gemini sent
    // (signature intact). The dummy fill is a defensive net for a turn where the
    // model emitted a functionCall with NO signature anywhere; it touches only
    // the first call of such a turn and never a turn that already carries one.
    messages.push({ role: "model", parts: fillMissingThoughtSignature(resp.parts) });
    saidBeside.push(resp.text);

    // Process each tool call. Each call yields exactly one functionResponse
    // part, in order — Gemini matches them positionally, so 1:1 is mandatory.
    const responseParts: GeminiPart[] = [];
    // Coach workout parity S3: a tile request in a response that also CALLS
    // logSet gets a note that covers both outcomes. It is NOT dropped here:
    // that logSet may fail validation and queue nothing, so the post-loop
    // `tileWillPush()` decides from the real intents (B-pass seat 1 F1).
    // Computed before the per-call loop, so call order does not matter.
    const responseHasTileSurfacingWrite = resp.functionCalls.some((c) =>
      TILE_SURFACING_TOOL_NAMES.has(c.name)
    );

    for (const call of resp.functionCalls) {
      const startMs = Date.now();
      const tool = byName(call.name);

      // ── Unknown tool ───────────────────────────────────────────
      if (!tool) {
        toolCallsLog.push({ name: call.name, status: "unknown" });
        responseParts.push({
          functionResponse: {
            name: call.name,
            response: { error: "unknown_tool" },
          },
        });
        continue;
      }

      // ── Tier check (PRO tools blocked for free users) ──────────
      if (tool.tier === "pro" && !opts.ctx.isPro) {
        toolCallsLog.push({ name: call.name, status: "pro_blocked" });
        responseParts.push({
          functionResponse: {
            name: call.name,
            response: {
              error: "pro_required",
              message: `${call.name} requires PRO subscription`,
            },
          },
        });
        continue;
      }

      // ── Capability check (execution-time, defense-in-depth) ─────
      // `visibleTools` (built once above from `allTools(isPro, capabilities)`)
      // already excludes a `requiresCapability` tool the caller never
      // declared, so Gemini normally can't call it. But the model can still
      // emit a functionCall BY NAME for a tool that was never offered —
      // hallucinated, or recalled from an earlier turn's `history` — and
      // until this check, execution here re-checked only `tool.tier`, never
      // `tool.requiresCapability`. Re-check it here too, using the same
      // caller-declared capability set the offer step used, so a
      // capability-gated tool can never run against a client build that
      // never declared support for it (review finding, Task 27 fix round).
      if (
        tool.requiresCapability &&
        !(opts.capabilities ?? new Set<string>()).has(tool.requiresCapability)
      ) {
        toolCallsLog.push({ name: call.name, status: "capability_blocked" });
        responseParts.push({
          functionResponse: {
            name: call.name,
            response: {
              error: "capability_required",
              message: `${call.name} requires client capability '${tool.requiresCapability}'`,
            },
          },
        });
        continue;
      }

      // ── Args validation via Zod ────────────────────────────────
      // A `null` on an optional field the declaration marks nullable is read
      // as "not sent" (OI-538 Landing 3d-iv); `call.args` itself is unchanged
      // and is what the invalid_args log below records.
      const parsed = tool.schema.safeParse(nullAsAbsent(tool.schema, call.args));
      const ownWeight = call.name === "logSet" && isOwnWeightAsSet(opts.userMessage, call.args);
      if (ownWeight || !parsed.success) {
        toolCallsLog.push({
          name: call.name,
          status: "invalid_args",
          args: call.args,
        });
        responseParts.push({
          functionResponse: {
            name: call.name,
            response: {
              error: "invalid_args",
              // Trim to first 3 issues — keep the response payload small
              // so the model isn't biased toward fixating on validation.
              details: ownWeight ? [{ path: "weightKg", message: OWN_WEIGHT_IS_NO_SET }] : invalidArgsDetails(parsed.error!.issues),
            },
          },
        });
        continue;
      }

      // ── Completion tile (coach workout parity S3) ─────────────────
      // After the capability check and the Zod validation (an invalid
      // trigger is invalid_args above). No intent is built here: the request
      // is recorded and ONE intent is pushed after the loop. The generic
      // write branch below is untouched, so every other tool's
      // functionResponse is byte-identical.
      if (call.name === REQUEST_COMPLETION_TILE_TOOL_NAME) {
        // A log_set intent ALREADY queued (an earlier round, or earlier in
        // this response) is definite: its APPLY surfaces the tile.
        if (intents.some((i) => i.type === "log_set")) {
          toolCallsLog.push({
            name: call.name,
            status: "not_needed",
            args: parsed.data as Record<string, unknown>,
          });
          responseParts.push({
            functionResponse: {
              name: call.name,
              response: {
                status: "not_needed",
                note: COMPLETION_TILE_NOT_NEEDED_NOTE,
              },
            },
          });
          continue;
        }
        tileRequested = true;
        const record: ToolCallRecord = {
          name: call.name,
          status: "tile_requested",
          args: parsed.data as Record<string, unknown>,
        };
        toolCallsLog.push(record);
        tileLogRecords.push(record);
        responseParts.push({
          functionResponse: {
            name: call.name,
            response: {
              status: tool.queuedStatus ?? "tile_requested",
              ...(responseHasTileSurfacingWrite
                ? { note: COMPLETION_TILE_SAME_RESPONSE_NOTE }
                : writeClaimRule && tool.queuedNote
                ? { note: tool.queuedNote }
                : {}),
            },
          },
        });
        continue;
      }

      // ── Execute by kind ────────────────────────────────────────
      if (tool.kind === "read") {
        if (!tool.handler) {
          // Misconfigured tool definition — should be caught at registry
          // load time but guard here too.
          toolCallsLog.push({
            name: call.name,
            status: "failed",
            error: "no_handler",
          });
          responseParts.push({
            functionResponse: {
              name: call.name,
              response: { error: "internal", message: "tool has no handler" },
            },
          });
          continue;
        }

        const maxLatency = Math.min(tool.maxLatencyMs ?? 3000, timeLeftMs(opts.deadlineAtMs));
        const readHandler = tool.handler;

        try {
          const data = await withinTime<unknown>(
            maxLatency,
            () => readHandler(opts.ctx, parsed.data),
          );

          toolCallsLog.push({
            name: call.name,
            status: "ok",
            args: parsed.data as Record<string, unknown>,
            latency_ms: Date.now() - startMs,
          });
          responseParts.push({
            functionResponse: {
              name: call.name,
              // Wrap non-object results so the response is always a JSON object
              // (Gemini's functionResponse expects an object payload).
              response: _wrapAsObject(data),
            },
          });
        } catch (e) {
          const isTimeout = (e as Error)?.message === "tool_timeout";
          toolCallsLog.push({
            name: call.name,
            status: isTimeout ? "timeout" : "failed",
            args: parsed.data as Record<string, unknown>,
            latency_ms: Date.now() - startMs,
            error: String(e),
          });
          responseParts.push({
            functionResponse: {
              name: call.name,
              response: {
                error: isTimeout ? "tool_timeout" : "execution_failed",
                message: isTimeout
                  ? `${call.name} took too long`
                  : `${call.name} failed`,
              },
            },
          });
        }
      } else {
        // ── Write — build intent, queue, short-circuit ───────────
        if (!tool.intentBuilder) {
          toolCallsLog.push({
            name: call.name,
            status: "failed",
            error: "no_intent_builder",
          });
          responseParts.push({
            functionResponse: {
              name: call.name,
              response: {
                error: "internal",
                message: "tool has no intentBuilder",
              },
            },
          });
          continue;
        }

        try {
          // intentBuilder is async-capable as of Phase C.1 (logMealByText).
          // `await` here works for both sync and async builders — sync values
          // are wrapped in a resolved promise automatically.
          // Scale 2c: a builder that asks the model itself gets the time left.
          const buildIntent = tool.intentBuilder;
          const partial = await withinTime(
            timeLeftMs(opts.deadlineAtMs),
            () => buildIntent(parsed.data, opts.ctx),
          );
          const intent: ToolIntent = {
            ...partial,
            id: crypto.randomUUID(),
            createdAt: new Date().toISOString(),
          };
          intents.push(intent);
          toolCallsLog.push({
            name: call.name,
            status: "queued",
            args: parsed.data as Record<string, unknown>,
            // OI-663: the card's identity, so its outcome can be recorded.
            intent_id: intent.id,
            intent_type: intent.type,
          });
          responseParts.push({
            functionResponse: {
              name: call.name,
              response: {
                status: "queued_for_user_confirmation",
                intent_id: intent.id,
                ...(writeClaimRule ? { note: QUEUED_NOTE } : {}),
              },
            },
          });
        } catch (e) {
          // intentBuilder shouldn't throw, but isolate failures so a buggy
          // builder doesn't kill the rest of the batch.
          toolCallsLog.push({
            name: call.name,
            status: "failed",
            args: parsed.data as Record<string, unknown>,
            error: String(e),
          });
          responseParts.push({
            functionResponse: {
              name: call.name,
              response: {
                error: "intent_build_failed",
                message: `${call.name} could not be queued`,
              },
            },
          });
        }
      }
    }

    // Feed all function responses back to the model in one turn.
    // Per the live Gemini REST docs (verified 2026-04-19), the role for
    // the tool-result turn is "user" — the model treats functionResponse
    // parts as user-supplied input. Some older spec drafts called for
    // role:"function", but the live API rejects that with a 400.
    messages.push({ role: "user", parts: responseParts });
  }

  // Coach workout parity S3: the single post-loop tile push. Reached from
  // every exit (terminal text, rounds exhausted, the Gemini-throw break) and
  // BEFORE the FC2 block, so `intents` is complete when FC2 decides. A
  // repeated request only set the same flag, so at most ONE tile intent. A
  // log_set from a LATER round drops the request: its log entries become
  // "not_needed".
  if (tileWillPush()) {
    const tileTool = byName(REQUEST_COMPLETION_TILE_TOOL_NAME);
    try {
      if (!tileTool?.intentBuilder) throw new Error("no_intent_builder");
      const partial = await tileTool.intentBuilder(
        { trigger: "user_says_done" },
        opts.ctx,
      );
      intents.push({
        ...partial,
        id: crypto.randomUUID(),
        createdAt: new Date().toISOString(),
      });
    } catch (e) {
      for (const r of tileLogRecords) {
        r.status = "failed";
        r.error = String(e);
      }
    }
  } else if (tileRequested) {
    for (const r of tileLogRecords) r.status = "not_needed";
  }

  if (opts.planClaimCheck === true && !hadHardFailure && intents.length === 0) {
    // Out of rounds after the second try: the first answer, not the apology.
    finalText = finalText || (unbacked ?? "");
    if (claimsPlanChange(finalText)) {
      const canHelp = visibleTools.some((t) => t.name === "modifyWorkoutForInjury");
      const line = sendsForHelp(finalText) ? NOTHING_CHANGED_LINE_HELP : hasLogTag(finalText) ? NOTHING_CHANGED : canHelp ? NOTHING_CHANGED_LINE : NOTHING_CHANGED_LINE_FREE;
      finalText = `${withoutWrittenCalls(withoutDeadTags(finalText))}\n\n${line}`.trim();
    }
  } else if (opts.planClaimCheck === true && intents.length > 0 && intents.every((i) => LOG_CARDS.has(i.type)) && claimsPlanChange(finalText, true)) {
    finalText = `${finalText.trim()}\n\n${NOTHING_ELSE_LINE}`;
  }

  // Loop exhausted without a terminal text response.
  // B3: Replace the raw "ran out of steps" leak with a Captain-voice
  // degrade-gracefully message. The original copy leaked internal
  // implementation detail ("steps") to the user — not acceptable.
  // Root cause is usually a PRESENT/TODAY query that hit tool-calling
  // instead of reading the snapshot directly (see Manual §8 fix).
  if (!finalText) {
    // FC2 (diagnose 7fbe21): if write intents were queued but no terminal text
    // came back (summarization round threw, or rounds exhausted), acknowledge
    // the queued action POSITIVELY — never leak an apology / "ran out of steps"
    // message over the confirmation card the user is looking at.
    if (intents.length > 0) {
      // Coach workout parity S3: when every intent is auto-run (the tile)
      // there is no APPLY card to point at.
      finalText = intents.every((i) => AUTO_RUN_INTENT_TYPES.has(i.type))
        ? COMPLETION_TILE_FC2_AUTO_TEXT
        : "Copy that, Recruit — I've queued that below. Review the details and tap APPLY to confirm.";
      // The call was forced in the last round: what the model said beside it ("see a doctor") stands, now with its card.
      const said = intents.every((i) => LOG_CARDS.has(i.type)) ? "" : withoutWrittenCalls(withoutDeadTags(unbacked ?? ""));
      if (said !== "") finalText = `${said}\n\n${finalText}`;
    } else {
      console.log(`[tool-loop] max rounds (${maxRounds}) exhausted without terminal response`);
      finalText = HARD_FAILURE_APOLOGY_ROUNDS_EXHAUSTED;
      failureKind = "rounds_exhausted";
      // APK +43 obs 2 (B-pass finding, diagnose a1c6b9) — this is the OTHER
      // hardcoded non-model apology in this file (the catch block above sets
      // the first one). It has the exact same self-perpetuation shape: if
      // this text gets persisted as a normal reply and replayed into the
      // NEXT request's `history`, the model echoes/continues from it as if
      // it were a real prior turn. hadHardFailure must cover BOTH — the
      // FC2 queued-intent acknowledgment right above is real, useful output
      // and stays excluded from this flag.
      hadHardFailure = true;
    }
  }

  return {
    text: hadHardFailure ? finalText : withLogsOf(saidBeside, finalText, intents.map((i) => i.type), sentBack),
    intents,
    toolCallsLog,
    tokensUsed,
    usedFallback,
    modelUsed,
    roundsExecuted,
    hadHardFailure,
    failureKind,
  };
}

/**
 * Gemini's functionResponse.response field is typed as an object. If a read
 * tool returns a primitive or an array, wrap it under a `value` key so the
 * round-trip stays well-formed.
 */
function _wrapAsObject(data: unknown): Record<string, unknown> {
  if (data !== null && typeof data === "object" && !Array.isArray(data)) {
    return data as Record<string, unknown>;
  }
  return { value: data };
}
