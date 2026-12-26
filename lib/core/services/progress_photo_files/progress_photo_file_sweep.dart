// Weight photo timeline, slice 1b PR 1 (docs/plans/weight-photo-device-wipe.md):
// the WIPE of on-device progress-photo files. Nothing in the app writes such a
// file yet; the cache that will (a later PR) is built only on top of this.
//
// The rule: photo files may exist on a device only for the user whose Supabase
// auth session is live on it. Whenever an auth event arrives (and once when
// Supabase has started) the live user id is read and every other user's
// directory under `<cache>/progress_photos` is removed; with nobody signed in,
// all of them. The AUTH session decides, not Hive and not a Riverpod provider.
//
// What protects a signed-in user's files at a cold start is WHERE this is
// attached (`SupabaseService._doInitialize`, after `Supabase.initialize` has
// restored the persisted session), not the `ready` input of the rule.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

import '../error_telemetry.dart';

/// The directory, under the application cache directory, that holds one
/// sub-directory per user (named by the lower-case user id).
const String kProgressPhotoFilesDir = 'progress_photos';

/// THE root of the on-device photo files. The sweep (attached in
/// `SupabaseService`) and the cache (`ProgressPhotoFileStore.instance`) both
/// use this one function: a second spelling of the path would let the cache
/// write where no sweep ever looks.
Future<Directory> progressPhotoFilesRoot() async => Directory(
    '${(await getApplicationCacheDirectory()).path}/$kProgressPhotoFilesDir');

/// A `.tmp` file directly inside the kept user's directory is removed only
/// when it is older than this (a live write is never touched).
const Duration kProgressPhotoStaleTmpAge = Duration(minutes: 10);

/// What a sweep does.
sealed class PhotoFileSweep {
  const PhotoFileSweep();
}

/// Nothing: Supabase has not started, so who is signed in is not known.
class PhotoFileSweepNone extends PhotoFileSweep {
  const PhotoFileSweepNone();
}

/// Nobody is signed in: no user's files may remain.
class PhotoFileSweepAll extends PhotoFileSweep {
  const PhotoFileSweepAll();
}

/// [owner] is signed in: every OTHER user's files go.
class PhotoFileSweepKeep extends PhotoFileSweep {
  const PhotoFileSweepKeep(this.owner);

  /// Lower-case user id.
  final String owner;
}

final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

/// Is [id] usable as a user's directory name exactly as it is: a UUID, already
/// lower-case (the only name the sweep keeps for that user)?
bool progressPhotoOwnerDirOk(String id) =>
    _uuid.hasMatch(id) && id == id.toLowerCase();

/// The one rule. A live uid that is not a UUID is never used as a directory
/// name: it reads as nobody.
PhotoFileSweep photoFileSweepFor(
    {required bool ready, required String? liveUid}) {
  if (!ready) return const PhotoFileSweepNone();
  if (liveUid == null || !_uuid.hasMatch(liveUid)) {
    return const PhotoFileSweepAll();
  }
  return PhotoFileSweepKeep(liveUid.toLowerCase());
}

/// Removes one entry of the photo directory. Injectable so a test can make a
/// removal fail (file permissions differ by environment).
typedef PhotoFileRemoveEntry = Future<void> Function(
    String path, FileSystemEntityType type);

Future<void> _removeEntry(String path, FileSystemEntityType type) async {
  switch (type) {
    case FileSystemEntityType.directory:
      await Directory(path).delete(recursive: true);
    case FileSystemEntityType.link:
      // The link itself, never what it points at.
      await Link(path).delete();
    default:
      await File(path).delete();
  }
}

/// What one sweep did; `failed` by class of entry.
class PhotoFileSweepResult {
  int seen = 0;
  int removed = 0;
  final Map<String, int> failed = {};
  final Set<String> errorTypes = {};
  final Set<int> osErrorCodes = {};

  int get failures => failed.values.fold(0, (a, b) => a + b);

  void _fail(String kind, Object error) {
    failed[kind] = (failed[kind] ?? 0) + 1;
    errorTypes.add(error.runtimeType.toString());
    if (error is FileSystemException && error.osError != null) {
      osErrorCodes.add(error.osError!.errorCode);
    }
  }
}

String _name(String path) {
  final cut = path.lastIndexOf(Platform.pathSeparator);
  return cut < 0 ? path : path.substring(cut + 1);
}

/// Applies [decision] to [root] (`<cache>/progress_photos`). Total: it never
/// throws. One entry that cannot be removed does not stop the others. The
/// root directory itself is never removed.
///
/// - none, or a root that is missing or not a directory: nothing.
/// - all: every entry of the root is removed.
/// - keep(U): every entry is removed except a real DIRECTORY named U
///   (compared lower-case); a file or a link named U goes too. Inside U's
///   directory only files ending `.tmp`, directly in it, older than
///   [kProgressPhotoStaleTmpAge].
Future<PhotoFileSweepResult> sweepProgressPhotoFiles(
  Directory root,
  PhotoFileSweep decision, {
  PhotoFileRemoveEntry removeEntry = _removeEntry,
  DateTime Function() now = DateTime.now,
}) async {
  final result = PhotoFileSweepResult();
  if (decision is PhotoFileSweepNone) return result;
  final keep = decision is PhotoFileSweepKeep ? decision.owner : null;
  try {
    if (FileSystemEntity.typeSync(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return result;
    }
    final entries = await root.list(followLinks: false).toList();
    for (final entry in entries) {
      final path = entry.path;
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) continue; // gone meanwhile
      result.seen++;
      if (keep != null &&
          type == FileSystemEntityType.directory &&
          _name(path).toLowerCase() == keep) {
        await _removeStaleTmp(Directory(path), result, removeEntry, now);
        continue;
      }
      await _remove(path, type, result, removeEntry);
    }
  } catch (e) {
    result._fail('listing', e);
  }
  _report(decision, result);
  return result;
}

Future<void> _remove(String path, FileSystemEntityType type,
    PhotoFileSweepResult result, PhotoFileRemoveEntry removeEntry) async {
  try {
    await removeEntry(path, type);
    result.removed++;
  } catch (e) {
    // Removed by someone else in the meantime (the OS clearing the cache):
    // done, not a failure.
    if (FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      result.removed++;
      return;
    }
    result._fail(
        type == FileSystemEntityType.directory
            ? 'directory'
            : type == FileSystemEntityType.link
                ? 'link'
                : 'file',
        e);
  }
}

Future<void> _removeStaleTmp(Directory owner, PhotoFileSweepResult result,
    PhotoFileRemoveEntry removeEntry, DateTime Function() now) async {
  try {
    final entries = await owner.list(followLinks: false).toList();
    for (final entry in entries) {
      final path = entry.path;
      if (!path.endsWith('.tmp')) continue;
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file) {
        continue;
      }
      final DateTime modified;
      try {
        modified = await File(path).lastModified();
      } catch (e) {
        result._fail('file', e); // age unknown: kept
        continue;
      }
      // A modified time in the future (the clock was set back) is not old.
      if (now().difference(modified) <= kProgressPhotoStaleTmpAge) continue;
      await _remove(path, FileSystemEntityType.file, result, removeEntry);
    }
  } catch (e) {
    result._fail('listing', e);
  }
}

/// One report per run that had a failure; never a path, a user id or a
/// file-system error's own text (it carries the path).
void _report(PhotoFileSweep decision, PhotoFileSweepResult result) {
  if (result.failures == 0) return;
  unawaited(ErrorTelemetry.recordNonFatal(
    StateError('progress photo sweep: ${result.failures} failed'),
    null,
    reason: 'progress_photo_file_sweep',
    extra: {
      'decision': decision is PhotoFileSweepKeep ? 'keep' : 'all',
      'seen': '${result.seen}',
      'removed': '${result.removed}',
      for (final e in result.failed.entries) 'failed_${e.key}': '${e.value}',
      'error_types': (result.errorTypes.toList()..sort()).join(','),
      'os_error_codes': (result.osErrorCodes.toList()..sort()).join(','),
    },
  ).catchError((Object _) {}));
}

/// One chain for everything that touches the photo directory: tasks run one
/// after another, and a task that throws does not stop the next. The cache
/// (a later PR) puts its writes and removals on the same queue.
class ProgressPhotoFileQueue {
  ProgressPhotoFileQueue({this.taskTimeout = const Duration(minutes: 2)});

  /// The longest the chain waits for ONE task. A file-system or plugin call
  /// that never answers must not hold every later sweep (a later sign-out
  /// would then never empty the files): after this the next task runs, and
  /// the stuck one is left to finish or not on its own.
  final Duration taskTimeout;

  static final ProgressPhotoFileQueue instance = ProgressPhotoFileQueue();

  Future<void> _tail = Future<void>.value();

  /// Completes when everything queued up to NOW has run.
  Future<void> get pending => _tail;

  Future<void> run(Future<void> Function() task) {
    final next = _tail.then((_) async {
      try {
        await task().timeout(taskTimeout);
      } catch (_) {
        // The task reports its own failures (and a task that ran out of
        // time is abandoned); the chain goes on.
      }
    });
    _tail = next;
    return next;
  }
}

/// Evaluates the rule now and on every auth event, and sweeps.
class ProgressPhotoFileSweepBinder {
  ProgressPhotoFileSweepBinder({
    required this.isReady,
    required this.liveUid,
    required this.root,
    ProgressPhotoFileQueue? queue,
    this.sweep = sweepProgressPhotoFiles,
  }) : queue = queue ?? ProgressPhotoFileQueue.instance;

  final bool Function() isReady;
  final String? Function() liveUid;
  final Future<Directory> Function() root;
  final ProgressPhotoFileQueue queue;
  final Future<PhotoFileSweepResult> Function(
      Directory root, PhotoFileSweep decision) sweep;

  /// An evaluation is queued and has NOT started. An event arriving then adds
  /// nothing: the queued one reads the live user when it runs.
  bool _queued = false;

  void evaluate() {
    if (_queued) return;
    _queued = true;
    queue.run(() async {
      // First statement: an event that arrives from here on queues a new
      // evaluation. The two reads below are synchronous and must stay so
      // (nothing can change between them).
      _queued = false;
      bool ready;
      String? uid;
      try {
        ready = isReady();
        uid = liveUid();
      } catch (_) {
        return; // unknown: not ready
      }
      final decision = photoFileSweepFor(ready: ready, liveUid: uid);
      if (decision is PhotoFileSweepNone) return;
      final Directory dir;
      try {
        dir = await root();
      } catch (e) {
        // No path_provider (a unit test) is expected; anything else means
        // nothing can be wiped on this device and must be visible.
        if (e.runtimeType.toString() != 'MissingPluginException') {
          unawaited(ErrorTelemetry.recordNonFatal(
            StateError('progress photo sweep: no root'),
            null,
            reason: 'progress_photo_file_sweep_root',
            extra: {'thrown_type': e.runtimeType.toString()},
          ).catchError((Object _) {}));
        }
        return;
      }
      await sweep(dir, decision);
    });
  }
}

/// Attaches the wipe to an auth-state stream: one evaluation at once, one per
/// event (the event's own session is never used: events are replayed to a late
/// subscriber and can be stale). A stream error (an offline token refresh)
/// evaluates nothing. Returns null on the web, where no files exist.
StreamSubscription<AuthState>? attachProgressPhotoFileSweep(
  Stream<AuthState> authStates, {
  required bool Function() isReady,
  required String? Function() liveUid,
  required Future<Directory> Function() root,
  ProgressPhotoFileQueue? queue,
  Future<PhotoFileSweepResult> Function(Directory root, PhotoFileSweep decision)
      sweep = sweepProgressPhotoFiles,
  bool isWeb = kIsWeb,
}) {
  if (isWeb) return null;
  final binder = ProgressPhotoFileSweepBinder(
      isReady: isReady, liveUid: liveUid, root: root, queue: queue, sweep: sweep);
  binder.evaluate();
  return authStates.listen(
    (_) => binder.evaluate(),
    onError: (Object _) {},
  );
}
