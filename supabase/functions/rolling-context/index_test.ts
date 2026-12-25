// supabase/functions/rolling-context/index_test.ts
//
// OI-238 (sibling of A5/OI-226, f7a2c9) — rolling-context's summarizeMessages()
// had no reportGeminiExhaustion wiring: `lastError` was never destructured,
// and the function didn't even receive a Supabase client, so an alert was
// structurally impossible on a total Gemini exhaustion.
//
// This is the one CRON-dispatched call site among the 5 OI-238 functions —
// it runs nightly inside a per-user loop, so it deliberately uses its OWN
// dedup source ("rolling_context_gemini_exhausted"), NOT the shared
// "ai_proxy_gemini_exhausted" source the other 4 (live, user-invoked) sites
// reuse — see the code comment at the call site for the full reasoning
// (a burst of per-user failures in one nightly run must not suppress a
// same-day LIVE ai-proxy alert to "warn" for the rest of that source's
// 30-minute dedup window).
//
// Since AS6b-2a (2026-12-24) index.ts serves only under `import.meta.main`, and
// archive_user_test.ts runs one user's whole night through archiveUser, the
// alert included ("an outage raises the alert ...": source, endpoint, status,
// message, and none for a refusal). The greps that stood here pinned its text.
//
// Run:
//   deno test --no-check --allow-all --node-modules-dir=none supabase/functions/rolling-context/

import { assert } from "https://deno.land/std@0.224.0/assert/mod.ts";

const source = Deno.readTextFileSync(
  new URL("./index.ts", import.meta.url),
);

Deno.test("rolling-context imports reportGeminiExhaustion", () => {
  assert(
    source.includes(
      'import { reportGeminiExhaustion } from "../_shared/gemini_failure_alert.ts";',
    ),
    "index.ts must import reportGeminiExhaustion",
  );
});
