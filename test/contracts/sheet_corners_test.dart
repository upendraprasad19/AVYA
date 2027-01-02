// Every sheet has the same small corners at its top, also one that paints
// itself. Reads the sources: a sheet can pick any radius, and no screen test
// would look at it.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Not a sheet, or the paywall's own change.
const _others = {
  'lib/shared/widgets/scroll_date_picker.dart', // a fade over the wheel
  'lib/shared/widgets/paywall_sheet_phase_variant.dart',
};

List<String> offCorners(Map<String, String> sources) {
  final top = RegExp(r'BorderRadius\.vertical\(\s*top:\s*Radius\.circular\(([^)]*)\)');
  return [
    for (final MapEntry(key: path, value: text) in sources.entries)
      for (final m in top.allMatches(text))
        if (!RegExp(r'^(6|AppRadius\.card[LMS]?)$').hasMatch(m.group(1)!.trim()))
          '$path: ${m.group(1)}',
  ];
}

void main() {
  test('no sheet has corners of its own size', () {
    final sources = {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && !_others.contains(f.path))
          f.path: f.readAsStringSync(),
    };
    expect(sources.values.where((t) => t.contains('BorderRadius.vertical(')).length,
        greaterThan(15));
    expect(offCorners(sources), isEmpty);
  });

  test('a corner of another size is found, on one line or on three', () {
    expect(
        offCorners({
          'a': 'borderRadius: BorderRadius.vertical(top: Radius.circular(16)),',
          'b': 'const BorderRadius.vertical(\n  top: Radius.circular(20),\n)',
          'c': 'BorderRadius.vertical(top: Radius.circular(AppRadius.card))',
        }),
        ['a: 16', 'b: 20']);
  });
}
