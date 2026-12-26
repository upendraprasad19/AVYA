// supabase/functions/_shared/request_replay.ts
//
// OI-428 (plan docs/plans/ai-gateway-retry-no-double-spend.md, 3.3; diagnose
// 5b1e0a). The server half of "a gateway error after the handler ran no longer
// spends a second daily unit".
//
// The app sends ONE `client_request_id` per tap (a body field, `req_` + 20
// lowercase hex) on every send of that tap, for the three request types that
// spend a unit per INSERT: `food_text_analysis`, `scan_meal`, `cart_auditor`.
// The unit is spent by the BEFORE INSERT trigger of the reservation row, so the
// whole design is: a re-send of the same tap must never INSERT again. This file
// decides, from the rows already stored for that id, what the handler does:
//
//   fresh        no row: reserve as today (the INSERT carries the id)
//   replay       a finished success: return the stored bytes, no unit
//   in_progress  the first run is still working: no new row
//   refused      anything else (a failure stamp, an input that differs, an
//                unreadable stored body, a stale pending row): no new row
//
// Everything here is pure but for the injected `inputHash` (async) and never
// throws. The ONE query and the INSERT/UPDATE helpers that name the new column
// live in `request_replay_db.ts` (they land with the migration that adds it).
//
// Cost control for honest clients, NOT a security boundary: a client can send
// one id on two channels or forge its own row. Rows of another user or channel
// are dropped here as defence in depth (the query also filters).

/** The only shape the server accepts; anything else is "no id" (today's path). */
export const REQUEST_ID_PATTERN = /^req_[0-9a-f]{20}$/;

/**
 * How long a `pending` row counts as "the first run is still working". The
 * worst-case handler is under 20 s + 0.7 s + 2 x timeoutMs (the 20 s retry
 * deadline in geminiChat is checked only after a pass ends): about 51 s food,
 * 61 s scan, 71 s cart. `request_replay_test.ts` derives that bound from the
 * three `timeoutMs` literals in `ai-proxy/index.ts` and fails when this window
 * no longer covers twice the largest. Same figure as the chat precedent
 * (`KEYED_PENDING_STALE_MS`, `_shared/chat_dedup.ts`).
 */
export const IN_PROGRESS_MS = 150_000;

export function parseRequestId(raw: unknown): string | null {
  return typeof raw === "string" && REQUEST_ID_PATTERN.test(raw) ? raw : null;
}

/** The fields of an `ai_coach_interactions` row this resolver reads. */
export interface ReplayRow {
  user_id?: string | null;
  channel?: string | null;
  model_used?: string | null;
  replay_body?: string | null;
  created_at?: string | null;
}

export type ReplayVerdict =
  | { kind: "fresh" }
  | { kind: "replay"; body: string }
  | { kind: "in_progress" }
  | { kind: "refused" };

export interface ResolveArgs {
  channel: string;
  userId: string;
  rows: readonly ReplayRow[] | null | undefined;
  nowMs: number;
  /** The hash of the FULL input of THIS request (see foodInputHash / imageInputHash). */
  inputHash: () => Promise<string>;
}

/** `{h, b}`: the input hash and the exact response text of the first run. */
export function makeEnvelope(hash: string, body: string): string {
  return JSON.stringify({ h: hash, b: body });
}

function readEnvelope(raw: unknown): { h: string; b: string } | null {
  if (typeof raw !== "string" || raw.length === 0) return null;
  try {
    const o = JSON.parse(raw);
    if (o && typeof o === "object" && typeof o.h === "string" && typeof o.b === "string" && o.b.length > 0) {
      return { h: o.h, b: o.b };
    }
  } catch (_) {
    // unreadable
  }
  return null;
}

/** A success label is a real model label: never `pending`, never `failed*`. */
function isSuccessLabel(m: unknown): boolean {
  return typeof m === "string" && m !== "" && m !== "pending" && !/^failed/.test(m);
}

function createdMs(r: ReplayRow): number {
  const t = typeof r.created_at === "string" ? Date.parse(r.created_at) : NaN;
  return Number.isNaN(t) ? Number.NEGATIVE_INFINITY : t;
}

export async function resolveRequestReplay(a: ResolveArgs): Promise<ReplayVerdict> {
  try {
    const mine = (a.rows ?? []).filter(
      (r) => r && r.user_id === a.userId && r.channel === a.channel,
    );
    if (mine.length === 0) return { kind: "fresh" };
    // Newest first, whatever order the query used.
    const row = [...mine].sort((x, y) => createdMs(y) - createdMs(x))[0];

    if (row.model_used === "pending") {
      const ms = createdMs(row);
      if (!Number.isFinite(ms)) return { kind: "refused" };
      return a.nowMs - ms < IN_PROGRESS_MS ? { kind: "in_progress" } : { kind: "refused" };
    }
    if (!isSuccessLabel(row.model_used)) return { kind: "refused" };

    const env = readEnvelope(row.replay_body);
    if (!env) return { kind: "refused" };
    let hash: string;
    try {
      hash = await a.inputHash();
    } catch (_) {
      return { kind: "refused" }; // never `fresh`: that would spend a second unit
    }
    return hash === env.h ? { kind: "replay", body: env.b } : { kind: "refused" };
  } catch (_) {
    return { kind: "refused" };
  }
}

export async function sha256Hex(text: string): Promise<string> {
  const bytes = new TextEncoder().encode(text);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

/** Food: the FULL typed text and the saved-foods flag (not the 500-char `user_message`). */
export function foodInputHash(text: string, useSavedFoods: unknown): Promise<string> {
  return sha256Hex(`food\n${useSavedFoods === true ? "1" : "0"}\n${text}`);
}

/** Scan and cart: the image string as sent. */
export function imageInputHash(image: string): Promise<string> {
  return sha256Hex(`img\n${image}`);
}

/** The answers. `in_progress` and `refused` are 409 so no screen counts them as
 * an outage and the client's re-send rule never re-sends them. */
export const REPLAY_CONFLICT = {
  in_progress: { error: "Request in progress", code: "in_progress" },
  refused: { error: "Request not available", code: "refused" },
} as const;
