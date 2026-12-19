// Weight photo timeline, slice 2b-i (docs/plans/weight-photo-markers.md, 5.1,
// 5.2, 10.2-10.4): `photoTimelineProvider` over real Hive, and the rule that
// keeps the index fresh for Home without a loop: the refresh mark written
// with the index, and `refreshIndexIfStale`.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7c1b24d3-1111-2222-3333-444444444444';

// Wednesday 9 Dec 2026, 10:00 IST.
final _now = DateTime.utc(2026, 12, 9, 4, 30);

Map<String, dynamic> _row(String id, String at, {Object? kg}) => {
      'id': id,
      'storage_path': '$kTestUserId/$id.jpg',
      'body_area': 'checkin',
      'taken_at': at,
      'weight_kg_at_time': kg,
      'created_at': at,
    };

void main() {
  late Directory tmp;
  final repo = ProgressPhotoRepository.instance;

  setUp(() async {
    tmp = await setUpHiveForTests();
    setTestClockTo(_now);
    ProgressPhotoRepository.debugIndexUserIdOverride =
        () => HiveUserSession.currentOwnerFullId;
  });

  tearDown(() async {
    ProgressPhotoRepository.debugIndexRowsOverride = null;
    ProgressPhotoRepository.debugIndexUserIdOverride = null;
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  String? owner() => HiveUserSession.currentOwnerFullId;
  Object? mark() =>
      HiveService.instance.userBox.get('progress_photo_index_refreshed_ms');

  group('photoTimelineEntriesOf', () {
    test('oldest first by capture time, with the IST day and the weight', () {
      final entries = photoTimelineEntriesOf([
        _row('new', '2026-12-08T04:00:00.000Z', kg: 78.4),
        _row('old', '2026-12-01T04:00:00.000Z'),
      ]);
      expect([for (final e in entries) e.id], ['old', 'new']);
      expect(entries.last.day, DateTime.utc(2026, 12, 8));
      expect(entries.last.takenAt, DateTime.utc(2026, 12, 8, 4));
      expect(entries.last.weightKg, 78.4);
      expect(entries.last.storagePath, '$kTestUserId/new.jpg');
      expect(entries.first.weightKg, isNull);
    });

    test('18:45 UTC is already the next IST day; an offset-less value is UTC',
        () {
      final entries = photoTimelineEntriesOf([
        _row('late', '2026-12-06T18:45:00.000Z'),
        _row('bare', '2026-12-08T18:45:00'),
      ]);
      expect(entries[0].day, DateTime.utc(2026, 12, 7));
      expect(entries[1].day, DateTime.utc(2026, 12, 9));
    });

    test('photos of one day follow their capture time, not their id', () {
      final entries = photoTimelineEntriesOf([
        _row('a-later', '2026-12-08T09:00:00.000Z'),
        _row('z-earlier', '2026-12-08T04:00:00.000Z'),
      ]);
      expect([for (final e in entries) e.id], ['z-earlier', 'a-later']);
      // The same instant: the id decides, so the order is total.
      final tie = photoTimelineEntriesOf([
        _row('b', '2026-12-08T04:00:00.000Z'),
        _row('a', '2026-12-08T04:00:00.000Z'),
      ]);
      expect([for (final e in tie) e.id], ['a', 'b']);
    });

    test('a bad row is skipped; a weight that is not a finite number above 0 '
        'reads as none', () {
      final entries = photoTimelineEntriesOf([
        _row('ok', '2026-12-08T04:00:00.000Z', kg: 0),
        _row('nan', '2026-12-08T05:00:00.000Z', kg: double.nan),
        _row('neg', '2026-12-08T06:00:00.000Z', kg: -3),
        _row('text', '2026-12-08T07:00:00.000Z', kg: '78'),
        _row('', '2026-12-08T04:00:00.000Z'),
        _row('no-date', 'garbage'),
        {
          ..._row('no-path', '2026-12-08T04:00:00.000Z'),
          'storage_path': '',
        },
        {'id': 7, 'storage_path': 'x', 'taken_at': '2026-12-08T04:00:00.000Z'},
      ]);
      expect([for (final e in entries) e.id], ['ok', 'nan', 'neg', 'text']);
      expect([for (final e in entries) e.weightKg], [null, null, null, null]);
    });
  });

  group('photoTimelineProvider', () {
    ProviderContainer container({String? token}) {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(token ?? kTestUserId),
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(photoTimelineProvider, (_, _) {});
      addTearDown(sub.close);
      return c;
    }

    test('an index write shows up with no manual invalidate', () async {
      final c = container();
      expect(c.read(photoTimelineProvider), isEmpty);
      await ProgressPhotoIndex.recordCaptured(
          owner(), _row('a', '2026-12-08T04:00:00.000Z'));
      expect([for (final e in c.read(photoTimelineProvider)) e.id], ['a']);
    });

    test('the anonymous token reads nothing', () async {
      await ProgressPhotoIndex.recordCaptured(
          owner(), _row('a', '2026-12-08T04:00:00.000Z'));
      final c = container(token: '<anon>');
      expect(c.read(photoTimelineProvider), isEmpty);
    });

    test('a completed restore rebuilds it', () async {
      var tick = 0;
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        restoreCompletedTickProvider.overrideWith((ref) => tick),
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(photoTimelineProvider, (_, _) {});
      addTearDown(sub.close);
      expect(c.read(photoTimelineProvider), isEmpty);
      // Written behind the index's back (no revision bump), as a restore does.
      await HiveService.instance.userBox.put('progress_photo_index',
          [_row('restored', '2026-12-08T04:00:00.000Z')]);
      expect(c.read(photoTimelineProvider), isEmpty);
      tick = 1;
      c.invalidate(restoreCompletedTickProvider);
      expect([for (final e in c.read(photoTimelineProvider)) e.id],
          ['restored']);
    });
  });

  group('the refresh mark', () {
    test('a refresh writes the mark with the index; a capture and a delete do '
        'not', () async {
      expect(ProgressPhotoIndex.refreshedAt(), isNull);
      await ProgressPhotoIndex.recordCaptured(
          owner(), _row('a', '2026-12-08T04:00:00.000Z'));
      await ProgressPhotoIndex.recordDeleted(owner(), 'a');
      expect(mark(), isNull);

      await ProgressPhotoIndex.recordRefreshed(
          owner(),
          [_row('x', '2026-12-08T04:00:00.000Z')],
          ProgressPhotoIndex.revision.value);
      expect(mark(), _now.millisecondsSinceEpoch,
          reason: 'the test clock, the one refreshIndexIfStale reads');
      expect(ProgressPhotoIndex.refreshedAt(),
          DateTime.fromMillisecondsSinceEpoch(_now.millisecondsSinceEpoch));
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['x']);
    });

    test('a refresh skipped by the revision rule writes no mark', () async {
      final revAtStart = ProgressPhotoIndex.revision.value;
      await ProgressPhotoIndex.recordCaptured(
          owner(), _row('fresh', '2026-12-08T04:00:00.000Z'));
      expect(
          await ProgressPhotoIndex.recordRefreshed(
              owner(), const [], revAtStart),
          isFalse);
      expect(mark(), isNull);
    });

    // The owner rule's test: the whole write is refused, so neither key lands
    // in the new owner's box. (That the two keys go in ONE write is pinned by
    // source in progress_photo_repository_index_wiring_test.dart: no seam
    // reaches the moment between two awaited writes on real Hive.)
    test('the owner changed while the read ran: nothing in the new box',
        () async {
      final ownerA = owner();
      final rev = ProgressPhotoIndex.revision.value;
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(_otherUser);
      expect(
          await ProgressPhotoIndex.recordRefreshed(
              ownerA, [_row('a', '2026-12-08T04:00:00.000Z')], rev),
          isFalse);
      expect(mark(), isNull);
      expect(ProgressPhotoIndex.read(), isEmpty);
    });

    test('a mark of another shape reads as none', () async {
      await HiveService.instance.userBox
          .put('progress_photo_index_refreshed_ms', 'yesterday');
      expect(ProgressPhotoIndex.refreshedAt(), isNull);
    });
  });

  group('progressPhotoIndexIsStale', () {
    const six = Duration(hours: 6);
    test('no mark, a future mark, and the 6 hour edge', () {
      expect(progressPhotoIndexIsStale(null, _now, six), isTrue);
      expect(
          progressPhotoIndexIsStale(
              _now.add(const Duration(minutes: 1)), _now, six),
          isTrue,
          reason: 'a mark in the future (a moved clock) is stale');
      expect(progressPhotoIndexIsStale(_now, _now, six), isFalse);
      expect(
          progressPhotoIndexIsStale(
              _now.subtract(const Duration(hours: 5, minutes: 59)), _now, six),
          isFalse);
      expect(progressPhotoIndexIsStale(_now.subtract(six), _now, six), isTrue,
          reason: 'exactly 6 hours old is stale');
      expect(progressPhotoIndexMaxAge, six);
    });
  });

  group('refreshIndexIfStale', () {
    late int reads;
    setUp(() {
      reads = 0;
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        reads++;
        return [_row('x', '2026-12-08T04:00:00.000Z')];
      };
    });

    test('no mark: one read. A fresh mark: none, across calls and a revision '
        'bump', () async {
      await repo.refreshIndexIfStale();
      expect(reads, 1);
      expect(mark(), isNotNull);

      await repo.refreshIndexIfStale();
      await ProgressPhotoIndex.recordCaptured(
          owner(), _row('local', '2026-12-09T03:00:00.000Z'));
      await repo.refreshIndexIfStale();
      await repo.refreshIndexIfStale();
      expect(reads, 1);
    });

    test('six hours later it reads again', () async {
      await repo.refreshIndexIfStale();
      setTestClockTo(_now.add(const Duration(hours: 5, minutes: 59)));
      await repo.refreshIndexIfStale();
      expect(reads, 1);
      setTestClockTo(_now.add(const Duration(hours: 6)));
      await repo.refreshIndexIfStale();
      expect(reads, 2);
    });

    test('a failed read leaves no mark, so the next call reads again',
        () async {
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        reads++;
        throw StateError('offline');
      };
      await repo.refreshIndexIfStale();
      expect(mark(), isNull);
      await repo.refreshIndexIfStale();
      expect(reads, 2);
    });

    test('the same user signs out and back in: the mark went with the box, so '
        'it reads again', () async {
      await repo.refreshIndexIfStale();
      expect(reads, 1);
      expect(ProgressPhotoIndex.read(), isNotEmpty);

      // What a sign-out does to the user's box.
      await UserRepository.instance.clearAllData();
      expect(mark(), isNull);
      expect(ProgressPhotoIndex.read(), isEmpty);

      await repo.refreshIndexIfStale();
      expect(reads, 2);
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['x']);
    });

    test('another account has its own mark', () async {
      await repo.refreshIndexIfStale();
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(_otherUser);
      expect(mark(), isNull);
      await repo.refreshIndexIfStale();
      expect(reads, 2);
    });
  });
}
