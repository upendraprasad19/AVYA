// Weight photo timeline, slice 1b PR 2 (docs/plans/weight-photo-device-cache.md):
// the phone's photo bytes source (the memory source in front of the on-device
// cache), the provider's choice of source, and the photo repository's two
// calls into the cache (a deleted photo, a refreshed list).
//
// Every assertion about the disk first awaits the queue.
//
// Run: flutter test test/contracts/progress_photo_file_bytes_test.dart

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_store.dart';
import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_sweep.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_file_bytes.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';

import '../helpers/hive_test_setup.dart';

const _u = '5f0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _v = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _n = 'p1.jpg';
const _path = '$_u/$_n';

Uint8List _bytes(int fill, [int n = 16]) =>
    Uint8List.fromList(List<int>.filled(n, fill));

/// A store whose delete-side calls throw or are recorded.
class _SpyStore extends ProgressPhotoFileStore {
  _SpyStore({this.throwing = false})
      : super(
          root: () async => throw StateError('never used'),
          liveUid: () => null,
          hiveOwner: () => null,
          queue: ProgressPhotoFileQueue(),
        );

  final bool throwing;
  final List<String> calls = [];

  @override
  Future<void> forget(String owner, String name) {
    calls.add('forget $owner $name');
    if (throwing) throw StateError('forget failed');
    return Future<void>.value();
  }

  @override
  Future<void> prune(String owner, Set<String> keepNames) {
    calls.add('prune $owner ${(keepNames.toList()..sort()).join(',')}');
    if (throwing) return Future<void>.error(StateError('prune failed'));
    return Future<void>.value();
  }
}

Map<String, dynamic> _row(String owner, String id) => {
      'id': id,
      'storage_path': '$owner/$id.jpg',
      'body_area': 'checkin',
      'taken_at': '2026-12-07T04:00:00.000Z',
      'weight_kg_at_time': null,
      'created_at': '2026-12-07T04:00:00.000Z',
    };

void main() {
  group('FileProgressPhotoBytes', () {
    late Directory temp;
    late Directory root;
    late ProgressPhotoFileQueue queue;
    late ProgressPhotoFileStore store;
    late String? owner; // the Hive owner AND the live user, moved together
    late List<String> downloads;
    Future<Uint8List?> Function(String path)? onDownload;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('photo_bytes_');
      root = Directory('${temp.path}/$kProgressPhotoFilesDir');
      await root.create();
      queue = ProgressPhotoFileQueue();
      owner = _u;
      downloads = [];
      onDownload = null;
      store = ProgressPhotoFileStore(
        root: () async => root,
        hiveOwner: () => owner,
        liveUid: () => owner,
        queue: queue,
      );
    });

    tearDown(() async {
      await queue.pending;
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    FileProgressPhotoBytes source() => FileProgressPhotoBytes(
          store: store,
          currentOwner: () => owner,
          download: (path) {
            downloads.add(path);
            final f = onDownload;
            return f != null ? f(path) : Future.value(_bytes(1));
          },
        );

    File file([String name = _n, String user = _u]) =>
        File('${root.path}/$user/$name');

    /// The cache write is fire-and-forget: let it be queued, then finish.
    Future<void> settled() async {
      await Future<void>.delayed(Duration.zero);
      await queue.pending;
    }

    test('a miss downloads once and leaves the file; a NEW source (a new '
        'token for the same user) serves it with no download', () async {
      final first = source();
      expect(await first.load(_u, _path), _bytes(1));
      await settled();
      expect(file().readAsBytesSync(), _bytes(1));
      expect(await first.load(_u, _path), _bytes(1));
      expect(downloads, [_path], reason: 'memory serves the second load');

      final second = source();
      expect(await second.load(_u, _path), _bytes(1));
      expect(downloads, [_path], reason: 'the file serves the new source');
    });

    test('offline: the download fails, the cached file is still shown',
        () async {
      await source().load(_u, _path);
      await settled();
      onDownload = (_) => throw const SocketException('offline');
      final s = source();
      expect(await s.load(_u, _path), _bytes(1));
      expect(await s.load(_u, '$_u/never_opened.jpg'), isNull);
    });

    test('a path of another account: no read, no download, no file',
        () async {
      await Directory('${root.path}/$_v').create();
      await file(_n, _v).writeAsBytes(_bytes(5));
      final s = source();
      expect(await s.load(_u, '$_v/$_n'), isNull);
      expect(await s.load(_v, '$_v/$_n'), isNull,
          reason: 'V is not the user of this device');
      expect(downloads, isEmpty);
      await settled();
      expect(file().existsSync(), isFalse);
    });

    test('the account changes during the download: null, and no file',
        () async {
      final gate = Completer<Uint8List?>();
      onDownload = (_) => gate.future;
      final s = source();
      final loading = s.load(_u, _path);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      owner = _v;
      gate.complete(_bytes(3));
      expect(await loading, isNull);
      await settled();
      expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
    });

    test('clear() during a download: null, and nothing is cached', () async {
      final gate = Completer<Uint8List?>();
      onDownload = (_) => gate.future;
      final s = source();
      final loading = s.load(_u, _path);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      s.clear();
      expect(s.isClearedForTests, isTrue);
      gate.complete(_bytes(3));
      expect(await loading, isNull);
      await settled();
      expect(file().existsSync(), isFalse);
      expect(await s.load(_u, _path), isNull, reason: 'cleared for good');
    });

    test('two loads of one path at once: one download', () async {
      final gate = Completer<Uint8List?>();
      onDownload = (_) => gate.future;
      final s = source();
      final a = s.load(_u, _path);
      final b = s.load(_u, _path);
      gate.complete(_bytes(4));
      expect(await a, _bytes(4));
      expect(await b, _bytes(4));
      expect(downloads, [_path]);
    });

    test('RETRY (evict, then load): the bad file is removed BEFORE the read, '
        'so the photo is downloaded again and the new bytes are cached',
        () async {
      final s = source();
      await s.load(_u, _path);
      await settled();
      expect(file().readAsBytesSync(), _bytes(1));

      onDownload = (_) async => _bytes(2);
      // The queue is busy (a sweep, say) when the user taps RETRY.
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      s.evict(_path);
      final loading = s.load(_u, _path);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(file().existsSync(), isTrue, reason: 'the removal is queued');
      gate.complete();
      expect(await loading, _bytes(2),
          reason: 'the read waited for the removal: a miss, then the network');
      expect(downloads, [_path, _path]);
      await settled();
      expect(file().readAsBytesSync(), _bytes(2));
    });

    test('a path with no separator or an empty name never reaches the cache',
        () async {
      // Not reachable through `load` (the path rule refuses them); the
      // split is total on its own.
      final s = source();
      s.evict('nonsense');
      s.evict('$_u/');
      s.evict('/x');
      await settled();
      expect(root.listSync(), isEmpty);
    });
  });

  group('which source the provider builds', () {
    test('on the web, or with the cache turned off: today\'s memory source',
        () {
      for (final built in [
        buildProgressPhotoBytesSource(isWeb: true),
        buildProgressPhotoBytesSource(isWeb: false, enabled: false),
        buildProgressPhotoBytesSource(isWeb: true, enabled: false),
      ]) {
        expect(built.source, isA<MemoryProgressPhotoBytes>());
        final memory = built.source as MemoryProgressPhotoBytes;
        expect(memory.isClearedForTests, isFalse);
        built.clear();
        expect(memory.isClearedForTests, isTrue);
      }
    });

    test('on a phone: the file source, cleared by the same handle', () {
      final built = buildProgressPhotoBytesSource(
          isWeb: false, enabled: true, store: _SpyStore());
      expect(built.source, isA<FileProgressPhotoBytes>());
      final f = built.source as FileProgressPhotoBytes;
      expect(f.isClearedForTests, isFalse);
      built.clear();
      expect(f.isClearedForTests, isTrue);
    });

    test('the cache ships turned on', () {
      expect(kProgressPhotoDeviceCacheEnabled, isTrue);
    });
  });

  group('a deleted photo', () {
    Future<void> turn() => Future<void>.delayed(Duration.zero);

    test('its cached copy is forgotten, by owner and name', () async {
      final store = _SpyStore();
      forgetDeletedPhotoCopy(_u, _path, store: store, isWeb: false);
      await turn();
      expect(store.calls, ['forget $_u $_n']);
    });

    test('nothing on the web, with the cache off, or for a path that is not '
        'the user\'s own', () async {
      final store = _SpyStore();
      forgetDeletedPhotoCopy(_u, _path, store: store, isWeb: true);
      forgetDeletedPhotoCopy(_u, _path,
          store: store, isWeb: false, enabled: false);
      forgetDeletedPhotoCopy(_u, '$_v/$_n', store: store, isWeb: false);
      forgetDeletedPhotoCopy(_u, '', store: store, isWeb: false);
      forgetDeletedPhotoCopy(_u, '$_u/a/b.jpg', store: store, isWeb: false);
      await turn();
      expect(store.calls, isEmpty);
    });

    test('the path of a photo found already gone comes from the local index',
        () {
      final rows = [
        _row(_u, 'a'),
        {'id': 'b', 'storage_path': ''},
        {'id': 'c', 'storage_path': 7},
        {'id': 'd'},
      ];
      expect(indexedPhotoPathOf(rows, 'a'), '$_u/a.jpg');
      expect(indexedPhotoPathOf(rows, 'b'), isNull);
      expect(indexedPhotoPathOf(rows, 'c'), isNull);
      expect(indexedPhotoPathOf(rows, 'd'), isNull);
      expect(indexedPhotoPathOf(rows, 'missing'), isNull);
      expect(indexedPhotoPathOf(const [], 'a'), isNull);
    });

    test('a cache that throws never reaches the caller (a delete that '
        'succeeded must not be reported as failed)', () async {
      final errors = <Object>[];
      await runZonedGuarded(() async {
        final store = _SpyStore(throwing: true);
        forgetDeletedPhotoCopy(_u, _path, store: store, isWeb: false);
        pruneAfterRefresh(_u, [_row(_u, 'a')], true,
            store: store, isWeb: false);
        await turn();
        expect(store.calls, hasLength(2));
      }, (e, _) => errors.add(e));
      await turn();
      expect(errors, isEmpty, reason: 'no unhandled error in the zone');
    });
  });

  group('a refreshed list', () {
    Future<void> turn() => Future<void>.delayed(Duration.zero);

    test('the names kept are the owner\'s own objects in the list', () {
      expect(
          progressPhotoNamesOf(_u, [
            _row(_u, 'a'),
            _row(_u, 'b'),
            _row(_v, 'theirs'),
            {'id': 'x', 'storage_path': null},
            {'id': 'y', 'storage_path': 42},
            {'id': 'z', 'storage_path': '$_u/deep/er.jpg'},
            {'id': 'w'},
          ]),
          {'a.jpg', 'b.jpg'});
    });

    test('an applied, non-empty, non-full list prunes to its names', () async {
      final store = _SpyStore();
      pruneAfterRefresh(_u, [_row(_u, 'b'), _row(_u, 'a')], true,
          store: store, isWeb: false);
      await turn();
      expect(store.calls, ['prune $_u a.jpg,b.jpg']);
    });

    test('no prune: not applied, an empty list, a full page, the web, the '
        'cache off', () async {
      final store = _SpyStore();
      final some = [_row(_u, 'a')];
      final full = [
        for (var i = 0; i < ProgressPhotoIndex.maxRows; i++) _row(_u, 'p$i'),
      ];
      pruneAfterRefresh(_u, some, false, store: store, isWeb: false);
      pruneAfterRefresh(_u, const [], true, store: store, isWeb: false);
      pruneAfterRefresh(_u, full, true, store: store, isWeb: false);
      pruneAfterRefresh(_u, some, true, store: store, isWeb: true);
      pruneAfterRefresh(_u, some, true,
          store: store, isWeb: false, enabled: false);
      await turn();
      expect(store.calls, isEmpty);
      // One row short of a full page is the complete list.
      pruneAfterRefresh(_u, full.sublist(1), true, store: store, isWeb: false);
      await turn();
      expect(store.calls, hasLength(1));
    });
  });

  group('refreshIndex drives the prune', () {
    late Directory tmp;
    late _SpyStore store;
    final repo = ProgressPhotoRepository.instance;

    setUp(() async {
      tmp = await setUpHiveForTests();
      store = _SpyStore();
      ProgressPhotoRepository.debugFileStoreOverride = store;
      ProgressPhotoRepository.debugIndexUserIdOverride =
          () => HiveUserSession.currentOwnerFullId;
    });

    tearDown(() async {
      ProgressPhotoRepository.debugFileStoreOverride = null;
      ProgressPhotoRepository.debugIndexRowsOverride = null;
      ProgressPhotoRepository.debugIndexUserIdOverride = null;
      await tearDownHiveForTests(tmp);
    });

    test('an applied refresh prunes to the cloud list, for the user it was '
        'read for', () async {
      ProgressPhotoRepository.debugIndexRowsOverride =
          () async => [_row(kTestUserId, 'x'), _row(kTestUserId, 'y')];
      await repo.refreshIndex();
      await Future<void>.delayed(Duration.zero);
      expect(store.calls, ['prune $kTestUserId x.jpg,y.jpg']);
    });

    test('a capture during the read wins: the refresh is dropped and NOTHING '
        'is pruned', () async {
      final gate = Completer<void>();
      ProgressPhotoRepository.debugIndexRowsOverride = () async {
        await gate.future;
        return [_row(kTestUserId, 'old')];
      };
      final refresh = repo.refreshIndex();
      await ProgressPhotoIndex.recordCaptured(
          kTestUserId, _row(kTestUserId, 'fresh'));
      gate.complete();
      await refresh;
      await Future<void>.delayed(Duration.zero);
      expect(store.calls, isEmpty);
    });

    test('an empty answer prunes nothing', () async {
      ProgressPhotoRepository.debugIndexRowsOverride = () async => [];
      await repo.refreshIndex();
      await Future<void>.delayed(Duration.zero);
      expect(store.calls, isEmpty);
    });
  });

  group('where the repository calls the cache (source pins, presence only)',
      () {
    final src = File(
            'lib/features/profile/repositories/progress_photo_repository.dart')
        .readAsStringSync()
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');

    test('delete forgets the copy after the row is gone, before the object',
        () {
      final start = src.indexOf('Future<bool> delete(String id) async {');
      final end = src.indexOf('Future<void> removeDeletedPhotoObject(');
      expect(start, greaterThanOrEqualTo(0));
      expect(end, greaterThan(start));
      final body = src.substring(start, end);
      final rowDelete = body.indexOf('.delete()');
      final forget = body.indexOf(
          'forgetDeletedPhotoCopy(userId, path, store: debugFileStoreOverride);');
      final object = body.indexOf('await removeDeletedPhotoObject(path);');
      expect(rowDelete, greaterThanOrEqualTo(0));
      expect(forget, greaterThan(rowDelete));
      expect(object, greaterThan(forget));
      expect('forgetDeletedPhotoCopy('.allMatches(body).length, 1);
      // A photo found already gone: its path is read from the index BEFORE
      // the index row is removed, and its copy is forgotten too.
      final gone = body.substring(body.indexOf('if (rows.isEmpty) {'), rowDelete);
      final known = gone.indexOf(
          'final known = indexOwner == null ? null : _indexedPath(id);');
      final removed = gone.indexOf('ProgressPhotoIndex.recordDeleted(');
      final forgotten =
          gone.indexOf('if (known != null) _forgetCopy(userId, known);');
      expect(known, greaterThanOrEqualTo(0));
      expect(removed, greaterThan(known));
      expect(forgotten, greaterThan(removed));
    });

    test('the refresh hands the prune what recordRefreshed answered', () {
      final start = src.indexOf('Future<void> _refreshIndexFor(String owner)');
      final end = src.indexOf('listStrict(', start);
      final body = src.substring(start, end);
      expect(
          body.replaceAll(RegExp(r'\s+'), ' '),
          contains('final applied = await ProgressPhotoIndex.recordRefreshed( '
              'owner, rows, revisionAtStart); '
              'pruneAfterRefresh(owner, rows, applied, '
              'store: debugFileStoreOverride);'));
    });

    test('the page size of the read is the bound the prune trusts', () {
      expect(src, contains('.limit(400)'));
      expect(ProgressPhotoIndex.maxRows, 400);
    });
  });
}
