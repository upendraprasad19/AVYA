// OI-731: the server twin of `isAssistedLift` (lib/core/utils/assisted_lift.dart). The logged kilos of an assisted
// machine (Assisted Pull Up, Chin Up, Chest Dip, or a custom lift named so) are its HELP: less is harder. Such a lift
// has no personal record and no estimated max. Ask it only for a weighted logging type. Both sides read
// testdata/assisted_lift_names.json. The app's off switch is per phone and has no server side.
const ASSISTED = /\bassisted\b/gi;
const NEGATED = /\b(?:non|un|not)[\s\-\u2010-\u2015\u2212]*$/i;

export function isAssistedLift(name: unknown): boolean {
  return typeof name === "string" && [...name.matchAll(ASSISTED)].some((m) => !NEGATED.test(name.slice(0, m.index)));
}

/** The help of the hardest set: the least kilos above 0, as the app's snapshot reads it; null with no such set. The
 * summary row's own `weight_kg` is the MOST help of the session, so a warm-up. */
export function leastHelpKg(sets: unknown): number | null {
  const kg = (Array.isArray(sets) ? sets : []).map((s) => s?.weight_kg)
    .filter((w): w is number => typeof w === "number" && Number.isFinite(w) && w > 0);
  return kg.length > 0 ? Math.min(...kg) : null;
}
