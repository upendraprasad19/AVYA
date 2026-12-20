// AS1b3 (OI-711), T6b: the REAL ProfileScreen on real Hive, with the real
// `goalForecastProvider`: the Journey card, the MY TARGETS row and the pace
// sheet behind its tap.
//
// ONE boot. Switch OFF first: today's two wordings (which disagree: 36 weeks
// on the Journey card, 25 on MY TARGETS), the row's and the sheet's child
// lists. Then the switch is turned ON the way the dev panel does it (the real
// `OneForecastFlag.debugSet`, then the two invalidates) and four states are
// walked through the same screen.
// Plan docs/plans/athlete-state-as1b3.md.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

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
import 'package:icanbefitter/features/profile/services/one_forecast_flag.dart';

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

  setUp(() {
    expect(OneForecastFlag.debugOverride, isNull);
    setTestClockTo(kOneForecastNow);
  });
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

  // Today's wordings. MY TARGETS prints the device clock's date with no
  // year: a pattern, never compared with the forecast's date.
  final legacyTargets = find.textContaining(RegExp(
      r"^At this pace, you'll reach 70 kg on [A-Z][a-z]{2} \d{1,2} \(~25 weeks\)$"));
  final legacyJourney = find.textContaining('At this rate: ~');
  final legacySheet = find.textContaining('At this pace, projected');
  final basis = find.textContaining('body-weight change per week');

  // The sheet's two lines keep their look whichever arm wrote them (code
  // review B1: the build re-wrapped both Texts, and nothing held their style).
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

  testWidgets('the Journey card, MY TARGETS and the pace sheet: today\'s '
      'wordings with the switch off, the ONE sentence once it is on',
      (tester) async {
    final first = kPlanOnlyState;
    await rig.boot(
      tester,
      home: const ProfileScreen(),
      profile: first.profile,
      healthRows: first.healthRows,
    );
    final ProviderContainer c =
        rig.containerOf(tester, find.byType(ProfileScreen));

    /// The dev toggle's refresh, then time for it to land.
    Future<void> refresh() async {
      c.invalidate(userProfileProvider);
      c.invalidate(weightHistoryProvider);
      await rig.settle(tester);
    }

    Future<void> seed(OneForecastState s) async {
      await rig.seedState(tester,
          profile: s.profile, healthRows: s.healthRows);
      await refresh();
      expect(c.read(goalForecastProvider)?.forecast.kind, s.kind,
          reason: 'the stored state reached the provider: ${s.name}');
    }

    // ═══ OFF ═════════════════════════════════════════════════════════════
    expect(tester.takeException(), isNull);
    // Two calculations, two answers, on one screen (the reason for AS1b3).
    expect(find.text('At this rate: ~36 weeks to goal'), findsOneWidget);
    expect(legacyTargets, findsOneWidget);
    expect(inTargets(legacyTargets), findsOneWidget);
    expect(find.text(first.sentence), findsNothing);
    // The row: the line, a 6 px gap, the chevron.
    expect(shapes(tester, lineRow(legacyTargets)),
        ['expanded', 'gap w6', 'chevron']);
    expect(targetsTap, findsOneWidget);

    await openSheet(tester);
    expect(sheetTitle, findsOneWidget);
    // The legacy sheet counts from the PROFILE weight.
    expect(find.text('Current: 80.0 kg → Target: 70.0 kg'), findsOneWidget);
    expect(find.text('At this pace, projected ~25 weeks to goal.'),
        findsOneWidget);
    expect(basis, findsOneWidget);
    expect(
        styleOf(tester, find.text('At this pace, projected ~25 weeks to goal.')),
        goalLineStyle());
    expect(styleOf(tester, basis), basisStyle());
    expect(shapes(tester, sheetColumn), [
      'text', 'gap h8', 'text', 'gap h4', 'text', 'gap h12', //
      'text', 'gap h4', 'text', 'gap h16', 'align',
    ]);
    await closeSheet(tester);
    expect(c.exists(goalForecastProvider), isFalse,
        reason: 'OFF: nothing on the Profile tab reads the forecast');

    // ═══ ON, through the real writer and the toggle's two invalidates ═════
    unawaited(OneForecastFlag.debugSet(true));
    await rig.settle(tester);
    expect(OneForecastFlag.enabled, isTrue);
    expect(legacyTargets, findsOneWidget,
        reason: 'nothing has rebuilt the screen yet');
    await refresh();
    expect(c.exists(goalForecastProvider), isTrue);

    // ── planOnly ─────────────────────────────────────────────────────────
    // ONE sentence, on both cards.
    expect(find.text(first.sentence), findsNWidgets(2));
    expect(inTargets(find.text(first.sentence)), findsOneWidget);
    expect(legacyTargets, findsNothing);
    expect(legacyJourney, findsNothing);
    expect(shapes(tester, lineRow(find.text(first.sentence))),
        ['expanded', 'gap w6', 'chevron']);
    expect(targetsTap, findsOneWidget);

    await openSheet(tester);
    // "Current" is the weight the forecast was judged on: the last weigh-in.
    expect(find.text('Current: 88.0 kg → Target: 70.0 kg'), findsOneWidget);
    expect(
        find.descendant(of: sheetColumn, matching: find.text(first.sentence)),
        findsOneWidget);
    expect(legacySheet, findsNothing);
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
    expect(find.text(kOnTrackState.sentence), findsNWidgets(2));
    expect(find.text(first.sentence), findsNothing);
    expect(legacyTargets, findsNothing);
    expect(legacyJourney, findsNothing);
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
    expect(legacySheet, findsNothing);
    // Not a pace-based date: no basis line, and no stray 4 px gap.
    expect(basis, findsNothing);
    expect(shapes(tester, sheetColumn), [
      'text', 'gap h8', 'text', 'gap h4', 'text', 'gap h12', //
      'text', 'gap h16', 'align',
    ]);
    await closeSheet(tester);

    // ── Maintain, on target: a sentence, nothing to open ─────────────────
    await seed(kMaintainOnState);
    expect(find.text(kMaintainOnState.sentence), findsNWidgets(2));
    expect(legacyTargets, findsNothing);
    expect(legacyJourney, findsNothing);
    expect(inTargets(find.byIcon(Icons.chevron_right)), findsNothing);
    expect(shapes(tester, lineRow(find.text(kMaintainOnState.sentence))),
        ['expanded']);
    expect(targetsTap, findsNothing);
    await tester.tap(find.text('MY TARGETS'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetTitle, findsNothing);

    // ── reached: the same ────────────────────────────────────────────────
    await seed(kReachedState);
    expect(find.text(kReachedState.sentence), findsNWidgets(2));
    expect(inTargets(find.byIcon(Icons.chevron_right)), findsNothing);
    expect(targetsTap, findsNothing);
    await tester.tap(find.text('MY TARGETS'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sheetTitle, findsNothing);

    // ── back to a Cut not yet reached: the row opens the sheet again ─────
    await seed(kNotMovingState);
    expect(find.text(kNotMovingState.sentence), findsNWidgets(2));
    expect(targetsTap, findsOneWidget);
    await openSheet(tester);
    expect(
        find.descendant(
            of: sheetColumn, matching: find.text(kNotMovingState.sentence)),
        findsOneWidget);
    expect(basis, findsNothing);
    await closeSheet(tester);
    expect(tester.takeException(), isNull);

    // ═══ OFF again: the legacy arms are back, from the same stored state ══
    await seed(first);
    unawaited(OneForecastFlag.debugSet(false));
    await rig.settle(tester);
    expect(OneForecastFlag.enabled, isFalse);
    await refresh();
    expect(find.text('At this rate: ~36 weeks to goal'), findsOneWidget);
    expect(legacyTargets, findsOneWidget);
    expect(find.text(first.sentence), findsNothing);
  });
}
