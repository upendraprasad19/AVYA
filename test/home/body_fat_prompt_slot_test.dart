// The Home body fat card: the server answer, the card, closing it.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/body_fat_prompt_copy.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/body_fat_prompt_slot.dart';
import 'package:icanbefitter/features/profile/providers/body_fat_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/body_measurements_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/body_fat_prompt_rules.dart';
import 'package:icanbefitter/features/profile/services/measurement_prompt_rules.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

class _NoMeasurementPrompt extends MeasurementPromptNotifier {
  @override
  MeasurementPrompt build() => MeasurementPrompt.none;
}

class _Profile extends UserProfileNotifier {
  @override
  Map<String, dynamic> build() => {
        'onboarding_completed_at': '2026-01-05T04:00:00.000Z',
        'date_of_birth': '1995-06-15',
        'gender': 'male',
        'height_cm': 175.0,
      };
}

class _History extends BodyMeasurementsNotifier {
  _History(this.latest);
  final Map<String, ({double cm, String date})> latest;
  @override
  BodyMeasurementsState build() =>
      BodyMeasurementsState(loaded: true, latest: latest);
}

class _Pro extends SubscriptionInfoNotifier {
  _Pro(this.isPro);
  final bool isPro;
  @override
  SubscriptionInfoData build() => SubscriptionInfoData(isPro: isPro);
}

void main() {
  late Directory dir;
  var reads = 0;

  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() async {
    const bound = Duration(seconds: 5);
    await Future.any<void>(
        [tearDownHiveForTests(dir), Future<void>.delayed(bound)]);
  });
  setUp(() => reads = 0);

  ProviderContainer container({
    FreeAiState ai = FreeAiState.open,
    bool isPro = false,
    Future<({bool used, int attempts, int todayAttempts})> Function(String)? reader,
    Map<String, ({double cm, String date})> measured = const {},
  }) {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
      freeAiStateProvider.overrideWithValue(ai),
      userProfileProvider.overrideWith(_Profile.new),
      subscriptionInfoProvider.overrideWith(() => _Pro(isPro)),
      measurementsEnabledProvider.overrideWithValue(true),
      measurementPromptProvider.overrideWith(_NoMeasurementPrompt.new),
      bodyMeasurementsProvider.overrideWith(() => _History(measured)),
      freeBodyFatReaderProvider.overrideWithValue((id) {
        reads++;
        return reader?.call(id) ?? Future.value((used: false, attempts: 0, todayAttempts: 0));
      }),
    ]);
    addTearDown(c.dispose);
    addTearDown(() async {
      await HiveService.instance.userBox.delete('free_body_fat_used');
      await MigratedKey.delete('body_fat_prompt_dismissed_at');
    });
    return c;
  }

  Future<BodyFatPrompt> settled(ProviderContainer c) async {
    c.listen(bodyFatPromptProvider, (_, __) {});
    c.read(bodyFatPromptProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return c.read(bodyFatPromptProvider);
  }

  test('nothing is shown while the server has not answered', () async {
    final hang = Completer<({bool used, int attempts, int todayAttempts})>();
    final c = container(reader: (_) => hang.future);
    expect(await settled(c), BodyFatPrompt.none);
  });

  test('a failed read shows nothing and is read again after an invalidate', () async {
    var fail = true;
    final c = container(reader: (_) async {
      if (fail) throw StateError('offline');
      return (used: false, attempts: 0, todayAttempts: 0);
    });
    expect(await settled(c), BodyFatPrompt.none);
    fail = false;
    c.invalidate(freeBodyFatStateProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.read(bodyFatPromptProvider), BodyFatPrompt.freePhoto);
    expect(reads, 2);
  });

  test('the free weeks of AI are over: the tape, and the server is not asked', () async {
    final c = container(ai: FreeAiState.ended);
    expect(await settled(c), BodyFatPrompt.freeTape);
    expect(reads, 0);
    expect(UserRepository.instance.freeBodyFatEstimateUsed, isFalse);
  });

  test('a spent estimate is remembered on the device and asks for the tape', () async {
    final c = container(reader: (_) async => (used: true, attempts: 1, todayAttempts: 1));
    expect(await settled(c), BodyFatPrompt.freeTape);
    expect(UserRepository.instance.freeBodyFatEstimateUsed, isTrue);
  });

  test('tries used up: the tape, and nothing remembered', () async {
    final c = container(reader: (_) async => (used: false, attempts: 15, todayAttempts: 0));
    expect(await settled(c), BodyFatPrompt.freeTape);
    expect(UserRepository.instance.freeBodyFatEstimateUsed, isFalse);
  });

  test('an account switch during the read writes nothing to the next account',
      () async {
    const other = 'aaaa0000-0000-0000-0000-000000000000';
    final answer = Completer<({bool used, int attempts, int todayAttempts})>();
    final c = container(reader: (_) => answer.future);
    c.listen(bodyFatPromptProvider, (_, __) {});
    c.read(bodyFatPromptProvider);
    await HiveUserSession.openForUser(other);
    answer.complete((used: true, attempts: 1, todayAttempts: 1));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(UserRepository.instance.freeBodyFatEstimateUsed, isFalse);
    await HiveUserSession.openForUser(kTestUserId);
  });

  test('the next account is not shown a card from the previous account\'s answer',
      () async {
    const other = 'aaaa0000-0000-0000-0000-000000000000';
    final token = StateProvider<String>((ref) => kTestUserId);
    final slow = Completer<({bool used, int attempts, int todayAttempts})>();
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      userProfileProvider.overrideWith(_Profile.new),
      subscriptionInfoProvider.overrideWith(() => _Pro(false)),
      measurementsEnabledProvider.overrideWithValue(true),
      measurementPromptProvider.overrideWith(_NoMeasurementPrompt.new),
      bodyMeasurementsProvider.overrideWith(() => _History(const {})),
      freeBodyFatReaderProvider.overrideWithValue((id) => id == kTestUserId
          ? Future.value((used: false, attempts: 0, todayAttempts: 0))
          : slow.future),
    ]);
    addTearDown(c.dispose);
    expect(await settled(c), BodyFatPrompt.freePhoto);
    await HiveUserSession.openForUser(other);
    c.read(token.notifier).state = other;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.read(bodyFatPromptProvider), BodyFatPrompt.none);
    await HiveUserSession.openForUser(kTestUserId);
  });

  test('the day\'s tries used up: nothing today', () async {
    final c = container(
        reader: (_) async => (used: false, attempts: 5, todayAttempts: 5));
    expect(await settled(c), BodyFatPrompt.none);
  });

  test('sizes already measured this month keep the tape card away', () async {
    final day = istDateStr(DateTime.now());
    final c = container(
      reader: (_) async => (used: true, attempts: 1, todayAttempts: 1),
      measured: {'waist': (cm: 85, date: day), 'neck': (cm: 38, date: day)},
    );
    expect(await settled(c), BodyFatPrompt.none);
  });

  test('PRO never asks the server', () async {
    expect(await settled(container(isPro: true)), BodyFatPrompt.proPhoto);
    expect(reads, 0);
  });

  test('closing silences the card', () async {
    final c = container(isPro: true);
    await settled(c);
    await c.read(bodyFatPromptProvider.notifier).dismiss();
    expect(c.read(bodyFatPromptProvider), BodyFatPrompt.none);
  });

  testWidgets('the card shows, opens Edit Profile and closes', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: BodyFatPromptSlot())),
      GoRoute(
          path: '/profile/edit',
          builder: (_, __) => const Scaffold(body: Text('EDIT'))),
    ]);
    final c = container(isPro: true);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: MaterialApp.router(routerConfig: router)));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text(BodyFatPromptCopy.proPhoto));
    await tester.pumpAndSettle();
    expect(find.text('EDIT'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.byIcon(Icons.close)));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text(BodyFatPromptCopy.proPhoto), findsNothing);
  });
}
