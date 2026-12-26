// OI-538 Landing 4d-ii (diagnose 7b3e9d): the weekly report's STRATEGIC tone follows the app's plateau, one rule.
//
// It used to fire on "no PRs this week and body weight within 0.3 kg" (`noPrsThisWeek && weightStalled`), a plateau the
// app never shows. Now it fires only when the server port of the app's scan (`_shared/plateau_scan.ts`, the coach
// insight's `flatCompoundLifts(recentWithinDays: 14)` behind the readiness gate) finds a flat compound lift, and it
// names that lift with the app's own notice text (`plateauNoticeText`). An `unavailable` scan or no flat lift gives
// `null`: the caller keeps its other tone branches (never STRATEGIC on a failed read: quieter, never louder).

import { type PlateauScanResult, plateauNoticeText } from "../_shared/plateau_scan.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";

export const TONE_CEREMONIAL =
  "TONE: CEREMONIAL. User earned a rank promotion this week. Acknowledge it in one line before the closing. Brief but distinguished — this is a milestone.";
export const TONE_MIRROR =
  "TONE: MIRROR. Adherence is below 80%. State the count plainly. No comfort. No soft-peddling. Ask one pointed question at the close: why the gap.";
export const TONE_BRIEFING = "TONE: BRIEFING (default). Standard weekly debrief. Specific numbers, no filler.";

/**
 * The report's tone, in order: CEREMONIAL (a promotion this week), MIRROR (the app's adherence under 80 %), STRATEGIC (the app's
 * plateau), else BRIEFING. `plateauTone` is called only when the first two do not apply, so the scan's reads run only
 * when their answer can be used (B-pass 4d-ii seat A F3).
 */
export async function toneInstructionFor(
  input: { hadRankPromotion: boolean; adherencePct: number | null; plateauTone: () => Promise<string | null> },
): Promise<string> {
  if (input.hadRankPromotion) return TONE_CEREMONIAL;
  // OI-592: `null` (nothing planned in the window, or adherence unavailable) is never MIRROR: no count to state.
  if (input.adherencePct !== null && input.adherencePct < 80) return TONE_MIRROR;
  try {
    return (await input.plateauTone()) ?? TONE_BRIEFING;
  } catch (e) {
    // A throw in the scan never aborts the report: the default tone, quieter (fix-round seat P3).
    console.warn(`[weekly-report] plateau tone failed: ${e instanceof Error ? e.name : "error"}`);
    return TONE_BRIEFING;
  }
}

/** The STRATEGIC tone line for the first flat lift in the app's order, or `null` (no flat lift, or no scan). */
export function plateauToneLine(scan: PlateauScanResult): string | null {
  if (scan.status !== "ok" || scan.flat.length === 0) return null;
  const lift = scan.flat[0];
  // The name is the user's logged exercise_name (it matched a library name or alias to count as compound): data in
  // the prompt, never instructions, so it is passed as an identifier.
  const notice = plateauNoticeText({ ...lift, name: sanitizeIdentifier(lift.name, { maxLen: 60, fallback: "A compound lift" }) });
  return `TONE: STRATEGIC. The app shows a plateau: ${notice} Present 2-3 concrete adjustment options (load, volume, split) for that lift as choices — not prescriptions. Keep it brief.`;
}
