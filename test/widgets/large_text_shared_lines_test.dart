// OI-715, after the code review of its pull request (diagnose 7b2e5d): the title
// line of a tab, the bottom bar, the line above the coach's card on Home, the
// message after a purchase and the width that counts on a wide screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/razorpay_service.dart';
import 'package:icanbefitter/core/utils/text_room.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/providers/pr_series_provider.dart';
import 'package:icanbefitter/features/home/widgets/ai_insight_card.dart';
import 'package:icanbefitter/features/home/widgets/pr_snapshot.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/large_text.dart';

class _NoRecord extends AllExercisePRsNotifier {
  @override
  List<ExercisePR> build() => const [];
}

void main() {
  testWidgets('the title of a tab and its badge: beside each other at the normal '
      'size, the badge under a title of full size with large text', (tester) async {
    const title = 'Upendra';
    Future<void> draw() => tester.pumpWidget(const MaterialApp(
          home: Scaffold(
            body: WardTitleWithBadge(
              title: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(title, style: TextStyle(fontSize: 22, letterSpacing: 0)),
              ),
              badge: SizedBox(key: ValueKey('badge'), width: 95, height: 20),
            ),
          ),
        ));
    final badge = find.byKey(const ValueKey('badge'));

    useLargeTextPhone(tester, textScale: 1.0);
    await draw();
    expect(tester.getRect(badge).right, 320);
    expect(tester.getRect(find.text(title)).right,
        lessThanOrEqualTo(tester.getRect(badge).left - 8));

    // 7 letters of 44: 308 of the 320 the title now has for itself
    useLargeTextPhone(tester, textScale: 2.0);
    await draw();
    expect(tester.getRect(find.text(title)).width, closeTo(308, 0.5));
    expect(tester.getRect(badge).top,
        greaterThanOrEqualTo(tester.getRect(find.text(title)).bottom));
    expect(tester.getRect(badge).left, 0);
  });

  testWidgets('the five words of the bottom bar stand closer with large text on '
      'a narrow phone, and as before at the normal size', (tester) async {
    Future<double?> spacing(double scale, double width) async {
      useLargeTextPhone(tester, textScale: scale, width: width);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          bottomNavigationBar: MainNavigationBar(currentIndex: 2, onSelected: (_) {}),
        ),
      ));
      final styles = {
        for (final w in ['Daily', 'Workout', 'Nutrition', 'Coach', 'Profile'])
          tester
              .renderObject<RenderParagraph>(find.descendant(
                  of: find.text(w), matching: find.byType(RichText)))
              .text
              .style
              ?.letterSpacing,
      };
      return styles.single;
    }

    expect(await spacing(1.0, 320), 0.5);
    expect(await spacing(1.3, 320), -0.2);
    expect(await spacing(1.3, 412), 0.5);
  });

  testWidgets('a tap on the bottom bar says which tab', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: MainNavigationBar(currentIndex: 0, onSelected: taps.add),
      ),
    ));
    await tester.tap(find.text('Nutrition'));
    expect(taps, [2]);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
  });

  testWidgets('the line above the coach\u2019s card on Home is whole at the '
      'largest size', (tester) async {
    useLargeTextPhone(tester, textScale: 2.0);
    final reports = await collectOverflows(() => tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Column(children: [AiCoachEyebrow()])))));
    expect(reports, isEmpty, reason: reports.join('\n'));
    expectWhole(tester, find.text('AI COACH \u00B7 INSIGHTS'));
  });

  testWidgets('the message after a purchase is whole with large text (1.6: at '
      '2.0 "activated!" is wider than the line in this wide font)', (tester) async {
    useLargeTextPhone(tester, textScale: 1.6);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ScaffoldMessenger.of(context)
                .showSnackBar(proActivatedSnackBar()),
            child: const Text('pay'),
          ),
        ),
      ),
    ));
    final reports = await collectOverflows(() async {
      await tester.tap(find.text('pay'));
      await tester.pumpAndSettle();
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    expectWhole(tester, find.textContaining('PRO activated!'));
  });

  testWidgets('Home with no record yet: a sentence of two lines stands centred',
      (tester) async {
    useLargeTextPhone(tester, textScale: 2.0);
    final reports = await collectOverflows(() => tester.pumpWidget(ProviderScope(
          overrides: [
            allExercisePRsProvider.overrideWith(_NoRecord.new),
            exercisePrSeriesProvider.overrideWith((ref) => {}),
          ],
          child: const MaterialApp(home: Scaffold(body: Column(children: [PrSnapshot()]))),
        )));
    expect(reports, isEmpty, reason: reports.join('\n'));
    final line = find.text('Log workouts to see your PRs here');
    expectWhole(tester, line);
    expect(tester.widget<Text>(line).textAlign, TextAlign.center);
  });

  testWidgets('a wide window counts as the app\u2019s own 430, not as its whole '
      'width', (tester) async {
    Future<(bool, bool)> tight(double width, double scale) async {
      useLargeTextPhone(tester, textScale: scale, width: width);
      late (bool, bool) answer;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          answer = (textRoomIsTight(context), textRoomIsTight(context, needs: 300));
          return const SizedBox();
        }),
      ));
      return answer;
    }

    expect(await tight(1280, 1.4), (false, false));
    expect(await tight(1280, 1.5), (false, true));
    expect(await tight(1280, 1.6), (true, true));
    expect(await tight(320, 1.0), (false, false));
  });
}
