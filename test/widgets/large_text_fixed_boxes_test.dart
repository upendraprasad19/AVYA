// OI-715: with large system text, the words of a box of fixed size stay inside
// it (they shrink), a button of fixed height grows by a line, and a chip that
// holds a sentence or a name takes a second line instead of shrinking it.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/services/request_gate.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/diff_day_header.dart';
import 'package:icanbefitter/features/home/widgets/day_detail_sheet.dart';
import 'package:icanbefitter/features/home/widgets/quick_action_button.dart';
import 'package:icanbefitter/features/train/widgets/hold_chip_group.dart';
import 'package:icanbefitter/shared/providers/sync_state_provider.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet_phase_variant.dart';
import 'package:icanbefitter/shared/widgets/sync_banner.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/large_text.dart';

class _Sync extends SyncStateNotifier {
  _Sync(this._state);
  final SyncState _state;
  @override
  SyncState build() => _state;
}

Future<void> _pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(body: Align(alignment: Alignment.topLeft, child: child)),
      ),
    ));

/// How many lines [text] is drawn on.
int _lines(WidgetTester tester, String text) {
  final p = tester.renderObject<RenderBox>(find.text(text));
  final one = TextPainter(
    text: TextSpan(text: 'X', style: tester.widget<Text>(find.text(text)).style),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(tester.element(find.text(text))),
  )..layout();
  return (p.size.height / one.height).round();
}

void main() {
  tearDown(() => PurchaseMode.debugOverrideForTests = null);

  testWidgets('the next hold\u2019s DELOAD chip keeps its size and its words '
      'stay on their lines inside it (scale 2.0)', (tester) async {
    useLargeTextPhone(tester, textScale: 2.0, width: 900);
    final reports = await collectOverflows(() => _pump(
          tester,
          HoldChipGroup(
            phaseLabel: 'PHASE I',
            holds: [
              HoldWeekInfo(
                ordinal: 3,
                weekStart: DateTime(2026, 12, 7),
                isDeload: false,
                isCompleted: false,
              ),
            ],
            todayHoldOrdinal: 3,
            onTapHold: (_) {},
          ),
        ));
    expect(reports, isEmpty, reason: reports.join('\n'));
    final chip = tester.getRect(find
        .ancestor(of: find.text('DELOAD'), matching: find.byType(WardDashedBorder))
        .first);
    expect(chip.size, const Size(48, 48));
    expect(_lines(tester, 'DELOAD'), 1);
    final word = tester.getRect(find.text('DELOAD'));
    final room = chip.inflate(0.01);
    expect(room.contains(word.topLeft), isTrue, reason: '$word in $chip');
    expect(room.contains(word.bottomRight), isTrue, reason: '$word in $chip');
  });

  testWidgets('a chip with wraps takes a second line at full size; without it '
      'the word shrinks on one line (scale 2.0)', (tester) async {
    useLargeTextPhone(tester, textScale: 2.0);
    const long = '4 OF 5 SCANS USED TODAY';
    Future<void> chip({required bool wraps}) => _pump(
        tester,
        SizedBox(
            width: 220,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [WardChip(label: long, wraps: wraps)],
            )));
    await chip(wraps: true);
    expect(_lines(tester, long), greaterThan(1));
    // Its own size on the screen: no FittedBox made it smaller.
    expect(find.descendant(of: find.byType(WardChip), matching: find.byType(FittedBox)), findsNothing);
    expect(tester.getRect(find.byType(WardChip)).right, lessThanOrEqualTo(220));
    await chip(wraps: false);
    expect(_lines(tester, long), 1);
    expect(tester.getRect(find.byType(WardChip)).right, lessThanOrEqualTo(220));
  });

  testWidgets('the day sheet: a long workout name goes under the date with '
      'large text, beside it at the normal size', (tester) async {
    const name = 'Upper Push';
    Future<void> sheet() => _pump(
        tester,
        SingleChildScrollView(
          child: DayDetailSheet(date: DateTime(2031, 3, 5), schedule: const {
            'workout_name': name,
            'type': 'workout',
            'exercises': <Map<String, dynamic>>[],
          }),
        ));
    final chip = find.widgetWithText(WardChip, name.toUpperCase());

    useLargeTextPhone(tester, textScale: 2.0);
    final reports = await collectOverflows(sheet);
    expect(reportsIn(reports, ['day_detail_sheet.dart', 'ward_']), isEmpty, reason: reports.join('\n'));
    expect(chip, findsOneWidget);
    expect(tester.getRect(chip).right, lessThanOrEqualTo(320));
    final start = find.descendant(of: find.byType(WardTwoEnds).first, matching: find.byType(Column)).first;
    expect(tester.getRect(chip).top, greaterThanOrEqualTo(tester.getRect(start).bottom));

    useLargeTextPhone(tester, textScale: 1.0, width: 600);
    await sheet();
    expect(tester.getRect(chip).top, lessThan(tester.getRect(start).bottom));
    expect(tester.getRect(chip).right, greaterThan(500), reason: 'at the right end');
  });

  testWidgets('the day sheet: a workout name longer than a line keeps its size '
      'and takes a second line (scale 2.0)', (tester) async {
    const name = 'Full Body Strength And Conditioning';
    useLargeTextPhone(tester, textScale: 2.0);
    final reports = await collectOverflows(() => _pump(
        tester,
        SingleChildScrollView(
          child: DayDetailSheet(date: DateTime(2031, 3, 5), schedule: const {
            'workout_name': name,
            'type': 'workout',
            'exercises': <Map<String, dynamic>>[],
          }),
        )));
    expect(reportsIn(reports, ['day_detail_sheet.dart', 'ward_']), isEmpty, reason: reports.join('\n'));
    final chip = find.widgetWithText(WardChip, name.toUpperCase());
    expect(tester.getRect(chip).right, lessThanOrEqualTo(320));
    expect(_lines(tester, name.toUpperCase()), greaterThan(1));
    expect(find.descendant(of: chip, matching: find.byType(FittedBox)), findsNothing);
  });

  testWidgets('a phase\u2019s Roman number stays on one line inside its circle '
      '(scale 2.0)', (tester) async {
    useLargeTextPhone(tester, textScale: 2.0);
    await _pump(
        tester,
        const WardPhaseBlock(
            roman: 'III', title: 'Peak', weeksLabel: 'WEEKS 9-12', description: 'Heavy'));
    expect(_lines(tester, 'III'), 1);
    final circle = tester.getRect(find
        .ancestor(of: find.text('III'), matching: find.byType(Container))
        .first);
    expect(circle.size, const Size(40, 40));
    final number = tester.getRect(find.text('III'));
    expect(number.left, greaterThanOrEqualTo(circle.left));
    expect(number.right, lessThanOrEqualTo(circle.right));
  });

  testWidgets('the sync banner is 32 high, and higher where its sentence takes '
      'a second line', (tester) async {
    addTearDown(() => RequestGate.current = null);
    for (final (state, words) in [
      (const SyncQueued(12), '12 changes waiting to sync'),
      (const SyncPaused(), 'Sync paused \u2014 your data is safe'),
      // nothing owed, but the server is slow: the third banner
      (const SyncIdle(), 'Slow connection. Your data is safe.'),
    ]) {
      RequestGate.current = state is SyncIdle
          ? (RequestGate(http.Client())..slowAndWaiting.value = true)
          : null;
      Future<double> height(double scale, double width) async {
        useLargeTextPhone(tester, textScale: scale, width: width);
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [syncStateProvider.overrideWith(() => _Sync(state))],
          child: const MaterialApp(home: Scaffold(body: Column(children: [SyncBanner()]))),
        ));
        final words_ = tester.renderObject<RenderParagraph>(find.descendant(
            of: find.text(words), matching: find.byType(RichText)));
        expect(words_.didExceedMaxLines, isFalse, reason: words);
        final banner = tester.getRect(find.byType(SyncBanner));
        expect(tester.getRect(find.text(words)).bottom, lessThanOrEqualTo(banner.bottom));
        return banner.height;
      }

      expect(await height(1.0, 800), 32, reason: words);
      final reports = <String>[];
      double large = 0;
      reports.addAll(await collectOverflows(() async => large = await height(2.0, 320)));
      expect(reports, isEmpty);
      expect(_lines(tester, words), greaterThan(1));
      expect(large, greaterThan(32), reason: words);
    }
  });

  testWidgets('the coach\u2019s plan preview: with large text the badge goes '
      'under the workout\u2019s name, which stays whole', (tester) async {
    const name = 'Upper Body Strength';
    Future<void> header() => _pump(
        tester,
        const Padding(
          padding: EdgeInsets.all(40),
          child: DiffDayHeader(
            day: Text('MON', style: TextStyle(fontSize: 11)),
            name: name,
            nameStyle: TextStyle(fontSize: 13),
            badge: Text('SKIP (DONE)', style: TextStyle(fontSize: 10)),
          ),
        ));
    useLargeTextPhone(tester, textScale: 2.0);
    final reports = await collectOverflows(header);
    expect(reports, isEmpty, reason: reports.join('\n'));
    final words = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(name), matching: find.byType(RichText)));
    expect(words.didExceedMaxLines, isFalse);
    expect(tester.getRect(find.text('SKIP (DONE)')).top,
        greaterThanOrEqualTo(tester.getRect(find.text(name)).bottom));

    useLargeTextPhone(tester, textScale: 1.0, width: 600);
    await header();
    expect(tester.getRect(find.text('SKIP (DONE)')).top,
        lessThan(tester.getRect(find.text(name)).bottom));
    expect(tester.getRect(find.text('SKIP (DONE)')).right, 560,
        reason: 'at the right end');
  });

  testWidgets('a quick action keeps its word on one line inside its tile '
      '(320 wide, scale 2.0)', (tester) async {
    useLargeTextPhone(tester, textScale: 2.0);
    final reports = await collectOverflows(() => _pump(
        tester,
        Row(children: [
          for (final w in ['Workout', 'Meals', 'Water', 'Weight'])
            QuickActionButton(
                icon: Icons.fitness_center,
                label: w,
                state: QuickActionState.idle,
                onTap: () {}),
        ])));
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(_lines(tester, 'WORKOUT'), 1);
    final tile = tester.getRect(find.widgetWithText(QuickActionButton, 'WORKOUT'));
    expect(tester.getRect(find.text('WORKOUT')).right, lessThanOrEqualTo(tile.right));
    expect(tile.height, 62);
  });

  testWidgets('the phase sheet\u2019s button is 52 high, and higher where its '
      'words take a second line', (tester) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay;
    final button = find.widgetWithText(ElevatedButton, 'UPGRADE TO PRO  \u2192');
    Future<void> open(double scale) async {
      useLargeTextPhone(tester, textScale: scale);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPaywallSheetPhaseVariant(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
    }

    await open(1.0);
    expect(tester.getSize(button).height, 52);
    await collectOverflows(() => open(2.0));
    expect(_lines(tester, 'UPGRADE TO PRO  \u2192'), greaterThan(1));
    final box = tester.getRect(button);
    // the box of a text is never larger than its button: only the button's own
    // height says that the second line has room
    expect(box.height, greaterThan(52));
    final words = tester.getRect(find.text('UPGRADE TO PRO  \u2192'));
    expect(words.top, greaterThanOrEqualTo(box.top));
    expect(words.bottom, lessThanOrEqualTo(box.bottom));
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
  });
}
