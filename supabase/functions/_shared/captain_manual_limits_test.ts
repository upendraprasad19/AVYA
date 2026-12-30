// supabase/functions/_shared/captain_manual_limits_test.ts
//
// Part B (gemini3-limits-caching): the Captain manual's tier/limit facts are
// interpolated from _shared/ai_limits.ts, never typed, and never promise
// "unlimited". Also pins the two plain-words rules added after the Gemini 3 probe
// (tool names leaked into user text; "your plan is already built into the system").
//
// Run: deno test --no-check --allow-all --node-modules-dir=none
//      supabase/functions/_shared/captain_manual_limits_test.ts

import { assert, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { captainPrompt, CAPTAIN_MANUAL } from "./captain_manual.ts";
import {
  FREE_CART_AUDITOR_DAILY,
  FREE_CHAT_DAILY_CAP,
  FREE_SCAN_MEAL_DAILY,
  FREE_VISION_DAILY_CAP,
  PRO_CART_AUDITOR_DAILY,
  PRO_CHAT_DAILY_CAP,
  PRO_SCAN_MEAL_DAILY,
  PRO_VISION_DAILY_CAP,
} from "./ai_limits.ts";

Deno.test("manual states the chat and vision caps from ai_limits.ts", () => {
  assertStringIncludes(CAPTAIN_MANUAL, `Free tier: ${FREE_CHAT_DAILY_CAP} messages/day`);
  assertStringIncludes(CAPTAIN_MANUAL, `(${PRO_CHAT_DAILY_CAP} messages/day)`);
  // OI-593: the manual states the scan and cart allowances the APP shows (per feature), never the
  // combined server counter, which is their sum (also held by ai_message_limit_parity_test.dart).
  assertStringIncludes(
    CAPTAIN_MANUAL,
    `- Meal scans: free ${FREE_SCAN_MEAL_DAILY}/day, PRO ${PRO_SCAN_MEAL_DAILY}/day. Cart Auditor checks: free ${FREE_CART_AUDITOR_DAILY}/day, PRO ${PRO_CART_AUDITOR_DAILY}/day\n- Morning brief`,
  );
  assertStringIncludes(CAPTAIN_MANUAL, "- Meal scans: free 3/day, PRO 10/day. Cart Auditor checks: free 1/day, PRO 10/day\n");
  assert(!CAPTAIN_MANUAL.includes("combined"), "the combined-budget sentence is gone from the ON manual");
  assert(!CAPTAIN_MANUAL.includes("ONE daily budget"));
  assert(FREE_SCAN_MEAL_DAILY + FREE_CART_AUDITOR_DAILY === FREE_VISION_DAILY_CAP);
  assert(PRO_SCAN_MEAL_DAILY + PRO_CART_AUDITOR_DAILY === PRO_VISION_DAILY_CAP);
});

Deno.test("manual never offers 'unlimited' and no stale 10/day figure remains", () => {
  assert(!/Want unlimited/i.test(CAPTAIN_MANUAL), "the upsell line must be gone");
  assert(!/Unlimited AI messages/i.test(CAPTAIN_MANUAL));
  assert(!/messages\/day to AI coach, forever/.test(CAPTAIN_MANUAL.replace(`${FREE_CHAT_DAILY_CAP} messages/day`, "")),
    "only the interpolated free cap may precede 'messages/day to AI coach'");
  assert(!CAPTAIN_MANUAL.includes("Free tier: 10 messages"), "stale pre-Part-B free cap");
  assert(!CAPTAIN_MANUAL.includes("Scan-meal: 10/day"), "stale pre-Part-B scan cap");
});

Deno.test("the free AI has an end, and the coach says both halves of it", () => {
  assert(!/day to AI coach, forever/.test(CAPTAIN_MANUAL), "free AI is not forever");
  assertStringIncludes(CAPTAIN_MANUAL, "during the first 4 weeks of the plan");
  assertStringIncludes(CAPTAIN_MANUAL, "AFTER THOSE 4 WEEKS every AI feature is part of PRO");
  assertStringIncludes(CAPTAIN_MANUAL, "Free for good: workouts and their history, hold weeks, food search");
  assertStringIncludes(CAPTAIN_MANUAL, "named below is for those 4 weeks only");
  assertStringIncludes(CAPTAIN_MANUAL, "never name one");
});

Deno.test("a PRO user at the cap gets no upsell instruction", () => {
  assertStringIncludes(CAPTAIN_MANUAL, "When a PRO user hits the");
  assertStringIncludes(CAPTAIN_MANUAL, "resets at midnight IST. No upsell");
});

Deno.test("chat channel carries the plain-words rules", () => {
  const p = captainPrompt("chat");
  assertStringIncludes(p, "NEVER name an internal tool, function or data field to the user");
  assertStringIncludes(p, "already built into the system");
  assertStringIncludes(p, "point them to the Train tab");
});

// OI-348 Landing 3a (P1): phases do not stop at XII. The manual must not tell
// the coach they do, and the hold-week warning that follows the line stays.
Deno.test("manual says phases continue past XII, with no end point", () => {
  assert(!/II\s*[-–]\s*XII/.test(CAPTAIN_MANUAL), "stale 'Phases II–XII' wording");
  assert(!/2\s*[-–]\s*12/.test(CAPTAIN_MANUAL), "stale 'phases 2-12' wording");
  assertStringIncludes(
    CAPTAIN_MANUAL,
    "All phases after Phase I auto-generated, with no end point (free locks at Phase I after 4 weeks)",
  );
});
