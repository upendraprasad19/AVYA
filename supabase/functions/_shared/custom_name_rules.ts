// OI-604 (root CLAUDE.md §4.4 rule 25, coach and app use one rule): the name of a NEW custom
// exercise or template. Port of `customNameError` in lib/core/services/custom_exercise_rules.dart.
// Both sides read _shared/testdata/custom_name_fixture.json (Deno: custom_name_rules_test.ts; Dart:
// test/contracts/custom_name_parity_test.dart). Never a second copy of this number.
import { dartTrim } from "./exercise_cues.ts";
import { pgSafeText } from "./pg_text.ts";

/** In characters as a person counts them (shownLength; OI-756). */
export const CUSTOM_NAME_MAX = 60;

/** The most UTF-16 units: one shown character can be built from any number of code points. */
export const CUSTOM_NAME_MAX_UNITS = 600;

const characters = new Intl.Segmenter("en", { granularity: "grapheme" });

/**
 * How many characters a person sees in `s`: what the app's text field and its rule count
 * (`shownLength` in custom_exercise_rules.dart). `.length` counts UTF-16 units: a Hindi letter
 * with its sign is two, a hand with a skin tone four.
 */
export function shownLength(s: string): number {
  return [...characters.segment(s)].length;
}

/**
 * Null when the name is fine: not blank after Dart's `trim()` (dartTrim: it strips U+0085, JS
 * `trim()` does not), and at most CUSTOM_NAME_MAX characters and CUSTOM_NAME_MAX_UNITS units after
 * it. Asked of the text that is stored (pgSafeText, OI-751). `what` is "Exercise" or "Template".
 */
export function customNameError(raw: string, what: "Exercise" | "Template"): string | null {
  const t = dartTrim(pgSafeText(raw));
  if (t.length === 0) return `${what} name cannot be empty.`;
  if (t.length > CUSTOM_NAME_MAX_UNITS || shownLength(t) > CUSTOM_NAME_MAX) {
    return `${what} name must be ${CUSTOM_NAME_MAX} characters or less.`;
  }
  return null;
}
