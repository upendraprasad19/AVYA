// SoT concept `exercise_name_unique_in_day` (OI-358): the REAL Active Workout
// screen and its REAL sheets, through `pumpScreen`. The writer contract lives in
// test/contracts/exercise_name_unique_in_day_behavioral_test.dart.
//
// On `main` the first three tests throw "Multiple widgets used the same
// GlobalKey": each one's guard is the only thing between it and that exception.
@Timeout(Duration(minutes: 6))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/widgets/create_custom_exercise_sheet.dart';
import 'package:icanbefitter/features/train/widgets/picker_others_heading.dart';

import 'log_exercise/card_harness.dart';
import '../../helpers/large_text.dart';

const _bench = 'Barbell Bench Press';
const _row = 'Seated Cable Row';
const _curl = 'Barbell Curl';
const _press = 'Overhead Press';
const _custom = 'Zercher Hold';

Map<String, dynamic> _lib(String id, String name) => {
      'id': id,
      'name': name,
      'category': 'Push',
      'primary_muscles': ['Chest'],
      'logging_type': 'weight_reps',
    };

final _library = [
  _lib('E1', _bench),
  _lib('E2', _row),
  _lib('E3', _curl),
  _lib('E4', _press),
];

const _takenTag = WardroomCopy.activeAlreadyInWorkoutTag;

String _takenMessage(String name) => WardroomCopy.activeAlreadyInWorkoutTemplate
    .replaceAll('{exercise}', name);

Future<ScreenHarness> _pump(WidgetTester tester, List<String> names) async {
  await ensureHive(tester);
  await tester.runAsync(() => HiveService.instance.customBox.clear());
  return pumpScreen(tester,
      exercises: [for (final n in names) exercise(name: n)],
      libraryRows: _library);
}

const _pose = "Child's Pose";
const _ownApostrophe = "Zed's Hold";

/// What a phone with smart punctuation types: a curly apostrophe, two spaces.
final _typedPose = 'child${String.fromCharCode(0x2019)}s  pose';

Future<ScreenHarness> _pumpWithPose(WidgetTester tester) async {
  await ensureHive(tester);
  await tester.runAsync(() => HiveService.instance.customBox.clear());
  return pumpScreen(tester,
      exercises: [exercise(name: _bench), exercise(name: _row)],
      libraryRows: [..._library, _lib('E5', _pose)]);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<String> _names(ScreenHarness h) =>
    h.state.exercises.map((e) => e.name).toList();

Finder _inSheet(Finder f) =>
    find.descendant(of: find.byType(BottomSheet).last, matching: f);

Future<void> _openAddPicker(WidgetTester tester) async {
  final add = find.text('+ ADD EXERCISE').first;
  await tester.ensureVisible(add);
  await tester.pump();
  await tester.tap(add);
  await _settle(tester);
}

Future<void> _openSwapSheet(WidgetTester tester, int cardIndex) async {
  await tester.tap(find.byIcon(Icons.swap_horiz).at(cardIndex));
  await _settle(tester);
}

/// Fills the name on the open CreateCustomExerciseSheet and saves it for real.
Future<void> _createCustom(WidgetTester tester, String name) async {
  await tester.enterText(
      find.descendant(
          of: find.byType(BottomSheet).last, matching: find.byType(TextField)).first,
      name);
  await tester.pump();
  await tester.ensureVisible(_inSheet(find.text('SAVE')));
  await tester.pump();
  await tapWithRealIo(tester, _inSheet(find.text('SAVE')));
  // The sheet closes, and onCreated runs, only after the real write.
  final sheet = find.byType(CreateCustomExerciseSheet);
  await pumpUntilRealIoDone(tester, () => sheet.evaluate().isEmpty,
      what: 'saving the custom exercise');
  await _settle(tester);
}

/// SAVE a name the exercise list already holds (founder 2026-11-25, A16: "why should there be
/// duplicate names?"): the sheet refuses with a message and STAYS open, so the user can type
/// another name or search for the existing exercise. Waits on the message, not the sheet.
Future<void> _createCustomRefused(WidgetTester tester, String name) async {
  await tester.enterText(
      find.descendant(
          of: find.byType(BottomSheet).last, matching: find.byType(TextField)).first,
      name);
  await tester.pump();
  await tester.ensureVisible(_inSheet(find.text('SAVE')));
  await tester.pump();
  await tapWithRealIo(tester, _inSheet(find.text('SAVE')));
  final message = find.text(
      WardroomCopy.customExerciseNameTakenTemplate.replaceAll('{exercise}', name));
  await pumpUntilRealIoDone(tester, () => message.evaluate().isNotEmpty,
      what: 'the duplicate-name refusal');
  await _settle(tester);
}

bool _customNamed(String name) => HiveService.instance.customBox.values
    .whereType<Map>()
    .any((m) => m['name'] == name);

/// The swap sheet's own "+ ADD EXERCISE": create a custom, auto-swap it in.
Future<void> _swapToNewCustom(WidgetTester tester, int cardIndex, String name) async {
  await _openSwapSheet(tester, cardIndex);
  await tester.tap(_inSheet(find.text('+ ADD EXERCISE')));
  await _settle(tester);
  await _createCustom(tester, name);
}

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  group('the crash itself', () {
    testWidgets('A: adding a name in the session', (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      h.notifier.addExercise(exercise(name: _bench));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_names(h), [_bench, _row]);
    });

    testWidgets('B: swapping into a name in another slot', (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      h.notifier.swapExercise(1, exercise(name: _bench));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_names(h), [_bench, _row]);
    });

    testWidgets('C: starting a stored day that already holds a name twice',
        (tester) async {
      final h = await _pump(tester, [_row]);
      h.notifier.startWorkout(WorkoutDayData(dayNumber: 1, name: 'D', exercises: [
        exercise(name: _bench),
        exercise(name: _bench),
        exercise(name: _row),
      ]));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_names(h), [_bench, _row]);
      h.notifier.cancelWorkout();
      await tester.pump();
    });
  });

  group('Add picker', () {
    testWidgets('a name in the session is shown, findable and cannot be tapped',
        (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _openAddPicker(tester);
      expect(_inSheet(find.text(_takenTag)), findsNWidgets(2));

      await tester.enterText(_inSheet(find.byType(TextField)).first, 'bench');
      await _settle(tester);
      expect(_inSheet(find.text(_bench)), findsOneWidget,
          reason: 'greyed, not hidden: the user must see why');

      await tester.tap(_inSheet(find.text(_bench)));
      await _settle(tester);
      expect(_names(h), [_bench, _row]);
      expect(find.byType(BottomSheet), findsOneWidget, reason: 'nothing happened');
    });

    // f2a6c8: a name the create guard calls taken must be one the search finds,
    // or the refusal sends the user to look for something search cannot show.
    testWidgets('Add picker search ignores curly apostrophes and extra spaces',
        (tester) async {
      await _pumpWithPose(tester);
      await _openAddPicker(tester);
      await tester.enterText(_inSheet(find.byType(TextField)).first, _typedPose);
      await _settle(tester);
      expect(_inSheet(find.text(_pose)), findsOneWidget);
      expect(_inSheet(find.text(_curl)), findsNothing,
          reason: 'mirror: the search still narrows');
    });

    testWidgets('Swap sheet search does too, for the list and for own exercises',
        (tester) async {
      await _pumpWithPose(tester);
      await tester.runAsync(() => HiveService.instance.customBox.put(
          'custom_exercise_zed', <String, dynamic>{
        'id': 'custom_exercise_zed',
        'name': _ownApostrophe,
        'type': 'exercise',
        'category': 'Push',
        'logging_type': 'weight_reps',
      }));
      await _openSwapSheet(tester, 0);
      await tester.enterText(_inSheet(find.byType(TextField)).first, _typedPose);
      await _settle(tester);
      expect(_inSheet(find.text(_pose)), findsOneWidget);
      expect(_inSheet(find.text(_curl)), findsNothing);

      await tester.enterText(_inSheet(find.byType(TextField)).first,
          'zed${String.fromCharCode(0x2019)}s  hold');
      await _settle(tester);
      expect(_inSheet(find.text(_ownApostrophe)), findsOneWidget);
    });

    testWidgets('a hold from the list comes in seconds, a rep row keeps its text (OI-766)', (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.customBox.clear());
      final h = await pumpScreen(tester, exercises: [exercise(name: _bench)], libraryRows: [
        ..._library,
        {..._lib('E55', 'Dead Bug'), 'logging_type': 'timed', 'default_reps': '30-60 sec each'},
        {..._lib('E67', 'Mountain Climber'), 'logging_type': 'bodyweight_reps', 'default_reps': '20-30'},
        {..._lib('E68', 'Shadow Boxing'), 'logging_type': 'timed', 'default_reps': '3 min rounds'},
        // An own hold carries its seconds in a field of their own; a number where a text belongs is no crash.
        {..._lib('E69', 'My Own Hold'), 'logging_type': 'timed', 'default_reps': '10', 'default_duration_seconds': 75},
        {..._lib('E70', 'Odd Row Hold'), 'logging_type': 'timed', 'default_reps': 20},
      ]);
      for (final name in ['Dead Bug', 'Mountain Climber', 'Shadow Boxing', 'My Own Hold', 'Odd Row Hold']) {
        await _openAddPicker(tester);
        await tester.enterText(_inSheet(find.byType(TextField)).first, name);
        await _settle(tester);
        await tester.tap(_inSheet(find.text(name)).last);
        await _settle(tester);
      }
      expect({for (final e in h.state.exercises.skip(1)) e.name: e.reps}, {
        'Dead Bug': '45',
        'Mountain Climber': '20-30',
        'Shadow Boxing': '180',
        'My Own Hold': '75',
        'Odd Row Hold': '30',
      });
      expect(find.textContaining('45s ·', findRichText: true, skipOffstage: false), findsWidgets);
      expect(find.textContaining('eachs', findRichText: true, skipOffstage: false), findsNothing);
    });

    testWidgets('a new name still adds and closes the sheet', (tester) async {
      final h = await _pump(tester, [_bench]);
      await _openAddPicker(tester);
      await tester.tap(_inSheet(find.text(_curl)));
      await _settle(tester);
      expect(_names(h), [_bench, _curl]);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('create-custom named like a session exercise: refused in the sheet, nothing created',
        (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _openAddPicker(tester);
      await tester.tap(_inSheet(find.text('+ CREATE CUSTOM')));
      await _settle(tester);
      await _createCustomRefused(tester, _bench);

      expect(_names(h), [_bench, _row]);
      expect(find.byType(CreateCustomExerciseSheet), findsOneWidget,
          reason: 'the sheet stays open so the user can change the name');
      expect(_customNamed(_bench), isFalse,
          reason: 'founder 2026-11-25: a duplicate name is not kept in the library');
      expect(find.text(_takenMessage(_bench)), findsNothing,
          reason: 'refused at the sheet, before it ever reaches the workout');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'create-custom named like a session row that is in NO list: the workout refuses the add and says so',
        (tester) async {
      // `Zercher Hold` is in the session (an old plan or coach-made row) but in neither
      // the library nor the customs, so the create is allowed and the workout's own
      // guard is the one that refuses.
      final h = await _pump(tester, [_custom, _row]);
      await _openAddPicker(tester);
      await tester.tap(_inSheet(find.text('+ CREATE CUSTOM')));
      await _settle(tester);
      await _createCustom(tester, _custom);

      expect(_names(h), [_custom, _row]);
      expect(find.text(_takenMessage(_custom)), findsOneWidget);
      expect(_customNamed(_custom), isTrue, reason: 'the new exercise itself is kept');
      expect(tester.takeException(), isNull);
    });

    testWidgets('create-custom named like a library exercise that is NOT in the session: refused too',
        (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _openAddPicker(tester);
      await tester.tap(_inSheet(find.text('+ CREATE CUSTOM')));
      await _settle(tester);
      await _createCustomRefused(tester, _curl);

      expect(_names(h), [_bench, _row]);
      expect(find.byType(CreateCustomExerciseSheet), findsOneWidget);
      expect(_customNamed(_curl), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('create-custom: case and spaces do not get around it',
        (tester) async {
      await _pump(tester, [_bench]);
      await _openAddPicker(tester);
      await tester.tap(_inSheet(find.text('+ CREATE CUSTOM')));
      await _settle(tester);
      await _createCustomRefused(tester, 'barbell CURL');

      expect(find.byType(CreateCustomExerciseSheet), findsOneWidget);
      expect(_customNamed('barbell CURL'), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  // Founder 2026-11-28: a user adding mid-workout can pick ANY exercise. Their equipment
  // only orders the list, through PickerRows.
  group('Add picker offers every exercise', () {
    // The harness keeps one Hive dir per file: the bodyweight profile must not leak.
    tearDown(() => HiveService.instance.userBox.delete('profile'));

    testWidgets('theirs first, one name once, and a barbell row adds',
        (tester) async {
      await ensureHive(tester);
      await tester.runAsync(() => HiveService.instance.customBox.clear());
      Map<String, dynamic> gear(String id, String name, List<String> equipment,
              {String category = 'Push'}) =>
          {..._lib(id, name), 'category': category, 'equipment_needed': equipment};
      // The barbell row is keyed FIRST in Hive.
      final h = await pumpScreen(tester, exercises: [
        exercise(name: _bench)
      ], libraryRows: [
        gear('A0', 'Barbell Row Test', ['barbell']),
        gear('L1', 'Floor Press Test', ['bodyweight']),
        gear('Z1', 'Twin Test', ['barbell'], category: 'Core'),
        gear('Z2', 'Carry Test', ['barbell'], category: 'full_body'),
      ]);
      await tester.runAsync(() async {
        await HiveService.instance.userBox
            .put('profile', <String, dynamic>{'equipment_access': 'bodyweight'});
        await HiveService.instance.customBox.put(
            'custom_exercise_twin', <String, dynamic>{
          'id': 'custom_exercise_twin',
          'name': 'Twin Test',
          'type': 'exercise',
          'category': 'Flexibility',
          'primary_muscles': <String>['Own Muscle'],
          'logging_type': 'weight_reps',
          'equipment_needed': <String>[],
        });
      });
      await _openAddPicker(tester);
      double top(String name) => tester.getTopLeft(_inSheet(find.text(name))).dy;
      expect(top('Floor Press Test'), lessThan(top('Barbell Row Test')));
      expect(top('Twin Test'), lessThan(top('Barbell Row Test')));
      expect(_inSheet(find.text('Twin Test')), findsOneWidget);

      // Filed Flexibility, replacing a Core built-in: the Core chip still finds it.
      await tester.tap(_inSheet(find.text('CORE')).first);
      await _settle(tester);
      expect(_inSheet(find.text('Own Muscle')), findsOneWidget);
      expect(_inSheet(find.text('Floor Press Test')), findsNothing,
          reason: 'mirror: with nothing typed the chip still narrows');

      // A typed name can always be reached, whatever chip is selected: the
      // duplicate-name refusal tells the user to search it (81a2dd). The chip
      // orders a search and hides nothing (O16).
      final others = _inSheet(find.text(PickerOthersHeading.words));
      await tester.enterText(_inSheet(find.byType(TextField)).first, 'test');
      await _settle(tester);
      expect(top('Twin Test'), lessThan(tester.getTopLeft(others).dy));
      expect(top('Floor Press Test'), greaterThan(tester.getTopLeft(others).dy));
      expect(top('Floor Press Test'), lessThan(top('Barbell Row Test')));
      await tester.enterText(_inSheet(find.byType(TextField)).first, 'floor');
      await _settle(tester);
      expect(others, findsOneWidget, reason: 'the first row, with no Core match');
      expect(_inSheet(find.text('Floor Press Test')), findsOneWidget);
      expect(_inSheet(find.text('Twin Test')), findsNothing,
          reason: 'mirror: the search still narrows');
      expect(_inSheet(find.text('FULL BODY')), findsNothing);
      await tester.enterText(_inSheet(find.byType(TextField)).first, 'carry');
      await _settle(tester);
      expect(_inSheet(find.text('FULL BODY')), findsOneWidget,
          reason: 'the badge, not FULL_BODY (O19)');
      await tester.enterText(_inSheet(find.byType(TextField)).first, 'zzz');
      await _settle(tester);
      expect(others, findsNothing);
      expect(_inSheet(find.text('No exercises found')), findsOneWidget);

      await tester.enterText(_inSheet(find.byType(TextField)).first, 'barbell row');
      await _settle(tester);
      await tester.tap(_inSheet(find.text('Barbell Row Test')));
      await _settle(tester);
      expect(_names(h), [_bench, 'Barbell Row Test'],
          reason: 'a Push row, picked under the CORE chip');
    });

    testWidgets('a name of the session found under another chip stays dead',
        (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _openAddPicker(tester);
      await tester.tap(_inSheet(find.text('CORE')).first);
      await tester.enterText(_inSheet(find.byType(TextField)).first, _row);
      await _settle(tester);
      expect(_inSheet(find.text(PickerOthersHeading.words)), findsOneWidget);
      await tester.tap(_inSheet(find.text(_row)).last);
      await _settle(tester);
      expect(_inSheet(find.text(_takenTag)), findsOneWidget);
      expect(_names(h), [_bench, _row]);
    });
  });

  group('Swap sheet', () {
    testWidgets('another slot name is dead on the row body and has no SELECT',
        (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _openSwapSheet(tester, 0);
      expect(_inSheet(find.text(_row)), findsOneWidget);
      expect(_inSheet(find.text(_takenTag)), findsOneWidget);

      await tester.tap(_inSheet(find.text(_row)));
      await _settle(tester);
      expect(_names(h), [_bench, _row]);
      expect(find.byType(BottomSheet), findsOneWidget, reason: 'nothing happened');

      expect(_inSheet(find.text('SELECT')), findsNWidgets(2),
          reason: 'the other two library rows keep SELECT');
    });

    testWidgets('a new name still swaps', (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _openSwapSheet(tester, 1);
      await tester.tap(_inSheet(find.text('SELECT')).first);
      await _settle(tester);
      expect(_names(h)[0], _bench);
      expect(_names(h)[1], isNot(_row));
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('a custom row of the OUTGOING exercise is greyed too', (tester) async {
      final h = await _pump(tester, [_custom, _row]);
      await tester.runAsync(() => HiveService.instance.customBox.put(
          'custom_exercise_c1',
          {'id': 'c1', 'name': _custom, 'type': 'exercise', 'category': 'Push'}));
      await _openSwapSheet(tester, 0);
      // The sheet's header shows the outgoing name in the same text, and the
      // custom section sits below the fold of a lazy list. Search brings the
      // row into the tree; the second match is the row, not the header.
      await tester.enterText(_inSheet(find.byType(TextField)).first, 'zercher');
      await _settle(tester);
      expect(_inSheet(find.text(_custom)), findsNWidgets(2),
          reason: 'the header and the row');
      expect(_inSheet(find.text(_takenTag)), findsOneWidget);
      expect(_inSheet(find.text('SELECT')), findsNothing);

      await tester.tap(_inSheet(find.text(_custom)).last);
      await _settle(tester);
      expect(_names(h), [_custom, _row]);
      expect(find.byType(BottomSheet), findsOneWidget, reason: 'nothing happened');
    });

    testWidgets(
        'auto-swap into a session name that is in NO list: message, slot unchanged, no UNDO',
        (tester) async {
      final h = await _pump(tester, [_custom, _row]);
      await _swapToNewCustom(tester, 1, _custom);

      expect(_names(h), [_custom, _row]);
      expect(find.text(_takenMessage(_custom)), findsOneWidget);
      expect(find.text('UNDO'), findsNothing,
          reason: 'nothing was swapped, so there is nothing to undo');
      expect(tester.takeException(), isNull);
    });

    testWidgets('auto-swap into a session name: refused in the create sheet, slot unchanged, no UNDO',
        (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _openSwapSheet(tester, 1);
      await tester.tap(_inSheet(find.text('+ ADD EXERCISE')));
      await _settle(tester);
      await _createCustomRefused(tester, _bench);

      expect(_names(h), [_bench, _row]);
      expect(find.byType(CreateCustomExerciseSheet), findsOneWidget);
      expect(_customNamed(_bench), isFalse);
      expect(find.text('UNDO'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('swap UNDO', () {
    testWidgets('still restores in the plain case', (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _swapToNewCustom(tester, 1, _custom);
      expect(_names(h), [_bench, _custom]);
      await tester.tap(find.text('UNDO'));
      await _settle(tester);
      expect(_names(h), [_bench, _row]);
    });

    testWidgets('finds its slot after a removal shifted the indexes', (tester) async {
      final h = await _pump(tester, [_bench, _row, _curl]);
      await _swapToNewCustom(tester, 1, _custom);
      expect(_names(h), [_bench, _custom, _curl]);

      h.notifier.removeExercise(0);
      await tester.pump();
      expect(_names(h), [_custom, _curl]);

      await tester.tap(find.text('UNDO'));
      await _settle(tester);
      expect(_names(h), [_row, _curl],
          reason: 'the captured index 1 would have overwritten $_curl');
    });

    testWidgets('after the outgoing name was added back: message, no change',
        (tester) async {
      final h = await _pump(tester, [_bench, _row]);
      await _swapToNewCustom(tester, 1, _custom);
      h.notifier.addExercise(exercise(name: _row));
      await tester.pump();
      expect(_names(h), [_bench, _custom, _row]);

      await tester.tap(find.text('UNDO'));
      await _settle(tester);
      expect(_names(h), [_bench, _custom, _row]);
      expect(find.text(_takenMessage(_row)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
      'large text on a 320-wide phone: the ADD EXERCISE picker title and + CREATE CUSTOM stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await _pumpWithPose(tester);
      await _openAddPicker(tester);
    });
    final ours = reportsIn(reports, ['exercise_picker_sheet.dart']);
    expect(ours, isEmpty, reason: ours.join('\n'));
    final title = find.text('ADD EXERCISE');
    final create = find.text('+ CREATE CUSTOM');
    expect(title, findsOneWidget);
    expect(create, findsOneWidget);
    expect(tester.getBottomRight(title).dx, lessThanOrEqualTo(320));
    expect(tester.getBottomRight(create).dx, lessThanOrEqualTo(320));
    // the title and the button do not fit on one line: the button is below
    expect(tester.getTopLeft(create).dy,
        greaterThanOrEqualTo(tester.getBottomRight(title).dy - 0.5));
  });
}
