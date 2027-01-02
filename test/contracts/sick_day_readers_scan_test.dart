// A sick day past the protected ones keeps its workout and its status
// `planned` (first month 3b). Whoever asks a row "is a workout planned here?"
// must say what it does on such a day: three readers forgot it. PRESENCE only;
// each reader's behaviour has a test of its own.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files that treat it as any planned day, with the reason.
const _asPlanned = {
  'lib/core/utils/calendar_day_status.dart': 'the rule itself',
  'lib/features/home/widgets/weekly_calendar.dart': 'draws the S from the row',
  'lib/features/train/providers/week_offer_provider.dart':
      'the plan still holds a workout, so the extra week is not offered yet',
};

void main() {
  test('every reader of a planned day knows a sick one', () {
    final readers = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('CalendarDayStatus.planned'))
          f.path.replaceAll(r'\', '/'),
    ];
    expect(readers, containsAll(_asPlanned.keys));
    expect(readers.length, greaterThan(_asPlanned.length));
    expect([
      for (final p in readers)
        if (!_asPlanned.containsKey(p) &&
            !File(p).readAsStringSync().contains('isSickRow('))
          p,
    ], isEmpty);
  });
}
