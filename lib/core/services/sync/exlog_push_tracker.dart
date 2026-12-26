// OI-538 Landing 4e-i-b1: convergence of the cloud PR flag without locks
// (plan docs/plans/2026-12-01-coach-parity-l4.md "4e-i-b1", B1.2).
//
// Every exercise-log push pass and every restore row loop enters and exits a
// tracker. Nothing ever waits for anything:
// - a pass that meets a live restore loop (or a restore that entered since its
//   snapshot) SKIPS and marks the tracker dirty;
// - overlap of any two entries, or a restore that wrote a row (a put or a
//   re-key; a local row that won writes nothing), marks it
//   dirty;
// - a key pushed while another entry is live is CONTESTED: the follow-up
//   force-pushes it (`SyncSkipIndex.forcePushKeys`), so a stale pass that
//   committed last cannot make the follow-up skip it;
// - when the last live entry exits a dirty tracker, the caller runs one more
//   exercise-log pass from the box as it then is. Nothing live means nothing:
//   a wedged pass delays the follow-up until it exits (a 60 s "stale pass"
//   exception spawned follow-up after follow-up; round 6 E1).
//
// Pure: no Hive, no SyncService. One tracker per
// signed-in user: SyncService replaces it on a user change, and work that
// started under the old tracker only ever exits that one.

enum ExlogEntryKind { pass, followUp, restore }

/// An ON exercise-log push pass lets the event loop run once every this many
/// rows (round 10 cost fold, seat M F1).
const int kExlogPushYieldEvery = 25;

/// The overlap / dirty state of one user's exercise-log push work.
class ExlogPushTracker {
  final Map<int, ExlogEntryKind> _live = {};
  int _nextId = 0;
  int _restoreSeq = 0;
  bool _dirty = false;
  final Set<String> _contested = {};

  /// Entries (passes and restore row loops) currently inside.
  int get active => _live.length;

  /// Whether a follow-up pass is owed.
  bool get dirty => _dirty;

  /// Bumped on every restore enter.
  int get restoreSeq => _restoreSeq;

  /// Whether any restore row loop is inside.
  bool get restoreActive =>
      _live.values.any((k) => k == ExlogEntryKind.restore);

  /// Keys pushed while another entry was live (a copy).
  Set<String> get contested => Set.of(_contested);

  int _enter(ExlogEntryKind kind) {
    if (_live.isNotEmpty) _dirty = true;
    final id = _nextId++;
    _live[id] = kind;
    return id;
  }

  /// A push pass starts ([followUp]: the follow-up pass this tracker asked
  /// for). Returns its id for [exit].
  int enterPass({bool followUp = false}) =>
      _enter(followUp ? ExlogEntryKind.followUp : ExlogEntryKind.pass);

  /// A restore row loop starts. Returns its id for [exit].
  int enterRestore() {
    _restoreSeq++;
    return _enter(ExlogEntryKind.restore);
  }

  /// A follow-up is owed (a restore touched a row, or a pass skipped or
  /// stopped because of a restore).
  void markDirty() {
    _dirty = true;
  }

  /// A pass pushed [key]. Contested when another entry is live.
  void notePushed(String key) {
    if (_live.length > 1) _contested.add(key);
  }

  /// Puts [keys] back into the contested set: a follow-up pass that was
  /// handed them as force-pushes did not finish its loop. A set union, so
  /// idempotent. It does NOT set [dirty]: the next ordinary exit claims the
  /// keys, a follow-up's own exit never does (no self re-fire).
  void recontest(Iterable<String> keys) {
    _contested.addAll(keys);
  }

  /// An entry ends. An unknown or already-exited id is a no-op. Returns
  /// whether the entry was a follow-up pass.
  bool exit(int id) => _live.remove(id) == ExlogEntryKind.followUp;

  /// Claims the owed follow-up: returns the contested keys (possibly empty)
  /// and clears them and [dirty], when NOTHING is live and a debt exists.
  /// After an ordinary exit the debt is [dirty] or any contested key; after a
  /// follow-up's own exit ([byFollowUp]) it is [dirty] only, so a follow-up
  /// that keeps failing cannot re-fire itself. Otherwise null. A caller that
  /// cannot run a pass right now does NOT call this, so the debt stays.
  Set<String>? takeFollowUp({required bool byFollowUp}) {
    if (_live.isNotEmpty) return null;
    final owed = _dirty || (!byFollowUp && _contested.isNotEmpty);
    if (!owed) return null;
    _dirty = false;
    final out = Set.of(_contested);
    _contested.clear();
    return out;
  }
}

/// The live exercise-log push state of the app, held statically so the test
/// teardown helpers can wait for it WITHOUT constructing `SyncService` (its
/// constructor attaches listeners and registers a user-change callback; round
/// 8 J1). `SyncService` reads and replaces [tracker]; this file stays pure (no
/// imports).
class ExlogPushState {
  ExlogPushState._();

  /// The current user's tracker. `SyncService._onUserChanged` replaces it as
  /// its FIRST statement.
  static ExlogPushTracker tracker = ExlogPushTracker();

  /// Follow-up passes fired and not yet finished.
  static final List<Future<void>> followUps = <Future<void>>[];

  /// Test seams (production leaves them null). Awaited where called: after a
  /// pushed row and before the next row's checks (never before the first or
  /// after the last row), and once right after a restore entered.
  static Future<void> Function()? debugBetweenRowsHook;
  static Future<void> Function()? debugRestoreEnteredHook;

  /// Replaces the pause between the rule's name groups in an ON push pass
  /// (round 10 cost fold): a test lands a restore, an edit or a delete in the
  /// window between the snapshot and the first row.
  static Future<void> Function()? debugRulePauseHook;

  /// Awaited first inside a follow-up pass's try, before its session await
  /// (B-pass seat A F1): a test makes the follow-up throw before its pass.
  static Future<void> Function()? debugFollowUpStartHook;

  /// Snapshots taken by ON push passes (a test reads it to see whether a pass
  /// got past the restore skip).
  static int debugSnapshotCount = 0;

  /// Follow-up passes fired (claimed) since the last reset.
  static int debugFollowUpCount = 0;

  /// A fresh user: a new tracker (old work exits only the object it entered).
  static void replaceTracker() {
    tracker = ExlogPushTracker();
  }

  /// Waits until no follow-up is pending and the tracker has no live entry,
  /// or [timeout] passes. Returns at once (no timer, no await) when there is
  /// nothing to wait for, so it is safe in any teardown, FakeAsync included.
  static Future<void> debugAwaitExlogFollowUpsIfCreated(
      {Duration timeout = const Duration(seconds: 1)}) {
    if (followUps.isEmpty && tracker.active == 0) return Future.value();
    return _awaitIdle(timeout);
  }

  static Future<void> _awaitIdle(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (followUps.isEmpty && tracker.active == 0) return;
      if (followUps.isNotEmpty) {
        try {
          await Future.wait(List.of(followUps))
              .timeout(deadline.difference(DateTime.now()));
        } catch (_) {}
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
  }

  /// Test reset: a fresh tracker, no follow-ups, no hooks, counters zero.
  static void debugReset() {
    tracker = ExlogPushTracker();
    followUps.clear();
    debugBetweenRowsHook = null;
    debugRestoreEnteredHook = null;
    debugRulePauseHook = null;
    debugFollowUpStartHook = null;
    debugSnapshotCount = 0;
    debugFollowUpCount = 0;
  }
}
