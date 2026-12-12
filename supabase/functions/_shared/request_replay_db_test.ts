// Deno tests for _shared/request_replay_db.ts (OI-428, diagnose 5b1e0a).
// The query shape, the failure direction (a failed lookup is "no id", never a replay),
// the two error classifiers and the two answers. The decision itself is
// request_replay_test.ts; the placement in ai-proxy is a source pin
// (test/contracts/ai_request_replay_wiring_test.dart); the unit accounting is the
// docker harness test/sql/ai_request_replay_local.sh.
//
// Mutants (each reddens a test): the user filter dropped; the channel filter dropped; an
// error read as "no rows" instead of failed; a 42703 on another column read as a missing
// request-id column; 23505 not recognised; the replay answer not byte-identical.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/request_replay_db_test.ts

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  answerFor,
  conflictResponse,
  isDuplicateRequestError,
  isRequestIdColumnMissing,
  isRequestReplayEnabled,
  lookupRequestRows,
  replayResponse,
} from "./request_replay_db.ts";

type Call = { method: string; args: unknown[] };

function fakeDb(result: { data?: unknown; error?: unknown }, throws = false) {
  const calls: Call[] = [];
  const chain: Record<string, unknown> = {};
  for (const m of ["select", "eq", "order", "limit"]) {
    chain[m] = (...args: unknown[]) => {
      calls.push({ method: m, args });
      if (m === "limit") {
        if (throws) throw new Error("boom");
        return Promise.resolve({ data: result.data ?? null, error: result.error ?? null });
      }
      return chain;
    };
  }
  return { db: { from: (t: string) => { calls.push({ method: "from", args: [t] }); return chain; } }, calls };
}

Deno.test("lookup filters user, channel and id, newest first, at most 5", async () => {
  const rows = [{ user_id: "u", channel: "scan_meal", model_used: "x", replay_body: null, created_at: "t" }];
  const { db, calls } = fakeDb({ data: rows });
  const out = await lookupRequestRows(db, "u", "scan_meal", "req_0123456789abcdef0123");
  assertEquals(out, { rows, failed: false });
  const eqs = calls.filter((c) => c.method === "eq").map((c) => `${c.args[0]}=${c.args[1]}`);
  assertEquals(eqs, ["user_id=u", "channel=scan_meal", "client_request_id=req_0123456789abcdef0123"]);
  assertEquals(calls.find((c) => c.method === "from")!.args, ["ai_coach_interactions"]);
  assertEquals(calls.find((c) => c.method === "order")!.args[1], { ascending: false });
  assertEquals(calls.find((c) => c.method === "limit")!.args, [5]);
});

Deno.test("a lookup error or throw is FAILED (behave as no id), never an empty answer", async () => {
  const a = await lookupRequestRows(fakeDb({ error: { message: "x" } }).db, "u", "c", "i");
  assertEquals(a, { rows: null, failed: true });
  const b = await lookupRequestRows(fakeDb({}, true).db, "u", "c", "i");
  assertEquals(b, { rows: null, failed: true });
  const c = await lookupRequestRows(fakeDb({ data: null }).db, "u", "c", "i");
  assertEquals(c, { rows: [], failed: false });
});

Deno.test("23505 and the index name are a duplicate; nothing else is", () => {
  assert(isDuplicateRequestError({ code: "23505", message: "duplicate key", details: "Key (user_id, channel, client_request_id)=(u, scan_meal, req_x) already exists." }));
  assert(!isDuplicateRequestError({ code: "23505", message: 'duplicate key value violates unique constraint "idx_other"', details: "Key (user_id, client_key)=(u, coach_1) already exists." }));
  assert(!isDuplicateRequestError({ code: "23505", message: "duplicate key" }));
  assert(isDuplicateRequestError({ message: 'violates unique constraint "uq_ai_coach_interactions_user_channel_request"' }));
  assert(!isDuplicateRequestError({ code: "P0001", message: "food_text_daily_limit_reached" }));
  assert(!isDuplicateRequestError({ code: "23514", message: "client_request_id format" }));
  assert(!isDuplicateRequestError(null));
});

Deno.test("a missing request-id column is PGRST204/42703 AND names the column", () => {
  assert(isRequestIdColumnMissing({ code: "PGRST204", message: "Could not find the 'client_request_id' column of 'ai_coach_interactions'" }));
  assert(isRequestIdColumnMissing({ code: "42703", message: 'column "client_request_id" does not exist' }));
  assert(!isRequestIdColumnMissing({ code: "42703", message: 'column "other" does not exist' }));
  assert(!isRequestIdColumnMissing({ code: "PGRST204", message: "Could not find the 'replay_body' column" }));
  assert(!isRequestIdColumnMissing({ code: "23505", message: "client_request_id" }));
  assert(!isRequestIdColumnMissing(undefined));
});

Deno.test("replay is the stored bytes with 200; conflicts are 409 with their code", async () => {
  const h = { "Access-Control-Allow-Origin": "*" };
  const stored = '{"meal_name":"Thali","items":[]}';
  const r = replayResponse(stored, h);
  assertEquals(r.status, 200);
  assertEquals(await r.text(), stored);
  assertEquals(r.headers.get("Content-Type"), "application/json");
  assertEquals(r.headers.get("Access-Control-Allow-Origin"), "*");
  for (const k of ["in_progress", "refused"] as const) {
    const c = conflictResponse(k, h);
    assertEquals(c.status, 409);
    const j = await c.json();
    assertEquals(j.code, k);
    assertEquals(typeof j.error, "string");
  }
});

Deno.test("answerFor: replay, refused and in_progress answer; fresh does not", async () => {
  const h = {};
  assertEquals((await answerFor({ kind: "replay", body: "B" }, h)!.text()), "B");
  assertEquals(answerFor({ kind: "refused" }, h)!.status, 409);
  assertEquals(answerFor({ kind: "in_progress" }, h)!.status, 409);
  assertEquals(answerFor({ kind: "fresh" }, h), null);
});

Deno.test("the switch is exactly the string true, default off", () => {
  const prev = Deno.env.get("ENABLE_REQUEST_REPLAY");
  try {
    Deno.env.delete("ENABLE_REQUEST_REPLAY");
    assertEquals(isRequestReplayEnabled(), false);
    for (const v of ["TRUE", "1", "yes", " true", ""]) {
      Deno.env.set("ENABLE_REQUEST_REPLAY", v);
      assertEquals(isRequestReplayEnabled(), false, v);
    }
    Deno.env.set("ENABLE_REQUEST_REPLAY", "true");
    assertEquals(isRequestReplayEnabled(), true);
  } finally {
    if (prev === undefined) Deno.env.delete("ENABLE_REQUEST_REPLAY");
    else Deno.env.set("ENABLE_REQUEST_REPLAY", prev);
  }
});
