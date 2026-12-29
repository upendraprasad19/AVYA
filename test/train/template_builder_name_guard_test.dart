// Landing 2b: one template name once in the library, for the Template Builder
// as for the coach's create (`TemplateNames`). Before, the Builder had no name
// check at all: two templates with one name could be saved by hand, and the
// cloud (`UNIQUE (user_id, name)`) then refused the second one's push on every
// pass.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:icanbefitter/core/router/tab_reset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/features/train/screens/template_builder_screen.dart';

import '../features/train/log_exercise/card_harness.dart';

const _exercises = <Map<String, dynamic>>[
  {'exercise_id': 'E1', 'exercise_name': 'Barbell Bench Press', 'sets': 3, 'reps': '8'},
];

Future<void> _seedTemplate(WidgetTester tester, String id, String name) =>
    tester.runAsync(() => HiveService.instance.workoutBox.put(id, {
          'id': id,
          'type': 'template',
          'name': name,
          'exercises': _exercises,
          'exercise_count': 1,
        }));

List<Map> _library() => [
      for (final v in HiveService.instance.workoutBox.values)
        if (v is Map && v['type'] == 'template') v,
    ];

Future<void> _pump(WidgetTester tester,
    {String? editingId, required String name}) async {
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      home: TemplateBuilderScreen(editData: {
        'templateId': ?editingId,
        'templateData': {'name': name, 'exercises': _exercises},
      }),
    ),
  ));
  await tester.pump();
}

bool _saveEnabled(WidgetTester tester) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, 'SAVE')).onPressed !=
    null;

bool unsaved(WidgetTester tester) =>
    tester.widget<UnsavedChanges>(find.byType(UnsavedChanges)).isUnsaved();

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  group('TemplateNames (the rule)', () {
    testWidgets('takenBy: case, spacing and curly apostrophes do not make a new '
        'name; a non-template row never holds a name', (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox.clear());
      await _seedTemplate(tester, 'tmpl_a', "Mike's  Push Day");
      await tester.runAsync(() => HiveService.instance.workoutBox.put(
          'schedule_2026-12-01',
          {'type': 'workout', 'name': 'Leg Day', 'workout_name': 'Leg Day'}));

      expect(TemplateNames.takenBy("Mike's  Push Day"), 'tmpl_a');
      expect(TemplateNames.takenBy(' mike’s push day '), 'tmpl_a');
      expect(TemplateNames.takenBy('Mikes Push Day'), isNull);
      expect(TemplateNames.takenBy('Push Day'), isNull,
          reason: 'a shorter name is another name');
      expect(TemplateNames.takenBy('Leg Day'), isNull);
      expect(TemplateNames.takenBy("Mike's Push Day", exceptId: 'tmpl_a'), isNull,
          reason: 'a template does not take its own name from itself');
      expect(TemplateNames.alreadyExistsMessage('PPL - Push'),
          'A template called "PPL - Push" already exists in your library.');
    });

    test('blocksSave: a create is always checked; an edit only when its name '
        'changed', () {
      bool blocks(String name, String? original, {required bool taken}) =>
          TemplateNames.blocksSave(
              newName: name, originalName: original, isTaken: taken);

      expect(blocks('New', null, taken: false), isFalse);
      expect(blocks('Taken', null, taken: true), isTrue);
      // An edit that keeps its name saves, also when a duplicate of it
      // already exists from before the rule.
      expect(blocks('Saved', 'Saved', taken: true), isFalse);
      expect(blocks(' saved ', 'Saved', taken: true), isFalse,
          reason: 'the same name key is the same name');
      expect(blocks('Other', 'Saved', taken: true), isTrue);
      expect(blocks('Other', 'Saved', taken: false), isFalse);
    });
  });

  group('the Builder', () {
    testWidgets('the tab bar asks only while something differs (plan '
        'tab-bar-home)', (tester) async {
      await ensureHive(tester);
      await _pump(tester, editingId: 'tmpl_x', name: 'Mine');
      expect(unsaved(tester), isFalse);
      await tester.enterText(find.byType(TextField).first, 'Mine 2');
      expect(unsaved(tester), isTrue);
      await tester.enterText(find.byType(TextField).first, 'Mine');
      expect(unsaved(tester), isFalse);
    });

    testWidgets('a NEW template under a taken name: the sentence, nothing '
        'written, SAVE still usable', (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox.clear());
      await _seedTemplate(tester, 'tmpl_taken', 'Push Day');
      await _pump(tester, name: 'push day');

      // Real I/O for the tap: if the guard ever stops firing, the save runs
      // to its end and the assertions below fail at once, instead of the
      // write hanging in the fake zone until the file's time limit.
      await tapWithRealIo(tester, find.text('SAVE'));
      await tester.pump();

      expect(find.text(TemplateNames.alreadyExistsMessage('push day')),
          findsOneWidget);
      expect(_library().map((t) => t['id']), ['tmpl_taken'],
          reason: 'pre-fix a second template with the same name was saved');
      expect(_saveEnabled(tester), isTrue,
          reason: 'the refusal must come before _isSaving is set');
      expect(tester.takeException(), isNull);
    });

    testWidgets('RENAMING a template onto a taken name is refused',
        (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox.clear());
      await _seedTemplate(tester, 'tmpl_mine', 'Mine');
      await _seedTemplate(tester, 'tmpl_other', 'Other');
      await _pump(tester, editingId: 'tmpl_mine', name: 'Mine');

      await tester.enterText(find.byType(TextField).first, 'Other');
      await tester.pump();
      await tapWithRealIo(tester, find.text('SAVE'));
      await tester.pump();

      expect(find.text(TemplateNames.alreadyExistsMessage('Other')),
          findsOneWidget);
      expect((HiveService.instance.workoutBox.get('tmpl_mine') as Map)['name'],
          'Mine');
    });

    testWidgets('RENAMING onto the name the edited template itself now holds '
        '(renamed on another device since the Builder opened) is not refused',
        (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox.clear());
      await _seedTemplate(tester, 'tmpl_mine', 'Renamed Elsewhere');
      await _pump(tester, editingId: 'tmpl_mine', name: 'Mine');

      await tester.enterText(find.byType(TextField).first, 'Renamed Elsewhere');
      await tester.pump();
      await tapWithRealIo(tester, find.text('SAVE'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(
          find.text(TemplateNames.alreadyExistsMessage('Renamed Elsewhere')),
          findsNothing,
          reason: 'a template does not take its own name from itself');
    });

    testWidgets('EDITING a template under its own name saves, also when '
        'another row already holds that name and when the edited row is not '
        'in Hive', (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox.clear());
      // A duplicate from before the rule; the edited row itself is NOT stored
      // (the Builder is handed its data, it does not re-read Hive).
      await _seedTemplate(tester, 'tmpl_twin', 'Saved');
      await _pump(tester, editingId: 'tmpl_ghost', name: 'Saved');

      await tapWithRealIo(tester, find.text('SAVE'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text(TemplateNames.alreadyExistsMessage('Saved')),
          findsNothing,
          reason: 'an edit that keeps its name is never blocked by the rule');
    });
  });

  test('source pin (presence only): the guard sits before _isSaving is set',
      () {
    final src = File('lib/features/train/screens/template_builder_screen.dart')
        .readAsStringSync();
    final save = src.indexOf('Future<void> _saveTemplate() async {');
    final guard = src.indexOf('TemplateNames.saveRefusal(', save);
    final saving = src.indexOf('setState(() => _isSaving = true);', save);
    expect(save, greaterThanOrEqualTo(0));
    expect(guard, greaterThan(save));
    expect(saving, greaterThan(guard));
  });

  group('the Builder: the one name rule (OI-604)', () {
    testWidgets('a NEW 61-character name is refused with the rule\'s message, '
        'nothing written; a blank name too', (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox.clear());
      await _pump(tester, name: 'x' * 61);
      await tapWithRealIo(tester, find.text('SAVE'));
      await tester.pump();
      expect(find.text('Template name must be 60 characters or less.'),
          findsOneWidget);
      expect(_library(), isEmpty);
      expect(_saveEnabled(tester), isTrue);

      await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
      await _pump(tester, name: '   ');
      await tapWithRealIo(tester, find.text('SAVE'));
      await tester.pump();
      expect(find.text('Template name cannot be empty.'), findsOneWidget);
      expect(_library(), isEmpty);
    });

    testWidgets('an EDIT of a stored 70-character name saves unchanged, and '
        'its field has no limit that would cut it', (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox.clear());
      final long70 = 'Hypertrophy Split - ${'x' * 50}';
      await _seedTemplate(tester, 'tmpl_long', long70);
      await _pump(tester, editingId: 'tmpl_long', name: long70);
      expect(tester.widget<TextField>(find.byType(TextField).first).maxLength,
          isNull);
      await tapWithRealIo(tester, find.text('SAVE'));
      await tester.pump();
      expect(find.text('Template name must be 60 characters or less.'),
          findsNothing);
      expect((HiveService.instance.workoutBox.get('tmpl_long') as Map)['name'],
          long70);
    });

    testWidgets('a new template\'s name field stops at 60', (tester) async {
      await ensureHive(tester);
      await _pump(tester, name: 'Push');
      expect(tester.widget<TextField>(find.byType(TextField).first).maxLength,
          60);
    });
  });
}
