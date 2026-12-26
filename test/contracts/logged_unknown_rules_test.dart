// test/contracts/logged_unknown_rules_test.dart
//
// Programme step 6d-i (plan docs/plans/custom-food-logged-unknown.md, W0): the
// pure rules of the logged-entry "unknown" marker.
//
// Mutants (each reddens a test below): normalize sorts but does not dedupe; no
// vocabulary filter (a fiber or a stray word survives); the order not canonical;
// a non-list not []; the union skipping normalisation; entryUnknownOf reading a
// non-map item; unknownOfCustomFoodRow reading only present nulls (an ABSENT key
// is unknown too) or listing fiber; withEntryUnknown leaving a stale key when
// the list is empty; typedFields counting a garbage text, an unchanged text or an
// empty text as typed.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';

void main() {
  group('normalizeUnknownFields', () {
    test('canonical order, deduplicated, vocabulary only', () {
      expect(normalizeUnknownFields(['fat', 'protein', 'fat', 'carbs']), [
        'protein',
        'carbs',
        'fat',
      ]);
      expect(
        normalizeUnknownFields(['fiber', 'water', 'protein']),
        ['protein'],
        reason: 'M: no vocabulary filter (fiber is never marked)',
      );
      expect(
        normalizeUnknownFields(['Protein', 'PROTEIN']),
        isEmpty,
        reason: 'case-sensitive: only the exact words',
      );
    });

    test(
      'anything that is not a list of strings is empty and never throws',
      () {
        for (final bad in <Object?>[
          null,
          'protein',
          7,
          {'a': 1},
          <Object?>[],
        ]) {
          expect(normalizeUnknownFields(bad), isEmpty, reason: '$bad');
        }
        expect(normalizeUnknownFields([1, null, 'carbs', {}]), ['carbs']);
      },
    );
  });

  test('unionUnknown merges normalised lists in canonical order', () {
    expect(
      unionUnknown([
        ['fat'],
        null,
        ['carbs', 'bogus'],
        'x',
      ]),
      ['carbs', 'fat'],
    );
    expect(unionUnknown(const []), isEmpty);
  });

  test(
    'entryUnknownOf is the union of the items, a non-map item is nothing',
    () {
      expect(
        entryUnknownOf([
          {
            'name': 'a',
            'unknown': ['protein'],
          },
          {'name': 'b'},
          'not a map',
          {
            'name': 'c',
            'unknown': ['fat', 'protein'],
          },
        ]),
        ['protein', 'fat'],
      );
      expect(
        entryUnknownOf([
          {'name': 'a'},
        ]),
        isEmpty,
      );
    },
  );

  group('unknownOfCustomFoodRow (6a one rule)', () {
    test('a present null and an ABSENT key are both unknown', () {
      expect(
        unknownOfCustomFoodRow({
          'calories_per_100g': 50,
          'protein_per_100g': null,
          'carbs_per_100g': 5,
          'fat_per_100g': 1,
        }),
        ['protein'],
      );
      expect(
        unknownOfCustomFoodRow({
          'calories_per_100g': 50,
          'carbs_per_100g': 5,
          'fat_per_100g': 1,
        }),
        ['protein'],
        reason: 'M: only present nulls counted',
      );
    });

    test(
      'a known zero is known; <f>_std is honoured; fiber is never listed',
      () {
        expect(
          unknownOfCustomFoodRow({
            'protein_per_100g': 0,
            'carbs_std': 12,
            'fat_per_100g': 0.0,
            'fiber_per_100g': null,
          }),
          isEmpty,
          reason: 'M: fiber listed, or a 0 read as unknown',
        );
        expect(
          unknownOfCustomFoodRow({'protein_per_100g': '5'}),
          ['protein', 'carbs', 'fat'],
          reason: 'a numeric String is not known (6a rule)',
        );
      },
    );
  });

  group('withEntryUnknown', () {
    test('writes the normalised list and removes the key when empty', () {
      final row = <String, dynamic>{'a': 1};
      withEntryUnknown(row, ['fat', 'protein']);
      expect(row['unknown_fields'], ['protein', 'fat']);
      withEntryUnknown(row, const []);
      expect(
        row.containsKey('unknown_fields'),
        isFalse,
        reason: 'M: a stale key left behind',
      );
      withEntryUnknown(row, ['junk']);
      expect(row.containsKey('unknown_fields'), isFalse);
    });
  });

  group('typedFields', () {
    const initial = {'protein': '20', 'carbs': '', 'fat': '5'};

    test('a changed valid number is typed, including a typed 0', () {
      expect(
        typedFields(
          initial: initial,
          current: {'protein': '25', 'carbs': '0', 'fat': '5'},
        ),
        {'protein', 'carbs'},
      );
    });

    test('unchanged, empty and garbage text are never typed', () {
      expect(
        typedFields(
          initial: initial,
          current: {'protein': '20', 'carbs': '', 'fat': 'abc'},
        ),
        isEmpty,
        reason: 'M: unchanged / empty / unparsable counted as typed',
      );
      expect(
        typedFields(initial: initial, current: {'protein': ' 20 '}),
        isEmpty,
        reason: 'surrounding spaces do not make a change',
      );
    });

    test('a field missing from initial compares against the empty text', () {
      expect(typedFields(initial: const {}, current: {'fat': '3'}), {'fat'});
    });
  });
}
