// AS4b-2 (plan docs/plans/athlete-state-as4b2-usual-foods.md, D5): the address
// that opens the Diet Plan screen with a new plan instead of the saved one.

/// The query key: when the new plan was asked for, in ms since the epoch.
const String kNewDietPlanParam = 'new';

/// An address outlives the tap that made it (a reload, back and forward on the
/// web), and must not hide the saved plan then.
const Duration _newFor = Duration(seconds: 60);

/// The address for a plan asked for at [now].
String newDietPlanAddress(DateTime now) =>
    '/nutrition/diet-plan?$kNewDietPlanParam=${now.millisecondsSinceEpoch}';

/// Whether [asked], the value of [kNewDietPlanParam], still asks for one.
bool opensNewDietPlan(String? asked, DateTime now) {
  final at = int.tryParse(asked ?? '');
  if (at == null) return false;
  final age = now.millisecondsSinceEpoch - at;
  return age >= 0 && age < _newFor.inMilliseconds;
}
