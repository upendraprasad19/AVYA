import '../services/hive_service.dart';

// Two patterns, never a lookbehind: Safari before iOS 16.4 throws on one.
final RegExp _assisted = RegExp(r'\bassisted\b', caseSensitive: false);
final RegExp _negated = RegExp(r'\b(?:non|un|not)[\s\-\u2010-\u2015\u2212]*$',
    caseSensitive: false);

/// OI-731: a lift whose logged kilos are the machine's HELP, not the load:
/// Assisted Pull Up, Chin Up and Chest Dip, or a custom lift named so. Less is
/// harder. By its name, which is all a logged row has; "Non-assisted pull up" is
/// a normal lift. Ask it only for a weighted logging type. Server twin:
/// `_shared/assisted_lift.ts`; both read `_shared/testdata/assisted_lift_names.json`.
bool isAssistedLiftName(String name) => _assisted
    .allMatches(name)
    .any((m) => !_negated.hasMatch(name.substring(0, m.start)));

/// [isAssistedLiftName] behind the off switch
/// `configBox['disable_assisted_lift_rule']`: what every reader of a load asks.
/// Default ON, also with no readable box (a pure test).
bool isAssistedLift(String name) {
  if (!isAssistedLiftName(name)) return false;
  try {
    return HiveService.instance.configBox.get('disable_assisted_lift_rule') !=
        true;
  } catch (_) {
    return true;
  }
}

/// The step of help, and the least a machine shows: [lessHelp] never goes below.
const double kAssistStepKg = 2.5;

/// One step less help than [help], or null when less than one step would be left.
double? lessHelp(double help) {
  final next = help - kAssistStepKg;
  return next < kAssistStepKg ? null : next;
}
