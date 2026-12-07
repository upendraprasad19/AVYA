// Weight photo timeline, slice 2b-i PR b (docs/plans/weight-photo-markers.md,
// 5.3): where the photo viewer gets a photo's bytes. This is the SEAM the
// on-device photo store (board slice 1b) plugs into: the viewer only knows
// [ProgressPhotoBytesSource].
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_store.dart';

import '../repositories/progress_photo_repository.dart';
import 'progress_photo_file_bytes.dart';

/// Gives the bytes of one of the signed-in user's progress photos, or null
/// (not this user's, not reachable, the account changed meanwhile).
abstract class ProgressPhotoBytesSource {
  /// [ownerAtStart] is the user the caller is showing photos FOR, read before
  /// its first await; [storagePath] is the row's `storage_path`.
  Future<Uint8List?> load(String ownerAtStart, String storagePath);

  /// Forget the bytes held for [storagePath], so the next [load] fetches them
  /// again (the viewer's RETRY after bytes that would not decode).
  void evict(String storagePath);
}

/// Is [storagePath] an object directly inside [owner]'s own folder: exactly
/// `'<owner>/<name>'` with a non-empty owner and a name that holds no further
/// `/` (so no `..` hop and no nested path)? The shape `capture` writes.
bool progressPhotoPathIsOwners(String owner, String storagePath) {
  if (owner.isEmpty || !storagePath.startsWith('$owner/')) return false;
  final name = storagePath.substring(owner.length + 1);
  return name.isNotEmpty && !name.contains('/');
}

/// The network source: the last [capacity] photos are kept in MEMORY only
/// (nothing is written to disk), a miss downloads the object.
///
/// **Owner rule.** A path that is not an object directly inside the owner's
/// folder ([progressPhotoPathIsOwners]) is refused with no download, and so is any call whose owner is not the open Hive
/// session's owner; the same is checked again when the bytes arrive, and a
/// late result is neither returned nor cached. One instance lives per auth
/// token ([progressPhotoBytesSourceProvider]) and is cleared when it changes.
class MemoryProgressPhotoBytes implements ProgressPhotoBytesSource {
  MemoryProgressPhotoBytes({
    Future<Uint8List?> Function(String path)? download,
    String? Function()? currentOwner,
    this.capacity = 8,
  })  : _download =
            download ?? ProgressPhotoRepository.instance.downloadObject,
        _currentOwner =
            currentOwner ?? (() => HiveUserSession.currentOwnerFullId);

  final Future<Uint8List?> Function(String path) _download;
  final String? Function() _currentOwner;

  /// The most photos held in memory.
  final int capacity;

  // Insertion order = least recently used first.
  final LinkedHashMap<String, Uint8List> _cache =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight = {};
  bool _cleared = false;

  @visibleForTesting
  List<String> get cachedPathsForTests => _cache.keys.toList();

  @visibleForTesting
  bool get isClearedForTests => _cleared;

  @override
  Future<Uint8List?> load(String ownerAtStart, String storagePath) {
    if (_cleared ||
        !progressPhotoPathIsOwners(ownerAtStart, storagePath) ||
        _currentOwner() != ownerAtStart) {
      return Future<Uint8List?>.value();
    }
    final hit = _cache.remove(storagePath);
    if (hit != null) {
      _cache[storagePath] = hit; // most recently used
      return Future<Uint8List?>.value(hit);
    }
    final running = _inFlight[storagePath];
    if (running != null) return running;
    final run = _fetch(ownerAtStart, storagePath);
    _inFlight[storagePath] = run;
    // Released on success AND on failure, so a retry downloads again.
    run.whenComplete(() {
      if (identical(_inFlight[storagePath], run)) {
        _inFlight.remove(storagePath);
      }
    });
    return run;
  }

  Future<Uint8List?> _fetch(String ownerAtStart, String storagePath) async {
    Uint8List? bytes;
    try {
      bytes = await _download(storagePath);
    } catch (_) {
      bytes = null;
    }
    if (bytes == null || bytes.isEmpty) return null;
    // The account may have changed while the download ran.
    if (_cleared || _currentOwner() != ownerAtStart) return null;
    _cache[storagePath] = bytes;
    while (_cache.length > capacity) {
      _cache.remove(_cache.keys.first);
    }
    return bytes;
  }

  @override
  void evict(String storagePath) {
    _cache.remove(storagePath);
  }

  /// Drops every photo and refuses every later call (the token changed).
  void clear() {
    _cleared = true;
    _cache.clear();
    _inFlight.clear();
  }
}

/// One [ProgressPhotoBytesSource] per auth token: a sign-out, a sign-in or an
/// account switch disposes the old one and clears its photos. It reads no
/// box (nothing to serve stale), so it has no anonymous early return.
final progressPhotoBytesSourceProvider =
    Provider<ProgressPhotoBytesSource>((ref) {
  ref.watch(authUserIdTokenProvider);
  final built = buildProgressPhotoBytesSource();
  ref.onDispose(built.clear);
  return built.source;
});

/// The source for this platform and how to clear it: on the web (or with the
/// device cache turned off) today's memory-only source, on a phone the same
/// source in front of the on-device cache (`progress_photo_file_bytes.dart`).
({ProgressPhotoBytesSource source, void Function() clear})
    buildProgressPhotoBytesSource({
  bool isWeb = kIsWeb,
  bool enabled = kProgressPhotoDeviceCacheEnabled,
  ProgressPhotoFileStore? store,
}) {
  if (isWeb || !enabled) {
    final memory = MemoryProgressPhotoBytes();
    return (source: memory, clear: memory.clear);
  }
  final file = FileProgressPhotoBytes(store: store);
  return (source: file, clear: file.clear);
}

/// The bytes of the photo at a `storage_path`, for the signed-in user (the
/// token IS the owner id whenever it is not anonymous). Null: not available.
final progressPhotoBytesProvider =
    FutureProvider.autoDispose.family<Uint8List?, String>((ref, storagePath) {
  final token = ref.watch(authUserIdTokenProvider);
  if (token == '<anon>') return null;
  return ref.watch(progressPhotoBytesSourceProvider).load(token, storagePath);
});
