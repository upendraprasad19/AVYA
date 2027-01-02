import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'hive_service.dart';
import 'sync_flags.dart';

/// A push that waits for the writes to stop (scale phase 2b, plan
/// `docs/plans/scale2b-delayed-push.md`): [run] is called [idle] after the last
/// [arm], and [cap] after the first at the latest.
class DelayedPush {
  DelayedPush({required this.idle, required this.cap, required this.run});

  final Duration idle;
  final Duration cap;
  final void Function() run;

  /// Tests with real storage cannot wait half a minute. 1 in production.
  @visibleForTesting
  static double debugScale = 1;

  Timer? _idleTimer;
  Timer? _capTimer;

  bool get isArmed => _capTimer != null;

  void arm() {
    _idleTimer?.cancel();
    _idleTimer = Timer(idle * debugScale, _fire);
    _capTimer ??= Timer(cap * debugScale, _fire);
  }

  void cancel() {
    _idleTimer?.cancel();
    _capTimer?.cancel();
    _idleTimer = _capTimer = null;
  }

  void _fire() {
    cancel();
    run();
  }
}

/// The pushes whose rows a restore could overwrite.
enum UnsentKind {
  workout('push_owed_workout'),
  nutrition('push_owed_nutrition');

  const UnsentKind(this.key);

  /// In the account's own `userBox`: a sign-out wipes it with the rows, another
  /// account never sees it. NOT beside the rows: some thirty places read every
  /// entry of workoutBox and nutritionBox and expect rows.
  final String key;

  static Box<dynamic> get _box => HiveService.instance.userBox;
}

/// What a restore remembers from the moment BEFORE it fetches.
@immutable
class UnsentMark {
  const UnsentMark._(this._seq, this._owed);
  final int _seq;
  final Set<UnsentKind> _owed;
}

/// Which local rows the cloud has not confirmed yet. A restore must leave those
/// alone: the cloud copy it holds is older than the edit.
class UnsentPushes {
  const UnsentPushes._();

  /// A push that never succeeds would keep the restore away for ever. After this
  /// long the cloud wins again (as `SchedUnpushedSwaps`).
  static const Duration maxAge = Duration(days: 14);

  static int _seq = 0;
  static final Map<UnsentKind, int> _lastWrite = {};

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// A row of [kind] was written and is not in the cloud.
  static void note(UnsentKind kind) {
    _lastWrite[kind] = ++_seq;
    try {
      if (!isOwed(kind)) {
        final box = UnsentKind._box;
        final at = clock().millisecondsSinceEpoch;
        // In the root zone: nobody waits for this write, so it must finish
        // whatever the caller's zone does. In a widget test's fake clock it
        // never did, and closing the box then waited for ever.
        Zone.root.run(
            () => unawaited(box.put(kind.key, at).catchError((Object _) {})));
      }
    } catch (_) {} // the box is closed: nobody is signed in
  }

  static bool isOwed(UnsentKind kind) {
    if (!SyncFlags.syncPushDelayEnabled) return false;
    try {
      final since = UnsentKind._box.get(kind.key);
      if (since is! int) return false;
      final age = clock().millisecondsSinceEpoch - since;
      return age < maxAge.inMilliseconds;
    } catch (_) {
      return false;
    }
  }

  static bool get anyOwed => UnsentKind.values.any(isOwed);

  /// Taken before a push reads the rows; hand it to [confirm].
  static int lastWriteOf(UnsentKind kind) => _lastWrite[kind] ?? 0;

  /// Everything up to [lastWrite] is in the cloud. A write since then keeps the
  /// mark.
  static Future<void> confirm(UnsentKind kind, int lastWrite) async {
    if (lastWriteOf(kind) != lastWrite) return;
    try {
      await UnsentKind._box.delete(kind.key);
    } catch (_) {}
  }

  /// A restore takes this BEFORE it fetches.
  static UnsentMark fetchMark() => UnsentMark._(_seq, {
        for (final k in UnsentKind.values)
          if (isOwed(k)) k,
      });

  /// Whether local rows of [kind] may be newer than what was fetched after
  /// [mark]: unsent then, or written since.
  static bool protects(UnsentKind kind, UnsentMark mark) =>
      SyncFlags.syncPushDelayEnabled &&
      (mark._owed.contains(kind) || lastWriteOf(kind) > mark._seq);
}
