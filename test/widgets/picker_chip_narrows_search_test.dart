// BEHAVIOURAL: a typed search is narrowed by the category chip in the swap sheet, and the
// matches the chip hides are counted in a hint line that one tap turns into "All".
//
// Reader: lib/features/train/widgets/exercise_swap_sheet.dart through
// lib/features/train/services/picker_narrowing.dart. The add sheet is private to the
// active-workout library and only reachable by pumping the whole screen, so its wiring is
// covered by the pure test (picker_narrowing_test.dart) plus the source assertions at the end.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/features/train/widgets/exercise_swap_sheet.dart';
import 'package:icanbefitter/features/train/widgets/picker_chip_hint.dart';

import '../features/train/log_exercise/card_harness.dart';

const _squat = 'Chip Squat Test';
const _row = 'Chip Row Test';
const _press = 'Chip Press Test';
const _own = 'Chip Own Test';
const _hint = 'picker-chip-hint';
const _current = 'Wall Slide Test';

Map<String, dynamic> _lib(String id, String name, String category) =>
    <String, dynamic>{
      'id': id,
      'name': name,
      'category': category,
      'logging_type': 'weight_reps',
      'equipment_needed': <String>['bodyweight'],
    };

Future<void> _pump(
  WidgetTester tester, {
  String category = 'Legs',
  Set<String> taken = const {},
}) async {
  await ensureHive(tester);
  await seedLibrary(tester, rows: [
    _lib('C1', _squat, 'Legs'),
    _lib('C2', _row, 'Pull'),
    _lib('C3', _press, 'Push'),
    _lib('C9', _current, 'Legs'),
  ]);
  await tester.runAsync(() async {
    final box = HiveService.instance.customBox;
    await box.clear();
    await box.put('custom_exercise_chip_own', <String, dynamic>{
      'type': 'exercise',
      'id': 'custom_exercise_chip_own',
      'name': _own,
      'category': 'Push',
      'equipment_needed': <String>[],
    });
  });
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: ExerciseSwapSheet(
        key: UniqueKey(),
        currentExerciseName: _current,
        category: category,
        capability: EquipmentVocab.effectiveItems('full_gym', const [], const []),
        takenNames: taken,
        onSelect: (_) {},
      ),
    ),
  ));
  await tester.pump();
}

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

Finder get _hintFinder => find.byKey(const ValueKey(_hint));

String _stripComments(String src) => src
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
    .join('\n');

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('chip Legs + a query: only the Legs row, a hint counts the rest',
      (tester) async {
    await _pump(tester);
    await _search(tester, 'chip');
    expect(find.text(_squat), findsOneWidget);
    expect(find.text(_row), findsNothing);
    expect(find.text(_press), findsNothing);
    expect(find.text('RESULTS · LEGS'), findsOneWidget);
    expect(_hintFinder, findsOneWidget);
    expect(find.text('2 MORE IN OTHER CATEGORIES · SHOW ALL'), findsOneWidget);
  });

  testWidgets('one hidden match reads 1 MORE, and tapping it shows both',
      (tester) async {
    await _pump(tester);
    await _search(tester, 'chip r');
    expect(find.text(_row), findsNothing);
    expect(find.text('1 MORE IN OTHER CATEGORIES · SHOW ALL'), findsOneWidget);

    await tester.tap(_hintFinder);
    await tester.pump();
    expect(find.text(_row), findsOneWidget);
    expect(_hintFinder, findsNothing, reason: 'mirror: nothing is hidden under All');
    expect(find.text('RESULTS · ALL CATEGORIES'), findsOneWidget);
  });

  testWidgets('an own exercise shows under any chip and is not counted',
      (tester) async {
    await _pump(tester);
    await _search(tester, 'chip own');
    expect(find.text(_own), findsOneWidget);
    expect(_hintFinder, findsNothing,
        reason: 'the own row ignores the chip, so nothing is hidden');
    expect(find.text('No matching exercises found'), findsNothing);
  });

  testWidgets('a taken row hidden by the chip is counted', (tester) async {
    await _pump(tester, taken: {'chip row test'});
    await _search(tester, 'chip row');
    expect(find.text(_row), findsNothing);
    expect(find.text('1 MORE IN OTHER CATEGORIES · SHOW ALL'), findsOneWidget);
    expect(find.text('No matching exercises found'), findsNothing);
  });

  testWidgets('mirror: no query means the chip is a plain filter with no hint',
      (tester) async {
    await _pump(tester);
    expect(find.text(_squat), findsOneWidget);
    expect(find.text(_row), findsNothing);
    expect(_hintFinder, findsNothing);
  });

  testWidgets('a spaces-only query is no search', (tester) async {
    await _pump(tester);
    await _search(tester, '   ');
    expect(find.text('LIBRARY · LEGS'), findsOneWidget);
    expect(find.text(_row), findsNothing);
    expect(_hintFinder, findsNothing);
  });

  test('the add sheet narrows through narrowPickerRows and renders the hint', () {
    final src = _stripComments(File(
            'lib/features/train/screens/active_workout/exercise_picker_sheet.dart')
        .readAsStringSync());
    expect(src, contains('narrowPickerRows('));
    // The hint is the ONE shared widget, so the two sheets word it alike.
    expect(src, contains('PickerChipHint('));
    expect(src, contains("_selectedCategory = 'All'"));
    expect(src, contains('_hiddenByChip'));
    final lib = File('lib/features/train/screens/active_workout/screen.dart')
        .readAsStringSync();
    expect(lib, contains("import '../../services/picker_narrowing.dart';"));
  });

  testWidgets('PickerChipHint states the count and SHOW ALL fires the callback',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PickerChipHint(hiddenByChip: 3, onShowAll: () => taps++),
      ),
    ));
    expect(find.text('3 MORE IN OTHER CATEGORIES · SHOW ALL'), findsOneWidget);
    await tester.tap(find.byKey(PickerChipHint.hintKey));
    expect(taps, 1);
  });
}
