// AS2c, T2: `captainsLogNewsProvider` over a real user box. The log itself is a
// counting stand-in: what a look costs is part of the contract.
// Plan docs/plans/athlete-state-as2c-home-news.md, D1, D2.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_news_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_announced.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';
const _training = CaptainsLogKind.trainingDays;
const _weight = CaptainsLogKind.weightDirection;

void main() {
  late Directory tmp;
  late Set<CaptainsLogKind>? known;
  late int looks;
  late bool broken;

  /// Noon IST on 21 December 2026, plus [days].
  void day(int days) =>
      setTestClockTo(DateTime.utc(2026, 12, 21 + days, 6, 30));

  void settled(String? uid) {
    HiveUserSession.debugCurrentUidResolverForTests =
        uid == null ? null : () => uid;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(uid);
  }

  setUp(() async {
    tmp = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    known = {};
    looks = 0;
    broken = false;
    day(0);
    settled(kTestUserId);
    await CaptainsLogFlag.debugSet(true);
  });

  tearDown(() async {
    settled(null);
    resetTestClock();
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tmp);
  });

  final token = NotifierProvider<_Token, String>(_Token.new);

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      captainsLogProvider.overrideWith((ref) {
        looks++;
        if (broken) throw StateError('log');
        final k = known;
        return k == null
            ? null
            : CaptainsLog([
                for (final kind in CaptainsLogKind.values)
                  CaptainsLogEntry(
                      kind: kind,
                      state: k.contains(kind)
                          ? CaptainsLogState.known
                          : CaptainsLogState.needsMore),
              ]);
      }),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Object? box() => HiveService.instance.userBox.get(CaptainsLogAnnounced.key);
  Future<void> disk() => Future<void>.delayed(const Duration(milliseconds: 60));

  List<CaptainsLogKind> look(ProviderContainer c) {
    c.read(captainsLogNewsProvider.notifier).check();
    return c.read(captainsLogNewsProvider).kinds;
  }

  bool introduced(ProviderContainer c) =>
      c.read(captainsLogNewsProvider).intro;

  test('baseline, then news for its day over a restart, then gone', () async {
    expect(look(container()), isEmpty);
    await disk();
    expect(box(), {'intro': '2026-12-21'}, reason: 'an empty log: introduced');

    day(1);
    known = {_training, _weight};
    final c = container();
    expect(look(c), [_training, _weight]);
    await disk();
    expect(look(container()), [_training, _weight], reason: 'a restart');

    day(2);
    expect(look(c), isEmpty, reason: 'the same app, the next day');
    expect(look(container()), isEmpty);
    expect(box(), {
      'intro': '2026-12-21',
      'trainingDays': '2026-12-22',
      'weightDirection': '2026-12-22',
    });
  });

  group('the introduction of an empty log (AS4a-2)', () {
    test('for its day, over a restart; the next day it is gone', () async {
      final c = container();
      expect(look(c), isEmpty);
      expect(introduced(c), isTrue);
      await disk();
      final again = container();
      look(again);
      expect(introduced(again), isTrue, reason: 'a restart');
      day(1);
      for (final x in [c, container()]) {
        look(x);
        expect(introduced(x), isFalse);
      }
      expect(box(), {'intro': '2026-12-21'});
    });

    test('the X, a tap and an opened log end it for good', () async {
      for (final end in <void Function(CaptainsLogNewsNotifier)>[
        (n) => n.markRead(),
        (n) => n.opened(const {}),
      ]) {
        await HiveService.instance.userBox.delete(CaptainsLogAnnounced.key);
        final c = container();
        look(c);
        expect(introduced(c), isTrue);
        end(c.read(captainsLogNewsProvider.notifier));
        expect(introduced(c), isFalse);
        await disk();
        expect(box(), {'intro': 'read'});
        final again = container();
        look(again);
        expect(introduced(again), isFalse);
      }
    });

    test('an entry that becomes known on that day takes its place', () async {
      final c = container();
      look(c);
      await disk();
      known = {_training};
      expect(look(c), isEmpty, reason: 'one look a day');
      expect(introduced(c), isTrue);
      final again = container();
      expect(look(again), [_training]);
      expect(introduced(again), isFalse, reason: 'one card, the news');
      await disk();
      expect(box(), {'intro': 'read', 'trainingDays': '2026-12-21'});
    });

    test('a log opened before the first look needs none; what is known later '
        'is news', () async {
      final c = container();
      c.read(captainsLogNewsProvider.notifier).opened(const {});
      await disk();
      expect(box(), {'intro': 'read'});
      look(c);
      expect(introduced(c), isFalse);
      await disk(); // the log is worked out anew for the next look
      day(1);
      known = {_training};
      expect(look(c), [_training]);
    });

    test('not for a log that shows something, nor before the restore has '
        'settled', () async {
      known = {_training};
      final c = container();
      look(c);
      expect(introduced(c), isFalse);
      await disk();
      day(1);
      known = {};
      look(c);
      expect(introduced(c), isFalse, reason: 'it had something once');
      await disk();
      await HiveService.instance.userBox.delete(CaptainsLogAnnounced.key);
      settled(null);
      final early = container();
      look(early);
      expect(introduced(early), isFalse);
      await disk();
      expect(box(), isNull);
    });

    test('the next account gets its own', () async {
      final c = container();
      look(c);
      await disk();
      await HiveUserSession.openForUser(_otherUser);
      settled(_otherUser);
      c.read(token.notifier).set(_otherUser);
      expect(introduced(c), isFalse, reason: 'not looked yet');
      look(c);
      expect(introduced(c), isTrue);
    });
  });

  test('a log that came with the user is never news', () async {
    known = {..._all};
    expect(look(container()), isEmpty);
    await disk();
    expect((box()! as Map).values.toSet(), {'read'});
    day(1);
    looks = 0;
    expect(look(container()), isEmpty);
    expect(looks, 0, reason: 'every entry has its mark: the log is not read');
  });

  test('one look a day, and a card survives the calls that do not look',
      () async {
    await HiveService.instance.userBox
        .put(CaptainsLogAnnounced.key, <String, String>{});
    known = {_training};
    final c = container();
    expect(look(c), [_training]);
    known = {_training, _weight};
    await c.pump(); // the log is let go once nobody reads it
    expect(look(c), [_training]);
    expect(looks, 1);
    day(1);
    expect(look(c), [_weight]);
    expect(looks, 2);
  });

  test('before the restore has settled nothing is read, stored or counted',
      () async {
    settled(null);
    known = {_training};
    final c = container();
    expect(look(c), isEmpty);
    c.read(captainsLogNewsProvider.notifier).opened({_training});
    await disk();
    expect(looks, 0);
    expect(box(), isNull, reason: 'a half-filled map would kill the baseline');
    settled(kTestUserId);
    known = {_training, _weight};
    expect(look(c), isEmpty);
    await disk();
    expect(box(), {'trainingDays': 'read', 'weightDirection': 'read'});
  });

  test('a log that is null is no look', () async {
    known = null;
    final c = container();
    expect(look(c), isEmpty);
    await disk();
    expect(box(), isNull);
    known = {};
    look(c);
    await disk();
    expect(box(), {'intro': '2026-12-21'});
  });

  test('two changes in one stretch both land', () async {
    await HiveService.instance.userBox
        .put(CaptainsLogAnnounced.key, {'loggingDays': 'read'});
    known = {_training};
    final c = container();
    expect(look(c), [_training]);
    final news = c.read(captainsLogNewsProvider.notifier);
    news.opened({_weight});
    news.markRead();
    expect(c.read(captainsLogNewsProvider).kinds, isEmpty);
    await disk();
    expect(box(), {
      'loggingDays': 'read',
      'trainingDays': 'read',
      'weightDirection': 'read',
      'intro': 'read',
    });
  });

  test('opening the log empties a waiting card and marks all that was on it',
      () async {
    await HiveService.instance.userBox
        .put(CaptainsLogAnnounced.key, <String, String>{'aNewerBuilds': 'x'});
    known = {_training};
    final c = container();
    expect(look(c), [_training]);
    c.read(captainsLogNewsProvider.notifier).opened({_training, _weight});
    expect(c.read(captainsLogNewsProvider).kinds, isEmpty);
    await disk();
    expect(box(), {
      'aNewerBuilds': 'x',
      'trainingDays': 'read',
      'weightDirection': 'read',
      'intro': 'read',
    });
  });

  test('a box cleared under it: what was written before does not come back',
      () async {
    known = {_training};
    final c = container();
    look(c);
    await disk();
    await HiveService.instance.userBox.delete(CaptainsLogAnnounced.key);
    c.read(captainsLogNewsProvider.notifier).opened({_weight});
    await disk();
    expect(box(), {'weightDirection': 'read', 'intro': 'read'});
  });

  test('another account: the card goes, and a late tap writes nothing',
      () async {
    await HiveService.instance.userBox
        .put(CaptainsLogAnnounced.key, <String, String>{});
    known = {_training};
    final c = container();
    final sub = c.listen(captainsLogNewsProvider, (_, _) {});
    expect(look(c), [_training]);
    await disk();
    await HiveUserSession.openForUser(_otherUser);
    settled(_otherUser);
    // The token has not moved yet: the old card is still up.
    c.read(captainsLogNewsProvider.notifier).markRead();
    c.read(captainsLogNewsProvider.notifier).opened({_weight});
    await disk();
    expect(box(), isNull);
    c.read(token.notifier).set(_otherUser);
    expect(sub.read().kinds, isEmpty);
    expect(look(c), isEmpty, reason: 'their own baseline');
    await disk();
    expect(box(), {'trainingDays': 'read'});
  });

  test('the token has moved and the owner has not: nothing is written',
      () async {
    final c = container();
    final news = c.read(captainsLogNewsProvider.notifier);
    c.read(token.notifier).set(_otherUser);
    news.opened({_weight}); // before the notifier is built again
    await disk();
    expect(box(), isNull);
  });

  test('a call that changes nothing tells nobody', () async {
    await HiveService.instance.userBox
        .put(CaptainsLogAnnounced.key, <String, String>{});
    known = {_training};
    final c = container();
    expect(look(c), [_training]);
    var told = 0;
    final sub = c.listen(captainsLogNewsProvider, (_, _) => told++);
    look(c);
    await c.pump();
    expect(told, 0);
    sub.close();
  });

  test('a second opening writes nothing', () async {
    final c = container();
    final news = c.read(captainsLogNewsProvider.notifier);
    news.opened({_weight});
    await disk();
    var writes = 0;
    final sub = HiveService.instance.userBox
        .watch(key: CaptainsLogAnnounced.key)
        .listen((_) => writes++);
    news.opened({_weight});
    await disk();
    expect(writes, 0);
    news.opened({_weight, _training});
    await disk();
    expect(writes, 1);
    await sub.cancel();
  });

  test('the switch off, and signed out: no look at all', () async {
    known = {_training};
    final c = container();
    await CaptainsLogFlag.debugSet(false);
    expect(look(c), isEmpty);
    await CaptainsLogFlag.debugSet(true);
    c.read(token.notifier).set('<anon>');
    expect(look(c), isEmpty);
    await disk();
    expect(looks, 0);
    expect(box(), isNull);
  });

  test("yesterday's card goes when today's look fails or cannot read the map",
      () async {
    for (final fail in [
      () async => broken = true,
      () => HiveService.instance.userBox.put(CaptainsLogAnnounced.key, 'junk'),
    ]) {
      broken = false;
      day(0);
      await HiveService.instance.userBox
          .put(CaptainsLogAnnounced.key, <String, String>{});
      known = {_training};
      final c = container();
      expect(look(c), [_training]);
      await c.pump(); // the log is let go once nobody reads it
      day(1);
      await fail();
      expect(look(c), isEmpty);
    }
  });

  test('opened says whether it could store', () async {
    final c = container();
    final news = c.read(captainsLogNewsProvider.notifier);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    expect(news.opened({_training}), isFalse);
    SyncService.instance
        .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
    expect(news.opened({_training}), isFalse,
        reason: 'food or weigh-ins did not come back (OI-744)');
    settled(kTestUserId);
    expect(news.opened({_training}), isTrue);
    expect(news.opened({_training}), isTrue, reason: 'nothing to add');
  });

  test('a stored value of another shape: no card and no write', () async {
    await HiveService.instance.userBox.put(CaptainsLogAnnounced.key, 'junk');
    known = {_training};
    final c = container();
    expect(look(c), isEmpty);
    expect(c.read(captainsLogNewsProvider.notifier).opened({_training}), isFalse);
    await disk();
    expect(box(), 'junk');
    expect(looks, 0);
  });

  test('a log that throws is told once, and the next call looks again',
      () async {
    final reasons = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, st, {required reason, extra}) => reasons.add(reason);
    broken = true;
    final c = container();
    look(c);
    look(c);
    expect(reasons, ['captains_log_news']);
    broken = false;
    c.invalidate(captainsLogProvider);
    look(c);
    await disk();
    expect(box(), {'intro': '2026-12-21'});
  });
}

const _all = CaptainsLogKind.values;

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String v) => state = v;
}
