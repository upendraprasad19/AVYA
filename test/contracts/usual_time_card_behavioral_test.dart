// R1 (plan docs/plans/athlete-state-r1-usual-start.md): from workouts stored by
// the real writer to the card, the tap, the profile the server reads, and the
// record.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show utcInstantStamp;
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/notification_prefs_repository.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/reminder_time_flag.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart'
    show kProposalValueKey;
import 'package:icanbefitter/features/train/services/session_changes.dart';
import 'package:icanbefitter/features/train/services/usual_start.dart'
    show kWasTimeKey;
import 'package:icanbefitter/features/train/services/usual_start_reader.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';

class _Week extends CalendarWeekNotifier {
  @override
  List<CalendarDayData> build() => <CalendarDayData>[];

  /// What a new day or a stored workout does: the week is read again.
  void again() => state = <CalendarDayData>[];
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Before the Hive helper mocks path_provider, so outside the group.
  testWidgets('fonts first', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: Column(children: [
      ProposalCard(
        proposal: const Proposal(
            code: ProposalCode.r1,
            key: 'k',
            reason: 'r',
            fullChange: 'c',
            askLabel: 'SET'),
        onDecide: (_, _, _, {variant}) => true,
      ),
      Text('a', style: AppTypography.h1),
      Text('b', style: AppTypography.h3),
      Text('c', style: AppTypography.bodySm),
      Text('d', style: AppTypography.monoXs),
      Text('e', style: AppTypography.titleS),
    ]))));
    await tester.pump(const Duration(seconds: 1));
  });

  group('on real Hive', () {
    late Directory tmp;
    late ProviderContainer c;
    final token = NotifierProvider<_Token, String>(_Token.new);
    // Monday 4 January 2027, noon IST: day 0.
    final noon = DateTime.utc(2027, 1, 4, 6, 30);
    void onDay(int day) => setTestClockTo(noon.add(Duration(days: day)));

    Map<String, dynamic> profile() => Map<String, dynamic>.from(
        HiveService.instance.userBox.get('profile') as Map);
    Future<void> setTime(Object? time) =>
        HiveService.instance.userBox.put('profile', {
          'full_name': 'keep me',
          'wake_up_time': '06:30:00',
          'preferred_workout_time': ?time,
        });

    /// A workout begun on [day] at [hour]:[minute] IST and finished [lasts]
    /// later, stored under the day it was finished.
    Future<void> workout(int day, int hour, int minute,
        {Duration lasts = const Duration(minutes: 50), String id = ''}) async {
      final start = DateTime.utc(2027, 1, 4 + day, hour, minute)
          .subtract(const Duration(hours: 5, minutes: 30));
      final done = await WorkoutWriteService.instance.recordSessionChanges(
        date: start.add(lasts),
        session: buildSession(
          id: 's$day$id',
          startedAt: utcInstantStamp(start),
          completedAt: utcInstantStamp(start.add(lasts)),
          readiness: null,
          planned: const [],
          readinessDrop: null,
          finals: const [],
        ),
        expectedOwner: kTestUserId,
      );
      expect(done.success, isTrue);
    }

    /// Five workouts around 6:45 PM.
    Future<void> evenings() async {
      for (final (i, m) in [40, 45, 45, 50, 55].indexed) {
        await workout(-2 * i - 1, 18, m);
      }
    }

    ProviderContainer container([Proposal? card]) => ProviderContainer(overrides: [
          authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
          calendarWeekProvider.overrideWith(_Week.new),
          if (card != null)
            reminderTimeCandidateProvider.overrideWithValue(card),
        ]);

    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      await HiveService.instance.workoutBox
          .put(kSessionChangesRestoredKey, kSessionChangesVersion);
      await ReminderTimeFlag.debugSet(true);
      await ProposalDecisionStore.mergeCloudRows(const [],
          expectedOwner: kTestUserId);
      onDay(0);
      await setTime(null);
      await evenings();
      c = container();
    });

    tearDown(() async {
      c.dispose();
      ProfileWriteService.instance.debugFailNextPatchWith = null;
      SyncService.pausedForSimulation = false;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    Proposal? raised() {
      c
        ..invalidate(userProfileProvider)
        ..invalidate(reminderTimeCandidateProvider);
      return c.read(reminderTimeCandidateProvider);
    }

    Proposal? open() {
      raised();
      c.invalidate(proposalsProvider);
      return c
          .read(proposalsProvider)
          .where((p) => p.code == ProposalCode.r1)
          .firstOrNull;
    }

    List<ProposalDecision> log() => c.read(proposalDecisionsProvider);

    // ── What the reader takes ──

    test('minutes of the IST day, the newest first, the first of each day, of '
        '42 days', () async {
      List<int> starts() => recentStarts(HiveService.instance.workoutBox,
          todayKey: istTodayStr());
      expect(starts(), [1120, 1125, 1125, 1130, 1135]);
      // 18:29 UTC is 23:59 here, 18:31 UTC is 00:01: both sides of midnight.
      await workout(-11, 23, 59, lasts: const Duration(minutes: 40));
      await workout(-12, 0, 1);
      expect(starts().skip(5), [23 * 60 + 59, 1]);
      await workout(-1, 6, 0, id: 'b');
      expect(starts().first, 6 * 60, reason: 'two workouts, the first counts');
      await workout(-41, 5, 0);
      await workout(-42, 4, 0);
      expect(starts().last, 5 * 60);
      expect(starts(), hasLength(8));
      await workout(0, 7, 5);
      expect(starts().first, 7 * 60 + 5, reason: 'the one finished today');
      expect(starts(), hasLength(9));
      await HiveService.instance.workoutBox
          .put(sessionChangesKey('2027-01-03'), {'v': 1, 'sessions': 'x'});
      expect(starts(), hasLength(8));
    });

    // ── The card ──

    test('no time in the profile: the card, its words and its payload',
        () async {
      final p = open()!;
      expect(p.key, 'r1:18:45');
      expect(p.reason, 'You usually start training around 6:45 PM.');
      expect(
          p.fullChange,
          'Your profile has no set time for it. Your coach reads it, and so '
          'does the workout reminder.');
      expect(p.askLabel, 'SET IT TO 6:45 PM');
      expect((p.gentleChange, p.note), (null, null));
      expect(p.payload, {'value': '18:45', 'was': null});
      await MigratedKey.write('isPro', true);
      c.invalidate(subscriptionInfoProvider);
      expect(open(), isNotNull);
    });

    test('three quarters of an hour from the time in the profile, in each shape '
        'it is stored in', () async {
      for (final (stored, was) in [
        ('18:00', '18:00'),
        ('18:00:00', '18:00'), // as a restore leaves it
        ('19:30', '19:30'),
        ('06:45', '06:45'),
      ]) {
        await setTime(stored);
        final p = raised()!;
        expect(p.payload, {'value': '18:45', 'was': was}, reason: stored);
      }
      expect(raised()!.fullChange, startsWith('Your profile says 6:45 AM.'));
      for (final near in ['18:01', '18:45', '18:45:00', '19:29']) {
        await setTime(near);
        expect(raised(), isNull, reason: near);
      }
      for (final none in ['evenings', '', 1845]) {
        await setTime(none);
        expect(raised()!.payload['was'], isNull, reason: '$none');
        expect(raised()!.fullChange, startsWith('Your profile has no set time'));
      }
    });

    test('the clock is a circle: ten to midnight is near ten past', () async {
      await HiveService.instance.workoutBox.deleteAll([
        for (final k in HiveService.instance.workoutBox.keys)
          if ('$k'.startsWith('session_changes_')) k,
      ]);
      for (final (i, m) in [10, 15, 15, 20, 15].indexed) {
        await workout(-2 * i - 1, 0, m);
      }
      await setTime('23:50');
      expect(raised(), isNull);
      await setTime('23:15');
      expect(raised()!.payload, {'value': '00:15', 'was': '23:15'});
    });

    test('no usual start: none', () async {
      await HiveService.instance.workoutBox
          .delete(sessionChangesKey('2027-01-03'));
      expect(raised(), isNull, reason: 'four workouts');
      await workout(-1, 6, 0);
      expect(raised(), isNotNull, reason: 'four of five');
      await workout(-3, 6, 0);
      expect(raised(), isNull);
    });

    test('the reminder off, by its key or by the old one: none', () async {
      for (final key in ['workout_reminders', 'workout_reminder']) {
        await NotificationPrefsRepository.write({
          key: {'enabled': false},
        });
        expect(raised(), isNull, reason: key);
        await NotificationPrefsRepository.write({
          key: {'enabled': true, 'time': '20:00'},
        });
        expect(raised(), isNotNull, reason: key);
        await HiveService.instance.userBox
            .delete(NotificationPrefsRepository.hiveKey);
      }
    });

    test('none before the stored sessions were read back once', () async {
      await HiveService.instance.workoutBox.delete(kSessionChangesRestoredKey);
      expect(raised(), isNull);
      await HiveService.instance.workoutBox
          .put(kSessionChangesRestoredKey, kSessionChangesVersion);
      expect(raised(), isNotNull);
    });

    test('the switch, signed out, another user, before the restore: none',
        () async {
      expect(open(), isNotNull);
      // Only a stored true: the value is all that stands before the card.
      for (final v in [null, false, 'true', 1]) {
        await HiveService.instance.configBox.put('enable_reminder_time', v);
        expect(raised(), isNull, reason: '$v');
      }
      await ReminderTimeFlag.debugSet(false);
      expect(raised(), isNull);
      await ReminderTimeFlag.debugSet(true);
      expect(raised(), isNotNull);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(raised(), isNull);
      for (final t in ['<anon>', _other]) {
        c.read(token.notifier).set(t);
        c.read(authUserIdTokenProvider);
        await c.pump();
        // A change of user takes the marker of the restore away.
        SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
        expect(raised(), isNull, reason: t);
      }
      c.read(token.notifier).set(kTestUserId);
      c.read(authUserIdTokenProvider);
      await c.pump();
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      expect(raised(), isNotNull);
    });

    test('the time changed in the profile while the card is up: it follows',
        () async {
      final seen = <String?>[];
      final sub = c.listen(reminderTimeCandidateProvider,
          (_, p) => seen.add(p?.payload['was'] as String?),
          fireImmediately: true);
      addTearDown(sub.close);
      final notifier = c.read(userProfileProvider.notifier);
      await notifier.updateProfile({'preferred_workout_time': '07:00'});
      expect(c.read(reminderTimeCandidateProvider)?.payload['was'], '07:00');
      await notifier.updateProfile({'preferred_workout_time': '18:30'});
      expect(c.read(reminderTimeCandidateProvider), isNull);
      await c.pump();
      expect(seen, [null, '07:00', null]);
    });

    test('the fifth workout stored while the screen is open: the card comes',
        () async {
      await HiveService.instance.workoutBox
          .delete(sessionChangesKey('2027-01-03'));
      final sub = c.listen(reminderTimeCandidateProvider, (_, _) {});
      addTearDown(sub.close);
      expect(sub.read(), isNull, reason: 'four workouts');
      await workout(0, 9, 0);
      (c.read(calendarWeekProvider.notifier) as _Week).again();
      expect(sub.read()?.key, 'r1:18:45');
    });

    test('an answer holds it 14 days, "stop" until it is turned on', () async {
      void answer(ProposalDecisionKind kind) => c
          .read(proposalDecisionsProvider.notifier)
          .decide(ProposalCode.r1, 'r1:18:45', kind);
      answer(ProposalDecisionKind.notNow);
      onDay(13);
      expect(open(), isNull);
      onDay(14);
      expect(open(), isNotNull);
      answer(ProposalDecisionKind.stop);
      onDay(29);
      expect(open(), isNull);
      answer(ProposalDecisionKind.resume);
      expect(open(), isNotNull);
      await HiveService.instance.userBox.flush();
    });

    test('a throw hides this card only, and is reported', () async {
      final reported = <String>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => reported.add(reason);
      addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
      await HiveService.instance.workoutBox.close();
      expect(raised(), isNull);
      expect(reported, contains('reminder_time_candidate'));
      // Switched off, the sessions are not looked at: nothing to report.
      reported.clear();
      await ReminderTimeFlag.debugSet(false);
      expect(raised(), isNull);
      expect(reported, isEmpty);
    });

    // ── The tap ──

    Future<void> pump(WidgetTester tester, List<Widget> children) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(child: Column(children: children)))),
      ));
      await tester.pump();
    }

    /// Lets the fake clock and the disk take turns until [done] and the box is
    /// quiet, or closing it hangs.
    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(done(), isTrue);
      var quiet = false;
      for (var i = 0; i < 100 && !quiet; i++) {
        await tester.pump();
        quiet = await tester.runAsync(() => HiveService.instance.userBox
                .flush()
                .then((_) => true)
                .timeout(const Duration(milliseconds: 100),
                    onTimeout: () => false)) ??
            false;
      }
      expect(quiet, isTrue);
      await tester.pump(const Duration(milliseconds: 750));
    }

    final full = find.byKey(const Key('proposal_full'));
    const one = [ProposalCards(limit: 1)];
    const two = [ProposalCards(limit: 1), ProposalCards(limit: 1)];

    testWidgets('a free user\'s tap: stored as Edit Profile stores it, recorded, '
        'said, and no gate', (tester) async {
      await tester.runAsync(() => setTime('07:00:00'));
      raised();
      await pump(tester, one);
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await tester.tap(full);
      await tester.pump();
      expect(find.text(ProposalCopy.saving), findsOneWidget);
      expect(log(), isEmpty, reason: 'recorded only once stored');
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(tester, () => log().isNotEmpty);
      expect(profile()..remove('updated_at'), {
        'full_name': 'keep me',
        'wake_up_time': '06:30:00',
        'preferred_workout_time': '18:45',
      });
      expect((log().single.code, log().single.kind),
          (ProposalCode.r1, ProposalDecisionKind.accepted));
      expect(log().single.payload, {'value': '18:45', 'was': '07:00'});
      expect(
          find.text('Your usual training time is 6:45 PM now. You can change it '
              'in Edit Profile.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('proposal_r1')), findsNothing);
      expect(find.byType(PaywallSheet), findsNothing);
      expect(
          File('lib/features/profile/screens/edit_profile_screen.dart')
              .readAsStringSync(),
          contains("'preferred_workout_time': ?pwtIso"));
    });

    testWidgets('the card in both places: one record', (tester) async {
      await pump(tester, two);
      await tester.tap(full.first);
      await tester.tap(full.last);
      await settle(tester, () => log().isNotEmpty);
      expect(log(), hasLength(1));
      expect(profile()['preferred_workout_time'], '18:45');
    });

    testWidgets('another time stored between the card and the tap: nothing is '
        'written or recorded', (tester) async {
      await pump(tester, one);
      await tester.runAsync(() => setTime('21:00'));
      await tester.tap(full);
      await settle(tester,
          () => find.text(ProposalCopy.saving).evaluate().isEmpty);
      expect(profile()['preferred_workout_time'], '21:00');
      expect(log(), isEmpty);
    });

    testWidgets('a card without a time of day writes and records nothing',
        (tester) async {
      await tester.runAsync(() => setTime('07:00'));
      for (final value in [null, 'x', 1845]) {
        c.dispose();
        c = container(Proposal(
            code: ProposalCode.r1,
            key: 'k $value',
            reason: 'r',
            fullChange: 'c',
            askLabel: 'SET',
            payload: {kProposalValueKey: value, kWasTimeKey: '07:00'}));
        await pump(tester, one);
        await tester.tap(full);
        await settle(tester,
            () => find.text(ProposalCopy.saving).evaluate().isEmpty);
        expect(profile()['preferred_workout_time'], '07:00', reason: '$value');
        expect(log(), isEmpty, reason: '$value');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a write that fails: said, nothing recorded, and it can be '
        'tapped again', (tester) async {
      await pump(tester, one);
      ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk');
      await tester.tap(full);
      await settle(tester,
          () => find.text(ProposalCopy.r1NotSaved).evaluate().isNotEmpty);
      expect(log(), isEmpty);
      expect(profile().containsKey('preferred_workout_time'), isFalse);
      await tester.tap(full);
      await settle(tester, () => log().isNotEmpty);
      expect(profile()['preferred_workout_time'], '18:45');
    });

    testWidgets('another user signed in before the write: nothing is written '
        'for either', (tester) async {
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await pump(tester, one);
      await tester.tap(full);
      await tester.pump();
      await tester.runAsync(() async {
        HiveUserSession.debugCurrentUidResolverForTests = () => _other;
        await HiveUserSession.openForUser(_other);
        await HiveService.instance.userBox.put('profile', {'full_name': 'B'});
      });
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(
          tester, () => find.text(ProposalCopy.saving).evaluate().isEmpty);
      await tester.runAsync(() async {
        expect(profile(), {'full_name': 'B'});
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
        await HiveUserSession.openForUser(kTestUserId);
        expect(profile().containsKey('preferred_workout_time'), isFalse);
        expect(ProposalDecisionStore.ordered(), isEmpty);
      });
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('"not now" writes nothing in the profile', (tester) async {
      await pump(tester, one);
      final before = profile();
      await tester.tap(find.byKey(const Key('proposal_not_now')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proposal_reason_notNow')));
      await settle(tester, () => log().isNotEmpty);
      expect(log().single.kind, ProposalDecisionKind.notNow);
      expect(profile(), before);
    });
  });
}
