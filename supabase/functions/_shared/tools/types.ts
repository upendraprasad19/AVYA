import { z } from "npm:zod@3.25.76";

/** A tool either reads (server-execute, returns data to model) or writes (emits typed intent for client to confirm + execute). */
export type ToolKind = "read" | "write";

/** Confirmation UX class for write tools. Read tools have no confirmation. */
export type ConfirmationClass = "trivial" | "reviewable" | "destructive";

/** Tier requirement. Free tools are visible to all users; PRO tools are filtered out for free users at registry build time. */
export type ToolTier = "free" | "pro";

/** Family grouping for tools (for telemetry + organization). */
export type ToolFamily = "workout" | "nutrition" | "progress" | "plan";

/** Context passed to read-tool handlers. Includes auth + Supabase service-role client. */
export interface ToolContext {
  userId: string;
  isPro: boolean;
  // Supabase service-role client. Type kept loose to avoid coupling to a specific client version.
  // Callers should pass a SupabaseClient<Database> instance.
  // deno-lint-ignore no-explicit-any
  sb: any;
  requestId: string;
  /** Test seam (OI-538 Landing 4b-ii-b); production never sets it. The clock a tool reads (default `new Date()`). */
  now?: Date;
  /**
   * Test seam (OI-538 Landing 4b-ii-b); production never sets it. Soft read budgets, in ms: getPromotionStatus's
   * `completion` / `freshness` / `logs`, getProgressSummary's `adherence` (4e-ii-b).
   */
  softDeadlineMs?: { completion?: number; freshness?: number; logs?: number; adherence?: number };
  /** Test seam (OI-538 Landing 4e-ii-b); production never sets it. The retry delay of getProgressSummary's schedule reads. */
  readRetryDelayMs?: number;
}

/** A typed write intent emitted by a write tool, returned to the client for confirmation + Hive execution. */
export interface ToolIntent {
  /** Stable unique ID for this intent (used for client-side lifecycle tracking + concurrent-edit guard). */
  id: string;
  /** Tool name that emitted this intent (e.g. "swapExercise"). Client uses this to route to the right dispatcher branch. */
  type: string;
  /** Validated payload — exactly the shape the tool's Zod schema parsed. */
  // deno-lint-ignore no-explicit-any
  payload: Record<string, any>;
  /** UX class — drives which widget renders the confirmation. */
  confirmationClass: ConfirmationClass;
  /** Human-readable one-line summary for inline cards (e.g. "Squat → Goblet Squat"). */
  previewSummary: string;
  /** ISO 8601 timestamp; client enforces a 1h TTL. */
  createdAt: string;
}

/** A single tool invocation record for telemetry. Stored as one element of ai_coach_interactions.tool_calls JSONB. */
export interface ToolCallRecord {
  name: string;
  status:
    | "ok"
    | "queued"
    | "invalid_args"
    | "pro_blocked"
    | "capability_blocked"
    | "unknown"
    | "failed"
    | "timeout"
    // Coach workout parity S3 (requestCompletionTile): a recorded tile
    // request, and one dropped because sets are logged in the same turn.
    | "tile_requested"
    | "not_needed";
  // deno-lint-ignore no-explicit-any
  args?: Record<string, any>;
  latency_ms?: number;
  error?: string;
  /**
   * OI-663: on a `queued` record of an APPLY card only, the id and the type
   * of the intent this call queued (the card's identity on the client). The
   * client records the card's outcome on this element through the RPC
   * `set_coach_card_outcome` (`outcome`, `outcome_at`), and a restore reads
   * it back. The tile record and the legacy tag marker carry neither.
   */
  intent_id?: string;
  intent_type?: string;
}

/** A tool definition — one of these per tool. Lives in supabase/functions/_shared/tools/<family>/<toolName>.ts. */
export interface ToolDefinition<TArgs = unknown, TResult = unknown> {
  name: string;
  family: ToolFamily;
  kind: ToolKind;
  /** Required for write tools; ignored for read tools. */
  confirmationClass?: ConfirmationClass;
  tier: ToolTier;
  /**
   * Optional capability gate for the CLIENT app build, independent of `tier`.
   * When set, the tool is included in `allTools()`'s output only when the
   * caller's declared capability set (from the request's `client_capabilities`
   * field, parsed by `_shared/client_capabilities.ts`) contains this exact
   * string. Absent (the default for every tool as of this batch) means the
   * tool is always included, subject only to `tier`. Added for the day-swap
   * capability handshake (spec 2026-09-26-day-swapper-design.md §5.8) so an
   * old client build is never offered a tool it cannot execute.
   */
  requiresCapability?: string;
  /**
   * Coach workout parity S3: the functionResponse note and status for a tool
   * that is NOT queued for an APPLY card (only requestCompletionTile, an
   * auto-run intent). Read only by the tool loop's dedicated tile branch; the
   * generic write branch never reads them, so every other tool's
   * functionResponse is unchanged.
   */
  queuedNote?: string;
  queuedStatus?: string;
  /** Plain-text description sent to Gemini in the function declaration. Tell the model when to call this. */
  description: string;
  /**
   * Optional natural-language hints that disambiguate this tool from siblings.
   * Appended to `description` when emitting Gemini function declarations so the
   * model has explicit guidance for multi-intent messages. Per spec §5.2.
   */
  selectionHints?: string;
  /** Zod schema validating the function-call args. */
  schema: z.ZodTypeAny;
  /** Optional max latency for read tools. Default 3000ms. Ignored for write tools. */
  maxLatencyMs?: number;
  /**
   * Build a ToolIntent for write tools. Receives the validated args plus the
   * tool context (auth + Supabase client + tier). Required when kind='write'.
   *
   * MAY be async — returning `Promise<...>` lets a tool do server-side prep
   * (e.g. parse free-text via Gemini) before emitting the intent. Sync builders
   * just return the object directly; tool-loop awaits both shapes naturally.
   *
   * If the builder throws, tool-loop catches it and feeds an `intent_build_failed`
   * functionResponse back to the model so the conversation can recover.
   */
  intentBuilder?: (
    args: TArgs,
    ctx: ToolContext,
  ) =>
    | Promise<Omit<ToolIntent, "id" | "createdAt">>
    | Omit<ToolIntent, "id" | "createdAt">;
  /** Execute a read tool server-side. Receives validated args + context. Required when kind='read'. */
  handler?: (ctx: ToolContext, args: TArgs) => Promise<TResult>;
}
