// OI-711: the REAL ProfileScreen on real Hive, with the real
// `goalForecastProvider`: the ONE goal sentence stands once on the tab, on MY
// TARGETS, with the pace sheet behind its tap; the Journey card says what has
// changed so far and nothing about the future.
//
// ONE boot; every state of the fixture is walked through the same screen.
// Plan docs/plans/flip-one-forecast.md.
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/profile/screen.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

/// A child of a `Column` / `Row` as a short word: its type, and for a
/// `SizedBox` its fixed size, for an `Icon` its glyph.
String _shape(Widget w) {
  if (w is SizedBox) {
    if (w.height != null) return 'gap h${w.height!.toStringAsFixed(0)}';
    if (w.width != null) return 'gap w${w.width!.toStringAsFixed(0)}';
    return 'gap';
  }
  if (w is Icon) {
    return w.icon == Icons.chevron_right ? 'chevron' : 'icon';
  }
  if (w is Text) return 'text';
  if (w is Expanded) return 'expanded';
  if (w is Align) return 'align';
  return w.runtimeType.toString();
}

void main() {
  final rig = RealScreenBoot('one_forecast_profile_');
  rig.install();

  setUp(() => setTestClockTo(kOneForecastNow));
  tearDown(resetTestClock);

  // ── finders ───────────────────────────────────────────────────────────
  // The MY TARGETS card's own column (its header sits in a Row inside it).
  final targetsColumn =
      find.ancestor(of: find.text('MY TARGETS'), matching: find.byType(Column))
          .first;
  Finder inTargets(Finder f) =>
      find.descendant(of: targetsColumn, matching: f);
  final targetsTap =
      find.ancestor(of: find.text('MY TARGETS'), matching: find.byType(InkWell));
  final sheetTitle = find.text('GOAL PROJECTION');
  final sheetColumn =
      find.ancestor(of: sheetTitle, matching: find.byType(Column)).first;

  final basis = find.textContaining('body-weight change per week');

  // The look of the sheet's two lines.
  // Built inside the test: GoogleFonts needs a test zone.
  TextStyle goalLineStyle() =>
      AppTypography.body.copyWith(color: AppColors.textDim);
  TextStyle basisStyle() =>
      AppTypography.bodySm.copyWith(color: AppColors.textGhost);
  TextStyle? styleOf(WidgetTester tester, Finder text) =>
      tester.widget<Text>(text).style;

  List<String> shapes(WidgetTester tester, Finder flex) =>
      [for (final w in tester.widget<Flex>(flex).children) _shape(w)];

  /// The Row of the MY TARGETS card that holds its projection line.
  Finder lineRow(Finder line) =>
      find.ancestor(of: inTargets(line), matching: find.byType(Row)).first;

  Future<void> openSheet(WidgetTester tester) async {
    await tester.ensureVisible(find.text('MY TARGETS'));
    await tester.pump();
    await tester.tap(find.text('MY TARGETS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> closeSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(10, 10)); // the barrier
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetTitle, findsNothing);
  }

  testWidgets('the ONE sentence stands once on the tab, on MY TARGETS, in '
      'every state; the sheet behind it says the same', (tester) async {
    final first = kPlanOnlyState;
    await rig.boot(
      tester,
      home: const ProfileScreen(),
      profile: first.profile,
      healthRows: first.healthRows,
    );
    final ProviderContainer c =
        rig.containerOf(tester, find.byType(ProfileScreen));

    /// What a write of the profile and of a weigh-in does, then time to land.
    Future<void> refresh() async {
      c.invalidate(userProfileProvider);
      c.invalidate(weightHistoryProvider);
      await rig.settle(tester);
    }

    Future<void> seed(OneForecastState s) async {
      await rig.seedState(tester,
          profile: s.profile, healthRows: s.healthRows);
      await refresh();
      // On a busy machine the weigh-ins can need more than one round.
      for (var i = 0;
          i < 5 && c.read(goalForecastProvider)?.forecast.kind != s.kind;
          i++) {
        await rig.settle(tester);
      }
      expect(c.read(goalForecastProvider)?.forecast.kind, s.kind,
          reason: 'the stored state reached the provider: ${s.name}');
    }

    // The sentence once, on MY TARGETS.
    void once(OneForecastState s) {
      expect(find.text(s.sentence), findsOneWidget, reason: s.name);
      expect(inTargets(find.text(s.sentence)), findsOneWidget, reason: s.name);
      expect(find.textContaining('At this rate'), findsNothing);
      expect(find.textContaining('At this pace'), findsNothing);
      expect(tester.takeException(), isNull, reason: s.name);
    }

    // ── planOnly ─────────────────────────────────────────────────────────
    once(first);
    expect(shapes(tester, lineRow(find.text(first.sentence))),
        ['expanded', 'gap w6', 'chevron']);
    expect(targetsTap, findsOneWidget);

    await openSheet(tester);
    // "Current" is the weight the forecast was judged on: the last weigh-in.
    expect(find.text('Current: 88.0 kg → Target: 70.0 kg'), findsOneWidget);
    expect(
        find.descendant(of: sheetColumn, matching: find.text(first.sentence)),
        findsOneWidget);
    // A date from the pace alone: the basis line and its gap are there.
    expect(basis, findsOneWidget);
    expect(
        styleOf(
            tester,
            find.descendant(
                of: sheetColumn, matching: find.text(first.sentence))),
        goalLineStyle());
    expect(styleOf(tester, basis), basisStyle());
    expect(shapes(tester, sheetColumn), [
      'text', 'gap h8', 'text', 'gap h4', 'text', 'gap h12', //
      'text', 'gap h4', 'text', 'gap h16', 'align',
    ]);
    await closeSheet(tester);

    // ── onTrack: a date from the user's own rate ─────────────────────────
    await seed(kOnTrackState);
    once(kOnTrackState);
    expect(find.text(first.sentence), findsNothing);
    // The Journey card: 84.0 on 26 May to 81.2 on 21 June.
    expect(find.text('Lost 2.8kg in 4 weeks'), findsOneWidget);
    expect(inTargets(find.byIcon(Icons.chevron_right)), findsOneWidget);
    await openSheet(tester);
    expect(
        find.text('Current: ${kOnTrackState.weightKg.toStringAsFixed(1)} kg '
            '→ Target: 70.0 kg'),
        findsOneWidget);
    expect(
        find.descendant(
            of: sheetColumn, matching: find.text(kOnTrackState.sentence)),
        findsOneWidget);
    // Not a pace-based date: no basis line, and no stray 4 px gap.
    expect(basis, findsNothing);
    expect(shapes(tester, sheetColumn), [
      'text', 'gap h8', 'text', 'gap h4', 'text', 'gap h12', //
      'text', 'gap h16', 'align',
    ]);
    await closeSheet(tester);

    // ── Maintain, on target: a sentence, nothing to open ─────────────────
    await seed(kMaintainOnState);
    once(kMaintainOnState);
    expect(inTargets(find.byIcon(Icons.chevron_right)), findsNothing);
    expect(shapes(tester, lineRow(find.text(kMaintainOnState.sentence))),
        ['expanded']);
    expect(targetsTap, findsNothing);
    await tester.tap(find.text('MY TARGETS'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetTitle, findsNothing);

    // ── reached: the same ────────────────────────────────────────────────
    await seed(kReachedState);
    once(kReachedState);
    expect(inTargets(find.byIcon(Icons.chevron_right)), findsNothing);
    expect(targetsTap, findsNothing);
    await tester.tap(find.text('MY TARGETS'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetTitle, findsNothing);

    // ── back to a Cut not yet reached: the row opens the sheet again ─────
    await seed(kNotMovingState);
    once(kNotMovingState);
    expect(targetsTap, findsOneWidget);
    await openSheet(tester);
    expect(
        find.descendant(
            of: sheetColumn, matching: find.text(kNotMovingState.sentence)),
        findsOneWidget);
    expect(basis, findsNothing);
    await closeSheet(tester);
    expect(tester.takeException(), isNull);

    // ── the other states of the fixture ──────────────────────────────────
    for (final s in kOneForecastStates) {
      await seed(s);
      once(s);
      expect(inTargets(find.byIcon(Icons.chevron_right)),
          forecastOpensPaceSheet(s.kind) ? findsOneWidget : findsNothing,
          reason: s.name);
    }

    // ── no goal, no target: no sentence, and the targets stand ───────────
    await rig.seedState(tester, profile: {
      ...first.profile,
      'primary_goal': null,
      'target_weight_kg': null,
    }, healthRows: first.healthRows);
    await refresh();
    expect(c.read(goalForecastProvider)?.sentence, isNull);
    expect(inTargets(find.byIcon(Icons.chevron_right)), findsNothing);
    expect(targetsTap, findsNothing);
    expect(find.text('MY TARGETS'), findsOneWidget);

    // ── the Journey card's empty line: only without two weigh-ins ────────
    const empty = 'Log your weight to see your change';
    expect(find.text(empty), findsNothing);
    for (final (rows, shown) in [
      (<String, double>{}, true),
      ({'2026-06-20': 80.0}, true),
      ({'2026-06-01': 80.0, '2026-06-20': 80.0}, false), // steady: not told to log
      ({'2026-06-01': 82.0, '2026-06-20': 80.0}, false),
    ]) {
      await rig.seedState(tester, profile: first.profile, healthRows: {
        for (final e in rows.entries)
          'weight_${e.key}': {
            'type': 'weight_log', 'date': e.key, 'weight_kg': e.value, //
          },
      });
      await refresh();
      expect(find.text(empty), shown ? findsOneWidget : findsNothing,
          reason: '$rows');
    }
    expect(find.text('Lost 2.0kg in 3 weeks'), findsOneWidget);
    // Without a target weight the card has no change to show, so it asks nothing.
    await rig.seedState(tester,
        profile: {...first.profile, 'target_weight_kg': null}, healthRows: {});
    await refresh();
    expect(find.text(empty), findsNothing);
  });
}
