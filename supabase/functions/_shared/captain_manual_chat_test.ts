// Deno tests for the chat-channel suffix of the Captain's Manual
// (A-batch, ai-coach-ux-tool-integrity spec 2026-09-18, founder obs 1).
// Run: deno test --allow-all supabase/functions/_shared/captain_manual_chat_test.ts
//
// Pins two instruction families the client cannot enforce:
//   1. REPLY LENGTH — the chat channel previously had NO cap (morning/
//      weekly/proactive all did), so replies ran long, especially on photo
//      turns.
//   2. ANTI-INTERROGATION — the model must resolve names→IDs from its own
//      snapshot and never demand "exercises, sets, reps" checklists
//      (founder screenshot 2026-09-18).
// The other channels' caps must remain UNCHANGED (guard against the suffix
// being dropped or overwritten).

import {
  assert,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { captainManual, captainPrompt, type CoachChannel } from "./captain_manual.ts";

// OI-538 Landing 3d-v: every assertion reads the SUFFIX only. The manual
// itself carries an exercise-name rule, so a whole-prompt check is blind to
// the suffix's own line. (Run with DISABLE_COACH_PARITY_TEXT_RULES unset.)
const suffix = (c: CoachChannel) => captainPrompt(c).slice(captainManual().length);

Deno.test("chat channel carries hard reply-length rules; the photo line is gone (3d-v)", () => {
  const s = suffix("chat");
  assertStringIncludes(s, "100 words or fewer");
  assertStringIncludes(s, "Bullets over paragraphs");
  // Photo turns go through ai-media-proxy, which never reads the manual; the
  // 60-word rule lives in its lead (media_reply_lead.ts).
  assert(!s.includes("60 words or fewer"), "the photo line could never apply here");
  assert(!s.includes("photo"));
});

Deno.test("chat channel carries anti-interrogation rules", () => {
  const s = suffix("chat");
  assertStringIncludes(s, "NEVER ask the user for exercise IDs");
  assertStringIncludes(s, "ONE short question");
  // OI-538 3d-iii B-pass (A4): names, not ids. The suffix's own wording (the
  // manual says "Exercise names: use them exactly ..."), a suffix-only marker.
  assertStringIncludes(s, "Use exercise names exactly as the snapshot shows them");
  assert(!captainManual().includes("Use exercise names exactly as the snapshot shows them"),
    "the marker must be the suffix's own, or this test is blind");
});

Deno.test("other channels keep their own caps (no regression)", () => {
  assertStringIncludes(captainPrompt("morning"), "under 80 words");
  assertStringIncludes(captainPrompt("proactive"), "under 60 words");
  assertStringIncludes(captainPrompt("weekly"), "3 wins, 1 friction");
  for (const c of ["morning", "weekly", "proactive"] as const) {
    assert(!suffix(c).includes("NEVER ask the user for exercise IDs"),
      "chat-specific rules must not leak into other channels");
    assert(!suffix(c).includes("Use exercise names exactly as the snapshot shows them"), c);
  }
});
