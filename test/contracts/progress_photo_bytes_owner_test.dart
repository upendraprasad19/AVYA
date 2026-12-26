// Weight photo timeline, slice 2b-i PR b (docs/plans/weight-photo-markers.md,
// 5.3): the photo viewer's bytes source never serves another account's
// photo, downloads a photo once, keeps at most 8 in memory, and is replaced
// (and cleared) when the auth token changes.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_file_bytes.dart';

const _a = 'user-a';
const _b = 'user-b';

Uint8List _bytes(int n) => Uint8List.fromList([n, n, n]);

void main() {
  group('MemoryProgressPhotoBytes', () {
    late List<String> downloads;
    late String? owner;
    Future<Uint8List?> Function(String path)? onDownload;

    MemoryProgressPhotoBytes source({int capacity = 8}) =>
        MemoryProgressPhotoBytes(
          capacity: capacity,
          currentOwner: () => owner,
          download: (path) {
            downloads.add(path);
            final f = onDownload;
            return f != null ? f(path) : Future.value(_bytes(1));
          },
        );

    setUp(() {
      downloads = [];
      owner = _a;
      onDownload = null;
    });

    test('a photo under the owner is downloaded once, then served from memory',
        () async {
      final s = source();
      expect(await s.load(_a, '$_a/p1.jpg'), _bytes(1));
      expect(await s.load(_a, '$_a/p1.jpg'), _bytes(1));
      expect(downloads, ['$_a/p1.jpg']);
    });

    test('a path of another account is refused with no download', () async {
      final s = source();
      expect(await s.load(_a, '$_b/p1.jpg'), isNull);
      // A prefix that only STARTS like the owner is not the owner's folder.
      expect(await s.load(_a, '${_a}x/p1.jpg'), isNull);
      expect(downloads, isEmpty);
    });

    test('only an object directly inside the owner folder is the owner\'s',
        () async {
      expect(progressPhotoPathIsOwners(_a, '$_a/p1.jpg'), isTrue);
      expect(progressPhotoPathIsOwners(_a, '$_a/../$_b/p1.jpg'), isFalse,
          reason: 'a hop out of the folder');
      expect(progressPhotoPathIsOwners(_a, '$_a/sub/p1.jpg'), isFalse);
      expect(progressPhotoPathIsOwners(_a, '$_a//p1.jpg'), isFalse);
      expect(progressPhotoPathIsOwners(_a, '$_a/'), isFalse);
      expect(progressPhotoPathIsOwners('', '/p1.jpg'), isFalse);
      // And `load` uses it: none of these is downloaded.
      final s = source();
      expect(await s.load(_a, '$_a/../$_b/p1.jpg'), isNull);
      expect(await s.load(_a, '$_a/sub/p1.jpg'), isNull);
      owner = '';
      expect(await s.load('', '/p1.jpg'), isNull);
      expect(downloads, isEmpty);
    });

    test('evict forgets one photo, so the next load downloads it again',
        () async {
      final s = source();
      await s.load(_a, '$_a/p1.jpg');
      await s.load(_a, '$_a/p2.jpg');
      s.evict('$_a/p1.jpg');
      expect(s.cachedPathsForTests, ['$_a/p2.jpg']);
      await s.load(_a, '$_a/p1.jpg');
      await s.load(_a, '$_a/p2.jpg');
      expect(downloads, ['$_a/p1.jpg', '$_a/p2.jpg', '$_a/p1.jpg']);
    });

    test('the session is already another owner (or closed): refused with no '
        'download', () async {
      final s = source();
      owner = _b;
      expect(await s.load(_a, '$_a/p1.jpg'), isNull);
      owner = null;
      expect(await s.load(_a, '$_a/p1.jpg'), isNull);
      expect(downloads, isEmpty);
    });

    test('the owner changed while the download ran: null, and nothing is kept',
        () async {
      final gate = Completer<Uint8List?>();
      onDownload = (_) => gate.future;
      final s = source();
      final loading = s.load(_a, '$_a/p1.jpg');
      owner = _b;
      gate.complete(_bytes(7));
      expect(await loading, isNull);
      expect(s.cachedPathsForTests, isEmpty);
    });

    test('two loads of one photo started together share one download',
        () async {
      final gate = Completer<Uint8List?>();
      onDownload = (_) => gate.future;
      final s = source();
      final one = s.load(_a, '$_a/p1.jpg');
      final two = s.load(_a, '$_a/p1.jpg');
      gate.complete(_bytes(3));
      expect(await Future.wait([one, two]), [_bytes(3), _bytes(3)]);
      expect(downloads, hasLength(1));
    });

    test('a failed download returns null and the next load downloads again',
        () async {
      var fail = true;
      onDownload = (_) async => fail ? null : _bytes(5);
      final s = source();
      expect(await s.load(_a, '$_a/p1.jpg'), isNull);
      onDownload = (_) => Future.error(StateError('offline'));
      expect(await s.load(_a, '$_a/p1.jpg'), isNull);
      fail = false;
      onDownload = (_) async => _bytes(5);
      expect(await s.load(_a, '$_a/p1.jpg'), _bytes(5));
      expect(downloads, hasLength(3));
      expect(s.cachedPathsForTests, ['$_a/p1.jpg']);
    });

    test('an empty body is not a photo', () async {
      onDownload = (_) async => Uint8List(0);
      final s = source();
      expect(await s.load(_a, '$_a/p1.jpg'), isNull);
      expect(s.cachedPathsForTests, isEmpty);
    });

    test('at most 8 photos are kept; the least recently USED one goes first',
        () async {
      final s = source();
      for (var i = 0; i < 8; i++) {
        await s.load(_a, '$_a/p$i.jpg');
      }
      // Use p0 again: p1 is now the least recently used.
      await s.load(_a, '$_a/p0.jpg');
      await s.load(_a, '$_a/p8.jpg');
      expect(s.cachedPathsForTests, hasLength(8));
      expect(s.cachedPathsForTests, isNot(contains('$_a/p1.jpg')));
      expect(s.cachedPathsForTests, contains('$_a/p0.jpg'));
      expect(s.cachedPathsForTests.last, '$_a/p8.jpg');
      expect(MemoryProgressPhotoBytes().capacity, 8);
    });

    test('clear drops every photo and refuses later calls', () async {
      final s = source();
      await s.load(_a, '$_a/p1.jpg');
      s.clear();
      expect(s.cachedPathsForTests, isEmpty);
      expect(await s.load(_a, '$_a/p1.jpg'), isNull);
      expect(downloads, hasLength(1));
    });

    test('a download that finishes after clear is not kept', () async {
      final gate = Completer<Uint8List?>();
      onDownload = (_) => gate.future;
      final s = source();
      final loading = s.load(_a, '$_a/p1.jpg');
      s.clear();
      gate.complete(_bytes(9));
      expect(await loading, isNull);
      expect(s.cachedPathsForTests, isEmpty);
    });
  });

  group('the providers', () {
    final token = StateProvider<String>((_) => _a);

    ProviderContainer container() {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    // Off the web the provider builds the file source (slice 1b PR 2); both
    // sources say whether they were cleared.
    bool cleared(ProgressPhotoBytesSource s) => s is MemoryProgressPhotoBytes
        ? s.isClearedForTests
        : (s as FileProgressPhotoBytes).isClearedForTests;

    test('a token change gives a new source and clears the old one', () {
      final c = container();
      final first = c.read(progressPhotoBytesSourceProvider);
      expect(identical(c.read(progressPhotoBytesSourceProvider), first), isTrue);

      c.read(token.notifier).state = _b;
      final second = c.read(progressPhotoBytesSourceProvider);
      expect(identical(second, first), isFalse);
      // The old one was cleared by the provider's dispose. (Asked directly:
      // with no Hive session open here, `load` would refuse for the owner
      // rule alone and prove nothing.)
      expect(cleared(first), isTrue);
      expect(cleared(second), isFalse);
    });

    test('the bytes provider asks the source with the token as the owner',
        () async {
      final calls = <(String, String)>[];
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        progressPhotoBytesSourceProvider
            .overrideWithValue(_Recording(calls, _bytes(4))),
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(progressPhotoBytesProvider('$_a/p1.jpg'), (_, _) {});
      addTearDown(sub.close);
      expect(await c.read(progressPhotoBytesProvider('$_a/p1.jpg').future),
          _bytes(4));
      expect(calls, [(_a, '$_a/p1.jpg')]);
    });

    test('the anonymous token never asks the source', () async {
      final calls = <(String, String)>[];
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue('<anon>'),
        progressPhotoBytesSourceProvider
            .overrideWithValue(_Recording(calls, _bytes(4))),
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(progressPhotoBytesProvider('$_a/p1.jpg'), (_, _) {});
      addTearDown(sub.close);
      expect(await c.read(progressPhotoBytesProvider('$_a/p1.jpg').future),
          isNull);
      expect(calls, isEmpty);
    });
  });

  group('ProgressPhotoRepository.downloadObject', () {
    final repo = ProgressPhotoRepository.instance;
    tearDown(() => ProgressPhotoRepository.debugDownloadOverride = null);

    test('the bytes of the object', () async {
      String? asked;
      ProgressPhotoRepository.debugDownloadOverride = (path) async {
        asked = path;
        return _bytes(2);
      };
      expect(await repo.downloadObject('$_a/p1.jpg'), _bytes(2));
      expect(asked, '$_a/p1.jpg');
    });

    test('a failure, an empty body and no answer in time are all null',
        () async {
      ProgressPhotoRepository.debugDownloadOverride =
          (_) => Future.error(StateError('403'));
      expect(await repo.downloadObject('$_a/p1.jpg'), isNull);

      ProgressPhotoRepository.debugDownloadOverride = (_) async => Uint8List(0);
      expect(await repo.downloadObject('$_a/p1.jpg'), isNull);

      final never = Completer<Uint8List>();
      ProgressPhotoRepository.debugDownloadOverride = (_) => never.future;
      expect(
          await repo.downloadObject('$_a/p1.jpg',
              timeout: const Duration(milliseconds: 20)),
          isNull);
      expect(progressPhotoDownloadTimeout, const Duration(seconds: 30));
    });
  });
}

class _Recording implements ProgressPhotoBytesSource {
  _Recording(this.calls, this.result);
  final List<(String, String)> calls;
  final Uint8List? result;

  @override
  Future<Uint8List?> load(String ownerAtStart, String storagePath) async {
    calls.add((ownerAtStart, storagePath));
    return result;
  }

  @override
  void evict(String storagePath) {}
}
