// The phone's copy of the date free AI ends (docs/plans/2026-12-30-free-ai-end-date.md) and the state the screens read.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/user_config_migrator.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

import '../helpers/hive_test_setup.dart';

/// Monday 25 January 2027, 00:00 in India, as the server words it.
const _end = '2027-01-24T18:30:00+00:00';
final _endsAt = DateTime.parse(_end);
const _other = '6f0a13b2-aaaa-bbbb-cccc-dddddddddddd';

class _Sub extends SubscriptionInfoNotifier {
  _Sub(this.pro);
  final bool pro;
  @override
  SubscriptionInfoData build() => SubscriptionInfoData(isPro: pro);
}

void main() {
  FreeAiState at(String utc, {bool pro = false, bool none = false}) =>
      freeAiStateAt(
          endsAt: none ? null : _endsAt, isPro: pro, now: DateTime.parse(utc));

  test('open, then ends soon from Wednesday, then ended from Monday', () {
    expect(at('2027-01-19T18:29:59Z'), FreeAiState.open);
    expect(at('2027-01-19T18:30:00Z'), FreeAiState.endsSoon);
    expect(at('2027-01-24T18:29:59Z'), FreeAiState.endsSoon);
    expect(at('2027-01-24T18:30:00Z'), FreeAiState.ended);
  });

  test('PRO, or no date: open', () {
    expect(at('2030-01-01T00:00:00Z', pro: true), FreeAiState.open);
    expect(at('2030-01-01T00:00:00Z', none: true), FreeAiState.open);
  });

  group('asking', () {
    late Directory dir;
    late int asked;
    late String? answer;
    final window = FreeAiWindow.instance;

    setUp(() async {
      dir = await setUpHiveForTests();
      asked = 0;
      answer = _end;
      window.reset();
      FreeAiWindow.signedIn = () => HiveUserSession.currentOwnerFullId;
      FreeAiWindow.ask = () async {
        asked++;
        return answer;
      };
    });
    tearDown(() async {
      resetTestClock();
      window.reset();
      await tearDownHiveForTests(dir);
    });

    test('keeps the date; null takes it away again', () async {
      await window.refresh();
      expect(window.endsAt, _endsAt);
      answer = null;
      await window.refresh();
      expect(window.endsAt, isNull);
    });

    test('a failure or a broken answer changes nothing', () async {
      await window.refresh();
      final stamp = MigratedKey.read<String>(FreeAiWindow.askedAtKey);
      answer = 'soon';
      await window.refresh();
      FreeAiWindow.ask = () => throw const SocketException('offline');
      await window.refresh();
      expect(window.endsAt, _endsAt);
      expect(MigratedKey.read<String>(FreeAiWindow.askedAtKey), stamp);
    });

    test('a return to the app asks after six hours, not before', () async {
      setTestClockTo(DateTime.utc(2027, 1, 5, 6));
      await window.refresh();
      setTestClockTo(DateTime.utc(2027, 1, 5, 11, 59));
      await window.refresh(force: false);
      expect(asked, 1);
      setTestClockTo(DateTime.utc(2027, 1, 5, 12));
      await window.refresh(force: false);
      expect(asked, 2);
      setTestClockTo(DateTime.utc(2027, 1, 5, 7));
      await window.refresh(force: false);
      expect(asked, 3, reason: 'the clock was set back');
    });

    test('the account changed while the answer was on its way', () async {
      FreeAiWindow.ask = () async {
        await HiveUserSession.openForUser(_other);
        return _end;
      };
      await window.refresh();
      expect(HiveUserSession.currentOwnerFullId, _other);
      expect(window.endsAt, isNull);
    });

    test('another account signed in than the open one: not asked', () async {
      FreeAiWindow.signedIn = () => _other;
      await window.refresh();
      expect(asked, 0);
    });

    test('two calls at once: the later one is kept', () async {
      final slow = Completer<String?>();
      FreeAiWindow.ask = () => slow.future;
      final first = window.refresh();
      FreeAiWindow.ask = () async => _end;
      await window.refresh();
      slow.complete('2027-01-17T18:30:00+00:00');
      await first;
      expect(window.endsAt, _endsAt);
    });

    test('the state follows an answer, a new day and PRO', () async {
      ProviderContainer box({bool pro = false}) {
        final c = ProviderContainer(overrides: [
          authUserIdTokenProvider.overrideWithValue('u'),
          subscriptionInfoProvider.overrideWith(() => _Sub(pro)),
        ]);
        addTearDown(c.dispose);
        c.listen(freeAiStateProvider, (_, _) {});
        return c;
      }

      setTestClockTo(DateTime.utc(2027, 1, 20, 6));
      final free = box(), pro = box(pro: true);
      expect(free.read(freeAiStateProvider), FreeAiState.open);
      await window.refresh();
      expect(free.read(freeAiStateProvider), FreeAiState.endsSoon);
      setTestClockTo(DateTime.utc(2027, 1, 25, 6));
      free.invalidate(freeAiStateProvider);
      expect(free.read(freeAiStateProvider), FreeAiState.ended);
      expect(pro.read(freeAiStateProvider), FreeAiState.open);
    });

    test('both keys belong to the account', () {
      expect(UserConfigMigrator.userScopedKeys,
          containsAll([FreeAiWindow.endsAtKey, FreeAiWindow.askedAtKey]));
    });
  });

  // Presence only: these places need the whole app to run.
  test('it is asked at start, sign-in, resume and after onboarding', () {
    int calls(String p) =>
        'FreeAiWindow.instance.refresh('.allMatches(File(p).readAsStringSync()).length;
    expect(calls('lib/features/auth/screens/splash_screen.dart'), 1);
    expect(calls('lib/core/services/auth_session_bootstrapper.dart'), 1);
    expect(calls('lib/core/services/sync_service.dart'), 2);
    expect(calls('lib/features/onboarding/providers/onboarding_provider.dart'), 2);
    expect(File('lib/core/services/day_rollover_service.dart').readAsStringSync(),
        contains('ref.invalidate(freeAiStateProvider);'));
  });
}
