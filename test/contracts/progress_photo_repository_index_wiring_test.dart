// Weight photo timeline, slice 1 (docs/plans/weight-photo-checkin.md, 3.1).
//
// Two halves:
//  1. PRESENCE pins on the repository's real bodies (comment-stripped source):
//     `capture` and `delete` cannot be driven in a unit test (they need the
//     OS picker and Supabase), so where they call the index is pinned as text.
//     The index functions' BEHAVIOUR is in
//     progress_photo_index_writer_to_reader_test.dart.
//  2. BEHAVIOUR of `refreshIndex` through its row-read seam, on real Hive.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7c1b24d3-1111-2222-3333-444444444444';

String _stripComments(String src) => src
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

/// The text of the method that starts at [signature], up to the method that
/// starts at [next]. Throws (it runs while the groups are declared, where
/// `expect` is not allowed).
String _slice(String src, String signature, String next) {
  final start = src.indexOf(signature);
  if (start < 0) throw StateError('missing: $signature');
  final end = src.indexOf(next, start + signature.length);
  if (end <= start) throw StateError('missing after it: $next');
  return src.substring(start, end);
}

Map<String, dynamic> _row(String id) => {
      'id': id,
      'storage_path': '$kTestUserId/$id.jpg',
      'body_area': 'checkin',
      'taken_at': '2026-12-07T04:00:00.000Z',
      'weight_kg_at_time': null,
      'created_at': '2026-12-07T04:00:00.000Z',
    };

void main() {
  final src = _stripComments(File(
          'lib/features/profile/repositories/progress_photo_repository.dart')
      .readAsStringSync());

  group('presence: where the real bodies call the index', () {
    final capture =
        _slice(src, 'Future<String?> capture({', 'Future<void> cleanupAfterFailedInsert(');
    final delete =
        _slice(src, 'Future<bool> delete(String id) async {', 'Future<void> removeDeletedPhotoObject(');
    final listStrict = _slice(
        src, 'Future<List<Map<String, dynamic>>> listStrict(', 'Future<List<Map<String, dynamic>>> list(');

    test('capture reads the index owner before the picker, records after the '
        'insert, and returns the id', () {
      final owner = capture.indexOf('final indexOwner = _indexOwnerFor(userId);');
      final pick = capture.indexOf('picker.pickImage(');
      final insert = capture.indexOf(".from('progress_photos').insert(");
      final record =
          capture.indexOf('await ProgressPhotoIndex.recordCaptured(indexOwner, {');
      final ret = capture.indexOf('return id;');
      final all = 'owner=$owner pick=$pick insert=$insert record=$record ret=$ret';
      expect(owner, greaterThan(-1), reason: all);
      expect(pick, greaterThan(owner),
          reason: 'the owner is read BEFORE the first await: $all');
      expect(insert, greaterThan(pick), reason: all);
      expect(record, greaterThan(insert),
          reason: 'only a row the server accepted is recorded: $all');
      expect(ret, greaterThan(record), reason: all);
      expect('ProgressPhotoIndex.'.allMatches(capture).length, 1);
      expect(capture, contains('if (id != null) {'));
    });

    test('the recorded row carries the six index fields, created_at from the '
        "capture's own instant", () {
      final start =
          capture.indexOf('await ProgressPhotoIndex.recordCaptured(indexOwner, {');
      final body = capture.substring(start, capture.indexOf('});', start));
      for (final line in const [
        "'id': id,",
        "'storage_path': storagePath,",
        "'body_area': bodyArea,",
        "'taken_at': progressPhotoTakenAtWire(takenAt),",
        "'weight_kg_at_time': weightKgAtTime,",
        "'created_at': progressPhotoTakenAtWire(takenAt),",
      ]) {
        expect(body, contains(line));
      }
    });

    test('a cancelled pick tells the caller before the null return', () {
      expect(capture, contains('void Function()? onPickCancelled,'));
      // Each call is found from its OWN anchor, never the bare first indexOf
      // (photo-crop 2b: the test seam `debugCaptureCancelled` comes first).
      int callAfter(String anchor) {
        final at = capture.indexOf(anchor);
        expect(at, greaterThan(-1), reason: anchor);
        final call = capture.indexOf('onPickCancelled?.call();', at);
        expect(call, greaterThan(at), reason: anchor);
        expect(capture.indexOf('return null;', call), greaterThan(call),
            reason: anchor);
        return call;
      }

      final seam = callAfter('if (debugCaptureCancelled) {');
      final emptyPick = callAfter('if (xfile == null) {');
      expect(emptyPick, greaterThan(seam));
      // photo-crop 2b: a crop the user backed out of, after the crop call and
      // before the upload stage.
      final cropCancel = callAfter('if (upload == null) {');
      expect(cropCancel, greaterThan(capture.indexOf('result: await crop(xfile),')));
      expect(cropCancel, lessThan(capture.indexOf('uploadStage = true;')));
      expect(seam, lessThan(capture.indexOf('final override = debugCaptureOverride;')),
          reason: 'the seam runs before the capture override');
      expect('onPickCancelled?.call();'.allMatches(capture).length, 3);
    });

    test('delete records after the row delete, and also when the row is '
        'already gone', () {
      final owner = delete.indexOf('final indexOwner = _indexOwnerFor(userId);');
      final gone = delete.indexOf('if (rows.isEmpty) {');
      final goneRecord =
          delete.indexOf('await ProgressPhotoIndex.recordDeleted(indexOwner, id);');
      final rowDelete = delete.indexOf('.delete()');
      final record = delete.indexOf(
          'await ProgressPhotoIndex.recordDeleted(indexOwner, id);', rowDelete);
      final all =
          'owner=$owner gone=$gone goneRecord=$goneRecord rowDelete=$rowDelete record=$record';
      expect(owner, greaterThan(-1), reason: all);
      expect(delete.indexOf('try {'), greaterThan(owner),
          reason: 'the owner is read before the first await: $all');
      expect(goneRecord, greaterThan(gone), reason: all);
      expect(rowDelete, greaterThan(goneRecord), reason: all);
      expect(record, greaterThan(rowDelete), reason: all);
      expect('ProgressPhotoIndex.recordDeleted('.allMatches(delete).length, 2);
    });

    test('listStrict does not write the index (its page is 200 rows)', () {
      expect(listStrict, isNot(contains('ProgressPhotoIndex')));
    });

    test('the refresh read is bounded, filtered by user and without URLs', () {
      final refresh =
          _slice(src, 'Future<void> _refreshIndexFor(String owner) async {', 'Future<List<Map<String, dynamic>>> listStrict(');
      expect(refresh, contains('.limit(400)'));
      expect(refresh, contains(".eq('user_id', owner)"));
      expect(refresh, isNot(contains('createSignedUrl')));
      expect(
          refresh,
          contains(
              "'id, storage_path, body_area, taken_at, weight_kg_at_time, created_at'"));
      final rev = refresh.indexOf('final revisionAtStart = ProgressPhotoIndex.revision.value;');
      final seam = refresh.indexOf('final override = debugIndexRowsOverride;');
      expect(rev, greaterThan(-1));
      expect(seam, greaterThan(rev),
          reason: 'the revision is captured before the read starts');
    });

    test('an index write needs the Hive owner to BE the signed-in user', () {
      final helper = _slice(src, 'String? _indexOwnerFor(String userId) {', '@visibleForTesting');
      expect(helper, contains('HiveUserSession.currentOwnerFullId'));
      expect(helper, contains('return owner == userId ? owner : null;'));
    });
  });

  group('behaviour: refreshIndex', () {
    late Directory tmp;
    final repo = ProgressPhotoRepository.instance;

    setUp(() async {
      tmp = await setUpHiveForTests();
      ProgressPhotoRepository.debugIndexUserIdOverride =
          () => HiveUserSession.currentOwnerFullId;
    });

    tearDown(() async {
      ProgressPhotoRepository.debugIndexRowsOverride = null;
      ProgressPhotoRepository.debugIndexUserIdOverride = null;
      await tearDownHiveForTests(tmp);
    });

    test('the cloud rows land in the index', () async {
      ProgressPhotoRepository.debugIndexRowsOverride =
          () async => [_row('x'), _row('y')];
      await repo.refreshIndex();
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['x', 'y']);
    });

    test('single flight: a second call while one runs starts no second read',
        () async {
      var reads = 0;
      final gate = Completer<void>();
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        reads++;
        await gate.future;
        return [_row('x')];
      };
      final a = repo.refreshIndex();
      final b = repo.refreshIndex();
      await Future<void>.delayed(Duration.zero);
      expect(reads, 1);
      gate.complete();
      await Future.wait([a, b]);
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['x']);

      // The flight is released: the next call reads again.
      await repo.refreshIndex();
      expect(reads, 2);
    });

    test('a failed read keeps the index and does not throw', () async {
      await ProgressPhotoIndex.recordCaptured(kTestUserId, _row('kept'));
      ProgressPhotoRepository.debugIndexRowsOverride =
          () async => throw Exception('offline');
      await repo.refreshIndex();
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['kept']);

      // And the failed flight is released too.
      ProgressPhotoRepository.debugIndexRowsOverride = () async => [_row('x')];
      await repo.refreshIndex();
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['x']);
    });

    test('a capture recorded while the read is in flight survives', () async {
      final gate = Completer<void>();
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        await gate.future;
        return const []; // the cloud read predates the capture
      };
      final refresh = repo.refreshIndex();
      await ProgressPhotoIndex.recordCaptured(kTestUserId, _row('fresh'));
      gate.complete();
      await refresh;
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['fresh']);
    });

    test('a read that never answers is given up, and the next refresh '
        'starts a new read (B-pass finding 2)', () async {
      expect(progressPhotoStorageCallTimeout, const Duration(seconds: 10));
      final src = File(
              'lib/features/profile/repositories/progress_photo_repository.dart')
          .readAsStringSync();
      final start = src.indexOf('Future<void> _refreshIndexFor(String owner)');
      final body = src.substring(
          start, src.indexOf('Future<List<Map<String, dynamic>>> listStrict('));
      expect(
          '.timeout(progressPhotoStorageCallTimeout)'.allMatches(body).length,
          2,
          reason: 'the real read and the seam are both bounded');
    });

    test('no signed-in user: no read at all', () async {
      var reads = 0;
      ProgressPhotoRepository.debugIndexUserIdOverride = () => null;
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        reads++;
        return [_row('x')];
      };
      await repo.refreshIndex();
      expect(reads, 0);
      expect(ProgressPhotoIndex.read(), isEmpty);
    });

    test('the signed-in user is not the Hive owner: no read, no write',
        () async {
      var reads = 0;
      ProgressPhotoRepository.debugIndexUserIdOverride = () => _otherUser;
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        reads++;
        return [_row('x')];
      };
      await repo.refreshIndex();
      expect(reads, 0);
      expect(ProgressPhotoIndex.read(), isEmpty);
    });

    test("an account switch mid-read: A's rows never reach B, and B's own "
        "refresh is not joined to A's flight", () async {
      final gateA = Completer<void>();
      var reads = 0;
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        reads++;
        await gateA.future;
        return [_row('a-photo')];
      };
      final refreshA = repo.refreshIndex();
      await Future<void>.delayed(Duration.zero);
      expect(reads, 1);

      // A leaves, B signs in on the same device while A's read is in flight.
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(_otherUser);
      ProgressPhotoRepository.debugIndexRowsOverride =
          () async => [_row('b-photo')];
      await repo.refreshIndex();
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['b-photo'],
          reason: "B's refresh ran its own read");

      gateA.complete();
      await refreshA;
      expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['b-photo'],
          reason: "A's late rows were refused");
    });
  });

  // Slice 2b-i (docs/plans/weight-photo-markers.md, 10.2 / 11): the refresh
  // mark goes into the box in the SAME write as the list. PRESENCE ONLY: no
  // seam reaches the moment between two awaited writes on real Hive, so that
  // a second write is absent is pinned by source. (What the one write stores
  // is behavioural: photo_timeline_provider_behavioral_test.dart.)
  test('the index is written by exactly one putAll, and no put', () {
    final src = File(
            'lib/features/profile/services/progress_photo_index.dart')
        .readAsStringSync();
    final start = src.indexOf('static Future<bool> _write(');
    final end = src.indexOf('static bool _ownerStillCurrent(');
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    final body = src.substring(start, end);
    expect('putAll('.allMatches(body).length, 1);
    expect(RegExp(r'\.put\(').hasMatch(body), isFalse);
    // No writer of either key outside `_write`.
    final outside = src.substring(0, start) + src.substring(end);
    expect(RegExp(r'\.put(All)?\(').hasMatch(outside), isFalse);
  });
}
