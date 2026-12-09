// APK Test #13 / Bug a9f3d2 — pins the "completed-today" rendering contract.
//
// Symptom: home today-card showed DONE but calendar-strip showed no checkmark
// for the same Saturday. Root cause: the checkmark icon used AppColors.accent
// (gold) — the same color as the full-gold today-border — making it visually
// invisible. The fix adds an explicit `isCompleted && isToday` branch in
// WeeklyCalendar._buildIndicator that uses AppColors.ok (green) so both
// signals are independently visible.
//
// This source-grep test prevents two regression patterns:
//
//   1. Suppression regression — `if (isCompleted)` appears AFTER `if (isToday)`
//      in _buildIndicator, causing today's em-dash to override the checkmark.
//
//   2. Color-merge regression — the `isCompleted && isToday` case is removed or
//      collapsed into the plain `isCompleted` branch that uses the gold accent
//      color (invisible against the gold today-border).
//
//   3. Swap-glyph regression (D8, day-swapper batch) — `if (isSwapped)`
//      appears BEFORE `if (isCompleted)`, causing a completed-and-swapped day
//      to show 🔄 instead of the tick.

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const calendarFile =
      'lib/features/home/widgets/weekly_calendar.dart';
  const homeProviderFile =
      'lib/features/home/providers/home_provider.dart';

  late String calendarSource;
  late String homeProviderSource;

  setUpAll(() {
    calendarSource = File(calendarFile).readAsStringSync();
    homeProviderSource = File(homeProviderFile).readAsStringSync();
  });

  // ── Contract 1: both files derive completion from status == 'completed' ───

  // OI-538 Landing 3a (amendment): the strip no longer re-derives a day; it
  // draws calendarWeekProvider's status, classified by the one rule in
  // lib/core/utils/calendar_day_status.dart. The sentinel moved there; the
  // widget reads the classified status. Both halves are pinned.
  test('the strip derives isCompleted from status == "completed" (via the one rule)',
      () {
    final ruleSource =
        File('lib/core/utils/calendar_day_status.dart').readAsStringSync();
    expect(
      ruleSource.contains("statusStr == 'completed'"),
      isTrue,
      reason: 'calendarDayStatusOf must derive completed from '
          '`status == "completed"` (same field read by todayWorkoutProvider).',
    );
    expect(
      calendarSource.contains('ref.watch(calendarWeekProvider)') &&
          calendarSource.contains('cell.status == CalendarDayStatus.completed'),
      isTrue,
      reason: 'WeeklyCalendar must draw the provider\'s classified status, '
          'not re-derive completion from the row.',
    );
  });

  test('home_provider.dart derives isCompleted from status == "completed"',
      () {
    expect(
      homeProviderSource.contains("status == 'completed'"),
      isTrue,
      reason:
          'todayWorkoutProvider (home_provider.dart) must also derive '
          'completion from `status == "completed"`. '
          'Both readers must agree on the sentinel.',
    );
  });

  // ── Contract 2: no suppression regression ────────────────────────────────
  //
  // The regression pattern: `if (isToday)` guard before `if (isCompleted)`.
  // In _buildIndicator the safe ordering is:
  //   isCompleted (with isToday variants) → isSwapped → ... → isToday
  //
  // We detect the specific bad ordering by asserting that the raw text
  // "if (isToday)" does NOT appear before "if (isCompleted)" in _buildIndicator.
  // We do this by extracting the _buildIndicator method body and checking
  // the relative positions of the two patterns.

  test(
      '_buildIndicator checks isCompleted before bare isToday '
      '(no suppression regression)', () {
    // Locate _buildIndicator method in source.
    final indicatorStart = calendarSource.indexOf('Widget _buildIndicator(');
    expect(indicatorStart, isNot(-1),
        reason: '_buildIndicator must exist in weekly_calendar.dart');

    // Extract from method start to end of file (the method goes to end).
    final indicatorBody = calendarSource.substring(indicatorStart);

    // Find positions of the critical if-guards inside the extracted body.
    final posCompleted = indicatorBody.indexOf('if (isCompleted)');
    final posTodayBare = indicatorBody.indexOf('if (isToday)');

    expect(posCompleted, isNot(-1),
        reason: '_buildIndicator must contain `if (isCompleted)` guard');
    expect(posTodayBare, isNot(-1),
        reason: '_buildIndicator must contain `if (isToday)` guard (for '
            'non-completed today cells)');

    expect(
      posCompleted < posTodayBare,
      isTrue,
      reason:
          'Bug a9f3d2 regression guard: `if (isCompleted)` must appear '
          'BEFORE `if (isToday)` in _buildIndicator. '
          'If isToday fires first, completed-today cells get an em-dash '
          'instead of a checkmark.',
    );
  });

  // ── Contract 3: isCompleted+isToday uses a contrasting (non-accent) color ─
  //
  // The original bug: gold checkmark on gold-bordered cell = invisible.
  // Fix: when isCompleted AND isToday, use AppColors.ok (green) so both
  // the today-border (gold) and the completion indicator (green) are visible.
  //
  // We assert:
  //   a) There is an explicit `isCompleted && isToday` (or `isToday && isCompleted`)
  //      branch in _buildIndicator.
  //   b) That branch does NOT use AppColors.accent for the check icon color
  //      (that would make it invisible against the gold today-border).

  test(
      '_buildIndicator has explicit isCompleted+isToday branch '
      'with non-accent checkmark color', () {
    final indicatorStart = calendarSource.indexOf('Widget _buildIndicator(');
    expect(indicatorStart, isNot(-1));
    final indicatorBody = calendarSource.substring(indicatorStart);

    // The combined guard must be present in one of its two orderings.
    final hasCombinedBranch =
        indicatorBody.contains('isCompleted && isToday') ||
            indicatorBody.contains('isToday && isCompleted');

    expect(
      hasCombinedBranch,
      isTrue,
      reason:
          'Bug a9f3d2 regression guard: _buildIndicator must have an explicit '
          '`isCompleted && isToday` (or `isToday && isCompleted`) branch. '
          'Without it, the plain `isCompleted` branch uses AppColors.accent '
          '(gold), which is invisible against the full-gold today-border.',
    );
  });

  test(
      '_buildIndicator isCompleted+isToday branch uses AppColors.ok not accent',
      () {
    final indicatorStart = calendarSource.indexOf('Widget _buildIndicator(');
    expect(indicatorStart, isNot(-1));
    final indicatorBody = calendarSource.substring(indicatorStart);

    // Extract the region around the combined branch.
    // We find `isCompleted && isToday` or `isToday && isCompleted`,
    // then scan the next ~200 chars for `AppColors.ok` vs `AppColors.accent`.
    final combinedIdx = indicatorBody.contains('isCompleted && isToday')
        ? indicatorBody.indexOf('isCompleted && isToday')
        : indicatorBody.indexOf('isToday && isCompleted');

    expect(combinedIdx, isNot(-1));

    // Take a window of the next 200 chars after the branch head.
    final window = indicatorBody.substring(
      combinedIdx,
      (combinedIdx + 200).clamp(0, indicatorBody.length),
    );

    expect(
      window.contains('AppColors.ok'),
      isTrue,
      reason:
          'Bug a9f3d2 regression guard: the isCompleted+isToday checkmark '
          'must use AppColors.ok (green, contrasting) so it is visible against '
          'the full-gold today-border. '
          'AppColors.accent (gold on gold) is invisible — the original bug.',
    );

    // Belt-and-suspenders: the first check icon in this window must NOT be accent.
    final accentInWindow = window.indexOf('AppColors.accent');
    final okInWindow = window.indexOf('AppColors.ok');

    // If accent appears in the window, ok must appear before it (the ok branch
    // fires first and returns, so accent could appear later for the plain branch).
    if (accentInWindow != -1) {
      expect(
        okInWindow < accentInWindow,
        isTrue,
        reason:
            'Bug a9f3d2: AppColors.ok must appear before AppColors.accent in '
            'the isCompleted+isToday window — ensures the green variant fires '
            'first and returns, not the invisible gold variant.',
      );
    }
  });

  // ── Contract 4: no forbidden pattern — bare `if (isToday)` before check ──

  test(
      'no forbidden pattern: isCompleted is not nested inside an else-isToday '
      'block in _buildIndicator', () {
    final indicatorStart = calendarSource.indexOf('Widget _buildIndicator(');
    expect(indicatorStart, isNot(-1));
    final indicatorBody = calendarSource.substring(indicatorStart);

    // The regression pattern would look like:
    //   if (isToday) { return em-dash; }
    //   if (isCompleted) { return check; }
    //
    // We detect it by finding `if (isToday)` that occurs BEFORE `if (isCompleted)`
    // — this test is the flip of Contract 2's assertion and exists for clarity.
    final posCompleted = indicatorBody.indexOf('if (isCompleted)');
    final posTodayBare = indicatorBody.indexOf('if (isToday)');

    // posCompleted < posTodayBare is already asserted in Contract 2;
    // this test asserts the positive form that makes the intent explicit.
    expect(
      posCompleted,
      lessThan(posTodayBare),
      reason:
          'Forbidden pattern absent: `if (isCompleted)` must come before '
          '`if (isToday)` in _buildIndicator. '
          'Regression pattern: isToday returns em-dash before isCompleted check '
          '→ completed-today shows dash instead of tick.',
    );
  });

  // ── Contract 4: DONE wins over the swapped glyph (spec §13 #3 / D8) ──────
  //
  // Added for the day-swapper batch: before this fix, `if (isSwapped)`
  // returned the 🔄 glyph BEFORE either isCompleted branch ran, so a swapped
  // day that was later completed kept showing 🔄 instead of the tick. This
  // pins the STRUCTURAL half (source order); the behavioral half is
  // test/widgets/weekly_calendar_swap_precedence_test.dart.

  // Repointed 2026-12-08 (diagnose 7eebe2): the swap is no longer an
  // INDICATOR at all, so there is no order left to pin inside
  // `_buildIndicator`. The swap is a corner mark drawn beside the day's own
  // indicator, and "DONE wins" is the mark's own condition.
  test('the swap never replaces the indicator, and DONE wins over the mark '
      '(D8, 7eebe2)', () {
    final indicatorStart = calendarSource.indexOf('Widget _buildIndicator(');
    expect(indicatorStart, isNot(-1));
    final indicatorBody = calendarSource.substring(indicatorStart);

    expect(indicatorBody.contains('isCompleted && isToday'), isTrue);
    expect(indicatorBody.contains('isSwapped'), isFalse,
        reason: 'the indicator must not branch on the swap again: a moved '
            'day keeps its own symbol (dumbbell, dash, missed mark)');
    expect(calendarSource.contains(r'\u{1F504}'), isFalse,
        reason: 'the system emoji cannot take the theme colour');
    // The cell's flag is the row's raw `is_swapped` (home_provider), so the
    // mark's own condition carries "DONE wins": the behavioural half is
    // test/widgets/weekly_calendar_swap_precedence_test.dart.
    expect(calendarSource.contains('if (isSwapped)'), isTrue,
        reason: 'a day that was moved and then finished shows the tick AND '
            'the swap mark (founder 2026-12-09, 3e8b5d)');
    expect(calendarSource.contains('isSwapped && !isCompleted'), isFalse,
        reason: 'the old D8 rule (no mark on a done day) must not return');
    expect(RegExp(r'if \(isSwapped\b').allMatches(calendarSource).length, 1,
        reason: 'one place draws the swap');
  });
}
