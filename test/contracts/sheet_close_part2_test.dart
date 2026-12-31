// The sheets a person reads or chooses from keep their way out, and nothing is
// pushed off a small phone (diagnose c58d2e).
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/widgets/compass_tools_sheet.dart';
import 'package:icanbefitter/features/home/widgets/day_detail_sheet.dart';
import 'package:icanbefitter/features/home/widgets/streak_explainer_sheet.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/rank_service_record_sheet.dart';
import 'package:icanbefitter/features/train/widgets/swap_picker_sheet.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_sheet.dart';

import '../helpers/hive_test_setup.dart';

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
  addTearDown(tester.view.reset);
}

/// Opens [sheet] as an app opener does.
Future<void> _open(
  WidgetTester tester,
  Widget sheet, {
  double textScale = 1.0,
  bool scrollControlled = false,
}) async {
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: scrollControlled,
              useSafeArea: scrollControlled,
              builder: (_) => sheet,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _day(String status, {int exercises = 15}) => {
      'date': '2031-03-10',
      'type': status == 'rest' ? 'rest' : 'workout',
      'status': status,
      'workout_name': 'Upper Pull and Core',
      'exercises': [
        for (var i = 0; i < exercises; i++)
          {'exercise_name': 'Exercise number $i', 'sets': 3, 'reps': '10'},
      ],
    };

void main() {
  late Directory dir;
  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() => tearDownHiveForTests(dir));

  testWidgets('START WORKOUT stays on screen over a long day', (tester) async {
    await _smallPhone(tester);
    await _open(
      tester,
      DayDetailSheet(
          date: DateTime.now(), schedule: _day('planned'), onStart: () {}),
      scrollControlled: true,
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.textContaining('START')).bottom,
        lessThanOrEqualTo(568));
    expect(find.byTooltip('Close'), findsOneWidget);
  });

  for (final status in ['planned', 'completed', 'rest']) {
    testWidgets('a $status day fits a small phone at large text',
        (tester) async {
      await _smallPhone(tester);
      await _open(
        tester,
        DayDetailSheet(
            date: DateTime.now(), schedule: _day(status), onStart: () {}),
        textScale: 2.0,
        scrollControlled: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Close'), findsOneWidget);
    });
  }

  for (final (name, sheet) in <(String, Widget)>[
    (
      'streak explainer',
      const StreakExplainerSheet(freezesAvailable: 0, isPro: false)
    ),
    ('proposal reason', const ProposalReasonSheet()),
    ('spent day swap', DaySwapSpentSheet(onSeePro: () {})),
  ]) {
    testWidgets('$name fits a small phone at large text', (tester) async {
      await _smallPhone(tester);
      await _open(tester, sheet, textScale: 2.0);
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Close'), findsOneWidget);
    });
  }

  for (final (name, sheet) in <(String, Widget)>[
    ('compass tools', CompassToolsSheet(onSelect: (_, _) {})),
    ('rank service record', const RankServiceRecordSheet()),
  ]) {
    testWidgets('the close button of the $name stays put while the list '
        'scrolls', (tester) async {
      await _smallPhone(tester);
      await _open(tester, sheet, textScale: 2.0, scrollControlled: true);
      expect(tester.takeException(), isNull);
      // The first drag grows the sheet to its full height.
      final list = find.byType(CustomScrollView);
      await tester.drag(list, const Offset(0, -600));
      await tester.pumpAndSettle();
      final close = tester.getRect(find.byTooltip('Close'));
      await tester.drag(list, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byTooltip('Close')), close);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byWidget(sheet), findsNothing);
    });
  }

  testWidgets('a long workout card keeps its actions on screen', (tester) async {
    await _smallPhone(tester);
    await _open(
      tester,
      WorkoutReceiptSheet(
          receiptData: WorkoutReceiptData(
              date: DateTime(2031, 3, 10),
              workoutName: 'LEGS',
              exercises: [
                for (var i = 0; i < 20; i++)
                  ReceiptExercise(
                      name: 'Exercise $i', loggingType: 'weight_reps', sets: 3),
              ],
              totalVolumeKg: 0,
              totalSets: 0,
              tagline: '')),
      scrollControlled: true,
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('AMEND LOG')).bottom,
        lessThanOrEqualTo(568));
    expect(find.byTooltip('Close'), findsOneWidget);
  });

  testWidgets('the workout card actions clear the bottom system bar',
      (tester) async {
    await _smallPhone(tester);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    await _open(
      tester,
      WorkoutReceiptSheet(
          receiptData: WorkoutReceiptData(
              date: DateTime(2031, 3, 10),
              workoutName: 'LEGS',
              exercises: const [],
              totalVolumeKg: 0,
              totalSets: 0,
              tagline: '')),
      scrollControlled: true,
    );
    expect(tester.getRect(find.text('AMEND LOG')).bottom,
        lessThanOrEqualTo(568 - 48));
  });

}
