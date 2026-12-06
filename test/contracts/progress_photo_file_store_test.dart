// Weight photo timeline, slice 1b PR 2 (docs/plans/weight-photo-device-cache.md):
// the on-device photo cache on real temp directories, with injected owner
// reads and its own queue. Every assertion about the disk first awaits the
// queue.
//
// Run: flutter test test/contracts/progress_photo_file_store_test.dart

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_store.dart';
import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_sweep.dart';

const _u = '5f0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _v = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _n = '2026-12-06T10-00-00.000_checkin.jpg';

Uint8List _bytes(int n, [int fill = 7]) =>
    Uint8List.fromList(List<int>.filled(n, fill));

void main() {
  late Directory temp;
  late Directory root;
  late ProgressPhotoFileQueue queue;
  late String? hive;
  late String? live;
  late List<({Object error, String reason, Map<String, String>? extra})>
      reports;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_store_');
    root = Directory('${temp.path}/$kProgressPhotoFilesDir');
    await root.create();
    queue = ProgressPhotoFileQueue();
    hive = _u;
    live = _u;
    reports = [];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) =>
            reports.add((error: error, reason: reason, extra: extra));
  });

  tearDown(() async {
    await queue.pending;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  ProgressPhotoFileStore store({
    Future<Directory> Function()? rootOf,
    String? Function()? hiveOwner,
    String? Function()? liveUid,
    DateTime Function()? now,
    Duration readWait = const Duration(seconds: 2),
    int maxBytes = 1 << 30,
    int forgottenMax = kProgressPhotoForgottenMax,
  }) =>
      ProgressPhotoFileStore(
        root: rootOf ?? () async => root,
        hiveOwner: hiveOwner ?? () => hive,
        liveUid: liveUid ?? () => live,
        queue: queue,
        now: now ?? DateTime.now,
        readWait: readWait,
        maxBytes: maxBytes,
        forgottenMax: forgottenMax,
      );

  File fileOf(String owner, String name) => File('${root.path}/$owner/$name');

  List<String> namesOf(String owner) {
    final d = Directory('${root.path}/$owner');
    if (!d.existsSync()) return [];
    return d
        .listSync(followLinks: false)
        .map((e) => e.path.split(Platform.pathSeparator).last)
        .toList()
      ..sort();
  }

  group('names and owners', () {
    test('the name rule', () {
      for (final ok in [_n, 'a', 'a.b-c_d.JPG', 'x' * 200]) {
        expect(progressPhotoFileNameOk(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '',
        '.',
        '..',
        'a/b',
        r'a\b',
        '../a',
        'a b',
        'a:b',
        'a\u0000b',
        'a\n',
        'é.jpg',
        'photo.tmp',
        'x' * 201,
      ]) {
        expect(progressPhotoFileNameOk(bad), isFalse, reason: '<$bad>');
      }
    });

    test('an owner that is not a lower-case UUID touches no file', () async {
      final s = store(hiveOwner: () => 'abc', liveUid: () => 'abc');
      await s.write('abc', _n, _bytes(4));
      final upper = _u.toUpperCase();
      final s2 = store(hiveOwner: () => upper, liveUid: () => upper);
      await s2.write(upper, _n, _bytes(4));
      await s2.write('$_u/..', _n, _bytes(4));
      await queue.pending;
      expect(root.listSync(), isEmpty);
      expect(await s2.read(upper, _n), isNull);
    });

    test('a bad name touches no file, on every method', () async {
      final s = store();
      await s.write(_u, '../$_n', _bytes(4));
      await s.write(_u, 'x.tmp', _bytes(4));
      await s.write(_u, _n, Uint8List(0));
      await queue.pending;
      expect(root.listSync(), isEmpty);
      final outside = File('${temp.path}/victim.jpg');
      await outside.writeAsBytes(_bytes(3));
      await s.remove(_u, '../../victim.jpg');
      await s.forget(_u, '../../victim.jpg');
      expect(await s.read(_u, '../../victim.jpg'), isNull);
      await queue.pending;
      expect(outside.existsSync(), isTrue);
    });
  });

  group('write and read', () {
    test('a write lands at <root>/<owner>/<name>, with no temp file left, and '
        'reads back', () async {
      final s = store();
      await s.write(_u, _n, _bytes(64, 9));
      expect(fileOf(_u, _n).readAsBytesSync(), _bytes(64, 9));
      expect(namesOf(_u), [_n]);
      expect(await s.read(_u, _n), _bytes(64, 9));
      expect(reports, isEmpty);
    });

    test('a second write of the same name replaces the file', () async {
      final s = store();
      await s.write(_u, _n, _bytes(8, 1));
      await s.write(_u, _n, _bytes(5, 2));
      expect(await s.read(_u, _n), _bytes(5, 2));
      expect(namesOf(_u), [_n]);
    });

    test('a write is refused unless BOTH the Hive owner and the live user are '
        'the owner, judged when it runs', () async {
      final s = store();
      hive = _v;
      await s.write(_u, _n, _bytes(4));
      hive = _u;
      live = _v;
      await s.write(_u, _n, _bytes(4));
      live = null;
      await s.write(_u, _n, _bytes(4));
      hive = null;
      live = _u;
      await s.write(_u, _n, _bytes(4));
      expect(fileOf(_u, _n).existsSync(), isFalse);

      // Queued while U owns the device; U is gone when it runs.
      hive = _u;
      live = _u;
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      final w = s.write(_u, _n, _bytes(4));
      live = null;
      gate.complete();
      await w;
      expect(fileOf(_u, _n).existsSync(), isFalse);
    });

    test('an owner read that throws is "not the owner"', () async {
      final s1 = store(hiveOwner: () => throw StateError('late'));
      await s1.write(_u, _n, _bytes(4));
      final s2 = store(liveUid: () => throw StateError('no supabase'));
      await s2.write(_u, _n, _bytes(4));
      expect(fileOf(_u, _n).existsSync(), isFalse);
      await store().write(_u, _n, _bytes(4));
      expect(await s1.read(_u, _n), isNull);
      expect(await s2.read(_u, _n), isNull);
      expect(reports, isEmpty);
    });

    test('the owner changes between the rename and the second check: the file '
        'is removed again', () async {
      final s = store();
      s.debugAfterRenameForTests = () async {
        expect(fileOf(_u, _n).existsSync(), isTrue, reason: 'renamed already');
        live = _v;
      };
      await s.write(_u, _n, _bytes(4));
      expect(fileOf(_u, _n).existsSync(), isFalse);
      s.debugAfterRenameForTests = () async => hive = null;
      live = _u;
      await s.write(_u, _n, _bytes(4));
      expect(fileOf(_u, _n).existsSync(), isFalse);
    });

    test('a read is refused for another owner, and when the owner changes '
        'while the file is being read', () async {
      final s = store();
      await s.write(_u, _n, _bytes(4));
      live = _v;
      expect(await s.read(_u, _n), isNull);
      live = _u;
      hive = _v;
      expect(await s.read(_u, _n), isNull);
      hive = _u;
      expect(await s.read(_v, _n), isNull);
      s.debugAfterReadForTests = () async => hive = null;
      expect(await s.read(_u, _n), isNull);
      s.debugAfterReadForTests = () async => live = _v;
      hive = _u;
      expect(await s.read(_u, _n), isNull);
      s.debugAfterReadForTests = null;
      live = _u;
      expect(await s.read(_u, _n), isNotNull);
    });

    test('a missing file, an empty file, a directory or a link at the path: '
        'null', () async {
      final s = store();
      expect(await s.read(_u, _n), isNull);
      await Directory('${root.path}/$_u').create();
      expect(await s.read(_u, _n), isNull);
      await fileOf(_u, _n).writeAsBytes(const []);
      expect(await s.read(_u, _n), isNull);
      await Directory('${root.path}/$_u/dir.jpg').create();
      expect(await s.read(_u, 'dir.jpg'), isNull);
      final outside = File('${temp.path}/outside.jpg');
      await outside.writeAsBytes(_bytes(9));
      await Link('${root.path}/$_u/link.jpg').create(outside.path);
      expect(await s.read(_u, 'link.jpg'), isNull);
    });

    test('an owner directory that is a LINK is never read or written through',
        () async {
      final outside = Directory('${temp.path}/outside');
      await outside.create();
      await File('${outside.path}/$_n').writeAsBytes(_bytes(9));
      await Link('${root.path}/$_u').create(outside.path);
      final s = store();
      expect(await s.read(_u, _n), isNull);
      await s.write(_u, 'new.jpg', _bytes(4));
      await s.remove(_u, _n);
      await s.prune(_u, {});
      await queue.pending;
      expect(outside.listSync().map((e) => e.path.split('/').last).toList(),
          [_n]);
    });

    test('a read waits for what is queued; past the bound it answers null',
        () async {
      final s = store(readWait: const Duration(milliseconds: 80));
      await s.write(_u, _n, _bytes(4));
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      expect(await s.read(_u, _n), isNull, reason: 'the queue is held');
      final waiting = s.read(_u, _n);
      gate.complete();
      expect(await waiting, isNotNull, reason: 'released within the bound');
    });

    test('a read marks the file as shown now', () async {
      final shown = DateTime(2026, 12, 6, 12);
      final s = store(now: () => shown);
      await s.write(_u, _n, _bytes(4));
      await fileOf(_u, _n).setLastModified(DateTime(2026, 1, 1));
      await s.read(_u, _n);
      expect(fileOf(_u, _n).lastModifiedSync(), shown);
    });
  });

  group('remove, forget, prune', () {
    test('remove takes the file away and a later write may put it back (the '
        'RETRY path)', () async {
      final s = store();
      await s.write(_u, _n, _bytes(4, 1));
      await s.remove(_u, _n);
      expect(fileOf(_u, _n).existsSync(), isFalse);
      await s.remove(_u, _n); // already gone: nothing
      await s.write(_u, _n, _bytes(4, 2));
      expect(await s.read(_u, _n), _bytes(4, 2));
      expect(reports, isEmpty);
    });

    test('forget takes the file away and refuses every later write of it',
        () async {
      final s = store();
      await s.write(_u, _n, _bytes(4));
      await s.forget(_u, _n);
      expect(fileOf(_u, _n).existsSync(), isFalse);
      await s.write(_u, _n, _bytes(4));
      expect(fileOf(_u, _n).existsSync(), isFalse);
      await s.write(_u, 'other.jpg', _bytes(4));
      expect(fileOf(_u, 'other.jpg').existsSync(), isTrue);
    });

    test('a write already WAITING when the photo is forgotten writes nothing',
        () async {
      final s = store();
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      final w = s.write(_u, _n, _bytes(4));
      final f = s.forget(_u, _n);
      gate.complete();
      await w;
      await f;
      expect(fileOf(_u, _n).existsSync(), isFalse);
    });

    test('a photo forgotten between the rename and the second check is '
        'removed', () async {
      final s = store();
      s.debugAfterRenameForTests = () async => unawaited(s.forget(_u, _n));
      await s.write(_u, _n, _bytes(4));
      await queue.pending;
      expect(fileOf(_u, _n).existsSync(), isFalse);
    });

    test('a write that OUTLIVED its time limit and finishes after the photo '
        'was forgotten leaves no file', () async {
      final s = ProgressPhotoFileStore(
        root: () async => root,
        hiveOwner: () => hive,
        liveUid: () => live,
        queue: queue,
        writeTimeout: const Duration(milliseconds: 40),
      );
      final resumed = Completer<void>();
      s.debugBeforeWriteForTests = () async {
        await Future<void>.delayed(const Duration(milliseconds: 160));
      };
      s.debugAfterRenameForTests = () async => resumed.complete();
      final w = s.write(_u, _n, _bytes(4)); // stalls, is abandoned at 40 ms
      // The delete arrives once the write is already under way (past its
      // first check); its removal runs next and finds nothing to remove.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final f = s.forget(_u, _n);
      await w;
      await f;
      expect(resumed.isCompleted, isFalse, reason: 'the write is still out');
      await resumed.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fileOf(_u, _n).existsSync(), isFalse);
    });

    test('the forgotten set is bounded: the OLDEST name is writable again, '
        'the newest is not', () async {
      final s = store(forgottenMax: 3);
      for (final n in ['a.jpg', 'b.jpg', 'c.jpg', 'd.jpg']) {
        await s.forget(_u, n);
      }
      for (final n in ['a.jpg', 'b.jpg', 'd.jpg']) {
        await s.write(_u, n, _bytes(2));
      }
      expect(namesOf(_u), ['a.jpg']);
    });

    test('prune keeps the named files and temp files, removes the others, and '
        'leaves other users alone', () async {
      final s = store();
      for (final n in ['keep.jpg', 'gone.jpg', 'gone2.jpg']) {
        await s.write(_u, n, _bytes(2));
      }
      await File('${root.path}/$_u/live.9.tmp').writeAsBytes(_bytes(2));
      await Directory('${root.path}/$_u/sub').create();
      // A link is not a cached photo: prune leaves it (the sweep owns it).
      final outside = File('${temp.path}/outside.jpg');
      await outside.writeAsBytes(_bytes(2));
      await Link('${root.path}/$_u/zlink.jpg').create(outside.path);
      await Directory('${root.path}/$_v').create();
      await File('${root.path}/$_v/theirs.jpg').writeAsBytes(_bytes(2));

      await s.prune(_u, {'keep.jpg', 'not_cached.jpg'});

      expect(namesOf(_u), ['keep.jpg', 'live.9.tmp', 'sub', 'zlink.jpg']);
      expect(namesOf(_v), ['theirs.jpg']);
      await s.prune(_u, {});
      expect(namesOf(_u), ['live.9.tmp', 'sub', 'zlink.jpg']);
      expect(outside.existsSync(), isTrue);
      await s.prune('abc', {});
      await s.prune(_v, {'theirs.jpg'});
      expect(namesOf(_v), ['theirs.jpg']);
    });
  });

  group('bounds', () {
    test('past the byte cap the least recently SHOWN files go; the one just '
        'written and one just read stay', () async {
      var clock = DateTime(2026, 12, 6, 12);
      final s = store(maxBytes: 250, now: () => clock);
      for (final (i, n) in ['a.jpg', 'b.jpg', 'c.jpg'].indexed) {
        await s.write(_u, n, _bytes(80));
        await fileOf(_u, n).setLastModified(DateTime(2026, 1, 1 + i));
      }
      expect(namesOf(_u), ['a.jpg', 'b.jpg', 'c.jpg'], reason: '240 <= 250');
      // The user looks at the OLDEST one: it is now the most recently shown.
      expect(await s.read(_u, 'a.jpg'), isNotNull);
      clock = clock.add(const Duration(minutes: 1));

      await s.write(_u, 'd.jpg', _bytes(80));

      expect(namesOf(_u), ['a.jpg', 'c.jpg', 'd.jpg'],
          reason: 'b is the least recently shown');
      // One file bigger than the whole cap still stays (never the new one).
      await s.write(_u, 'huge.jpg', _bytes(400));
      expect(namesOf(_u), ['huge.jpg']);
    });

    test('at most four writes wait; a fifth is dropped', () async {
      final s = store();
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      final writes = [
        for (var i = 0; i < 6; i++) s.write(_u, 'p$i.jpg', _bytes(2)),
      ];
      gate.complete();
      await Future.wait(writes);
      expect(namesOf(_u), ['p0.jpg', 'p1.jpg', 'p2.jpg', 'p3.jpg']);
    });

    test('a write that fails or throws gives its slot back', () async {
      var broken = true;
      final s = store(
          rootOf: () async =>
              broken ? throw const FileSystemException('no dir') : root);
      for (var i = 0; i < 6; i++) {
        await s.write(_u, 'f$i.jpg', _bytes(2));
      }
      broken = false;
      await s.write(_u, _n, _bytes(2));
      expect(namesOf(_u), [_n]);
    });
  });

  group('never an error to the caller', () {
    test('every input throwing, a root that is a file: no throw, no error '
        'future, on every method', () async {
      Future<void> all(ProgressPhotoFileStore s) async {
        await s.write(_u, _n, _bytes(2));
        await s.remove(_u, _n);
        await s.forget(_u, _n);
        await s.prune(_u, {_n});
        expect(await s.read(_u, _n), isNull);
        await queue.pending;
      }

      await all(store(rootOf: () async => throw StateError('boom')));
      await all(store(rootOf: () => throw ArgumentError('sync boom')));
      await all(store(
          hiveOwner: () => throw StateError('x'),
          liveUid: () => throw StateError('y')));
      await root.delete();
      await File(root.path).writeAsString('not a directory');
      await all(store());
      expect(File(root.path).readAsStringSync(), 'not a directory');
    });

    test('the first write failure is reported once, with no path, name or '
        'user id; a missing plugin is never reported', () async {
      final s = store(
          rootOf: () async => throw FileSystemException(
              'Creation failed', '${temp.path}/$_u/$_n',
              const OSError('No space left on device', 28)));
      await s.write(_u, _n, _bytes(2));
      await s.write(_u, 'again.jpg', _bytes(2));
      expect(reports, hasLength(1));
      final r = reports.single;
      expect(r.reason, 'progress_photo_file_write');
      expect(r.extra,
          {'thrown_type': 'FileSystemException', 'os_error_code': '28'});
      final text = '${r.error} ${r.extra}';
      for (final secret in [_u, _n, temp.path, 'space']) {
        expect(text, isNot(contains(secret)), reason: 'leaks <$secret>');
      }

      final quiet = store(
          rootOf: () async => throw MissingPluginException('path_provider'));
      await quiet.write(_u, _n, _bytes(2));
      expect(reports, hasLength(1));
    });
  });

  group('with the sweep on the same queue', () {
    test('a write queued before the sign-out sweep is removed by it; one '
        'queued after it never lands', () async {
      final s = store();
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      final before = s.write(_u, _n, _bytes(4));
      // The session ends: the binder queues a sweep that reads nobody.
      final sweep = queue.run(() async {
        live = null;
        await sweepProgressPhotoFiles(
            root, photoFileSweepFor(ready: true, liveUid: live));
      });
      final after = s.write(_u, 'late.jpg', _bytes(4));
      gate.complete();
      await Future.wait([before, sweep, after]);
      expect(root.listSync(), isEmpty);
    });

    test('the directory the cache creates is the one the sweep keeps',
        () async {
      final s = store();
      await s.write(_u, _n, _bytes(4));
      await Directory('${root.path}/$_v').create();
      await sweepProgressPhotoFiles(
          root, photoFileSweepFor(ready: true, liveUid: _u));
      expect(fileOf(_u, _n).existsSync(), isTrue);
      expect(Directory('${root.path}/$_v').existsSync(), isFalse);
    });
  });

  group('one root (source pins, presence only)', () {
    String strip(String s) => s
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');

    test('the sweep attach and the cache name the same root function', () {
      final service = strip(
          File('lib/core/services/supabase_service.dart').readAsStringSync());
      final storeSrc = strip(File(
              'lib/core/services/progress_photo_files/progress_photo_file_store.dart')
          .readAsStringSync());
      expect(service, contains('root: progressPhotoFilesRoot,'));
      expect(storeSrc, contains('root: progressPhotoFilesRoot,'));
    });

    test('no other code spells the photo directory', () {
      final offenders = <String>[];
      for (final e in Directory('lib').listSync(recursive: true)) {
        if (e is! File || !e.path.endsWith('.dart')) continue;
        final path = e.path.replaceAll(r'\', '/');
        if (path.endsWith('progress_photo_files/progress_photo_file_sweep.dart')) {
          continue;
        }
        final text = strip(e.readAsStringSync());
        if (text.contains('kProgressPhotoFilesDir') ||
            text.contains("'progress_photos/") ||
            text.contains("/progress_photos'")) {
          offenders.add(path);
        }
      }
      expect(offenders, isEmpty);
      final sweep = strip(File(
              'lib/core/services/progress_photo_files/progress_photo_file_sweep.dart')
          .readAsStringSync());
      expect('getApplicationCacheDirectory()'.allMatches(sweep).length, 1);
    });
  });
}
