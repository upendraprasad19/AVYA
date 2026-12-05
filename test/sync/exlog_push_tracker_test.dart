// OI-538 Landing 4e-i-b1: the pure overlap / dirty / contested rules behind
// the cloud PR flag's follow-up pass (lib/core/services/sync/
// exlog_push_tracker.dart; plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b1" B1.2).

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_tracker.dart';

void main() {
  ExlogPushTracker fresh() => ExlogPushTracker();

  test('one pass alone owes nothing', () {
    final t = fresh();
    t.exit(t.enterPass());
    expect(t.dirty, isFalse);
    expect(t.takeFollowUp(byFollowUp: false), isNull);
  });

  test('two overlapping passes: a follow-up only once both exited', () {
    final t = fresh();
    final a = t.enterPass();
    final b = t.enterPass();
    expect(t.dirty, isTrue);
    t.exit(a);
    expect(t.takeFollowUp(byFollowUp: false), isNull, reason: 'b is still live');
    t.exit(b);
    expect(t.takeFollowUp(byFollowUp: false), isEmpty);
    expect(t.dirty, isFalse);
    expect(t.takeFollowUp(byFollowUp: false), isNull, reason: 'claimed once');
  });

  test('three overlapping entries: a count, not parity', () {
    final t = fresh();
    final ids = [t.enterRestore(), t.enterRestore(), t.enterPass()];
    t.exit(ids[0]);
    t.exit(ids[1]);
    expect(t.takeFollowUp(byFollowUp: false), isNull);
    t.exit(ids[2]);
    expect(t.takeFollowUp(byFollowUp: false), isNotNull);
  });

  test('a restore that touched a row owes a follow-up even alone', () {
    final t = fresh();
    final r = t.enterRestore();
    t.markDirty();
    expect(t.takeFollowUp(byFollowUp: false), isNull, reason: 'the restore is live');
    t.exit(r);
    expect(t.takeFollowUp(byFollowUp: false), isNotNull);
  });

  test('restoreActive and restoreSeq', () {
    final t = fresh();
    expect(t.restoreActive, isFalse);
    final seq0 = t.restoreSeq;
    final r = t.enterRestore();
    expect(t.restoreActive, isTrue);
    expect(t.restoreSeq, seq0 + 1);
    t.exit(r);
    expect(t.restoreActive, isFalse);
    expect(t.restoreSeq, seq0 + 1, reason: 'bumped on enter only');
  });

  test('an unclaimed debt stays for a later claim', () {
    final t = fresh();
    t.exit(t.enterRestore());
    t.markDirty();
    // The caller could not run a pass (simulation pause): no claim.
    t.exit(t.enterPass());
    expect(t.takeFollowUp(byFollowUp: false), isNotNull);
  });

  test('a pass that never exits blocks the follow-up (no stale exception)',
      () {
    final t = fresh();
    t.enterPass(); // a wedged upsert: never exits
    final r = t.enterRestore();
    t.markDirty();
    t.exit(r);
    expect(t.takeFollowUp(byFollowUp: false), isNull);
  });

  test('a follow-up that runs alone ends clean (termination)', () {
    final t = fresh();
    t.exit(t.enterRestore());
    t.markDirty();
    expect(t.takeFollowUp(byFollowUp: false), isNotNull);
    final f = t.enterPass(); // the follow-up, alone
    t.exit(f);
    expect(t.dirty, isFalse);
    expect(t.takeFollowUp(byFollowUp: false), isNull);
  });

  test('recontest puts keys back for the next follow-up', () {
    final t = fresh();
    final a = t.enterPass();
    final b = t.enterPass();
    t.notePushed('exlog_r');
    t.exit(a);
    t.exit(b);
    final first = t.takeFollowUp(byFollowUp: false);
    expect(first, {'exlog_r'});
    // The follow-up pass was skipped by a restore: it hands the keys back.
    final r = t.enterRestore();
    final f = t.enterPass();
    t.markDirty();
    t.recontest(first!);
    t.exit(f);
    t.exit(r);
    expect(t.takeFollowUp(byFollowUp: false), {'exlog_r'});
  });

  test('a contested-only debt: an ordinary exit claims it, a follow-up exit does not',
      () {
    final t = fresh();
    // A follow-up handed {R} failed before its loop: it hands R back.
    final f = t.enterPass(followUp: true);
    t.recontest(['exlog_r']);
    expect(t.exit(f), isTrue);
    expect(t.takeFollowUp(byFollowUp: true), isNull,
        reason: 'no self re-fire');
    // The next ordinary pass exits alone and claims R.
    final p = t.enterPass();
    expect(t.exit(p), isFalse);
    expect(t.takeFollowUp(byFollowUp: false), {'exlog_r'});
  });

  test('a follow-up exit still claims a real overlap (dirty)', () {
    final t = fresh();
    final f = t.enterPass(followUp: true);
    final p = t.enterPass();
    t.exit(p);
    t.exit(f);
    expect(t.takeFollowUp(byFollowUp: true), isNotNull);
  });

  test('contested: only keys pushed while another entry is live', () {
    final t = fresh();
    final a = t.enterPass();
    t.notePushed('exlog_alone');
    final b = t.enterPass();
    t.notePushed('exlog_shared');
    t.exit(b);
    t.notePushed('exlog_after');
    t.exit(a);
    expect(t.takeFollowUp(byFollowUp: false), {'exlog_shared'});
    expect(t.contested, isEmpty, reason: 'cleared by the claim');
  });

  test('an unknown or repeated exit is a no-op', () {
    final t = fresh();
    t.exit(42);
    final a = t.enterPass();
    t.exit(a);
    t.exit(a);
    expect(t.active, 0);
  });
}
