// OI-674 writer -> reader contract (SoT `streak_freeze_server_settle`): the
// names the database function speaks are the names the device sends and reads,
// and what the device caches is what the streak chip and the walk read.
//
// Half 1 (behavioral): an answer adopted through the real writer is read back
// by the real readers. Half 2 (presence): the parameter and answer field names
// in the SQL file equal the literals in the device code. A rename on one side
// only would make every call fail (PGRST202) or adopt nothing.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/streak_freezes.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

/// A migration file of the settle function: `NNN_streak_settle.sql`, with an
/// optional letter after the number (`NNNa_`), in either path style.
bool isSettleMigrationPath(String path) =>
    RegExp(r'[/\\]\d{3}[a-z]?_streak_settle\.sql$').hasMatch(path);

String _sqlFile() {
  final applied = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => isSettleMigrationPath(f.path))
      .toList();
  final base = applied.isNotEmpty
      ? applied.first.readAsStringSync()
      : File('test/sql/streak_settle_draft.sql').readAsStringSync();
  return _withEffectiveInnerFunction(base);
}

/// The refund replay REPLACES `_settle_streak_freezes_at` in a later file
/// (`NNN_streak_settle_refund_replay.sql`, else its draft): the text read here
/// is migration 207 with that function's EFFECTIVE definition spliced in.
String _withEffectiveInnerFunction(String base) {
  const open = 'CREATE OR REPLACE FUNCTION public._settle_streak_freezes_at(';
  const close = r'$fn$;';
  final later = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'[/\\]\d{3}[a-z]?_streak_settle_refund_replay\.sql$')
          .hasMatch(f.path))
      .toList();
  final draft = File('test/sql/streak_refund_replay_draft.sql');
  final replay = later.isNotEmpty
      ? later.single.readAsStringSync()
      : (draft.existsSync() ? draft.readAsStringSync() : null);
  // Never fall back to migration 207's own body in silence: the refund step it
  // holds is not the effective one (test/contracts/streak_refund_replay_body_diff_test.dart
  // also fails when a migration redefines the function under another file name).
  if (replay == null) {
    throw StateError('no refund replay file: neither supabase/migrations/NNN_streak_settle_refund_replay.sql nor its draft');
  }
  String cut(String sql) {
    final i = sql.indexOf(open);
    return sql.substring(i, sql.indexOf(close, i) + close.length);
  }

  return base.replaceFirst(cut(base), cut(replay));
}

/// The source with comments blanked out (string literals kept), so a check
/// cannot be satisfied by a word in a comment.
String _stripComments(String src) {
  final out = StringBuffer();
  var i = 0;
  while (i < src.length) {
    final c = src[i];
    final next = i + 1 < src.length ? src[i + 1] : '';
    if (c == '/' && next == '/') {
      while (i < src.length && src[i] != '\n') {
        i++;
      }
    } else if (c == '/' && next == '*') {
      i += 2;
      while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/')) {
        i++;
      }
      i += 2;
    } else if (c == "'" || c == '"') {
      out.write(c);
      i++;
      while (i < src.length && src[i] != c) {
        if (src[i] == r'\' && i + 1 < src.length) {
          out.write(src[i]);
          i++;
        }
        out.write(src[i]);
        i++;
      }
      if (i < src.length) out.write(src[i]);
      i++;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

void main() {
  group('writer -> reader (behavioral)', () {
    late Directory dir;
    setUp(() async {
      dir = await setUpHiveForTests();
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      StreakSettle.instance.resetForTests();
      setTestClockTo(DateTime(2026, 12, 11, 10));
    });
    tearDown(() async {
      resetTestClock();
      StreakSettle.instance.resetForTests();
      HiveUserSession.debugCurrentUidResolverForTests = null;
      await tearDownHiveForTests(dir);
    });

    test('an adopted answer row is what the chip rule and the walk read', () async {
      await HiveService.instance.userBox.put('profile',
          {'id': 'A', 'onboarding_completed_at': '2026-11-01T10:00:00'});
      final box = HiveService.instance.workoutBox;
      await box.put('schedule_2026-12-09', {'type': 'PUSH', 'status': 'completed'});
      await box.put('schedule_2026-12-10', {'type': 'PUSH', 'status': 'pending'});
      await box.put('schedule_2026-12-11', {'type': 'PUSH', 'status': 'pending'});
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 0,
        'streak_freeze_used_dates': <String>[],
        'streak_freezes_last_refill': '2026-12-07',
      });
      expect(WorkoutRepository.instance.currentStreak(), 0);

      // The function's `row` object, exactly as it names its fields.
      final changed = StreakProgressService.instance.adoptServerRow(
        StreakProgressService.cloudRowOfSettleAnswer({
          'available': 2,
          'used_dates': ['2026-12-10'],
          'last_refill': '2026-12-07',
          'grant_done': true,
          'version': 61,
          'last_gap_reset': null,
        }),
        spentNow: 1,
      );
      expect(changed, true);

      final progress = UserRepository.instance.getProgress()!;
      expect(shownStreakFreezes(progress, isPro: true), 2);
      expect(UserRepository.instance.getFreezeLastRefill(), '2026-12-07');
      expect(progress['streak_freezes_first_pro_grant_done'], true);
      expect(progress['streak_progress_version'], 61);
      // The walk reads the adopted ledger: the covered day no longer breaks it.
      expect(WorkoutRepository.instance.currentStreak(), 1);
      expect(WorkoutRepository.instance.settleCandidates(), isEmpty);
      expect(StreakProgressService.instance.takeFreezeNotice(), isNotNull);
    });
  });

  group('SQL <-> device names (presence)', () {
    final sql = _sqlFile();
    final settle =
        _stripComments(File('lib/core/services/streak_settle.dart').readAsStringSync());
    final service = _stripComments(
        File('lib/core/services/streak_progress_service.dart').readAsStringSync());

    test('the migration matcher accepts NNN_ and NNNa_, both path styles, and nothing else', () {
      expect(isSettleMigrationPath('supabase/migrations/207_streak_settle.sql'), true);
      expect(isSettleMigrationPath('supabase/migrations/207a_streak_settle.sql'), true);
      expect(isSettleMigrationPath(r'supabase\migrations\207b_streak_settle.sql'), true);
      expect(isSettleMigrationPath('supabase/migrations/20_streak_settle.sql'), false);
      expect(isSettleMigrationPath('supabase/migrations/207ab_streak_settle.sql'), false);
      expect(isSettleMigrationPath('supabase/migrations/207_streak_settle_draft.sql'), false);
      expect(isSettleMigrationPath('supabase/migrations/207_other.sql'), false);
    });

    test('the three parameters', () {
      final sig = RegExp(
              r'FUNCTION public\.settle_streak_freezes\(\s*(\w+) date,\s*(\w+) jsonb,\s*(\w+) date DEFAULT NULL')
          .firstMatch(sql);
      expect(sig, isNotNull, reason: 'the public signature moved');
      for (var i = 1; i <= 3; i++) {
        expect(RegExp("'${sig!.group(i)}'\\s*:").hasMatch(settle), isTrue,
            reason: 'the device must send ${sig.group(i)} as a key of its params map');
      }
      expect(RegExp(r"\.rpc\(\s*'settle_streak_freezes'").hasMatch(settle), isTrue);
    });

    test('the text read here is the EFFECTIVE inner function (the refund replay), not migration 207\'s', () {
      expect(sql, contains('CONTINUE WHEN v_d < v_monday - 7;'));
      expect('CREATE OR REPLACE FUNCTION public._settle_streak_freezes_at('.allMatches(sql).length, 1);
    });

    test('a candidate is {d, local_newer}', () {
      expect(sql, contains("e.value ->> 'd'"));
      expect(sql, contains("e.value -> 'local_newer'"));
      expect(settle, contains("'d': date, 'local_newer': localNewer"));
    });

    test('the answer fields the device reads are fields the function returns', () {
      for (final k in ['status', 'row', 'verdicts', 'spent_now', 'refunded_now', 'completions', 'server_ist_date']) {
        expect(sql, contains("'$k',"), reason: 'the function must return $k');
        expect(settle, contains("answer['$k']"), reason: 'the device must read $k');
      }
      for (final k in ['available', 'used_dates', 'last_refill', 'grant_done', 'version']) {
        expect(sql, contains("'$k',"), reason: 'row.$k');
        expect(service, contains("row['$k']"), reason: 'cloudRowOfSettleAnswer reads row.$k');
      }
      expect(sql, contains("'last_gap_reset',"));
      expect(settle, contains("row['last_gap_reset']"));
      for (final k in ['scheduled_date', 'completed_at', 'duration_seconds', 'workout_name']) {
        expect(sql, contains("'$k',"), reason: 'a completion carries $k');
      }
    });

    test('every status and verdict the device branches on is one the function can answer', () {
      // Each branch is the comparison the device makes on `status` / `e.value`.
      for (final v in ['disabled', 'clock_mismatch']) {
        expect(sql, contains("'status', '$v'"));
        expect(RegExp("status\\s*==\\s*'$v'").hasMatch(settle), isTrue,
            reason: 'the device must branch on status == $v');
      }
      expect(sql, contains("'status', 'ok'"));
      expect(RegExp(r"status\s*!=\s*'ok'").hasMatch(settle), isTrue,
          reason: 'anything but ok is a failure on the device');
      for (final v in ['not_workout', 'unknown', 'after_unknown']) {
        expect(sql, contains("'$v'"));
        expect(RegExp("e\\.value\\s*==\\s*'$v'").hasMatch(settle), isTrue,
            reason: 'the device must branch on the verdict $v');
      }
    });
  });
}
