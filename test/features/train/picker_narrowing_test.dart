// Pure rule shared by the two Train sheets that have category chips.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/picker_narrowing.dart';

Map<String, dynamic> _row(String name, String category,
        {List<String>? aliases, List<String>? also}) =>
    <String, dynamic>{
      'name': name,
      'category': category,
      'name_aliases': ?aliases,
      'picker_categories': ?also,
    };

final _rows = [
  _row('Goblet Squat', 'Legs'),
  _row('Goblet Row', 'Pull'),
  _row('Bench Press', 'Push'),
];

List<String> _names(List<Map<String, dynamic>> rows) =>
    [for (final r in rows) r['name'] as String];

void main() {
  test('empty query + chip: a plain filter, nothing hidden', () {
    final r = narrowPickerRows(_rows, query: '', category: 'Legs');
    expect(_names(r.shown), ['Goblet Squat']);
    expect(r.hiddenByChip, 0);
  });

  test('empty query + All: every row', () {
    final r = narrowPickerRows(_rows, query: '', category: 'All');
    expect(r.shown.length, 3);
    expect(r.hiddenByChip, 0);
  });

  test('query + All: every match, nothing hidden', () {
    final r = narrowPickerRows(_rows, query: 'goblet', category: 'all');
    expect(_names(r.shown), ['Goblet Squat', 'Goblet Row']);
    expect(r.hiddenByChip, 0);
  });

  test('query + chip: matches in two categories, one shown and one counted', () {
    final r = narrowPickerRows(_rows, query: 'goblet', category: 'Legs');
    expect(_names(r.shown), ['Goblet Squat']);
    expect(r.hiddenByChip, 1);
  });

  test('mirror: a row that does not match the query is never counted', () {
    final r = narrowPickerRows(_rows, query: 'goblet', category: 'Push');
    expect(r.shown, isEmpty);
    expect(r.hiddenByChip, 2, reason: 'Bench Press does not match "goblet"');
  });

  test('an alias matches the query', () {
    final rows = [..._rows, _row('Hip Thrust', 'Legs', aliases: ['Glute Bridge Old'])];
    final r = narrowPickerRows(rows, query: 'glute bridge', category: 'Legs');
    expect(_names(r.shown), ['Hip Thrust']);
    expect(r.hiddenByChip, 0);
  });

  test('a row found through picker_categories belongs under that chip', () {
    final rows = [_row('Stand-In Row', 'Pull', also: ['Legs'])];
    final r = narrowPickerRows(rows, query: 'stand', category: 'Legs');
    expect(_names(r.shown), ['Stand-In Row']);
    expect(r.hiddenByChip, 0);
  });

  test('a spaces-only query is no search', () {
    expect(isPickerSearch('   '), isFalse);
    expect(isPickerSearch(''), isFalse);
    expect(isPickerSearch(' squat '), isTrue);
    final r = narrowPickerRows(_rows, query: '   ', category: 'Legs');
    expect(_names(r.shown), ['Goblet Squat']);
    expect(r.hiddenByChip, 0);
  });
}
