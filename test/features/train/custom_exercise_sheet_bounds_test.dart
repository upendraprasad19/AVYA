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
  // A tall phone, so the whole sheet (capped at 85% of the screen) and its
  // SAVE fit even with the inline reason line showing.
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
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

  testWidgets('what the name field lets in is a name the rule takes: 60 Hindi '
      'letters with their sign, no 61st (OI-756)', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    final name = find.byType(TextField).first;
    await tester.enterText(name, '\u0915\u0940' * 61);
    expect(_text(tester, name), '\u0915\u0940' * 60);
    await _save(tester);
    expect(_rows().single['name'], '\u0915\u0940' * 60);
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

  Map<String, dynamic> coachRow(Map<String, dynamic> of) => {
        'id': 'c1111111-1111-4111-8111-111111111111',
        'name': 'Coach Row',
        'default_sets': 3,
        'primary_muscles': <String>[],
        'equipment_needed': <String>['bodyweight'],
        'approved_for_library': false,
        'submitted_to_library': false,
        'created_at': '2026-12-01T08:00:00+05:30',
        ...of,
      };

  for (final (type, category, words, kept) in [
    ('weighted_bodyweight', 'calisthenics',
        ['Calisthenics', 'Reps + added weight'], {'default_reps': '8'}),
    ('cardio', 'pull', ['Pull', 'Time + distance'],
        {'default_duration_seconds': 1200}),
    ('distance', 'legs', ['Legs', 'Distance + weight'], {'default_reps': '40'}),
  ]) {
    testWidgets('O19: a $type exercise of the coach opens with its words and an '
        'untouched SAVE keeps its row', (tester) async {
      await ensureHive(tester);
      await _clear(tester);
      final row =
          coachRow({'logging_type': type, 'category': category, ...kept});
      await tester.runAsync(
          () => HiveService.instance.customBox.put('custom_exercise_1', row));
      await _pumpSheet(tester, existing: {...row, '_key': 'custom_exercise_1'});
      expect(tester.takeException(), isNull);
      for (final w in words) {
        expect(find.text(w), findsOneWidget);
      }
      await _save(tester);
      expect(_error, findsNothing);
      final saved = _rows().single;
      expect(saved['logging_type'], type);
      expect(saved['category'], category);
      for (final MapEntry(:key, :value) in kept.entries) {
        expect(saved[key], value, reason: key);
      }
    });
  }

  testWidgets('O19: no word stands twice in a list', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester, existing: {
      ...coachRow({'logging_type': 'reps_only', 'category': 'pull'}),
      '_key': 'custom_exercise_1',
    });
    await tester.tap(find.text('Reps only'));
    await tester.pumpAndSettle();
    // The box behind the open list, and one item in it.
    expect(find.text('Reps only'), findsNWidgets(2));
    await tester.tap(find.text('Reps only').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pull'));
    await tester.pumpAndSettle();
    expect(find.text('Pull'), findsNWidgets(2));
    expect(find.text('Push'), findsOneWidget);
  });

  testWidgets('O19: a restored run keeps its time under the app key',
      (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    final row = coachRow({
      'logging_type': 'cardio',
      'category': 'cardio',
      'default_duration_secs': 900,
    });
    await tester.runAsync(
        () => HiveService.instance.customBox.put('custom_exercise_1', row));
    await _pumpSheet(tester, existing: {...row, '_key': 'custom_exercise_1'});
    await _save(tester);
    expect(_rows().single['default_duration_seconds'], 900);
    expect(_rows().single.containsKey('default_duration_secs'), isFalse);
  });

  testWidgets('O19 mirror: another type drops what belonged to the old one',
      (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    final row = coachRow({
      'logging_type': 'weighted_bodyweight',
      'category': 'push',
      'default_reps': '8',
    });
    await tester.runAsync(
        () => HiveService.instance.customBox.put('custom_exercise_1', row));
    await _pumpSheet(tester, existing: {...row, '_key': 'custom_exercise_1'});
    await tester.tap(find.text('Reps + added weight'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Time + distance').last);
    await tester.pumpAndSettle();
    await _save(tester);
    expect(_rows().single['logging_type'], 'cardio');
    expect(_rows().single.containsKey('default_reps'), isFalse);
  });

  Future<void> pickType(WidgetTester tester, String label) async {
    await tester.tap(find.text('Weight + reps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('B-pass P2-1: blank sets save 3; a blank timed duration saves 30',
      (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Band Row');
    await tester.enterText(_sets, '');
    await _save(tester);
    expect(_error, findsNothing);
    expect(_rows().single['default_sets'], 3);

    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Wall Sit');
    await pickType(tester, 'Timed');
    await tester.enterText(find.byKey(const Key('custom_default_duration')), '');
    await _save(tester);
    expect(_error, findsNothing);
    expect(_rows().single['default_duration_seconds'], 30);
  });

  testWidgets('B-pass P2-2: a bad reps text left behind a switch to Timed '
      'never blocks SAVE', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Wall Sit');
    await tester.enterText(_reps, '12-8');
    await pickType(tester, 'Timed');
    await _save(tester);
    expect(_error, findsNothing);
    final row = _rows().single;
    expect(row.containsKey('default_reps'), isFalse);
    expect(row['default_duration_seconds'], 30);
  });

  testWidgets('B-pass nit 1: the inline reason clears once a box changes',
      (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Band Row');
    await tester.enterText(_sets, '11');
    await _save(tester);
    expect(find.text(kCustomSetsBoundMessage), findsOneWidget);
    await tester.enterText(_sets, '4');
    await tester.pump();
    expect(_error, findsNothing);
    await tester.enterText(_reps, '12-8');
    await _save(tester);
    expect(find.text(kCustomRepsBoundMessage), findsOneWidget);
    await tester.enterText(_reps, '12');
    await tester.pump();
    expect(_error, findsNothing);
  });

  testWidgets('B-pass nit 1: a new SAVE clears the old reason even when it '
      'stops early (name cleared)', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, 'Band Row');
    await tester.enterText(_sets, '11');
    await _save(tester);
    expect(find.text(kCustomSetsBoundMessage), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await _save(tester);
    // OI-604 (d4f604): the early stop now says why (the one name rule); the
    // old reason is gone, nothing is written.
    expect(find.text(kCustomSetsBoundMessage), findsNothing);
    expect(find.text('Exercise name cannot be empty.'), findsOneWidget);
    expect(_rows(), isEmpty);
  });

  testWidgets('OI-604: a name of only spaces is refused with the rule\'s '
      'message; a one-character name saves', (tester) async {
    await ensureHive(tester);
    await _clear(tester);
    await _pumpSheet(tester);
    await tester.enterText(find.byType(TextField).first, '   ');
    await _save(tester);
    expect(find.text('Exercise name cannot be empty.'), findsOneWidget);
    expect(_rows(), isEmpty);
    await tester.enterText(find.byType(TextField).first, 'A');
    await _save(tester);
    expect(find.text('Exercise name cannot be empty.'), findsNothing);
    expect(_rows().length, 1);
  });
}
