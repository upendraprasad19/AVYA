// Deno tests for _shared/request_replay.ts (OI-428, plan
// docs/plans/ai-gateway-retry-no-double-spend.md 3.3 and 3.7; diagnose 5b1e0a).
// The behavioural proof that a re-send of one tap never reserves a second unit
// is the resolver table below plus the counted-INSERT test in
// request_replay_db_test.ts; index.ts cannot be imported, so its placement is a
// source pin (test/contracts/ai_request_replay_wiring_test.dart).
//
// Mutants (each reddens a test): `failed*` read as success; a pending row of any
// age read as in progress; the user or channel filter dropped; the hash compare
// dropped; a hash failure read as fresh; a body with an `error` key refused;
// the window not covering the worst-case handler.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/request_replay_test.ts

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  foodInputHash,
  imageInputHash,
  IN_PROGRESS_MS,
  makeEnvelope,
  parseRequestId,
  type ReplayRow,
  resolveRequestReplay,
  sha256Hex,
} from "./request_replay.ts";

const NOW = Date.parse("2026-12-06T10:00:00.000Z");
const ago = (ms: number) => new Date(NOW - ms).toISOString();
const USER = "user-a";
const CH = "scan_meal";
const BODY = '{"meal_name":"Thali","items":[]}';

function ok(hash: string, over: Partial<ReplayRow> = {}): ReplayRow {
  return {
    user_id: USER,
    channel: CH,
    model_used: "Gemini 3.1 Flash Lite",
    replay_body: makeEnvelope(hash, BODY),
    created_at: ago(5_000),
    ...over,
  };
}
const run = (rows: ReplayRow[] | null | undefined, hash = "h1", over: { channel?: string; userId?: string } = {}) =>
  resolveRequestReplay({
    channel: over.channel ?? CH,
    userId: over.userId ?? USER,
    rows,
    nowMs: NOW,
    inputHash: () => Promise.resolve(hash),
  });

Deno.test("parseRequestId: only req_ + 20 lowercase hex", () => {
  assertEquals(parseRequestId("req_0123456789abcdef0123"), "req_0123456789abcdef0123");
  for (const bad of [
    "req_0123456789abcdef012",
    "req_0123456789abcdef01234",
    "req_0123456789ABCDEF0123",
    "rid_0123456789abcdef0123",
    "coach_1763000000000",
    " req_0123456789abcdef0123",
    "",
    null,
    undefined,
    5,
    {},
  ]) {
    assertEquals(parseRequestId(bad), null, String(bad));
  }
});

Deno.test("no rows, null, undefined, and rows of another user or channel are fresh", async () => {
  assertEquals((await run([])).kind, "fresh");
  assertEquals((await run(null)).kind, "fresh");
  assertEquals((await run(undefined)).kind, "fresh");
  assertEquals((await run([ok("h1", { user_id: "user-b" })])).kind, "fresh");
  assertEquals((await run([ok("h1", { channel: "cart_auditor" })])).kind, "fresh");
  assertEquals((await run([ok("h1", { user_id: null })])).kind, "fresh");
});

Deno.test("a finished success with the same input replays the stored bytes", async () => {
  const v = await run([ok("h1")]);
  assertEquals(v, { kind: "replay", body: BODY });
});

Deno.test("a success whose input differs is refused (a reused id never serves another input)", async () => {
  assertEquals((await run([ok("h1")], "OTHER")).kind, "refused");
});

Deno.test("an inputHash failure with a candidate row is refused, never fresh", async () => {
  const v = await resolveRequestReplay({
    channel: CH,
    userId: USER,
    rows: [ok("h1")],
    nowMs: NOW,
    inputHash: () => Promise.reject(new Error("digest failed")),
  });
  assertEquals(v.kind, "refused");
});

Deno.test("a legitimate answer with an `error` key or a non-object body replays", async () => {
  for (const body of ['{"error":"no food detected"}', "[1,2]", "null", '"text"']) {
    const v = await run([ok("h1", { replay_body: makeEnvelope("h1", body) })]);
    assertEquals(v, { kind: "replay", body });
  }
});

Deno.test("every failure stamp, the sentinel, an empty or null label is refused", async () => {
  for (const m of ["failed_gemini", "failed_parse", "failed", "failedX", "", null, undefined]) {
    assertEquals((await run([ok("h1", { model_used: m as string | null })])).kind, "refused", String(m));
  }
});

Deno.test("an unreadable or missing stored body is refused", async () => {
  for (const b of [null, undefined, "", "not json", "{}", '{"h":"h1"}', '{"h":"h1","b":""}', '{"h":5,"b":"x"}', "[1]"]) {
    assertEquals((await run([ok("h1", { replay_body: b as string | null })])).kind, "refused", String(b));
  }
});

Deno.test("pending: in progress below the window, refused from it on", async () => {
  const pending = (ms: number) => ok("h1", { model_used: "pending", replay_body: null, created_at: ago(ms) });
  assertEquals((await run([pending(0)])).kind, "in_progress");
  assertEquals((await run([pending(IN_PROGRESS_MS - 1)])).kind, "in_progress");
  assertEquals((await run([pending(IN_PROGRESS_MS)])).kind, "refused");
  assertEquals((await run([pending(IN_PROGRESS_MS + 60_000)])).kind, "refused");
  assertEquals((await run([ok("h1", { model_used: "pending", created_at: null })])).kind, "refused");
  assertEquals((await run([ok("h1", { model_used: "pending", created_at: "garbage" })])).kind, "refused");
});

Deno.test("the NEWEST row decides, whatever order the rows come in", async () => {
  const older = ok("h1", { model_used: "failed_gemini", created_at: ago(60_000) });
  const newer = ok("h1", { created_at: ago(1_000) });
  assertEquals((await run([older, newer])).kind, "replay");
  assertEquals((await run([newer, older])).kind, "replay");
  const newerFail = ok("h1", { model_used: "failed_parse", created_at: ago(1_000) });
  const olderOk = ok("h1", { created_at: ago(60_000) });
  assertEquals((await run([olderOk, newerFail])).kind, "refused");
});

Deno.test("hashes: sha256 hex, food binds text AND the flag, image is its own namespace", async () => {
  assertEquals(
    await sha256Hex("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  );
  const a = await foodInputHash("dal and rice", true);
  assert(a !== await foodInputHash("dal and rice ", true), "a different text hashes differently");
  assert(a !== await foodInputHash("dal and rice", false), "the saved-foods flag is part of the input");
  assert(a !== await foodInputHash("dal and rice", "true"), "strictly boolean true");
  assert(await foodInputHash("x", true) !== await imageInputHash("x"), "namespaces do not collide");
  assertEquals(await imageInputHash("AAAA"), await imageInputHash("AAAA"));
});

Deno.test("IN_PROGRESS_MS covers twice the worst-case handler derived from index.ts", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  const lits = [...src.matchAll(/timeoutMs:\s*([0-9_]+)/g)].map((m) => Number(m[1].replace(/_/g, "")));
  // food 15 s, scan 20 s, cart 25 s: the three branches this window serves. A
  // fourth literal (or a missing one) means the shape changed: read it again.
  assertEquals(lits.length, 3, `expected the three timeoutMs literals, found ${JSON.stringify(lits)}`);
  const worst = 20_000 + 700 + 2 * Math.max(...lits);
  assert(
    IN_PROGRESS_MS >= 2 * worst,
    `IN_PROGRESS_MS ${IN_PROGRESS_MS} must cover twice the worst-case handler ${worst}`,
  );
});
