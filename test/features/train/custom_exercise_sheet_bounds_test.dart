// number-field 3c-2d (diagnose 9b4f2e), the custom exercise sheet as the user
// sees it: Default Sets / Duration on the shared number field (refused, never
// cut; the blank default in the hint), Default Reps through its own formatter,
// the coach's bounds refused INSIDE the sheet (never a snackbar behind it),
// a legacy row that breaks a bound still saves when the bound field is left
// alone, and a range like 8-12 stored as typed.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/custom_exercise_rules.dart';
import 'package:icanbefitter/features/train/widgets/create_custom_exercise_sheet.dart';

import 'log_exercise/card_harness.dart';

Future<void> _clear(WidgetTester tester) => tester.runAsync(() async {
      await HiveService.instance.customBox.clear();
      await HiveService.instance.exerciseBox.clear();
    });

Future<void> _pumpSheet(WidgetTester tester,
    {Map<String, dynamic>? existing}) async {
  final nav = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Scaffold()));
  unawaited(nav.currentState!.push(MaterialPageRoute<void>(
      builder: (_) =>
          Scaffold(body: CreateCustomExerciseSheet(existing: existing)))));
  await tester.pumpAndSettle();
}

Finder get _sets => find.byKey(const Key('custom_default_sets'));
Finder get _reps => find.byKey(const Key('custom_default_reps'));
Finder get _error => find.byKey(const Key('custom_exercise_error'));
String _text(WidgetTester tester, Finder f) =>
    tester.widget<TextField>(f).controller!.text;

List<Map> _rows() =>
    HiveService.instance.customBox.values.whereType<Map>().toList();

Future<void> _save(WidgetTester tester) async {
  // The sheet is capped at 85% of the screen: scroll SAVE into view first.
  await tester.ensureVisible(find.text('SAVE'));
  await tester.pumpAndSettle();
  await tapWithRealIo(tester, find.text('SAVE'));
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
}

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('sets refuse a 3rd digit; Next on sets, Done on reps; the hint '
      'and the live reps limit show', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(_sets, '10');
    await tester.enterText(_sets, '100');
    expect(_text(tester, _sets), '10');
    expect(tester.widget<TextField>(_sets).textInputAction,
        TextInputAction.next);
    expect(tester.widget<TextField>(_reps).textInputAction,
        TextInputAction.done);
    expect(find.text('Logged sets allow up to 60'), findsOneWidget);
    await tester.enterText(_reps, '8');
    await tester.enterText(_reps, '8x');
    expect(_text(tester, _reps), '8', reason: 'the reps formatter is wired');
    await tester.enterText(_sets, '');
    await tester.pump();
    expect(find.text('3 if empty'), findsOneWidget);
  });

  testWidgets('reps 12-8 is refused inside the sheet; nothing is stored',
      (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Band Row');
    await tester.enterText(_reps, '12-8');
    await _save(tester);
    expect(_error, findsOneWidget);
    expect(find.text(kCustomRepsBoundMessage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(_rows(), isEmpty);
    expect(find.byType(CreateCustomExerciseSheet), findsOneWidget);
  });

  testWidgets('11 sets are refused inside the sheet', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Band Row');
    await tester.enterText(_sets, '11');
    await _save(tester);
    expect(find.text(kCustomSetsBoundMessage), findsOneWidget);
    expect(_rows(), isEmpty);
  });

  testWidgets('a duplicate name is shown inside the sheet, not in a snackbar',
      (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await tester.runAsync(() => HiveService.instance.exerciseBox.put('E1', {
          'id': 'E1',
          'name': 'Band Row',
          'category': 'Pull',
          'logging_type': 'weight_reps',
        }));
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Band Row');
    await _save(tester);
    expect(
        find.text(WardroomCopy.customExerciseNameTakenTemplate
            .replaceAll('{exercise}', 'Band Row')),
        findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('8-12 and 4 sets are stored as typed', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Band Row');
    await tester.enterText(_sets, '4');
    await tester.enterText(_reps, '8-12');
    await _save(tester);
    expect(_error, findsNothing);
    final row = _rows().single;
    expect(row['default_reps'], '8-12');
    expect(row['default_sets'], 4);
  });

  testWidgets('a legacy row with 12 sets saves when only sharing changes; '
      'changing its sets to 11 is refused', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    final row = <String, dynamic>{
      'id': 'b1111111-1111-4111-8111-111111111111',
      'name': 'Legacy Row',
      'category': 'Pull',
      'logging_type': 'weight_reps',
      'default_sets': 12,
      'default_reps': 'AMRAP',
      'primary_muscles': <String>[],
      'equipment_needed': <String>[],
      'approved_for_library': false,
      'submitted_to_library': false,
      'created_at': '2026-12-01T08:00:00+05:30',
    };
    await tester.runAsync(
        () => HiveService.instance.customBox.put('custom_exercise_1', row));
    await _pumpSheet(tester, existing: {...row, '_key': 'custom_exercise_1'});
    await tester.enterText(_sets, '11');
    await _save(tester);
    expect(find.text(kCustomSetsBoundMessage), findsOneWidget);
    expect((_rows().single)['default_sets'], 12, reason: 'nothing written');
    await tester.enterText(_sets, '12');
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await _save(tester);
    final saved = _rows().single;
    expect(saved['submitted_to_library'], isTrue);
    expect(saved['default_sets'], 12);
    expect(saved['default_reps'], 'AMRAP');
  });
}
