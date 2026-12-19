// OI-646 (diagnose a7c3d1): what Home's today slot and header show around a
// phase build. Pure rules, the whole table; plus the source pins of the two
// call sites in home_screen.dart (presence only: the Home screen needs the
// whole shell to pump; the rules it calls are proven here, the providers in
// test/home/home_today_provider_phase_build_test.dart and the card in
// test/home/home_phase_slot_card_test.dart).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/services/home_today_slot.dart';

void main() {
  group('homeTodaySlot', () {
    test('a build running: preparing, whatever else is true (8 rows)', () {
      for (final hasRow in [true, false]) {
        for (final expired in [true, false]) {
          for (final pro in [true, false]) {
            expect(
              homeTodaySlot(
                  building: true,
                  hasRow: hasRow,
                  phaseExpired: expired,
                  isPro: pro),
              HomeTodaySlot.preparing,
              reason: 'hasRow=$hasRow expired=$expired pro=$pro',
            );
          }
        }
      }
    });

    test('no build: the rule Home always had (8 rows)', () {
      HomeTodaySlot slot(bool hasRow, bool expired, bool pro) => homeTodaySlot(
          building: false, hasRow: hasRow, phaseExpired: expired, isPro: pro);
      // No row and an expired phase: a card, by tier.
      expect(slot(false, true, true), HomeTodaySlot.generate);
      expect(slot(false, true, false), HomeTodaySlot.planExpired);
      // No row, phase not expired: the day (drawn as a rest day).
      expect(slot(false, false, true), HomeTodaySlot.day);
      expect(slot(false, false, false), HomeTodaySlot.day);
      // A row: always the day, expired or not.
      expect(slot(true, true, true), HomeTodaySlot.day);
      expect(slot(true, true, false), HomeTodaySlot.day);
      expect(slot(true, false, true), HomeTodaySlot.day);
      expect(slot(true, false, false), HomeTodaySlot.day);
    });
  });

  group('homeHeaderPlanSegment', () {
    test('no build: the week and the phase', () {
      expect(
          homeHeaderPlanSegment(
              building: false, weekSegment: 'WK 2', phase: 5),
          'WK 2 · PHASE 5');
      expect(
          homeHeaderPlanSegment(
              building: false, weekSegment: 'HOLDING · H1', phase: 1),
          'HOLDING · H1 · PHASE 1');
    });

    test('a build running: NEXT PHASE, never the new week beside the old '
        'phase (the founder\'s "WK 1 PHASE 5")', () {
      final s = homeHeaderPlanSegment(
          building: true, weekSegment: 'WK 1', phase: 5);
      expect(s, 'NEXT PHASE');
      expect(s.contains('WK'), isFalse);
      expect(s.contains('5'), isFalse);
    });
  });

  group('home_screen.dart call sites (presence only)', () {
    final src = File('lib/features/home/screens/home_screen.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s+'), ' ');

    test('_buildTodayRow hands homeTodaySlot its four real inputs', () {
      expect(
          src,
          contains(
              'final building = ref.watch(phaseBuildRunningProvider);'));
      expect(src,
          contains('final isPro = ref.watch(subscriptionInfoProvider).isPro;'));
      expect(
          src,
          contains('homeTodaySlot( building: building, '
              'hasRow: schedule != null, '
              'phaseExpired: WorkoutScheduleService.instance.isPhaseExpired(), '
              'isPro: isPro, )'));
      expect(
          src,
          contains('if (slot != HomeTodaySlot.day) { '
              'return HomePhaseSlotCard( slot: slot, onChanged: () { '
              'ref.invalidate(todayWorkoutProvider); '
              'ref.invalidate(currentPlanProvider); }, ); }'));
    });

    test('the header hands homeHeaderPlanSegment the watched signal', () {
      expect(
          src,
          contains('homeHeaderPlanSegment( '
              'building: ref.watch(phaseBuildRunningProvider), '
              'weekSegment: weekSegment, phase: currentPhase, )'));
      expect(src, contains(r"· $planSegment'"));
    });
  });
}
