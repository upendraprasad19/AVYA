// OI-604 (root CLAUDE.md §4.4 rule 25): the name of a new custom exercise or
// template is one rule, `customNameError`. This reads the fixture the server's
// port reads (supabase/functions/_shared/custom_name_rules_test.ts), so the two
// sides refuse the same names with the same words.
//
// OI-756: the length is counted in characters as a person sees them, as the
// name field's `maxLength` counts them; it was UTF-16 units, and a Hindi name
// of 40 letters was refused as longer than 60.
//
// Mutants: the length bound moved; `trim()` dropped; the count back in units;
// the bound on the units dropped; a door given its own check instead of the
// rule (the source pins below).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_exercise_rules.dart';
import 'package:icanbefitter/core/services/template_names.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  final fixture = jsonDecode(_src(
          'supabase/functions/_shared/testdata/custom_name_fixture.json'))
      as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  final messages = fixture['messages'] as Map<String, dynamic>;

  test('the numbers are the fixture\'s', () {
    expect(kCustomNameMax, fixture['max']);
    expect(kCustomNameMaxUnits, fixture['max_units']);
    expect(cases.length, greaterThanOrEqualTo(29));
  });

  test('characters are counted as a person sees them (OI-756)', () {
    final shown = (fixture['shown'] as List).cast<Map<String, dynamic>>();
    expect(shown.length, greaterThanOrEqualTo(11));
    for (final c in shown) {
      expect(shownLength(c['text'] as String), c['shown'],
          reason: '${c['text']}');
    }
  });

  test('every fixture case through the app rule, both wordings', () {
    for (final what in ['Exercise', 'Template']) {
      for (final c in cases) {
        final want = c['ok'] == true
            ? null
            : (messages[what] as Map<String, dynamic>)[c['reason']];
        expect(customNameError(c['raw'] as String, what: what), want,
            reason: '$what ${c['id']}');
      }
    }
  });

  group('the Template Builder check (pure)', () {
    final long70 = 'Hypertrophy Split - ${'x' * 50}';
    test('a create is held to the rule', () {
      expect(long70.length, 70);
      expect(templateBuilderNameError(text: 'x' * 61, originalName: null),
          'Template name must be 60 characters or less.');
      expect(templateBuilderNameError(text: 'x' * 60, originalName: null),
          isNull);
      expect(templateBuilderNameError(text: '  ', originalName: null),
          'Template name cannot be empty.');
    });
    test('an edit that keeps a stored long name saves; a rename is checked',
        () {
      expect(templateBuilderNameError(text: long70, originalName: long70),
          isNull);
      expect(
          templateBuilderNameError(text: ' $long70 ', originalName: '$long70 '),
          isNull,
          reason: 'trimmed against trimmed');
      expect(
          templateBuilderNameError(text: '${long70}y', originalName: long70),
          'Template name must be 60 characters or less.');
      expect(templateBuilderNameError(text: 'Short', originalName: long70),
          isNull);
      expect(templateBuilderNameError(text: '', originalName: long70),
          'Template name cannot be empty.',
          reason: 'the blank check is unconditional');
      expect(templateBuilderNameError(text: '   ', originalName: '   '),
          'Template name cannot be empty.');
    });
    test('the field limit is set only when the opening name fits', () {
      expect(templateBuilderNameMaxLength(null), 60);
      expect(templateBuilderNameMaxLength('x' * 60), 60);
      expect(templateBuilderNameMaxLength('x' * 61), isNull);
      // 40 Hindi letters with their sign: 80 units, 40 characters.
      expect(templateBuilderNameMaxLength('\u0915\u0940' * 40), 60,
          reason: 'the field keeps its limit for a name it could hold');
      expect(templateBuilderNameMaxLength('\u0915\u0940' * 61), isNull);
    });
  });

  test('every door calls the rule and holds no length check of its own', () {
    final repo =
        _src('lib/features/train/repositories/workout_repository.dart');
    expect("customNameError(name, what: 'Exercise')".allMatches(repo).length,
        1);
    expect("customNameError(name, what: 'Template')".allMatches(repo).length,
        1);
    expect(repo.contains('trimmed.length > 60'), isFalse);
    expect(repo.contains("name cannot be empty.'"), isFalse);
    final sheet =
        _src('lib/features/train/widgets/create_custom_exercise_sheet.dart');
    expect(
        "customNameError(_nameCtrl.text, what: 'Exercise')"
            .allMatches(sheet)
            .length,
        1);
    expect(sheet.contains('maxLength: kCustomNameMax,'), isTrue);
    final builder =
        _src('lib/features/train/screens/template_builder_screen.dart');
    expect(builder.contains('templateBuilderNameError('), isTrue);
    expect(
        _src('lib/core/services/template_names.dart')
            .contains("customNameError(text, what: 'Template')"),
        isTrue);
    expect(
        builder.contains(
            'originalName: _editingTemplateId == null ? null : _originalName'),
        isTrue);
    expect(builder.contains('Please enter a template name'), isFalse);
    expect(
        builder
            .contains('maxLength: templateBuilderNameMaxLength(_originalName)'),
        isTrue);
  });
}
