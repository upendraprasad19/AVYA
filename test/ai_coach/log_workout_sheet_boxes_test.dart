// OI-697: the coach's Log workout sheet asks an exercise for what Train's card
// asks. Until then every row asked for reps and kg: a treadmill run had no
// place for its minutes, and a push-up row stayed incomplete (LOG WORKOUT grey,
// no reason shown) until somebody typed a 0 for its weight.
//
// Writer: the sheet's `log_set` payload -> ToolDispatcher `_executeLogSet` ->
// WorkoutWriteService.logExercise. Reader: the `exlog_` row.
//
// The first test renders every font family and weight before Hive is opened
// (CLAUDE.md 4.9). Real disk work runs in tester.runAsync.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/widgets/log_workout_sheet.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/features/train/widgets/set_input_row.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_button.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_number_input.dart';

import '../helpers/hive_test_setup.dart';

final _refProvider = Provider<Ref>((ref) => ref);

/// The app's six types, each with a library exercise of it. The library holds
/// no `weighted_bodyweight` row today; an own exercise can have it.
const _library = <String, String>{
  'Bench Press': 'weight_reps',
  'Push Up': 'bodyweight_reps',
  'Weighted Dip': 'weighted_bodyweight',
  'Plank': 'timed',
  'Treadmill Run': 'cardio',
  'Farmers Carry': 'distance',
};

void main() {
  testWidgets('fonts first', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        Text('a', style: AppTypography.body),
        Text('b', style: AppTypography.bodyS),
        Text('c', style: AppTypography.body.copyWith(fontSize: 13, fontWeight: FontWeight.w700)),
        Text('d', style: AppTypography.mono.copyWith(fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w800)),
        Text('e', style: AppTypography.h2.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
        const WardButton(label: 'LOG', onPressed: null),
      ]),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsOneWidget);
  });

  late Directory dir;
  late ProviderContainer container;

  /// One planned exercise in the writer's own shape.
  Map<String, dynamic> planned(String id, String name, String type, {String reps = '10', int sets = 3, double? weight}) =>
      PlannedExercise(exerciseId: id, exerciseName: name, loggingType: type, sets: sets, reps: reps, restSeconds: 60, suggestedWeight: weight).toMap();

  Future<void> open(WidgetTester tester, List<Map<String, dynamic>> exercises, {Map<String, Map<String, dynamic>> own = const {}}) async {
    await tester.runAsync(() async {
      dir = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      for (final e in _library.entries) {
        await HiveService.instance.exerciseBox.put(e.key, {'name': e.key, 'logging_type': e.value});
      }
      for (final e in own.entries) {
        await HiveService.instance.customBox.put(e.key, e.value);
      }
      await HiveService.instance.workoutBox.put('schedule_${istDateStr(nowWall())}', {'type': 'workout', 'status': 'planned', 'exercises': exercises});
    });
    container = ProviderContainer();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: LogWorkoutSheet())),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> close(WidgetTester tester) => tester.runAsync(() async {
        container.dispose();
        SyncService.pausedForSimulation = false;
        await tearDownHiveForTests(dir);
      });

  List<String> labels(WidgetTester tester) =>
      [for (final f in tester.widgetList<TextField>(find.byType(TextField))) f.decoration!.labelText!];
  Finder box(String label) => find.widgetWithText(TextField, label);
  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.enterText(box(label), text);
    await tester.pump();
  }

  bool canLog(WidgetTester tester) => tester.widget<WardButton>(find.byType(WardButton)).onPressed != null;
  String? said(WidgetTester tester) {
    final line = find.byKey(const Key('log_workout_sheet_bounds_error'));
    return line.evaluate().isEmpty ? null : tester.widget<Text>(line).data;
  }

  Future<List<ToolIntent>> confirm(WidgetTester tester) async {
    await tester.tap(find.text('LOG WORKOUT'));
    await tester.pumpAndSettle();
    return container.read(pendingToolIntentsProvider);
  }

  /// Runs [intent] through the dispatcher and returns the row it stored.
  Future<Map> stored(WidgetTester tester, ToolIntent intent, String name) async {
    final result = await tester.runAsync(() => ToolDispatcher.instance.execute(container.read(_refProvider), intent));
    expect(result!.success, isTrue, reason: result.errorMessage);
    return HiveService.instance.workoutBox.get(WorkoutWriteService.exlogKey(nowWall(), name)) as Map;
  }

  /// The digits of each box on the screen, by its label.
  Map<String, List<int>> digits(WidgetTester tester) => {
        for (final f in tester.widgetList<WardNumberInput>(find.byType(WardNumberInput)))
          (f.decoration.labelText ?? f.decoration.hintText)!: [f.maxIntDigits, f.maxDecimals],
      };

  testWidgets('every type Train\'s row knows: the same boxes, each as wide', (tester) async {
    final row = File('lib/features/train/widgets/set_input_row.dart').readAsStringSync();
    final inputs = row.substring(row.indexOf('List<Widget> _buildInputs()'), row.indexOf('_limits(SetField'));
    expect(RegExp(r"case '(\w+)':").allMatches(inputs).map((m) => m[1]).toSet(), _library.values.toSet(), reason: 'a type of Train\'s row this test does not know');
    for (final e in _library.entries) {
      final c = [for (var i = 0; i < 4; i++) TextEditingController()];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SetInputRow(
              loggingType: e.value, weightController: c[0], repsController: c[1], durationController: c[2], distanceController: c[3], setNumber: 1),
        ),
      ));
      final train = [for (final f in tester.widgetList<TextField>(find.byType(TextField))) f.decoration!.hintText!];
      final trainDigits = digits(tester);
      await tester.pumpWidget(const SizedBox());

      await open(tester, [planned(e.key, e.key, e.value)]);
      final sheet = labels(tester);
      expect(sheet.first, 'SETS');
      expect(sheet.skip(1).toSet(), train.toSet(), reason: '${e.value}: Train asks for $train');
      expect(sheet, hasLength(train.length + 1), reason: e.value);
      // REPS has always taken a third digit here, and says that 100 is too many.
      expect(digits(tester), {'SETS': [2, 0], ...trainDigits, if (trainDigits.containsKey('REPS')) 'REPS': [3, 0]}, reason: e.value);
      final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect([for (final f in fields) f.textInputAction == TextInputAction.done], [for (final f in fields) identical(f, fields.last)], reason: 'Next along the row, Done on its last box');
      for (final f in find.byType(TextField).evaluate()) {
        expect(f.size!.width, greaterThanOrEqualTo(64), reason: '${e.value}: a box with room for its digits');
      }
      await close(tester);
    }
  });

  testWidgets('the library\'s type before the plan\'s; a type nobody knows is a weight row', (tester) async {
    await open(tester, [
      planned('Push Up', 'Push Up', 'cardio'),
      planned('Zottman Row', 'Zottman Row', 'yoga'),
      planned('Zottman Row 2', 'Zottman Row 2', ''),
      {'exercise_name': 'Zottman Row 3', 'logging_type': 7},
    ]);
    expect(labels(tester), ['SETS', 'REPS', for (var i = 0; i < 3; i++) ...['SETS', 'REPS', 'KG']]);
    await close(tester);
  });

  testWidgets('a bodyweight day opens ready: nobody types a 0 for a weight', (tester) async {
    await open(tester, [planned('Push Up', 'Push Up', 'bodyweight_reps', reps: '8-12'), planned('Weighted Dip', 'Weighted Dip', 'weighted_bodyweight')]);
    expect(labels(tester), ['SETS', 'REPS', 'SETS', 'REPS', 'KG']);
    expect(canLog(tester), isTrue);
    await type(tester, 'KG', '7.5');
    final intents = await confirm(tester);
    expect(intents.map((i) => i.previewSummary), ['Log Push Up — 10 reps × 3 sets', 'Log Weighted Dip — 7.5kg × 10 × 3 sets']);
    expect(intents.first.payload, {'exerciseId': 'Push Up', 'weightKg': 0.0, 'reps': 10, 'sets': 3, 'date': istDateStr(nowWall())});
    final row = await stored(tester, intents.first, 'Push Up');
    expect([row['logging_type'], row['set_number'], (row['sets'] as List).map((s) => (s as Map)['reps']).toList()], ['bodyweight_reps', 3, [10, 10, 10]]);
    await close(tester);
  });

  testWidgets('a weight row still needs its weight', (tester) async {
    await open(tester, [planned('Bench Press', 'Bench Press', 'weight_reps')]);
    expect(canLog(tester), isFalse);
    await type(tester, 'KG', '1000');
    expect([canLog(tester), said(tester)], [false, 'Bench Press: $kWeightTooHighMessage'], reason: 'typed whole and refused in words');
    await type(tester, 'KG', '0');
    expect([canLog(tester), said(tester)], [true, null], reason: 'decided: the coach\'s door takes 0 kg from the chat too');
    await type(tester, 'KG', '60');
    expect(canLog(tester), isTrue);
    await type(tester, 'SETS', '');
    expect(canLog(tester), isFalse, reason: 'how many sets is not known');
    await type(tester, 'SETS', '4');
    expect((await confirm(tester)).single.payload.keys, ['exerciseId', 'weightKg', 'reps', 'sets', 'date']);
    await close(tester);
  });

  testWidgets('a run: its minutes, its km when there is one, in Train\'s words when it is too much', (tester) async {
    await open(tester, [planned('Treadmill Run', 'Treadmill Run', 'cardio', reps: '20 min', sets: 1)]);
    expect((tester.widget(box('MIN')) as TextField).controller!.text, '', reason: 'plan text is no prefill');
    expect(canLog(tester), isFalse);
    expect(said(tester), isNull, reason: 'a blank box is seen');
    await type(tester, 'MIN', '0');
    expect([canLog(tester), said(tester)], [false, 'Treadmill Run: $kEnterDurationMessage'], reason: 'a 0 is said, as in Train');
    await type(tester, 'SETS', '');
    expect(said(tester), isNull);
    await type(tester, 'SETS', '1');
    await type(tester, 'MIN', '0.01');
    expect(canLog(tester), isTrue, reason: 'one second, by the parser Train uses');
    await type(tester, 'MIN', '361');
    expect([canLog(tester), said(tester)], [false, 'Treadmill Run: $kSetMinutesMaxMessage']);
    await type(tester, 'MIN', '12.5');
    expect(canLog(tester), isTrue, reason: 'a run without its km is a run');
    await type(tester, 'KM', '301');
    expect([canLog(tester), said(tester)], [false, 'Treadmill Run: $kSetKmMaxMessage']);
    await type(tester, 'KM', '.');
    expect([canLog(tester), said(tester)], [true, null], reason: 'a dot with nothing around it is blank, as in Train');
    await type(tester, 'KM', '2.4');
    final intent = (await confirm(tester)).single;
    expect(intent.previewSummary, 'Log Treadmill Run — 12 min 30 s · 2.4 km × 1 set');
    expect(intent.payload, {'exerciseId': 'Treadmill Run', 'weightKg': 0.0, 'reps': 0, 'sets': 1, 'durationSeconds': 750, 'distanceKm': 2.4, 'date': istDateStr(nowWall())});
    final set = ((await stored(tester, intent, 'Treadmill Run'))['sets'] as List).single as Map;
    expect([set['duration_sec'], set['distance_km'], set['reps']], [750, 2.4, 0]);
    await close(tester);
  });

  testWidgets('a carry: its distance; the weight may stay blank', (tester) async {
    await open(tester, [planned('Farmers Carry', 'Farmers Carry', 'distance', sets: 2)]);
    expect(labels(tester), ['SETS', 'M', 'KG']);
    expect(canLog(tester), isFalse);
    await type(tester, 'M', '0');
    expect([canLog(tester), said(tester)], [false, 'Farmers Carry: $kEnterDistanceMessage']);
    await type(tester, 'M', '');
    expect(canLog(tester), isFalse, reason: 'the distance cannot be blank');
    await type(tester, 'M', '40.5');
    expect((tester.widget(box('M')) as TextField).controller!.text, isNot('40.5'), reason: 'whole metres');
    await type(tester, 'M', '1234567');
    expect((tester.widget(box('M')) as TextField).controller!.text, isNot('1234567'), reason: 'six digits');
    await type(tester, 'M', '300001');
    expect([canLog(tester), said(tester)], [false, 'Farmers Carry: $kSetMetresMaxMessage']);
    await type(tester, 'M', '40');
    expect(canLog(tester), isTrue);
    await type(tester, 'KG', '501');
    expect([canLog(tester), said(tester)], [false, 'Farmers Carry: $kWeightTooHighMessage'], reason: 'the bound of the coach\'s door, whatever the type');
    await type(tester, 'KG', '24');
    final intent = (await confirm(tester)).single;
    expect(intent.previewSummary, 'Log Farmers Carry — 24kg · 40 m × 2 sets');
    final sets = ((await stored(tester, intent, 'Farmers Carry'))['sets'] as List).cast<Map>();
    expect(sets.map((s) => [s['distance_km'], s['weight_kg'], s['reps']]), [
      [0.04, 24.0, 0],
      [0.04, 24.0, 0],
    ]);
    await close(tester);
  });

  testWidgets('an own exercise: its type; minutes alone stay cardio', (tester) async {
    await open(tester, [
      planned('own1', 'Stair Sprint', 'cardio', sets: 1),
      planned('own2', 'Wall Lean', 'timed', sets: 1),
    ], own: {
      'custom_exercise_1': {'id': 'own1', 'type': 'exercise', 'name': 'Stair Sprint', 'logging_type': 'cardio'},
      'custom_exercise_2': {'id': 'own2', 'type': 'exercise', 'name': 'Wall Lean', 'logging_type': 'timed'},
    });
    expect(labels(tester), ['SETS', 'MIN', 'KM', 'SETS', 'SEC']);
    await type(tester, 'MIN', '10');
    await type(tester, 'SEC', '40');
    final intents = await confirm(tester);
    final run = await stored(tester, intents.first, 'Stair Sprint');
    expect([run['logging_type'], ((run['sets'] as List).single as Map)['duration_sec']], ['cardio', 600]);
    final hold = await stored(tester, intents.last, 'Wall Lean');
    expect([hold['logging_type'], ((hold['sets'] as List).single as Map)['duration_sec']], ['timed', 40]);
    expect(intents.last.payload.containsKey('loggingTypeHint'), isFalse);
    await close(tester);
  });

  testWidgets('an own exercise whose type was changed after the day was planned: asked and stored by the new one', (tester) async {
    await open(tester, [planned('own2', 'Wall Lean', 'weight_reps', sets: 1)], own: {
      'custom_exercise_2': {'id': 'own2', 'type': 'exercise', 'name': 'Wall Lean', 'logging_type': 'timed'},
    });
    expect(labels(tester), ['SETS', 'SEC']);
    await type(tester, 'SEC', '40');
    final hold = await stored(tester, (await confirm(tester)).single, 'Wall Lean');
    expect([hold['logging_type'], ((hold['sets'] as List).single as Map)['duration_sec']], ['timed', 40]);
    await close(tester);
  });

  testWidgets('an own run deleted since the day was planned: the plan\'s type, and minutes alone stay cardio', (tester) async {
    await open(tester, [planned('Stair Sprint', 'Stair Sprint', 'cardio', sets: 1)]);
    expect(labels(tester), ['SETS', 'MIN', 'KM']);
    await type(tester, 'MIN', '10');
    final intent = (await confirm(tester)).single;
    expect(intent.payload['loggingTypeHint'], 'cardio');
    final run = await stored(tester, intent, 'Stair Sprint');
    expect([run['logging_type'], ((run['sets'] as List).single as Map)['duration_sec']], ['cardio', 600]);
    await close(tester);
  });

  testWidgets('an own exercise whose row of today holds a time: the sheet says so before the dispatcher refuses', (tester) async {
    await open(tester, [planned('own1', 'Wall Lean', 'weight_reps')]);
    await tester.runAsync(() => HiveService.instance.workoutBox.put(WorkoutWriteService.exlogKey(nowWall(), 'Wall Lean'), {'exercise_name': 'Wall Lean', 'logging_type': 'timed', 'sets': const []}));
    await type(tester, 'KG', '20');
    expect([canLog(tester), said(tester)], [false, contains('logged by time')]);
    await close(tester);
  });

  testWidgets('two rows: Done on the last box of the last row only; a double tap logs once', (tester) async {
    await open(tester, [planned('Push Up', 'Push Up', 'bodyweight_reps'), planned('Weighted Dip', 'Weighted Dip', 'weighted_bodyweight')]);
    expect([for (final f in tester.widgetList<TextField>(find.byType(TextField))) f.textInputAction == TextInputAction.done], [false, false, false, false, true]);
    final press = tester.widget<WardButton>(find.byType(WardButton)).onPressed!;
    press();
    press();
    await tester.pumpAndSettle();
    expect(container.read(pendingToolIntentsProvider), hasLength(2), reason: 'one log for each row');
    await close(tester);
  });

  testWidgets('a small phone with large text: nothing runs over', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await open(tester, [for (final e in _library.entries) planned(e.key, e.key, e.value)]);
    expect(tester.takeException(), isNull);
    for (final f in find.byType(TextField).evaluate()) {
      expect(f.size!.width, greaterThanOrEqualTo(60));
    }
    await close(tester);
  });
}
