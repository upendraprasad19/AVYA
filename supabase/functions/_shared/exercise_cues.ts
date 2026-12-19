/**
 * The app's ONE parser of an exercise-library row's coaching fields, ported for the server (OI-538 Landing 4e-iii;
 * plan docs/plans/2026-12-01-coach-parity-l4.md "4e-iii normative spec"; founder ruling (c): one rule for the coach and
 * the app). App: `exerciseCuesOf` (lib/shared/widgets/exercise_plate/exercise_cues.dart), read by the active-workout
 * FORM & CUES panel, the plate sheet and the logging viewer:
 *   - cues: `coaching_cues` items (each via toString), split on ';', trimmed, blanks dropped; a non-list = none;
 *   - mistakes: `common_mistakes` items the same way, NOT split;
 *   - breathing: `breathing_cue` when a non-blank String (trimmed), dropped when it is a bare number;
 *   - warm-up: `warmup_protocol` when a non-blank String (trimmed).
 * Fixture shared with the Dart test: `_shared/testdata/exercise_cues_fixture.json`.
 */

export interface ExerciseCues {
  cues: string[];
  mistakes: string[];
  breathing: string | null;
  warmup: string | null;
}

const NUMERIC_ONLY = /^\d+(\.\d+)?$/;

/**
 * Dart's `toString()` for the values `jsonDecode` yields: a List prints `[a, b]`, a Map `{k: v}` (no quotes),
 * recursively. Stated divergences, all for a NON-STRING list item (none exist live: every cue and mistake item is a
 * string, measured 2026-12-04): a whole-number double (`1.0`) prints `1.0` in Dart, but JSON.parse cannot tell it from
 * the int `1`, so the port prints `1`; `-0.0` prints `0`; a large double prints in JS's form, not Dart's; a Map's
 * integer-like keys print in ascending order (JS object order), Dart keeps insertion order.
 */
function dartToString(v: unknown): string {
  if (v === null || v === undefined) return "null";
  if (typeof v === "string") return v;
  if (typeof v === "number" || typeof v === "boolean") return String(v);
  if (Array.isArray(v)) return `[${v.map(dartToString).join(", ")}]`;
  if (typeof v === "object") {
    return `{${Object.entries(v as Record<string, unknown>).map(([k, x]) => `${k}: ${dartToString(x)}`).join(", ")}}`;
  }
  return String(v);
}

/** U+0085 (NEL): Dart's `String.trim()` strips it, JS `trim()` does not; every other whitespace both strip alike. */
const NEL = String.fromCharCode(0x85);

/** Dart's `String.trim()`. */
export function dartTrim(s: string): string {
  let start = 0;
  let end = s.length;
  const ws = (ch: string) => ch === NEL || ch.trim() === "";
  while (start < end && ws(s[start])) start++;
  while (end > start && ws(s[end - 1])) end--;
  return s.slice(start, end);
}

function stringList(v: unknown, splitOnSemicolon: boolean): string[] {
  if (!Array.isArray(v)) return [];
  return v
    .flatMap((e) => splitOnSemicolon ? dartToString(e).split(";") : [dartToString(e)])
    .map(dartTrim)
    .filter((s) => s.length > 0);
}

function cleanString(v: unknown): string | null {
  const s = typeof v === "string" ? dartTrim(v) : "";
  return s.length === 0 ? null : s;
}

/** The app's `ExerciseCues.isEmpty`: nothing to show (the panel renders no heading). */
export function isEmptyCues(c: ExerciseCues): boolean {
  return c.cues.length === 0 && c.mistakes.length === 0 && c.breathing === null && c.warmup === null;
}

/** Port of `exerciseCuesOf`. Pure and total. */
export function exerciseCuesOf(row: Record<string, unknown> | null | undefined): ExerciseCues {
  if (!row) return { cues: [], mistakes: [], breathing: null, warmup: null };
  const breathing = cleanString(row.breathing_cue);
  return {
    cues: stringList(row.coaching_cues, true),
    mistakes: stringList(row.common_mistakes, false),
    breathing: breathing !== null && NUMERIC_ONLY.test(breathing) ? null : breathing,
    warmup: cleanString(row.warmup_protocol),
  };
}
