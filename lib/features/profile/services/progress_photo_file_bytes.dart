// Weight photo timeline, slice 1b PR 2 (docs/plans/weight-photo-device-cache.md):
// the photo viewer's bytes source on a phone. It is the memory source,
// UNCHANGED (its path rule, its Hive-owner checks before and after, its one
// download per path, its `clear`), whose "download" first looks in the
// on-device cache and only then asks the network, caching what it got.
//
// Also here: the two calls the photo repository makes into the cache (a
// deleted photo, a refreshed list).
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_store.dart';

import '../repositories/progress_photo_repository.dart';
import 'progress_photo_bytes.dart';
import 'progress_photo_index.dart';

/// `'<owner>/<name>'` split at its one separator, or null.
({String owner, String name})? _ownerAndName(String storagePath) {
  final cut = storagePath.indexOf('/');
  if (cut <= 0 || cut == storagePath.length - 1) return null;
  return (
    owner: storagePath.substring(0, cut),
    name: storagePath.substring(cut + 1),
  );
}

/// Fire and forget, with a sink: the cache is never an error to its caller,
/// and the caller does not rely on the store being total.
void _quietly(Future<void> Function() call) {
  unawaited(Future<void>.sync(call).catchError((Object _) {}));
}

class FileProgressPhotoBytes implements ProgressPhotoBytesSource {
  FileProgressPhotoBytes({
    ProgressPhotoFileStore? store,
    Future<Uint8List?> Function(String path)? download,
    String? Function()? currentOwner,
    int capacity = 8,
  })  : _store = store ?? ProgressPhotoFileStore.instance,
        _network =
            download ?? ProgressPhotoRepository.instance.downloadObject {
    _memory = MemoryProgressPhotoBytes(
      download: _fileThenNetwork,
      currentOwner: currentOwner,
      capacity: capacity,
    );
  }

  final ProgressPhotoFileStore _store;
  final Future<Uint8List?> Function(String path) _network;
  late final MemoryProgressPhotoBytes _memory;
  bool _cleared = false;

  @visibleForTesting
  bool get isClearedForTests => _cleared;

  @override
  Future<Uint8List?> load(String ownerAtStart, String storagePath) =>
      _memory.load(ownerAtStart, storagePath);

  /// Called by the memory source only for a path that already passed its
  /// path rule and owner check. NOT `async`: the cache read must start (and
  /// take the queue's pending work) before anything is awaited, so a removal
  /// queued just before this call is waited for.
  Future<Uint8List?> _fileThenNetwork(String storagePath) {
    final at = _ownerAndName(storagePath);
    if (at == null) return _network(storagePath);
    return _store.read(at.owner, at.name).then((hit) async {
      if (hit != null) return hit;
      final bytes = await _network(storagePath);
      if (bytes != null && bytes.isNotEmpty && !_cleared) {
        _quietly(() => _store.write(at.owner, at.name, bytes));
      }
      return bytes;
    });
  }

  @override
  void evict(String storagePath) {
    _memory.evict(storagePath);
    final at = _ownerAndName(storagePath);
    if (at != null) _quietly(() => _store.remove(at.owner, at.name));
  }

  /// Drops every photo held in memory and refuses every later call (the
  /// token changed); a download that finishes later caches nothing.
  void clear() {
    _cleared = true;
    _memory.clear();
  }
}

/// The object names of [rows] that sit directly in [owner]'s folder.
Set<String> progressPhotoNamesOf(
    String owner, List<Map<String, dynamic>> rows) {
  final names = <String>{};
  for (final r in rows) {
    final path = r['storage_path'];
    if (path is! String || !progressPhotoPathIsOwners(owner, path)) continue;
    names.add(path.substring(owner.length + 1));
  }
  return names;
}

/// The `storage_path` the local index holds for photo [id], or null.
String? indexedPhotoPathOf(List<Map<String, dynamic>> indexRows, String id) {
  for (final r in indexRows) {
    if (r['id'] != id) continue;
    final path = r['storage_path'];
    return path is String && path.isNotEmpty ? path : null;
  }
  return null;
}

/// The user deleted the photo at [storagePath]: its cached copy goes and may
/// not come back. Called right after the row was removed on the server,
/// whatever the local index said.
void forgetDeletedPhotoCopy(
  String userId,
  String storagePath, {
  ProgressPhotoFileStore? store,
  bool isWeb = kIsWeb,
  bool enabled = kProgressPhotoDeviceCacheEnabled,
}) {
  if (isWeb || !enabled) return;
  if (!progressPhotoPathIsOwners(userId, storagePath)) return;
  final name = storagePath.substring(userId.length + 1);
  final s = store ?? ProgressPhotoFileStore.instance;
  _quietly(() => s.forget(userId, name));
}

/// A refresh of the photo list was APPLIED to the index: cached copies of
/// photos no longer in it (deleted on another device) go. Nothing is pruned
/// for a refresh that was not applied, an empty list (an expired token can
/// answer 200 with no rows) or a full page (the list may be cut short).
void pruneAfterRefresh(
  String owner,
  List<Map<String, dynamic>> rows,
  bool applied, {
  ProgressPhotoFileStore? store,
  bool isWeb = kIsWeb,
  bool enabled = kProgressPhotoDeviceCacheEnabled,
}) {
  if (isWeb || !enabled) return;
  if (!applied || rows.isEmpty || rows.length >= ProgressPhotoIndex.maxRows) {
    return;
  }
  final names = progressPhotoNamesOf(owner, rows);
  final s = store ?? ProgressPhotoFileStore.instance;
  _quietly(() => s.prune(owner, names));
}
