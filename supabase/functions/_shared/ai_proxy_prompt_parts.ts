// The fixed prompt parts ai-proxy appends after the coach's system prompt.
// OI-538 Landing 3d-iii commit 1 moved the anti-fabrication rule here
// unchanged from ai-proxy/index.ts (Bug C, APK Test #3, 2026-04-26), so a test
// reads the text without booting the function. Commit 2: the rule names the
// snapshot keys the app really sends ("recent_logs" was never built); the
// pre-3d-iii text is ANTI_FABRICATION_RULE_OLD in parity_text_legacy.ts,
// served when DISABLE_COACH_PARITY_TEXT_RULES is exactly "true"
// (testdata/parity_texts_pre_3d_iii.json holds it as captured at the base).

import { ANTI_FABRICATION_RULE_OLD } from "./parity_text_legacy.ts";
import { captainManual, captainPrompt } from "./captain_manual.ts";

/**
 * OI-538 Landing 3d-v: ai-proxy's first prompt part. `off` true = the manual
 * alone, as before 3d-v; false = the manual plus captainPrompt("chat")'s
 * suffix (founder observation 1, 2026-09-18: written then, never wired).
 * ai-proxy passes `chatSuffixOff || !isChatChannel` (DISABLE_COACH_CHAT_SUFFIX
 * exactly "true", or a non-chat type; today every non-chat type returns
 * before the prompt is built, so the channel term is a guard, source-pinned).
 */
export function chatPromptHead(off: boolean): string {
  return off ? captainManual() : captainPrompt("chat");
}

/**
 * The anti-fabrication rule (Bug C: "100% skip Monday workouts").
 * `parityTextRules` false = the pre-3d-iii text byte for byte.
 */
export function antiFabricationRule(parityTextRules: boolean): string {
  if (!parityTextRules) return ANTI_FABRICATION_RULE_OLD;
  return `
IMPORTANT — Anti-fabrication rule:
Do NOT invent statistics. NEVER cite percentages, averages, frequencies,
or trends about the user's missed workouts, skipped days, attendance
patterns, or behavior unless the snapshot's "today_workout",
"yesterday_workout", "this_week_workouts", "coach_notices",
"nutrition_trend_7d", or "meals_today" actually contains data supporting
that claim. If asked about behavior with insufficient data, say so
honestly: "I don't have enough data on your Monday pattern yet" — never
make up a number.
`;
}
