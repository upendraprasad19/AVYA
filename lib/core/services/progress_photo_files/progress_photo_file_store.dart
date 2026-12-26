// Weight photo timeline, slice 1b PR 2 (docs/plans/weight-photo-device-cache.md):
// the on-device CACHE of progress photos, the only writer of files under
// `<cache>/progress_photos`. A file here is only ever a faster copy of an
// object in the user's own Storage folder: every miss and every failure falls
// through to the network, and the sweep (`progress_photo_file_sweep.dart`)
// removes every file that is not the live user's.
//
// WHO: a call acts only while BOTH the open Hive session's owner AND the live
// auth user are the owner it was called for. WHERE:
// `<root>/<owner>/<name>`, owner a lower-case UUID, name a plain file name.
// Writes, removals and prunes run on the sweep's queue; a read waits for what
// is queued (bounded) and then reads directly.
//
// Every public method is TOTAL: it never throws and its future never
// completes with an error.
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../error_telemetry.dart';
import '../hive_user_session.dart';
import 'progress_photo_file_sweep.dart';

/// The one-line revert: false builds today's memory-only source and turns
/// every store call of the app off. A compile-time constant, not a flag.
const bool kProgressPhotoDeviceCacheEnabled = true;

/// The longest a read waits for queued writes, removals and sweeps.
const Duration kProgressPhotoReadWait = Duration(seconds: 2);

/// The longest one write task may take before the queue moves on.
const Duration kProgressPhotoWriteTimeout = Duration(seconds: 30);

/// The most bytes one user's directory holds; the least recently shown files
/// go first.
const int kProgressPhotoCacheMaxBytes = 200 * 1024 * 1024;

/// The most writes enqueued and not yet finished; a further write is dropped.
const int kProgressPhotoMaxWaitingWrites = 4;

/// The most names remembered as deleted by the user.
const int kProgressPhotoForgottenMax = 1000;

final RegExp _nameRule = RegExp(r'^[A-Za-z0-9._-]{1,200}$');

/// May [name] be a file directly inside a user's directory?
bool progressPhotoFileNameOk(String name) =>
    _nameRule.hasMatch(name) &&
    name != '.' &&
    name != '..' &&
    !name.endsWith('.tmp');

class ProgressPhotoFileStore {
  ProgressPhotoFileStore({
    required Future<Directory> Function() root,
    required String? Function() liveUid,
    required String? Function() hiveOwner,
    ProgressPhotoFileQueue? queue,
    DateTime Function() now = DateTime.now,
    this.readWait = kProgressPhotoReadWait,
    this.writeTimeout = kProgressPhotoWriteTimeout,
    this.maxBytes = kProgressPhotoCacheMaxBytes,
    this.forgottenMax = kProgressPhotoForgottenMax,
  })  : _root = root,
        _liveUid = liveUid,
        _hiveOwner = hiveOwner,
        _now = now,
        queue = queue ?? ProgressPhotoFileQueue.instance;

  /// The app's store: the SAME root and queue as the sweep, the same live
  /// user read as its binder.
  static final ProgressPhotoFileStore instance = ProgressPhotoFileStore(
    root: progressPhotoFilesRoot,
    liveUid: () => Supabase.instance.client.auth.currentUser?.id,
    hiveOwner: () => HiveUserSession.currentOwnerFullId,
  );

  final Future<Directory> Function() _root;
  final String? Function() _liveUid;
  final String? Function() _hiveOwner;
  final DateTime Function() _now;
  final ProgressPhotoFileQueue queue;
  final Duration readWait;
  final Duration writeTimeout;
  final int maxBytes;
  final int forgottenMax;

  // Insertion order = oldest first.
  final LinkedHashSet<String> _forgotten = LinkedHashSet<String>();
  int _waitingWrites = 0;
  int _tmpCounter = 0;
  bool _writeFailureReported = false;

  /// Test seams: awaited between a write's rename and its second owner check,
  /// and between a read's file read and its second owner check.
  @visibleForTesting
  Future<void> Function()? debugAfterRenameForTests;
  /// Awaited just before the temp file is written (a slow disk).
  @visibleForTesting
  Future<void> Function()? debugBeforeWriteForTests;
  @visibleForTesting
  Future<void> Function()? debugAfterReadForTests;

  static Future<void> _done() => Future<void>.value();

  bool _valid(String owner, String name) =>
      progressPhotoOwnerDirOk(owner) && progressPhotoFileNameOk(name);

  /// The owner rule; an input that throws reads as "not the owner".
  bool _owns(String owner) {
    try {
      return _hiveOwner() == owner && _liveUid() == owner;
    } catch (_) {
      return false;
    }
  }

  static bool _isPlainFile(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.file;

  /// The owner's directory, only when it is a real directory (never a link).
  Future<Directory?> _ownerDir(String owner, {bool create = false}) async {
    final dir = Directory('${(await _root()).path}/$owner');
    if (create) await dir.create(recursive: true);
    return FileSystemEntity.typeSync(dir.path, followLinks: false) ==
            FileSystemEntityType.directory
        ? dir
        : null;
  }

  /// The cached bytes of [owner]'s photo [name], or null (not cached, not
  /// this user's now, or the queue did not drain within [readWait]).
  Future<Uint8List?> read(String owner, String name) async {
    try {
      // Taken before the first await: a removal queued just before this call
      // (the viewer's RETRY) is waited for.
      final pending = queue.pending;
      if (!_valid(owner, name)) return null;
      var waitedOut = false;
      await pending.timeout(readWait, onTimeout: () {
        waitedOut = true;
      });
      if (waitedOut) return null;
      if (!_owns(owner)) return null;
      final dir = await _ownerDir(owner);
      if (dir == null) return null;
      final path = '${dir.path}/$name';
      if (!_isPlainFile(path)) return null;
      final bytes = await File(path).readAsBytes();
      final hook = debugAfterReadForTests;
      if (hook != null) await hook();
      if (bytes.isEmpty || !_owns(owner)) return null;
      try {
        // For the cap: the least recently shown file goes first.
        await File(path).setLastModified(_now());
      } catch (_) {
        // Removed meanwhile: nothing to mark, and nothing is created.
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Caches [bytes] as [owner]'s photo [name]. Dropped silently when the
  /// names are not valid, too many writes are waiting, the user deleted this
  /// photo, or [owner] is not the user of this device when the write runs.
  Future<void> write(String owner, String name, Uint8List bytes) {
    try {
      if (!_valid(owner, name) || bytes.isEmpty) return _done();
      if (_waitingWrites >= kProgressPhotoMaxWaitingWrites) return _done();
      _waitingWrites++;
      return queue.run(() async {
        try {
          await _writeTask(owner, name, bytes).timeout(writeTimeout);
        } catch (e) {
          _reportWriteFailure(e);
        } finally {
          _waitingWrites--;
        }
      });
    } catch (_) {
      return _done();
    }
  }

  Future<void> _writeTask(String owner, String name, Uint8List bytes) async {
    final key = '$owner/$name';
    // Judged when the write RUNS: a delete that arrived while it waited wins.
    if (_forgotten.contains(key) || !_owns(owner)) return;
    final dir = await _ownerDir(owner, create: true);
    if (dir == null) return;
    final file = File('${dir.path}/$name');
    final tmp = File('${dir.path}/$name.${_tmpCounter++}.tmp');
    final stall = debugBeforeWriteForTests;
    if (stall != null) await stall();
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      try {
        if (_isPlainFile(tmp.path)) tmp.deleteSync();
      } catch (_) {
        // The sweep removes a stale temp file.
      }
      rethrow;
    }
    final hook = debugAfterRenameForTests;
    if (hook != null) await hook();
    // The forgotten set again: a write that outlived [writeTimeout] is not
    // cancelled, so a `forget` queued behind it may already have run (and
    // found nothing to remove) before this rename.
    if (!_owns(owner) || _forgotten.contains(key)) {
      if (_isPlainFile(file.path)) await file.delete();
      return;
    }
    await _trimToCap(dir, justWritten: name);
  }

  Future<void> _trimToCap(Directory dir, {required String justWritten}) async {
    final List<({String path, int size, DateTime modified})> files = [];
    var total = 0;
    try {
      final entries = await dir.list(followLinks: false).toList();
      for (final e in entries) {
        if (e.path.endsWith('.tmp') || !_isPlainFile(e.path)) continue;
        final stat = await FileStat.stat(e.path);
        files.add((path: e.path, size: stat.size, modified: stat.modified));
        total += stat.size;
      }
    } catch (_) {
      return; // could not list: no trimming this time
    }
    if (total <= maxBytes) return;
    files.sort((a, b) => a.modified.compareTo(b.modified));
    final keep = '${dir.path}/$justWritten';
    for (final f in files) {
      if (total <= maxBytes) break;
      if (f.path == keep) continue;
      try {
        await File(f.path).delete();
        total -= f.size;
      } catch (_) {
        // Left for the next write's trim.
      }
    }
  }

  /// Removes the cached copy so the next write may replace it (the viewer's
  /// RETRY after bytes that would not decode).
  Future<void> remove(String owner, String name) {
    try {
      if (!_valid(owner, name)) return _done();
      return queue.run(() => _removeTask(owner, name));
    } catch (_) {
      return _done();
    }
  }

  /// The user DELETED this photo: removes the cached copy and refuses every
  /// later write of the name (a download still in flight must not bring the
  /// file back). Object names carry their capture time and are never reused.
  /// The names are remembered for this app run only, the newest
  /// [forgottenMax]; that covers a download in flight, which is all it is for.
  Future<void> forget(String owner, String name) {
    try {
      if (!_valid(owner, name)) return _done();
      final key = '$owner/$name';
      _forgotten
        ..remove(key)
        ..add(key);
      while (_forgotten.length > forgottenMax) {
        _forgotten.remove(_forgotten.first);
      }
      return queue.run(() => _removeTask(owner, name));
    } catch (_) {
      return _done();
    }
  }

  Future<void> _removeTask(String owner, String name) async {
    final dir = await _ownerDir(owner);
    if (dir == null) return;
    final path = '${dir.path}/$name';
    if (_isPlainFile(path)) await File(path).delete();
  }

  /// Removes [owner]'s cached photos whose name is not in [keepNames]
  /// (photos deleted on another device). Temp files are the sweep's.
  Future<void> prune(String owner, Set<String> keepNames) {
    try {
      if (!progressPhotoOwnerDirOk(owner)) return _done();
      final keep = Set<String>.of(keepNames);
      return queue.run(() async {
        final dir = await _ownerDir(owner);
        if (dir == null) return;
        final entries = await dir.list(followLinks: false).toList();
        for (final e in entries) {
          final path = e.path;
          if (path.endsWith('.tmp') || !_isPlainFile(path)) continue;
          final name = path.substring(dir.path.length + 1);
          if (keep.contains(name)) continue;
          try {
            await File(path).delete();
          } catch (_) {
            // One file that will not go does not stop the others.
          }
        }
      });
    } catch (_) {
      return _done();
    }
  }

  /// The first write failure of a process, once, with no path, name or user
  /// id (a file-system error's own text carries the path).
  void _reportWriteFailure(Object error) {
    if (_writeFailureReported) return;
    // No path_provider in a unit test: expected, not a device problem.
    if (error.runtimeType.toString() == 'MissingPluginException') return;
    _writeFailureReported = true;
    unawaited(ErrorTelemetry.recordNonFatal(
      StateError('progress photo cache write failed'),
      null,
      reason: 'progress_photo_file_write',
      extra: {
        'thrown_type': error.runtimeType.toString(),
        if (error is FileSystemException && error.osError != null)
          'os_error_code': '${error.osError!.errorCode}',
      },
    ).catchError((Object _) {}));
  }
}
