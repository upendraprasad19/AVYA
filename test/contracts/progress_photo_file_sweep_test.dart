// Weight photo timeline, slice 1b PR 1 (docs/plans/weight-photo-device-wipe.md):
// the rule, the sweep on real temp directories, and the queue.
//
// Run: flutter test test/contracts/progress_photo_file_sweep_test.dart

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_sweep.dart';

const _u = '5f0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _v = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _w = '7b0a13b2-aaaa-bbbb-cccc-dddddddddddd';

void main() {
  late Directory temp;
  late Directory root;
  late List<({Object error, String reason, Map<String, String>? extra})>
      reports;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_sweep_');
    root = Directory('${temp.path}/$kProgressPhotoFilesDir');
    await root.create();
    reports = [];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) =>
            reports.add((error: error, reason: reason, extra: extra));
  });

  tearDown(() async {
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<File> file(String rel, [String body = 'x']) async {
    final f = File('${root.path}/$rel');
    await f.parent.create(recursive: true);
    await f.writeAsString(body);
    return f;
  }

  bool has(String rel) =>
      FileSystemEntity.typeSync('${root.path}/$rel', followLinks: false) !=
      FileSystemEntityType.notFound;

  List<String> names() => root
      .listSync(followLinks: false)
      .map((e) => e.path.split(Platform.pathSeparator).last)
      .toList()
    ..sort();

  group('the rule', () {
    test('not ready: nothing, whoever is signed in', () {
      expect(photoFileSweepFor(ready: false, liveUid: null),
          isA<PhotoFileSweepNone>());
      expect(photoFileSweepFor(ready: false, liveUid: _u),
          isA<PhotoFileSweepNone>());
    });

    test('ready and nobody: all', () {
      expect(photoFileSweepFor(ready: true, liveUid: null),
          isA<PhotoFileSweepAll>());
    });

    test('ready and a user id: keep it, lower-cased', () {
      final d = photoFileSweepFor(ready: true, liveUid: _u);
      expect(d, isA<PhotoFileSweepKeep>());
      expect((d as PhotoFileSweepKeep).owner, _u);
      final upper = photoFileSweepFor(ready: true, liveUid: _u.toUpperCase());
      expect((upper as PhotoFileSweepKeep).owner, _u);
    });

    test('a live id that is not a UUID is never a directory name: all', () {
      for (final bad in [
        'abc',
        '',
        '$_u/..',
        '../$_u',
        ' $_u',
        '$_u\n',
        _u.replaceFirst('5', 'g'),
        _u.substring(1),
      ]) {
        expect(photoFileSweepFor(ready: true, liveUid: bad),
            isA<PhotoFileSweepAll>(),
            reason: 'uid <$bad>');
      }
    });
  });

  group('the sweep', () {
    test('all: every entry goes, nested ones too; the root itself stays',
        () async {
      await file('$_u/a.jpg');
      await file('$_u/deep/er/b.jpg');
      await file('$_v/c.jpg');
      await file('stray.txt');
      final sibling = File('${temp.path}/not_ours/keep.txt');
      await sibling.parent.create();
      await sibling.writeAsString('mine');

      final r = await sweepProgressPhotoFiles(root, const PhotoFileSweepAll());

      expect(root.existsSync(), isTrue, reason: 'the root is never removed');
      expect(names(), isEmpty);
      expect(r.seen, 3);
      expect(r.removed, 3);
      expect(sibling.existsSync(), isTrue,
          reason: 'nothing next to the root is touched');
      expect(reports, isEmpty, reason: 'no failure, no report');
    });

    test('keep(U): the others and stray files go, U\'s files stay', () async {
      await file('$_u/a.jpg');
      await file('$_u/nested/b.jpg');
      await file('$_v/c.jpg');
      await file('$_w/d.jpg');
      await file('stray.txt');

      await sweepProgressPhotoFiles(root, const PhotoFileSweepKeep(_u));

      expect(names(), [_u]);
      expect(has('$_u/a.jpg'), isTrue);
      expect(has('$_u/nested/b.jpg'), isTrue);
      expect(reports, isEmpty);
    });

    test('keep(U) keeps a directory whose name differs only by case',
        () async {
      await file('${_u.toUpperCase()}/a.jpg');
      await file('$_v/c.jpg');
      await sweepProgressPhotoFiles(root, const PhotoFileSweepKeep(_u));
      expect(names(), [_u.toUpperCase()]);
    });

    test('keep(U): a FILE named U is not a user directory, it goes',
        () async {
      await file(_u);
      await sweepProgressPhotoFiles(root, const PhotoFileSweepKeep(_u));
      expect(names(), isEmpty);
    });

    test('a link in the root goes as a link; what it points at survives',
        () async {
      final outside = Directory('${temp.path}/outside');
      await outside.create();
      final target = File('${outside.path}/precious.txt');
      await target.writeAsString('keep me');
      await Link('${root.path}/$_v').create(outside.path);
      // A link NAMED as the live user is not that user's directory either.
      await Link('${root.path}/$_u').create(outside.path);

      final r =
          await sweepProgressPhotoFiles(root, const PhotoFileSweepKeep(_u));

      expect(names(), isEmpty);
      expect(target.existsSync(), isTrue);
      expect(target.readAsStringSync(), 'keep me');
      expect(r.removed, 2);
      expect(reports, isEmpty);
    });

    test('inside U: only an OLD .tmp directly in it goes', () async {
      final now = DateTime(2026, 12, 6, 12);
      final old = await file('$_u/old.tmp');
      await old.setLastModified(now.subtract(const Duration(minutes: 11)));
      final edge = await file('$_u/edge.tmp');
      await edge.setLastModified(now.subtract(const Duration(minutes: 10)));
      final fresh = await file('$_u/fresh.tmp');
      await fresh.setLastModified(now.subtract(const Duration(minutes: 1)));
      final future = await file('$_u/future.tmp');
      await future.setLastModified(now.add(const Duration(days: 2)));
      final nested = await file('$_u/nested/old.tmp');
      await nested.setLastModified(now.subtract(const Duration(days: 3)));
      final photo = await file('$_u/photo.jpg');
      await photo.setLastModified(now.subtract(const Duration(days: 3)));
      await Directory('${root.path}/$_u/dir.tmp').create();

      await sweepProgressPhotoFiles(root, const PhotoFileSweepKeep(_u),
          now: () => now);

      expect(has('$_u/old.tmp'), isFalse);
      expect(has('$_u/edge.tmp'), isTrue, reason: 'exactly 10 min is not old');
      expect(has('$_u/fresh.tmp'), isTrue, reason: 'a live write');
      expect(has('$_u/future.tmp'), isTrue, reason: 'clock set back: not old');
      expect(has('$_u/nested/old.tmp'), isTrue, reason: 'not directly in U');
      expect(has('$_u/photo.jpg'), isTrue);
      expect(has('$_u/dir.tmp'), isTrue, reason: 'a directory is not a file');
      expect(reports, isEmpty);
    });

    test('none: nothing is touched', () async {
      await file('$_v/c.jpg');
      await file('stray.txt');
      final r =
          await sweepProgressPhotoFiles(root, const PhotoFileSweepNone());
      expect(names(), ['stray.txt', _v]..sort());
      expect(r.seen, 0);
    });

    test('a missing root, or a root that is a file: nothing, no report',
        () async {
      await root.delete();
      await sweepProgressPhotoFiles(root, const PhotoFileSweepAll());
      expect(root.existsSync(), isFalse, reason: 'the sweep creates nothing');
      await File(root.path).writeAsString('not a directory');
      await sweepProgressPhotoFiles(root, const PhotoFileSweepAll());
      expect(File(root.path).readAsStringSync(), 'not a directory');
      expect(reports, isEmpty);
    });

    test('a root that is a LINK is never swept through to what it points at',
        () async {
      final outside = Directory('${temp.path}/outside');
      await outside.create();
      final precious = File('${outside.path}/precious.txt');
      await precious.writeAsString('keep me');
      await Directory('${outside.path}/$_v').create();
      await root.delete();
      await Link(root.path).create(outside.path);

      final r = await sweepProgressPhotoFiles(root, const PhotoFileSweepAll());

      expect(r.seen, 0);
      expect(precious.existsSync(), isTrue);
      expect(Directory('${outside.path}/$_v').existsSync(), isTrue);
      expect(
          FileSystemEntity.typeSync(root.path, followLinks: false),
          FileSystemEntityType.link,
          reason: 'the link itself is left alone too');
      expect(reports, isEmpty);
    });

    test('an entry that cannot be removed does not stop the rest, and is '
        'reported once with no path and no user id', () async {
      await file('$_v/c.jpg');
      await file('$_w/d.jpg');
      await file('a_stray.txt');
      await file('z_stray.txt');

      final r = await sweepProgressPhotoFiles(
        root,
        const PhotoFileSweepKeep(_u),
        removeEntry: (path, type) async {
          if (path.endsWith(_v)) {
            throw FileSystemException(
                'Deletion failed', path, const OSError('Permission denied', 13));
          }
          if (path.endsWith('a_stray.txt')) throw StateError('boom $path');
          await (type == FileSystemEntityType.directory
              ? Directory(path).delete(recursive: true)
              : File(path).delete());
        },
      );

      expect(names(), ['a_stray.txt', _v]..sort(),
          reason: 'the two that failed stay, every other entry went');
      expect(r.failures, 2);
      expect(r.removed, 2);
      expect(reports, hasLength(1));
      final report = reports.single;
      expect(report.reason, 'progress_photo_file_sweep');
      expect(report.extra, {
        'decision': 'keep',
        'seen': '4',
        'removed': '2',
        'failed_directory': '1',
        'failed_file': '1',
        'error_types': 'FileSystemException,StateError',
        'os_error_codes': '13',
      });
      final text = '${report.error} ${report.extra}';
      for (final secret in [_u, _v, _w, temp.path, 'stray', 'Permission']) {
        expect(text, isNot(contains(secret)), reason: 'leaks <$secret>');
      }
    });

    test('an entry that vanished while it was being removed is done, not a '
        'failure', () async {
      await file('$_v/c.jpg');
      await file('stray.txt');
      final r = await sweepProgressPhotoFiles(
        root,
        const PhotoFileSweepAll(),
        removeEntry: (path, type) async {
          // The OS cleared it first; our own removal then fails.
          if (type == FileSystemEntityType.directory) {
            await Directory(path).delete(recursive: true);
          } else {
            await File(path).delete();
          }
          throw FileSystemException('gone', path);
        },
      );
      expect(names(), isEmpty);
      expect(r.failures, 0);
      expect(r.removed, 2);
      expect(reports, isEmpty);
    });

    test('a stale .tmp whose removal fails is counted; the sweep goes on',
        () async {
      final now = DateTime(2026, 12, 6, 12);
      for (final n in ['a.tmp', 'b.tmp']) {
        final f = await file('$_u/$n');
        await f.setLastModified(now.subtract(const Duration(hours: 1)));
      }
      await file('$_v/c.jpg');
      final r = await sweepProgressPhotoFiles(
        root,
        const PhotoFileSweepKeep(_u),
        now: () => now,
        removeEntry: (path, type) async {
          if (path.endsWith('a.tmp')) throw StateError('no');
          await (type == FileSystemEntityType.directory
              ? Directory(path).delete(recursive: true)
              : File(path).delete());
        },
      );
      expect(has('$_u/a.tmp'), isTrue);
      expect(has('$_u/b.tmp'), isFalse);
      expect(has(_v), isFalse);
      expect(r.failed, {'file': 1});
      expect(reports.single.extra!['decision'], 'keep');
    });
  });

  group('the queue', () {
    test('tasks run one after another, in order', () async {
      final queue = ProgressPhotoFileQueue();
      final gate = Completer<void>();
      final order = <String>[];
      final first = queue.run(() async {
        order.add('a:start');
        await gate.future;
        order.add('a:end');
      });
      final second = queue.run(() async => order.add('b'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(order, ['a:start'], reason: 'b waits for a');
      gate.complete();
      await first;
      await second;
      expect(order, ['a:start', 'a:end', 'b']);
    });

    test('a task that throws does not stop the next, and run() never throws',
        () async {
      final queue = ProgressPhotoFileQueue();
      var ran = false;
      await queue.run(() async => throw StateError('boom'));
      await queue.run(() => throw ArgumentError('sync boom'));
      await queue.run(() async => ran = true);
      expect(ran, isTrue);
    });

    test('a task that never finishes is abandoned after the bound: the next '
        'task still runs', () async {
      final queue =
          ProgressPhotoFileQueue(taskTimeout: const Duration(milliseconds: 80));
      final never = Completer<void>();
      var ran = false;
      unawaited(queue.run(() => never.future));
      await queue
          .run(() async => ran = true)
          .timeout(const Duration(seconds: 5));
      expect(ran, isTrue);
      never.complete();
    });

    test('pending completes when everything queued so far has run', () async {
      final queue = ProgressPhotoFileQueue();
      final gate = Completer<void>();
      var done = 0;
      unawaited(queue.run(() async {
        await gate.future;
        done++;
      }));
      unawaited(queue.run(() async => done++));
      var settled = false;
      final pending = queue.pending.then((_) => settled = true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(settled, isFalse);
      gate.complete();
      await pending;
      expect(done, 2);
    });
  });
}
