// Weight photo timeline, slice 3b (docs/plans/weight-photo-goal-reached.md):
// `goalReachedProvider` and its seen mark, over real Hive. The weigh-ins and
// the profile are overridden with fixed qualifying values (the real ones
// already answer empty on the anonymous token, which would hide this
// provider's own guards); the real ones over the sign-out windows are a case
// in signed_out_provider_rebuild_behavioral_test.dart.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_reached_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/goal_reached_seen.dart';

import '../helpers/hive_test_setup.dart';

// Thursday 10 Dec 2026, 10:00 IST.
final _now = DateTime.utc(2026, 12, 10, 4, 30);
const _userB = '9b0a13b2-aaaa-bbbb-cccc-eeeeeeeeeeee';

class _WeighIns extends WeightHistoryNotifier {
  _WeighIns(this._initial);
  final List<WeightEntryData> _initial;
  @override
  List<WeightEntryData> build() => _initial;
  void set(List<WeightEntryData> next) => state = next;
}

class _Profile extends UserProfileNotifier {
  _Profile(this._initial);
  final Map<String, dynamic> _initial;
  @override
  Map<String, dynamic> build() => _initial;
  void set(Map<String, dynamic> next) => state = next;
}

WeightEntryData _w(String date, double kg) =>
    WeightEntryData(date: date, weight: kg);

/// 80 the day before yesterday, 79 yesterday, 77.5 today: a Cut to 78 is
/// reached today.
final _reachedToday = [
  _w('2026-12-08', 80),
  _w('2026-12-09', 79),
  _w('2026-12-10', 77.5),
];
const _cut78 = {'primary_goal': 'lose_fat', 'target_weight_kg': 78.0};

final _token = StateProvider<String>((_) => kTestUserId);

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpHiveForTests();
    setTestClockTo(_now);
    GoalReachedSeen.debugResetForTests();
  });

  tearDown(() async {
    GoalReachedSeen.debugResetForTests();
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  ProviderContainer container({
    List<WeightEntryData>? weighIns,
    Map<String, dynamic> profile = _cut78,
    String? fixedToken,
    int Function()? tick,
  }) {
    final c = ProviderContainer(overrides: [
      if (fixedToken != null)
        authUserIdTokenProvider.overrideWithValue(fixedToken)
      else
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(_token)),
      weightHistoryProvider
          .overrideWith(() => _WeighIns(weighIns ?? _reachedToday)),
      userProfileProvider.overrideWith(() => _Profile(profile)),
      if (tick != null)
        restoreCompletedTickProvider.overrideWith((ref) => tick()),
    ]);
    addTearDown(c.dispose);
    final sub = c.listen(goalReachedProvider, (_, _) {});
    addTearDown(sub.close);
    return c;
  }

  _WeighIns weighInsOf(ProviderContainer c) =>
      c.read(weightHistoryProvider.notifier) as _WeighIns;
  Object? stored() => HiveService.instance.userBox.get(GoalReachedSeen.key);

  group('when it shows', () {
    test('a reached target with no seen mark', () {
      final r = container().read(goalReachedProvider)!;
      expect(r.startKg, 80);
      expect(r.nowKg, 77.5);
      expect(r.marker, 'lose_fat:780');
    });

    test('it follows a new weigh-in and a profile change', () {
      final c = container(weighIns: [_w('2026-12-09', 80), _w('2026-12-10', 79)]);
      expect(c.read(goalReachedProvider), isNull);
      weighInsOf(c).set(_reachedToday);
      expect(c.read(goalReachedProvider), isNotNull);
      (c.read(userProfileProvider.notifier) as _Profile)
          .set({'primary_goal': 'general_fitness', 'target_weight_kg': 78.0});
      expect(c.read(goalReachedProvider), isNull);
    });

    test('a wrongly typed goal or target is no card, not a throw', () {
      expect(
          container(profile: {'primary_goal': 7, 'target_weight_kg': 78.0})
              .read(goalReachedProvider),
          isNull);
      expect(
          container(
                  profile: {'primary_goal': 'lose_fat', 'target_weight_kg': '78'})
              .read(goalReachedProvider),
          isNull);
      expect(container(profile: const {}).read(goalReachedProvider), isNull);
    });

    test('an int target works', () {
      expect(
          container(profile: {'primary_goal': 'lose_fat', 'target_weight_kg': 78})
              .read(goalReachedProvider),
          isNotNull);
    });

    test('today is the IST date of the clock: the window closes with it', () {
      final c = container();
      expect(c.read(goalReachedProvider), isNotNull);
      setTestClockTo(DateTime.utc(2026, 12, 16, 4, 30)); // 6 days later
      c.invalidate(goalReachedProvider);
      expect(c.read(goalReachedProvider), isNotNull);
      setTestClockTo(DateTime.utc(2026, 12, 17, 4, 30)); // 7 days later
      c.invalidate(goalReachedProvider);
      expect(c.read(goalReachedProvider), isNull);
    });
  });

  group('the seen mark', () {
    test('the same marker hides the card; another one does not', () async {
      await HiveService.instance.userBox
          .put(GoalReachedSeen.key, 'lose_fat:780');
      expect(container().read(goalReachedProvider), isNull);
      await HiveService.instance.userBox
          .put(GoalReachedSeen.key, 'lose_fat:800');
      expect(container().read(goalReachedProvider), isNotNull);
    });

    test('an unreadable mark means NO card', () async {
      GoalReachedSeen.debugReadOverride = () => throw StateError('box closed');
      expect(container().read(goalReachedProvider), isNull);
      GoalReachedSeen.debugReadOverride = null;
      await HiveService.instance.userBox.put(GoalReachedSeen.key, 42);
      expect(container().read(goalReachedProvider), isNull,
          reason: 'another shape is unreadable too');
    });

    test('a completed restore re-reads it', () async {
      var tick = 0;
      final c = container(tick: () => tick);
      expect(c.read(goalReachedProvider), isNotNull);
      await HiveService.instance.userBox
          .put(GoalReachedSeen.key, 'lose_fat:780');
      expect(c.read(goalReachedProvider), isNotNull, reason: 'cached');
      tick = 1;
      c.invalidate(restoreCompletedTickProvider);
      expect(c.read(goalReachedProvider), isNull);
    });
  });

  group('the anonymous token and a missing owner', () {
    test('anonymous: null, and the box is never read', () {
      final c = container(fixedToken: '<anon>');
      expect(c.read(goalReachedProvider), isNull);
      expect(GoalReachedSeen.debugReads, 0);
      // Control: signed in, the same data reads the box once and shows.
      final d = container(fixedToken: kTestUserId);
      expect(d.read(goalReachedProvider), isNotNull);
      expect(GoalReachedSeen.debugReads, 1);
    });

    test('no open Hive session: null, and the box is never read', () async {
      await HiveUserSession.closeAll();
      final c = container(fixedToken: kTestUserId);
      expect(c.read(goalReachedProvider), isNull);
      expect(GoalReachedSeen.debugReads, 0);
    });
  });

  group('dismiss', () {
    test('closes the card at once, writes the marker, and a fresh read stays '
        'closed', () async {
      final c = container();
      expect(c.read(goalReachedProvider.notifier).dismiss(), isTrue);
      expect(c.read(goalReachedProvider), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(stored(), 'lose_fat:780');
      expect(container().read(goalReachedProvider), isNull);
    });

    test('a second dismiss does nothing', () async {
      final writes = <String>[];
      GoalReachedSeen.debugWriteOverride = (m) async => writes.add(m);
      final c = container();
      final n = c.read(goalReachedProvider.notifier);
      expect(n.dismiss(), isTrue);
      expect(n.dismiss(), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(writes, ['lose_fat:780']);
    });

    test('with nothing showing it returns false and writes nothing', () async {
      final writes = <String>[];
      GoalReachedSeen.debugWriteOverride = (m) async => writes.add(m);
      final c = container(weighIns: const []);
      expect(c.read(goalReachedProvider.notifier).dismiss(), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(writes, isEmpty);
    });

    test('a rebuild while the write is still in flight keeps it closed',
        () async {
      // The box keeps answering "none" (a Hive put shows only after its disk
      // write) and the write never lands.
      final parked = Completer<void>();
      GoalReachedSeen.debugWriteOverride = (_) => parked.future;
      GoalReachedSeen.debugReadOverride = () => null;
      final c = container();
      expect(c.read(goalReachedProvider.notifier).dismiss(), isTrue);
      weighInsOf(c).set([..._reachedToday.take(2), _w('2026-12-10', 77.4)]);
      expect(c.read(goalReachedProvider), isNull,
          reason: 'the dismissed card must not come back with the next '
              'weigh-in');
      c.invalidate(goalReachedProvider);
      expect(c.read(goalReachedProvider), isNull);
      parked.complete();
    });

    test('a failed write still closes the card for this session', () async {
      GoalReachedSeen.debugWriteOverride =
          (_) async => throw StateError('disk full');
      final c = container();
      expect(c.read(goalReachedProvider.notifier).dismiss(), isTrue);
      await Future<void>.delayed(Duration.zero);
      c.invalidate(goalReachedProvider);
      expect(c.read(goalReachedProvider), isNull);
      expect(stored(), isNull);
    });
  });

  group('the account guard of dismiss', () {
    test('the Hive owner changed (the token did not): refused, nothing '
        'written under either account', () async {
      // The token is FIXED at A, so only the owner check can refuse. The
      // auth-uid seam follows the owner (hive_test_setup), so the box itself
      // would accept a write: a dismiss with no owner check lands in B's box.
      final c = container(fixedToken: kTestUserId);
      expect(c.read(goalReachedProvider), isNotNull);
      await HiveUserSession.openForUser(_userB);
      expect(debugAuthUidResolverForTests!(), _userB);
      expect(c.read(goalReachedProvider.notifier).dismiss(), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(stored(), isNull, reason: "B's box");
      expect(c.read(goalReachedProvider), isNotNull,
          reason: 'refused: the state is untouched');
      await HiveUserSession.openForUser(kTestUserId);
      expect(stored(), isNull, reason: "A's box");
    });

    test('the Hive session closed: refused', () async {
      final writes = <String>[];
      GoalReachedSeen.debugWriteOverride = (m) async => writes.add(m);
      final c = container(fixedToken: kTestUserId);
      expect(c.read(goalReachedProvider), isNotNull);
      await HiveUserSession.closeAll();
      expect(c.read(goalReachedProvider.notifier).dismiss(), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(writes, isEmpty);
    });

    test('the token changed and nothing rebuilt yet: refused', () async {
      final writes = <String>[];
      GoalReachedSeen.debugWriteOverride = (m) async => writes.add(m);
      final c = container();
      final n = c.read(goalReachedProvider.notifier);
      expect(c.read(goalReachedProvider), isNotNull);
      // Read the notifier's captured token against a NEW live token without
      // letting the provider rebuild: dismiss reads the token itself.
      c.read(_token.notifier).state = '<anon>';
      expect(n.dismiss(), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(writes, isEmpty);
    });
  });

  group('a dismissed card and the session', () {
    test('sign-out seen by the provider, then the same user again: the card '
        'can show again (the mark was wiped with the box)', () async {
      // The write is dropped, as a wiped box would leave it.
      GoalReachedSeen.debugWriteOverride = (_) async {};
      final c = container();
      expect(c.read(goalReachedProvider.notifier).dismiss(), isTrue);
      expect(c.read(goalReachedProvider), isNull);
      c.read(_token.notifier).state = '<anon>';
      expect(c.read(goalReachedProvider), isNull);
      c.read(_token.notifier).state = kTestUserId;
      expect(c.read(goalReachedProvider), isNotNull);
    });

    test('same token, same session: it stays dismissed', () async {
      GoalReachedSeen.debugWriteOverride = (_) async {};
      final c = container();
      expect(c.read(goalReachedProvider.notifier).dismiss(), isTrue);
      c.invalidate(goalReachedProvider);
      expect(c.read(goalReachedProvider), isNull);
    });

    // B-pass finding 2: the in-session mask is keyed on the MARKER, not on
    // the user alone. A dismissed card must not hide the card of another
    // target the same user reaches in the same session.
    test('same token, another target reached: its own card shows', () async {
      // The write never lands, so only the in-memory mask can hide a card.
      GoalReachedSeen.debugWriteOverride = (_) async {};
      final c = container();
      expect(c.read(goalReachedProvider.notifier).dismiss(), isTrue);
      expect(c.read(goalReachedProvider), isNull);
      (c.read(userProfileProvider.notifier) as _Profile)
          .set({'primary_goal': 'lose_fat', 'target_weight_kg': 77.8});
      final r = c.read(goalReachedProvider);
      expect(r, isNotNull);
      expect(r!.marker, 'lose_fat:778');
      // And the first target's card stays closed when the target goes back.
      (c.read(userProfileProvider.notifier) as _Profile).set(_cut78);
      expect(c.read(goalReachedProvider), isNull);
    });
  });
}
