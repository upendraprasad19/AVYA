// OI-604 (root CLAUDE.md §4.4 rule 25, coach and app use one rule): the name of a NEW custom
// exercise or template. Port of `customNameError` in lib/core/services/custom_exercise_rules.dart.
// Both sides read _shared/testdata/custom_name_fixture.json (Deno: custom_name_rules_test.ts; Dart:
// test/contracts/custom_name_parity_test.dart). Never a second copy of this number.
import { dartTrim } from "./exercise_cues.ts";
import { pgSafeText } from "./pg_text.ts";

export const CUSTOM_NAME_MAX = 60;

/**
 * Null when the name is fine: not blank after Dart's `trim()` (dartTrim: it strips U+0085, JS
 * `trim()` does not), and at most CUSTOM_NAME_MAX UTF-16 units after it (Dart `String.length` and
 * JS `.length` count the same units). Asked of the text that is stored (pgSafeText, OI-751). `what` is "Exercise" or "Template".
 */
export function customNameError(raw: string, what: "Exercise" | "Template"): string | null {
  const t = dartTrim(pgSafeText(raw));
  if (t.length === 0) return `${what} name cannot be empty.`;
  if (t.length > CUSTOM_NAME_MAX) return `${what} name must be ${CUSTOM_NAME_MAX} characters or less.`;
  return null;
}
