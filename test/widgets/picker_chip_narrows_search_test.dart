// BEHAVIOURAL (O16): in the swap sheet the category chip orders a typed search and hides no
// match: the chip's own first, then the rest under IN OTHER CATEGORIES.
//
// Reader: lib/features/train/widgets/exercise_swap_sheet.dart through
// lib/features/train/services/picker_narrowing.dart. The add sheet is driven through the
// whole screen in test/features/train/exercise_name_unique_screen_test.dart.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/widgets/exercise_swap_sheet.dart';
import 'package:icanbefitter/features/train/widgets/picker_others_heading.dart';

import '../features/train/log_exercise/card_harness.dart';
import '../helpers/large_text.dart';

const _squat = 'Chip Squat Test';
const _row = 'Chip Row Test';
const _press = 'Chip Press Test';
const _own = 'Chip Own Test';
const _bar = 'Chip Bar Test';
const _others = PickerOthersHeading.words;
const _current = 'Wall Slide Test';

Map<String, dynamic> _lib(String id, String name, String category,
        [String gear = 'bodyweight']) =>
    <String, dynamic>{
      'id': id,
      'name': name,
      'category': category,
      'logging_type': 'weight_reps',
      'equipment_needed': <String>[gear],
    };

Widget _sheet({
  String category = 'Legs',
  Set<String> taken = const {},
  String tier = 'full_gym',
  ValueChanged<SwapExerciseData>? onSelect,
  double scale = 1,
}) =>
    MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: ExerciseSwapSheet(
        key: UniqueKey(),
        currentExerciseName: _current,
        category: category,
        capability: EquipmentVocab.effectiveItems(tier, const [], const []),
        takenNames: taken,
        onSelect: onSelect ?? (_) {},
      ),
    ),
  );

Future<void> _pump(
  WidgetTester tester, {
  String category = 'Legs',
  Set<String> taken = const {},
  String tier = 'full_gym',
  ValueChanged<SwapExerciseData>? onSelect,
  Size size = const Size(900, 3000),
  double scale = 1,
}) async {
  await ensureHive(tester);
  await seedLibrary(tester, rows: [
    _lib('C1', _squat, 'Legs'),
    _lib('C2', _row, 'Pull'),
    _lib('C3', _press, 'Push'),
    _lib('C4', _bar, 'Pull', 'barbell'),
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
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(_sheet(
      category: category,
      taken: taken,
      tier: tier,
      onSelect: onSelect,
      scale: scale));
  await tester.pump();
}

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('chip Legs + a query: the Legs row first, then every other match',
      (tester) async {
    await _pump(tester);
    await _search(tester, 'chip');
    expect(find.text('RESULTS · LEGS'), findsOneWidget);
    expect(_top(tester, _squat), lessThan(_top(tester, _own)));
    expect(_top(tester, _own), lessThan(_top(tester, _others)));
    for (final name in [_row, _press, _bar]) {
      expect(find.text(name), findsOneWidget, reason: '$name, once');
      expect(_top(tester, name), greaterThan(_top(tester, _others)));
    }
    expect(find.text('No matching exercises found'), findsNothing);
  });

  testWidgets('a match outside the equipment stands last in the other part',
      (tester) async {
    await _pump(tester, tier: 'bodyweight');
    await _search(tester, 'chip');
    expect(_top(tester, _bar), greaterThan(_top(tester, _press)));
    expect(find.text('MORE FROM THE LIBRARY'), findsNothing,
        reason: 'the one row outside the equipment belongs to another category');
  });

  testWidgets('no match under the chip: the heading is there, RESULTS is not, '
      'and the row swaps', (tester) async {
    SwapExerciseData? picked;
    await _pump(tester, onSelect: (d) => picked = d);
    await _search(tester, 'chip row');
    expect(find.text('RESULTS · LEGS'), findsNothing);
    expect(find.text(_others), findsOneWidget);
    expect(find.text('No matching exercises found'), findsNothing);
    await tester.tap(find.text('SELECT'));
    expect(picked?.name, _row);
  });

  testWidgets('the heading is one for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    await _search(tester, 'chip row');
    expect(tester.getSemantics(find.text(_others)),
        matchesSemantics(label: _others, isHeader: true));
    handle.dispose();
  });

  testWidgets('chip All: one list, no heading', (tester) async {
    await _pump(tester, category: 'All');
    await _search(tester, 'chip');
    expect(find.text('RESULTS · ALL CATEGORIES'), findsOneWidget);
    expect(find.text(_row), findsOneWidget);
    expect(find.text(_others), findsNothing);
  });

  testWidgets('an own exercise shows under any chip, not under the heading',
      (tester) async {
    await _pump(tester);
    await _search(tester, 'chip own');
    expect(find.text(_own), findsOneWidget);
    expect(find.text(_others), findsNothing);
    expect(find.text('RESULTS · LEGS'), findsNothing,
        reason: 'no heading over nothing');
    expect(find.text('No matching exercises found'), findsNothing);
  });

  testWidgets('a taken row of another category shows and stays dead',
      (tester) async {
    SwapExerciseData? picked;
    await _pump(tester,
        taken: {'chip row test'}, onSelect: (d) => picked = d);
    await _search(tester, 'chip row');
    expect(find.text(_row), findsOneWidget);
    expect(find.text('SELECT'), findsNothing);
    await tester.tap(find.text(_row));
    expect(picked, isNull);
  });

  testWidgets('a row tells its category and type in plain words (O19)',
      (tester) async {
    await _pump(tester);
    expect(find.text('Legs · Weight + reps'), findsOneWidget);
    expect(find.text('Custom · Push · Weight + reps'), findsOneWidget);
    await tester.runAsync(() async {
      await HiveService.instance.exerciseBox.put('C5', {
        ..._lib('C5', 'Chip Carry Test', 'full_body'),
        'logging_type': 'distance',
        'difficulty_level': 'intermediate',
      });
      await HiveService.instance.customBox.put('custom_exercise_bare', {
        'type': 'exercise',
        'id': 'custom_exercise_bare',
        'name': 'Chip Bare Test',
        'logging_type': 'bodyweight_reps',
      });
    });
    await tester.pumpWidget(_sheet());
    await tester.pump();
    await _search(tester, 'chip');
    expect(find.text('Full body · Distance + weight · Intermediate'),
        findsOneWidget);
    expect(find.text('Custom · Reps only'), findsOneWidget,
        reason: 'no category: no empty place');
    expect(find.textContaining('_'), findsNothing);
  });

  testWidgets('no match anywhere says so', (tester) async {
    await _pump(tester);
    await _search(tester, 'zzz');
    expect(find.text('No matching exercises found'), findsOneWidget);
    expect(find.text(_others), findsNothing);
    expect(find.text('RESULTS · LEGS'), findsNothing);
  });

  testWidgets('mirror: no query, or only spaces, and the chip is a plain filter',
      (tester) async {
    await _pump(tester);
    for (final typed in ['', '   ']) {
      await _search(tester, typed);
      expect(find.text('LIBRARY · LEGS'), findsOneWidget);
      expect(find.text(_squat), findsOneWidget);
      expect(find.text(_row), findsNothing);
      expect(find.text(_others), findsNothing);
    }
  });

  testWidgets('320 dp wide at text scale 2.0, in the real fonts',
      (tester) async {
    await tester.runAsync(() async {
      for (final (family, file) in [
        (AppTypography.fraunces, 'Fraunces'),
        (AppTypography.dmSans, 'DMSans'),
        (AppTypography.jetBrainsMono, 'JetBrainsMono'),
      ]) {
        final loader = FontLoader(family);
        for (final face in Directory('assets/fonts')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.contains('$file-') && f.path.endsWith('.ttf'))) {
          loader.addFont(face.readAsBytes().then(ByteData.sublistView));
        }
        await loader.load();
      }
    });
    final overflows = await collectOverflows(() async {
      await _pump(tester, size: const Size(320, 3000), scale: 2);
      await tester.runAsync(() => HiveService.instance.exerciseBox.put('C5', {
            ..._lib('C5', 'Chip Row Two', 'full_body'),
            'logging_type': 'distance',
            'difficulty_level': 'intermediate',
          }));
      await tester.pumpWidget(_sheet(scale: 2));
      await _search(tester, 'chip row');
    });
    expect(overflows, isEmpty);
    expectWhole(tester, find.text(_others));
    expectWhole(tester, find.text(_row));
    expect(find.text('Full body · Distance + weight · Intermediate'),
        findsOneWidget);
  });
}
