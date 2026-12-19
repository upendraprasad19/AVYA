/**
 * The "User stats" sentence of the body-composition prompt (OI-614, rule 25: coach and app use one rule).
 *
 * The app sends `weight_kg`, `height_cm`, `gender` and `age` only when the profile holds them
 * (`bodyCompositionStatsOf`, lib/features/profile/services/body_composition_stats.dart; the age is the app's one
 * birthday-aware rule). This prints what was sent and NOTHING else: an absent stat is `unknown` (`unspecified` for
 * gender). The function used to default an absent gender to "male" and an absent age to 25, so the model was told
 * a stranger's stats as measurements.
 *
 * Fixture shared with the Dart test: `_shared/testdata/body_composition_stats_fixture.json`.
 */
import { sanitizeIdentifier } from "./sanitize_for_prompt.ts";

/**
 * Coerce a request-body field the prompt presents as a measurement.
 *
 * `Number(x) || "unknown"` conflates "invalid" with "legitimately zero" — a
 * posted `0` became "unknown" rather than "0". It also silently accepted
 * `Number(null) === 0`. Absent/blank/non-numeric is reported as unknown;
 * everything finite is reported verbatim, including 0, so the prompt never
 * states a measurement the caller did not send. (Round-1 review P2.)
 */
function _num(v: unknown): string {
  // Round-2 review: the first version still let three shapes through, each
  // violating this function's own stated purpose.
  //   "   "  -> Number(" ") === 0, and `v === ""` does not catch whitespace
  //   true   -> Number(true) === 1, so `age: true` rendered "1 years old"
  //   []     -> Number([]) === 0, and Number([5]) === 5
  // Only a genuine number, or a string that is entirely a number, is a
  // measurement the caller actually sent.
  if (typeof v === "number") return Number.isFinite(v) ? String(v) : "unknown";
  if (typeof v === "string" && v.trim() !== "") {
    const n = Number(v);
    return Number.isFinite(n) ? String(n) : "unknown";
  }
  return "unknown";
}

/**
 * `User stats: <gender>, <age> years old, <height> cm tall, <weight> kg.` from the request body.
 *
 * OI-47: these four come straight off the REQUEST BODY, so the UI's enum/number widgets are not the constraint -- an
 * authenticated caller POSTs whatever JSON it likes. `gender` is the free-text one (sanitised as an identifier); the
 * three numerics are coerced so a string payload cannot smuggle prose through a field the prompt presents as a
 * measurement.
 */
export function bodyStatsLine(body: unknown): string {
  const b = (body !== null && typeof body === "object" ? body : {}) as Record<string, unknown>;
  return `User stats: ${sanitizeIdentifier(b.gender as string | null | undefined, { fallback: "unspecified" })}, ${_num(b.age)} years old, ${
    _num(b.height_cm)
  } cm tall, ${_num(b.weight_kg)} kg.`;
}
