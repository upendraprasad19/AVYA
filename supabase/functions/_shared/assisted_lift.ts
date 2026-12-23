// OI-731: the server twin of `isAssistedLift` (lib/core/utils/assisted_lift.dart). The logged kilos of an assisted
// machine (Assisted Pull Up, Chin Up, Chest Dip, or a custom lift named so) are its HELP: less is harder. Such a lift
// has no personal record and no estimated max. Ask it only for a weighted logging type. Both sides read
// testdata/assisted_lift_names.json. The app's off switch is per phone and has no server side.
const ASSISTED = /(?<!\b(?:non|un|not)[\s-]*)\bassisted\b/i;

export function isAssistedLift(name: unknown): boolean {
  return typeof name === "string" && ASSISTED.test(name);
}
