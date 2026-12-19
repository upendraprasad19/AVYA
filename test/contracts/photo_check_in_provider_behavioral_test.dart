// Weight photo timeline, slice 1 (docs/plans/weight-photo-checkin.md, 3.2).
//
// `photoCheckInProvider` over real Hive: an index write flips the state with
// no manual invalidate, the anonymous token serves the empty state without
// reading the box, a completed restore rebuilds it, and "add another" follows
// the PRO state. (The Monday reopen through the day rollover is Test H in
// day_rollover_provider_invalidation_behavioral_test.dart; the sign-out and
// account-switch windows are a case in
// signed_out_provider_rebuild_behavioral_test.dart.)
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/photo_check_in_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';

import '../helpers/hive_test_setup.dart';

// Wednesday 9 Dec 2026, 10:00 IST; its week began Sunday 6 Dec 18:30 UTC.
final _now = DateTime.utc(2026, 12, 9, 4, 30);

Map<String, dynamic> _row(String id, String at) => {
      'id': id,
      'storage_path': '$kTestUserId/$id.jpg',
      'body_area': 'checkin',
      'taken_at': at,
      'weight_kg_at_time': null,
      'created_at': at,
    };

const _thisWeek = '2026-12-08T03:00:00.000Z';
const _lastWeek = '2026-12-01T03:00:00.000Z';

class _FakeSubscription extends SubscriptionInfoNotifier {
  _FakeSubscription(this._isPro);
  final bool _isPro;
  @override
  SubscriptionInfoData build() => SubscriptionInfoData(isPro: _isPro);
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpHiveForTests();
    setTestClockTo(_now);
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  ProviderContainer container({bool isPro = false, String? token}) {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(token ?? kTestUserId),
      subscriptionInfoProvider.overrideWith(() => _FakeSubscription(isPro)),
    ]);
    addTearDown(c.dispose);
    // Keep it alive, as the mounted row does.
    final sub = c.listen(photoCheckInProvider, (_, _) {});
    addTearDown(sub.close);
    return c;
  }

  test('no photo: open, and no "add another" for a free user', () {
    final c = container();
    final s = c.read(photoCheckInProvider);
    expect(s.doneThisWeek, isFalse);
    expect(s.canAddMore, isFalse);
  });

  test('an index write flips the state with no manual invalidate', () async {
    final c = container();
    expect(c.read(photoCheckInProvider).doneThisWeek, isFalse);

    await ProgressPhotoIndex.recordCaptured(kTestUserId, _row('a', _thisWeek));
    expect(c.read(photoCheckInProvider).doneThisWeek, isTrue,
        reason: 'the capture (from either door) turns the row to Done');

    await ProgressPhotoIndex.recordDeleted(kTestUserId, 'a');
    expect(c.read(photoCheckInProvider).doneThisWeek, isFalse,
        reason: "deleting this week's photo reopens the check-in (D6)");
  });

  test("last week's photo does not count", () async {
    final c = container();
    await ProgressPhotoIndex.recordCaptured(kTestUserId, _row('a', _lastWeek));
    expect(c.read(photoCheckInProvider).doneThisWeek, isFalse);
  });

  test('a raw box write alone is NOT seen (control: the revision listener '
      'is what carries the first three tests)', () async {
    final c = container();
    expect(c.read(photoCheckInProvider).doneThisWeek, isFalse);
    await HiveService.instance.userBox
        .put('progress_photo_index', [_row('a', _thisWeek)]);
    expect(c.read(photoCheckInProvider).doneThisWeek, isFalse);
    c.invalidate(photoCheckInProvider);
    expect(c.read(photoCheckInProvider).doneThisWeek, isTrue);
  });

  test('the anonymous token serves the empty state even with a row stored',
      () async {
    await HiveService.instance.userBox
        .put('progress_photo_index', [_row('a', _thisWeek)]);
    final c = container(isPro: true, token: '<anon>');
    final s = c.read(photoCheckInProvider);
    expect(s.doneThisWeek, isFalse);
    expect(s.canAddMore, isFalse);
  });

  test('a completed restore rebuilds it', () async {
    var tick = 0;
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
      subscriptionInfoProvider.overrideWith(() => _FakeSubscription(false)),
      restoreCompletedTickProvider.overrideWith((ref) => tick),
    ]);
    addTearDown(c.dispose);
    final sub = c.listen(photoCheckInProvider, (_, _) {});
    addTearDown(sub.close);

    expect(c.read(photoCheckInProvider).doneThisWeek, isFalse);
    // The restore swaps the box content under the provider (no index write).
    await HiveService.instance.userBox
        .put('progress_photo_index', [_row('a', _thisWeek)]);
    expect(c.read(photoCheckInProvider).doneThisWeek, isFalse);
    tick = 1;
    c.invalidate(restoreCompletedTickProvider);
    expect(c.read(photoCheckInProvider).doneThisWeek, isTrue);
  });

  test('"add another" follows the PRO state, done or not', () async {
    final pro = container(isPro: true);
    expect(pro.read(photoCheckInProvider).canAddMore, isTrue);
    await ProgressPhotoIndex.recordCaptured(kTestUserId, _row('a', _thisWeek));
    final s = pro.read(photoCheckInProvider);
    expect(s.doneThisWeek, isTrue);
    expect(s.canAddMore, isTrue);

    final free = container();
    expect(free.read(photoCheckInProvider).doneThisWeek, isTrue);
    expect(free.read(photoCheckInProvider).canAddMore, isFalse);
  });

  test('a disposed container leaves no listener on the index revision',
      () async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
      subscriptionInfoProvider.overrideWith(() => _FakeSubscription(false)),
    ]);
    c.read(photoCheckInProvider);
    c.dispose();
    // Would throw ("used after dispose") if the listener were still attached.
    await ProgressPhotoIndex.recordCaptured(kTestUserId, _row('a', _thisWeek));
  });
}
