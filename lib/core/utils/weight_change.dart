// The app's ONE weight-change rule (OI-538 Landing 4e-ii-a2-i; founder ruling
// (c): one rule for the coach, the server and the app). Nutrition History's
// monthly rows (`monthlyRows` -> `weightFor`) compute it through
// [weightChangeOver]; the server port is supabase/functions/_shared/weight_change.ts,
// held to the same answers by the shared fixture
// supabase/functions/_shared/testdata/weight_change_fixture.json
// (test/contracts/weight_change_rule_parity_test.dart).
// `weighIns` and `weightChangeText` moved here unchanged from
// lib/features/nutrition/services/nutrition_history_views.dart, which re-exports them.
// OI-538 4e-ii-a2-ii-a: [roundChange], [WeightChange.fromKey], [weightChangeLine]
// and [deviceWeighIns] for the device surfaces (the weight alert, the nudge
// signal, the comparison screen).

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';

/// A weigh-in as (IST-ish day key as stored, kg). The day key is the stored
/// date's first ten characters (pre-existing convention); unparseable dates are
/// dropped, and so is a weight that is not a finite number (as the TS port
/// does; 4e-ii-a2-ii-a B-pass). Same-day duplicates: the last one wins (input
/// is oldest first).
List<(String, double)> weighIns(Iterable<(String, double)> raw) {
  final byDay = <String, double>{};
  for (final (date, kg) in raw) {
    if (!kg.isFinite) continue;
    if (date.length < 10) continue;
    final day = date.substring(0, 10);
    if (parseDayKey(day) == null) continue;
    byDay[day] = kg;
  }
  final keys = byDay.keys.toList()..sort();
  return [for (final k in keys) (k, byDay[k]!)];
}

/// The device weigh-ins: [weightEntriesOf] over the health box's map (which the
/// CALLER reads through the user-scoped box) through [weighIns], one per day;
/// the list the weight alert and the nudge signal read.
List<(String, double)> deviceWeighIns(Map<dynamic, dynamic> healthBoxMap) =>
    weighIns([
      for (final e in weightEntriesOf(healthBoxMap)) (e.date, e.weight),
    ]);

/// The app's rounding of a change: one decimal, half away from zero; never a
/// signed zero (a zero is returned as 0.0: on the web `round()` can give -0).
/// The Dart twin of the TS `roundChange`. [x] must be finite.
double roundChange(double x) {
  final r = (x * 10).round() / 10;
  return r == 0 ? 0.0 : r;
}

/// "+1.2 kg", "−0.4 kg", "0.0 kg" (never a signed zero), or "—".
String weightChangeText(double? w) {
  if (w == null) return '—';
  final r = roundChange(w);
  if (r == 0) return '0.0 kg';
  return '${r > 0 ? '+' : '−'}${r.abs().toStringAsFixed(1)} kg';
}

/// A weight change and the weigh-in it was measured from: [anchorKey] is the
/// full stored day key (10 chars) of the last weigh-in BEFORE the period, or
/// null when the change is first-to-last inside the period; [fromKey] is the
/// day the change is measured from in either case (the anchor, else the first
/// weigh-in inside the period).
typedef WeightChange = ({double change, String? anchorKey, String fromKey});

/// The [weightChangeText] of the change, then " since " and [WeightChange]'s
/// `fromKey`, for example "−1.4 kg since 2026-11-01".
String weightChangeLine(WeightChange c) =>
    '${weightChangeText(c.change)} since ${c.fromKey}';

/// The change over the weigh-ins [ins] (from [weighIns]: one per day, sorted)
/// whose key's first [keyLength] characters lie in [from]..[to] inclusive
/// (`keyLength` 7 = months, 10 = days). [ins] must come from [weighIns]
/// (every key exactly ten characters; a shorter key would throw here):
/// - none inside: null;
/// - an anchor (the last weigh-in whose key prefix is before [from], any age):
///   the last inside minus the anchor;
/// - no anchor: the last inside minus the first when at least two are inside,
///   else null.
WeightChange? weightChangeOver(
  List<(String, double)> ins,
  String from,
  String to, {
  required int keyLength,
}) {
  final inside = [
    for (final e in ins)
      if (e.$1.substring(0, keyLength).compareTo(from) >= 0 &&
          e.$1.substring(0, keyLength).compareTo(to) <= 0)
        e,
  ];
  if (inside.isEmpty) return null;
  (String, double)? anchor;
  for (final e in ins) {
    if (e.$1.substring(0, keyLength).compareTo(from) < 0) anchor = e;
  }
  if (anchor == null) {
    if (inside.length >= 2) {
      return (
        change: inside.last.$2 - inside.first.$2,
        anchorKey: null,
        fromKey: inside.first.$1,
      );
    }
    return null;
  }
  return (
    change: inside.last.$2 - anchor.$2,
    anchorKey: anchor.$1,
    fromKey: anchor.$1,
  );
}
