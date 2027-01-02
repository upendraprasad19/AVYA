// Every sheet a person types into shows a way out (founder, 2026-12-31;
// diagnose a41f7b). Part 1: the typed-input forms.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/weight_log_sheet.dart';
import 'package:icanbefitter/features/profile/providers/body_measurements_provider.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart';
import 'package:icanbefitter/features/profile/widgets/body_measurements_sheet.dart';
import 'package:icanbefitter/features/profile/widgets/biometric_sync_card.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/train/widgets/create_custom_exercise_sheet.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

import 'package:icanbefitter/features/ai_coach/widgets/compass_form_sheet.dart';
import 'package:icanbefitter/features/ai_coach/widgets/compass_tools_sheet.dart'
    show CompassAction;
import 'package:icanbefitter/features/nutrition/widgets/diet_plan_food_search_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/edit_macros_sheet.dart';

import '../../scripts/snackbar_persist_lib.dart' show blankStringsAndComments;
import '../../scripts/ui_reuse_lib.dart' show argumentsAt, callsOf;
import '../helpers/hive_test_setup.dart';

/// (file, marker of the class or method that builds the sheet's body).
const _bodies = <(String, String)>[
  ('lib/features/profile/widgets/body_measurements_sheet.dart',
      'class _BodyMeasurementsSheetState'),
  ('lib/features/ai_coach/widgets/log_workout_sheet.dart',
      'class _LogWorkoutSheetState'),
  ('lib/features/train/widgets/create_custom_exercise_sheet.dart',
      'class _CreateCustomExerciseSheetState'),
  ('lib/features/nutrition/widgets/edit_macros_sheet.dart',
      'class _EditMacrosSheetState'),
  ('lib/features/ai_coach/widgets/workout_log_confirm_card.dart',
      'class _ExerciseEditSheetState'),
  ('lib/features/nutrition/widgets/ai_breakdown_card.dart',
      'class _AiBreakdownCardState'),
  ('lib/features/home/widgets/weight_log_sheet.dart',
      'class _WeightLogSheetState'),
  ('lib/features/home/widgets/water_quick_sheet.dart',
      'class _EditWaterTargetSheetState'),
  ('lib/features/profile/widgets/biometric_sync_card.dart',
      'class _ManualSleepSheetState'),
  ('lib/features/nutrition/screens/nutrition_screen.dart',
      'Future<void> _saveAsTemplate('),
  ('lib/features/ai_coach/widgets/compass_form_sheet.dart',
      'class _CompassFormSheetState'),
  ('lib/features/nutrition/widgets/diet_plan_food_search_sheet.dart',
      'class _DietPlanFoodSearchSheetState'),
  ('lib/features/nutrition/widgets/diet_plan_portion_sheet.dart',
      'class _DietPlanPortionSheetState'),
  ('lib/features/train/screens/template_builder_screen.dart',
      'class _ExerciseSearchSheetState'),
  ('lib/features/train/screens/active_workout/exercise_picker_sheet.dart',
      'class _ExercisePickerSheetState'),
  ('lib/features/ai_coach/widgets/swap_exercise_coach_sheet.dart',
      'class _CoachSwapSheetState'),
];

/// Every opener: what its `showModalBottomSheet(...)` or
/// `showWardSheet(...)` call contains, and how
/// many calls in lib/ contain it.
const _openers = <(String, int)>[
  ('BodyMeasurementsSheet(onBodyFatApplied', 1),
  ('LogWorkoutSheet()', 1),
  ('CreateCustomExerciseSheet(', 5),
  ('EditMacrosSheet(meal', 1),
  ('_ExerciseEditSheet(', 1),
  ("_editField(", 1),
  ('WeightLogSheet()', 2),
  ('_EditWaterTargetSheet(', 1),
  ('ManualSleepSheet(', 1),
  ("'SAVE AS TEMPLATE'", 1),
  ('CompassFormSheet(action', 1),
  ('DietPlanFoodSearchSheet(', 1),
  ('DietPlanPortionSheet(', 1),
  ('_ExerciseSearchSheet(', 1),
  ('_ExercisePickerSheet(', 1),
  ('CoachSwapSheet()', 1),
];

/// The sheets whose opener pads for the keyboard, from the sheet's own
/// context. Every other sheet pads itself, so its opener must add nothing.
const _openerPads = <String, String>{
  '_editField(': 'MediaQuery.of(sheetContext).viewInsets',
  "'SAVE AS TEMPLATE'": 'MediaQuery.of(ctx).viewInsets',
  'DietPlanPortionSheet(': 'MediaQuery.of(ctx).viewInsets',
  'DietPlanFoodSearchSheet(': 'mq.viewInsets',
};

/// The index of the bracket closing the one at [open] (strings, comments and
/// `${}` skipped).
int _close(String s, int open) {
  var depth = 0;
  for (var k = open; k < s.length; k++) {
    if (s.startsWith('//', k)) {
      k = s.indexOf('\n', k);
      continue;
    }
    final c = s[k];
    if (c == "'" || c == '"') {
      for (k++; s[k] != c; k++) {
        if (s.startsWith(r'${', k)) {
          k = _close(s, k + 1);
        } else if (s[k] == r'\') {
          k++;
        }
      }
    } else if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      if (--depth == 0) return k;
    }
  }
  throw StateError('unbalanced');
}

String _body(String file, String marker) {
  final s = File(file).readAsStringSync();
  final at = s.indexOf(marker);
  expect(at, isNonNegative, reason: '$file has no $marker');
  // The first brace that opens a block: after the signature or class header.
  final brace = RegExp(r'\{\s*\n').firstMatch(s.substring(at))!.start + at;
  return s.substring(at, _close(s, brace));
}

List<(String, String)> _sheetCalls() {
  final calls = <(String, String)>[];
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart') ||
        f.path.replaceAll(r'\', '/') ==
            'lib/shared/widgets/wardroom/ward_sheet.dart') {
      continue;
    }
    final s = f.readAsStringSync();
    for (final m
        in RegExp(r'\bshow(?:ModalBottom|Ward)Sheet(<\(\{[^}]*\}\)>|<[^(]*)?\(').allMatches(s)) {
      final lineStart = s.lastIndexOf('\n', m.start) + 1;
      if (s.substring(lineStart, m.start).contains('//')) continue;
      calls.add((f.path, s.substring(m.start, _close(s, m.end - 1) + 1)));
    }
  }
  return calls;
}

class _HeldWrite extends MeasurementWriteNotifier {
  final gate = Completer<WriteResult>();

  @override
  Future<WriteResult> save({
    required Map<String, double> sites,
    required WriteSource source,
    required bool inchesUsed,
  }) =>
      gate.future;

  @override
  bool? lastUnitInches() => false;
}

class _LoadedHistory extends BodyMeasurementsNotifier {
  @override
  BodyMeasurementsState build() =>
      const BodyMeasurementsState(loaded: true, latest: {});
}

class _HeldWeight extends WeightLogNotifier {
  final gate = Completer<WeightLogResult>();

  @override
  Future<WeightLogResult> logWeight(double weightKg) => gate.future;
}

IconButton _closeButton(WidgetTester tester) => tester.widget<IconButton>(
    find.ancestor(
        of: find.byIcon(Icons.close), matching: find.byType(IconButton)));

Future<void> _open(
  WidgetTester tester,
  void Function(BuildContext) show, {
  List<Override> overrides = const [],
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      ...overrides,
    ],
    child: MaterialApp(
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The smallest phone, the keyboard up, with the app's own fonts.
Future<void> _smallPhone(WidgetTester tester) async {
  for (final (family, file) in [
    ('DM Sans', 'DMSans'),
    ('Fraunces', 'Fraunces'),
    ('JetBrains Mono', 'JetBrainsMono'),
  ]) {
    final loader = FontLoader(family);
    for (final face in Directory('assets/fonts')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('$file-') && f.path.endsWith('.ttf'))) {
      loader.addFont(
          Future.value(ByteData.sublistView(face.readAsBytesSync())));
    }
    await loader.load();
  }
  tester.view.physicalSize = const Size(360, 568);
  tester.view.devicePixelRatio = 1.0;
  tester.view.viewInsets = const FakeViewPadding(bottom: 300);
  addTearDown(tester.view.reset);
}

void main() {
  test('every typed-input sheet draws the close bar', () {
    for (final (file, marker) in _bodies) {
      expect(_body(file, marker), contains('SheetTopBar('),
          reason: '$file, $marker');
    }
  });

  test('every opener of those sheets keeps it below the status bar and leaves '
      'the keyboard to the sheet', () {
    final calls = _sheetCalls();
    for (final (needle, count) in _openers) {
      final found = [
        for (final (file, call) in calls)
          // The innermost call: a sheet that opens another one contains it.
          if (call.contains(needle) &&
              !calls.any((o) =>
                  o.$2 != call &&
                  call.contains(o.$2) &&
                  o.$2.contains(needle)))
            (file, call),
      ];
      expect(found.length, count,
          reason: 'openers of $needle: ${found.map((f) => f.$1).toList()}');
      for (final (file, call) in found) {
        if (call.startsWith('showWardSheet')) {
          // Tall, below the status bar, unless it says otherwise.
          final code = blankStringsAndComments(call);
          expect(argumentsAt(code, callsOf(['showWardSheet'], code).first)['tall'],
              isNot('false'), reason: '$file $needle');
        } else {
          expect(call, contains('isScrollControlled: true'), reason: '$file $needle');
          expect(call, contains('useSafeArea: true'), reason: '$file $needle');
        }
        // A page inside the tabs reads the keyboard height as 0; a second
        // padding on top of the sheet's own lifts it twice.
        final pads = _openerPads[needle];
        expect(call, pads == null ? isNot(contains('viewInsets')) : contains(pads),
            reason: '$file $needle');
      }
    }
  });

  testWidgets('a measurement save in flight turns the close button off',
      (tester) async {
    final write = _HeldWrite();
    await _open(tester, (c) => BodyMeasurementsSheet.show(c), overrides: [
      bodyMeasurementsProvider.overrideWith(_LoadedHistory.new),
      measurementWriteProvider.overrideWith(() => write),
    ]);
    expect(_closeButton(tester).onPressed, isNotNull);
    await tester.enterText(find.byType(TextField).first, '80');
    await tester.pump();
    await tester.ensureVisible(find.byType(ElevatedButton).last);
    await tester.tap(find.byType(ElevatedButton).last);
    await tester.pump();
    expect(_closeButton(tester).onPressed, isNull);
    write.gate.complete(WriteResult.fail('x'));
    await tester.pumpAndSettle();
    expect(_closeButton(tester).onPressed, isNotNull,
        reason: 'a failed save gives the way out back');
  });

  testWidgets('the measurements bar stays put while the form scrolls, below '
      'the status bar', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 47);
    tester.view.viewPadding = const FakeViewPadding(top: 47);
    addTearDown(tester.view.reset);
    await _open(tester, (c) => BodyMeasurementsSheet.show(c),
        textScale: 2.0,
        overrides: [
          bodyMeasurementsProvider.overrideWith(_LoadedHistory.new),
          measurementWriteProvider.overrideWith(_HeldWrite.new),
        ]);
    final close = find.byIcon(Icons.close);
    final before = tester.getRect(close);
    expect(before.top, greaterThanOrEqualTo(47));
    final title = find.text('BODY MEASUREMENTS');
    final titleBefore = tester.getTopLeft(title).dy;
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title).dy, lessThan(titleBefore),
        reason: 'the form scrolled');
    expect(tester.getRect(close), before);
  });

  testWidgets('a weight save in flight turns the close button off',
      (tester) async {
    final dir = (await tester.runAsync(setUpHiveForTests))!;
    // After the test body: the sheet is still mounted when it ends.
    addTearDown(() => tearDownHiveForTests(dir));
    final write = _HeldWeight();
    await _open(tester, (c) => showWeightLogSheet(c), overrides: [
      weightLogNotifierProvider.overrideWith(() => write),
    ]);
    await tester.enterText(find.byType(TextField), '80');
    await tester.pump();
    final Future<void> saving =
        (tester.state(find.byType(WeightLogSheet)) as dynamic).saveForTest();
    Object? thrown;
    unawaited(saving.catchError((Object e) {
      thrown = e;
    }));
    await tester.pump();
    expect(_closeButton(tester).onPressed, isNull);
    write.gate.completeError(StateError('disk'));
    await tester.pump();
    expect(thrown, isA<StateError>());
    expect(_closeButton(tester).onPressed, isNotNull,
        reason: 'a failed save gives the way out back');
  });

  // Presence only: a held SAVE needs a real disk write that hangs this
  // harness; the DELETE test below observes the same flag on screen.
  test('the exercise form rebuilds when SAVE starts, so the button goes off',
      () {
    expect(
        _body('lib/features/train/widgets/create_custom_exercise_sheet.dart',
            'Future<void> _save() async'),
        contains('setState(() => _saving = true)'));
  });

  testWidgets('edit macros keeps SAVE above the keyboard', (tester) async {
    final dir = (await tester.runAsync(setUpHiveForTests))!;
    addTearDown(() => tearDownHiveForTests(dir));
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.reset);
    await _open(
      tester,
      (c) => showEditMacrosSheet(c, {
        'id': 'nlog_1',
        'meal_type': 'lunch',
        'date': '2026-12-01',
        'total_calories': 500,
        'items': <Map<String, dynamic>>[],
      }),
    );
    final save = find.text('SAVE');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(480));
  });

  for (final action in [
    CompassAction.injuryForm,
    CompassAction.scheduleForm,
    CompassAction.switchForm,
    CompassAction.historyForm,
  ]) {
    testWidgets('$action fits a small phone with large text and the keyboard',
        (tester) async {
      await _smallPhone(tester);
      await _open(
        tester,
        (c) => showCompassFormSheet(c, action, onCompose: (_) {}),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('food search fits a small phone with large text and the keyboard',
      (tester) async {
    await _smallPhone(tester);
    await _open(
      tester,
      (c) => showDietPlanFoodSearchSheet(c,
          search: (_) => const [], role: null, hiddenCount: 3),
      textScale: 2.0,
    );
    expect(find.byType(SheetTopBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('log sleep fits a small phone with large text and the keyboard',
      (tester) async {
    await _smallPhone(tester);
    await _open(
      tester,
      (c) => showModalBottomSheet<void>(
        context: c,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const ManualSleepSheet(),
      ),
      textScale: 2.0,
    );
    expect(find.byType(SheetTopBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the exercise form keeps SAVE above the keyboard when its opener '
      'adds nothing, and the close button is off while it deletes',
      (tester) async {
    final dir = (await tester.runAsync(setUpHiveForTests))!;
    addTearDown(() => tearDownHiveForTests(dir));
    final row = <String, dynamic>{
      'name': 'My Row',
      'logging_type': 'weight_reps',
      'category': 'strength',
      'primary_muscles': <String>[],
      'equipment_needed': <String>[],
    };
    await tester.runAsync(() =>
        HiveService.instance.customBox.put('custom_exercise_1', {...row}));
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.reset);
    await _open(
      tester,
      // As the openers do: from a page inside a Scaffold, no padding added.
      (c) => showModalBottomSheet<void>(
        context: c,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => CreateCustomExerciseSheet(
            existing: {...row, '_key': 'custom_exercise_1'}),
      ),
    );
    await tester.ensureVisible(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('SAVE')).bottom, lessThanOrEqualTo(480));
    final delete = find.byKey(const Key('custom_exercise_delete'));
    await tester.ensureVisible(delete);
    await tester.pumpAndSettle();
    expect(_closeButton(tester).onPressed, isNotNull);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(_closeButton(tester).onPressed, isNull);
  });

}
