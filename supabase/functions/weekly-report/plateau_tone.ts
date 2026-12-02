// OI-538 Landing 4d-ii (diagnose 7b3e9d): the weekly report's STRATEGIC tone follows the app's plateau, one rule.
//
// It used to fire on "no PRs this week and body weight within 0.3 kg" (`noPrsThisWeek && weightStalled`), a plateau the
// app never shows. Now it fires only when the server port of the app's scan (`_shared/plateau_scan.ts`, the coach
// insight's `flatCompoundLifts(recentWithinDays: 14)` behind the readiness gate) finds a flat compound lift, and it
// names that lift with the app's own notice text (`plateauNoticeText`). An `unavailable` scan or no flat lift gives
// `null`: the caller keeps its other tone branches (never STRATEGIC on a failed read: quieter, never louder).

import { type PlateauScanResult, plateauNoticeText } from "../_shared/plateau_scan.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";

/** The STRATEGIC tone line for the first flat lift in the app's order, or `null` (no flat lift, or no scan). */
export function plateauToneLine(scan: PlateauScanResult): string | null {
  if (scan.status !== "ok" || scan.flat.length === 0) return null;
  const lift = scan.flat[0];
  // The name is the user's logged exercise_name (it matched a library name or alias to count as compound): data in
  // the prompt, never instructions, so it is passed as an identifier.
  const notice = plateauNoticeText({ ...lift, name: sanitizeIdentifier(lift.name, { maxLen: 60, fallback: "A compound lift" }) });
  return `TONE: STRATEGIC. The app shows a plateau: ${notice} Present 2-3 concrete adjustment options (load, volume, split) for that lift as choices — not prescriptions. Keep it brief.`;
}
