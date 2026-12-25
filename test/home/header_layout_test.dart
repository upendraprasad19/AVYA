import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/services/home_today_slot.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';

/// F8 · Test #9 — Home header layout invariants.
///
/// Source-grep style: asserts the home_screen.dart file maintains the
/// 3-row + 1-gold-rule header pattern locked in the spec. Catches the
/// next "let me add a status strip back below the divider" drift.
void main() {
  late String src;

  setUpAll(() {
    final f = File('lib/features/home/screens/home_screen.dart');
    expect(f.existsSync(), isTrue, reason: 'Run from project root');
    src = f.readAsStringSync();
  });

  test('eyebrow contains DAILY + date weekday + WK + PHASE meta', () {
    expect(src.contains("'DAILY · \${weekdays[now.weekday - 1]}"), isTrue,
        reason: 'eyebrow must include DAILY · weekday');
    // The literal used to be inlined here as `WK $weekInPhase`. FOB-1 / OI-60
    // moved it into the shared formatter, because a hold week has no honest
    // week number and the eyebrow must show `HOLDING · Hn` instead — so the
    // segment is now computed, not hardcoded. Assert BOTH halves: that the
    // eyebrow still sources a week segment, and that the segment really is
    // "WK n" for a non-holding user. The second half is a behavioural
    // assertion rather than a grep, which is what the original `reason` below
    // was actually trying to protect.
    expect(src.contains('homeWeekSegment('), isTrue,
        reason: 'eyebrow must include WK number (phase-relative week, '
            'renamed from weekOfYear — diagnose a7d3f1)');
    expect(homeWeekSegment(holdOrdinal: null, weekInPhase: 2), 'WK 2',
        reason: 'the non-holding eyebrow segment IS the WK number; see '
            'test/contracts/hold_week_labels_test.dart for both arms');
    // OI-646: the phase part moved into homeHeaderPlanSegment (it reads NEXT
    // PHASE while a phase build runs). Both halves again: the eyebrow sources
    // the segment, and the segment carries the phase number.
    expect(src.contains('homeHeaderPlanSegment('), isTrue,
        reason: 'eyebrow must include PHASE number');
    expect(
        homeHeaderPlanSegment(building: false, weekSegment: 'WK 2', phase: 3),
        'WK 2 · PHASE 3');
  });

  test('_buildDateDisplay() helper is removed (date hero dropped)', () {
    expect(src.contains('_buildDateDisplay'), isFalse,
        reason: 'F8 dropped the duplicate date hero. _buildDateDisplay should be deleted.');
  });

  test('Home header renders streak via WardStatusStrip in a Padding row', () {
    expect(src.contains('WardStatusStrip('), isTrue);
    // With large text it goes under the greeting (OI-715). No test can draw the
    // whole of Home; the line itself is held by
    // test/widgets/large_text_shared_lines_test.dart.
    expect(src.contains('child: WardTitleWithBadge('), isTrue);
  });
}
