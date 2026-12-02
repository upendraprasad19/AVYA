@Timeout(Duration(minutes: 2))
library;

// OI-559 — the re-send queue on its own: a real Hive box, a fake token refresh
// and a fake post. Plan: docs/plans/oi559-error-resend.md, section 4.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/sync/telemetry_resend_queue.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

const _key = 'pending_telemetry_failures';
const _a = 'user-a';
const _b = 'user-b';
const _inserted = {'ok': true, 'priority_lane': 'low'};

// Built from code units: these characters must not appear in the source.
final _nul = String.fromCharCode(0);
final _highHalf = String.fromCharCode(0xD83D);
final _lowHalf = String.fromCharCode(0xDE00);
final _emoji = '$_highHalf$_lowHalf';

class _Rig {
  _Rig(this.box);

  final Box<dynamic> box;
  String? live = _a;
  bool liveThrows = false;
  bool breakBox = false;

  /// Short, so a post that never answers ends quickly. A test that wipes the
  /// real box inside a seam raises it: Hive's clear() writes the file first.
  Duration sendLimit = const Duration(milliseconds: 80);
  final List<Map<String, dynamic>> sent = [];
  int prepared = 0;
  Future<void> Function()? onPrepare;
  Future<Object?> Function(Map<String, dynamic> body)? onSend;
  String Function() version = () => '9.9.9';
  DateTime Function() clock = () => DateTime.utc(2026, 12, 1, 8, 30, 15, 250);

  late final TelemetryResendQueue queue = TelemetryResendQueue(
    box: () => breakBox ? throw StateError('box closed') : box,
    storageKey: _key,
    maxEntries: 50,
    liveUserId: () {
      if (liveThrows) throw StateError('no session');
      return live;
    },
    prepare: () async {
      prepared++;
      await onPrepare?.call();
    },
    send: (body) async {
      sent.add(body);
      return onSend == null ? _inserted : await onSend!(body);
    },
    currentClientVersion: () => version(),
    platform: () => 'web',
    sendLimit: sendLimit,
    clock: () => clock(),
  );

  List<dynamic> get stored =>
      List<dynamic>.from(box.get(_key) as List? ?? const []);

  List<String> get storedOps =>
      [for (final e in stored) (e as Map)['op_type'] as String];

  List<String> get sentOps => [for (final b in sent) b['op_type'] as String];

  /// Queued in this order, so the first one named is the oldest.
  Future<void> add(String op, {Object? error}) => queue.enqueue(
      op,
      error ?? const SocketException('offline'),
      queue.captureOrigin(retryCount: 0));
}

Map<String, dynamic> _old(String op, {Object? error = 'old text', Object? at}) =>
    {
      'op_type': op,
      'error': error,
      'queued_at': at ?? '2026-11-30T10:00:00.123456',
    };

void main() {
  late Directory dir;
  late _Rig rig;
  late List<String> reasons;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('resend_queue_');
    Hive.init(dir.path);
    rig = _Rig(await Hive.openBox<dynamic>('queueBox'));
    reasons = [];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) => reasons.add(reason);
  });

  tearDown(() async {
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    try {
      await Hive.close();
    } catch (_) {}
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  group('what is sent', () {
    test('the original type, version, retry count and time', () async {
      rig.version = () => '1.0.0+52';
      final origin = rig.queue.captureOrigin(retryCount: 3);
      await rig.queue
          .enqueue('upsert_water', const FormatException('bad'), origin);
      rig
        ..version = (() => '2.0.0+60')
        ..clock = () => DateTime.utc(2026, 12, 5);

      await rig.queue.drain();

      expect(rig.sent.single, {
        'error_code': 'FormatException',
        'error_message':
            'FormatException: bad [re-sent; queued 2026-12-01T08:30:15Z]',
        'op_type': 'upsert_water',
        'retry_count': 3,
        'client_version': '1.0.0+52',
        'platform': 'web',
      });
      expect(rig.stored, isEmpty);
    });

    test('a signed-out failure says so', () async {
      final owner = ValueNotifier<String?>(_a);
      rig.queue.attach(owner);
      rig.live = null;
      owner.value = null;
      await rig.add('op');
      rig.live = _a;

      await rig.queue.drain();

      expect(rig.sent.single['error_message'],
          endsWith('[re-sent; queued 2026-12-01T08:30:15Z; signed out]'));
    });

    test('an entry from before the fix: cleaned at send, then marked',
        () async {
      // Cut in the middle of the row, as the old 500-character cut could.
      final raw = 'bad${_nul}text $_highHalf end '
          'Failing row contains (c0ffee, my private words';
      await rig.box.put(_key, [_old('upsert_coach_interaction', error: raw)]);

      await rig.queue.drain();

      final message = rig.sent.single['error_message'] as String;
      expect(message, isNot(contains('my private words')));
      expect(message, isNot(contains(_nul)));
      expect(message.codeUnits, isNot(contains(0xD83D)));
      expect(message, startsWith('badtext  end '));
      expect(message,
          endsWith(' [re-sent; queued 2026-11-30T10:00:00 device time]'));
      expect(rig.sent.single['error_code'], 'String');
      expect(rig.sent.single['retry_count'], 0);
      expect(rig.sent.single['client_version'], '9.9.9');
    });

    test('missing and wrong-typed fields fall back, and the entry is sent',
        () async {
      await rig.box.put(_key, [
        {'op_type': 'out_of_range', 'error': 'e', 'retry_count': 5000},
        {
          'op_type': 'wrong_types',
          'error': 'e',
          'queued_at': 12,
          'error_code': 5,
          'retry_count': 'two',
          'client_version': 9,
          'uid': 7,
          'signed_out': 'yes',
        },
      ]);

      await rig.queue.drain();

      expect(rig.sentOps, ['wrong_types', 'out_of_range']);
      for (final body in rig.sent) {
        expect(body['error_code'], 'String');
        expect(body['retry_count'], 0);
        expect(body['client_version'], '9.9.9');
        expect(body['error_message'], 'e [re-sent; queued time unknown]');
      }
    });

    test('what is stored is already redacted, and the cut keeps pairs whole',
        () async {
      await rig.add('redacted',
          error: 'x Failing row contains (secret words)');
      await rig.add('long', error: '${'a' * 499}$_emoji tail');

      final texts = [for (final e in rig.stored) (e as Map)['error'] as String];
      expect(texts.last, isNot(contains('secret words')));
      expect(texts.first, 'a' * 499);
    });

    test('a whole surrogate pair is kept', () {
      expect(TelemetryResendQueue.cleanText('a${_emoji}b'), 'a${_emoji}b');
      expect(TelemetryResendQueue.cleanText('a${_lowHalf}b$_highHalf'), 'ab');
    });
  });

  group('what stays and what leaves', () {
    test('ten failed passes lose nothing and keep the order', () async {
      await rig.add('first');
      await rig.add('second');
      rig.onSend = (_) => throw const SocketException('offline');

      for (var i = 0; i < 10; i++) {
        await rig.queue.drain();
      }

      expect(rig.storedOps, ['second', 'first']);
      expect(rig.sentOps, List.filled(10, 'first'),
          reason: 'a transport failure stops the pass at the oldest');
    });

    test('a failure queued during a pass survives and waits', () async {
      await rig.add('first');
      rig.onSend = (_) async {
        await rig.add('during');
        return _inserted;
      };

      await rig.queue.drain();

      expect(rig.sentOps, ['first']);
      expect(rig.storedOps, ['during']);
    });

    test('non-reports are removed, the rest are sent', () async {
      await rig.box.put(_key, [
        'junk',
        7,
        {'op_type': 1, 'error': 'e'},
        {'op_type': 'no_error'},
        _old('good'),
      ]);

      await rig.queue.drain();

      expect(rig.sentOps, ['good']);
      expect(rig.stored, isEmpty);
    });

    test('another account\'s report is kept, skipped, and sent when that '
        'account is live', () async {
      rig.live = _b;
      await rig.add('of_b');
      rig.live = _a;
      await rig.add('of_a');

      await rig.queue.drain();

      expect(rig.sentOps, ['of_a']);
      expect(rig.storedOps, ['of_b']);
      expect(rig.prepared, 1,
          reason: 'no token refresh is spent on another account\'s report');

      rig.live = _b;
      await rig.queue.drain();

      expect(rig.sentOps, ['of_a', 'of_b']);
      expect(rig.stored, isEmpty);
    });

    test('a report with no known owner is sent', () async {
      rig.live = null;
      await rig.add('before_any_sign_in');
      expect((rig.stored.single as Map)['uid'], isNull);
      rig.live = _a;

      await rig.queue.drain();

      expect(rig.sentOps, ['before_any_sign_in']);
    });

    test('with nobody signed in, a pass changes nothing', () async {
      final before = [_old('old_entry'), 'junk'];
      await rig.box.put(_key, before);
      rig.live = null;

      await rig.queue.drain();

      expect(rig.sent, isEmpty);
      expect(rig.stored, before, reason: 'not even ids are added');
    });

    test('a sign-out during a pass stops it', () async {
      await rig.add('first');
      await rig.add('second');
      rig.onSend = (_) async {
        rig.live = null;
        return _inserted;
      };

      await rig.queue.drain();

      expect(rig.sentOps, ['first']);
      expect(rig.storedOps, ['second']);
    });

    test('an account change during the token refresh sends nothing of the '
        'old account', () async {
      await rig.add('of_a');
      rig.onPrepare = () async => rig.live = _b;

      await rig.queue.drain();

      expect(rig.prepared, 1);
      expect(rig.sent, isEmpty);
      expect(rig.storedOps, ['of_a']);
    });

    test('a sign-out during the token refresh sends nothing', () async {
      rig.live = null;
      await rig.add('unknown_owner');
      rig.live = _a;
      rig.onPrepare = () async => rig.live = null;

      await rig.queue.drain();

      expect(rig.sent, isEmpty);
      expect(rig.storedOps, ['unknown_owner']);
    });

    test('data wiped during the token refresh: nothing is sent or restored',
        () async {
      rig.sendLimit = const Duration(seconds: 10);
      await rig.add('wiped');
      rig.onPrepare = () => rig.box.clear();

      await rig.queue.drain();

      expect(rig.sent, isEmpty);
      expect(rig.box.isEmpty, isTrue);
    });

    test('data wiped during a post stays wiped, with no further post',
        () async {
      rig.sendLimit = const Duration(seconds: 10);
      await rig.add('first');
      await rig.add('second');
      rig.onSend = (_) async {
        await rig.box.clear();
        return _inserted;
      };

      await rig.queue.drain();

      expect(rig.sentOps, ['first']);
      expect(rig.box.isEmpty, isTrue);
    });

    test('a failed token refresh keeps the order and stops', () async {
      await rig.add('first');
      await rig.add('second');
      rig.onPrepare = () => throw const SocketException('offline');

      await rig.queue.drain();

      expect(rig.prepared, 1);
      expect(rig.sent, isEmpty);
      expect(rig.storedOps, ['second', 'first']);
    });

    final notInserted = <String, Object?>{
      'a rate-limit reply (which also says ok)': {
        'ok': true,
        'rate_limited': true,
      },
      'an empty reply': <String, dynamic>{},
      'no body': null,
      'a text body': 'ok',
    };
    notInserted.forEach((name, reply) {
      test('$name keeps the report and stops', () async {
        await rig.add('first');
        await rig.add('second');
        rig.onSend = (_) async => reply;

        await rig.queue.drain();

        expect(rig.sentOps, ['first']);
        expect(rig.storedOps, ['second', 'first']);
      });
    });

    for (final status in [0, 401, 403, 408, 429, 502, 503, 504]) {
      test('HTTP $status keeps the order and stops', () async {
        await rig.add('first');
        await rig.add('second');
        rig.onSend = (_) => throw FunctionException(status: status);

        await rig.queue.drain();

        expect(rig.sentOps, ['first']);
        expect(rig.storedOps, ['second', 'first']);
      });
    }

    for (final status in [400, 413, 500]) {
      test('HTTP $status: one try, moved out of the way, the rest go out',
          () async {
        await rig.add('refused');
        await rig.add('good');
        rig.onSend = (body) async => body['op_type'] == 'refused'
            ? throw FunctionException(status: status)
            : _inserted;

        await rig.queue.drain();

        expect(rig.sentOps, ['refused', 'good']);
        expect(rig.storedOps, ['refused']);

        await rig.add('newer');
        await rig.queue.drain();

        expect(rig.sentOps, ['refused', 'good', 'refused', 'newer'],
            reason: 'exactly one try per pass');
        expect(rig.storedOps, ['refused']);
      });
    }

    test('a refused report moves to the front of the list', () async {
      await rig.add('refused');
      await rig.add('waiting');
      rig.onSend = (body) => body['op_type'] == 'refused'
          ? throw const FunctionException(status: 400)
          : throw const SocketException('offline');

      await rig.queue.drain();

      expect(rig.storedOps, ['refused', 'waiting']);
    });

    test('three refusals end the pass', () async {
      for (var i = 0; i < 5; i++) {
        await rig.add('op$i');
      }
      rig.onSend = (_) => throw const FunctionException(status: 400);

      await rig.queue.drain();

      expect(rig.sentOps, ['op0', 'op1', 'op2']);
      expect(rig.stored, hasLength(5));
    });

    test('a report that cannot be prepared does not block the ones behind it',
        () async {
      await rig.add('good');
      final list = rig.stored..add(_old('no_stored_version'));
      await rig.box.put(_key, list);
      rig.version = () => throw StateError('no version');

      await rig.queue.drain();

      expect(rig.sentOps, ['good']);
      expect(rig.storedOps, ['no_stored_version']);
      expect(reasons, ['telemetry_resend_entry']);
    });

    test('three reports that cannot be prepared end the pass', () async {
      await rig.add('good');
      final list = rig.stored
        ..addAll([_old('bad1'), _old('bad2'), _old('bad3')]);
      await rig.box.put(_key, list);
      rig.version = () => throw StateError('no version');

      await rig.queue.drain();

      expect(rig.sent, isEmpty);
      expect(rig.stored, hasLength(4));
    });

    test('a post that never answers ends at the time limit; a late success '
        'removes nothing; the next pass runs', () async {
      await rig.add('slow');
      final late = Completer<Object?>();
      rig.onSend = (_) => late.future;

      await rig.queue.drain().timeout(const Duration(seconds: 5));
      late.complete(_inserted);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(rig.storedOps, ['slow']);

      rig.onSend = null;
      await rig.queue.drain();

      expect(rig.sent, hasLength(2));
      expect(rig.stored, isEmpty);
    });

    test('two drains at once send each report once', () async {
      await rig.add('only');
      final gate = Completer<Object?>();
      rig.onSend = (_) => gate.future;

      final first = rig.queue.drain();
      final second = rig.queue.drain();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      gate.complete(_inserted);
      await Future.wait([first, second]);

      expect(rig.sentOps, ['only']);
      expect(rig.stored, isEmpty);
    });

    test('the cap keeps the newest 50', () async {
      for (var i = 0; i < 55; i++) {
        await rig.add('op$i');
      }

      expect(rig.stored, hasLength(50));
      expect(rig.storedOps.first, 'op54');
      expect(rig.storedOps.last, 'op5');
    });

    test('every queued report has its own id', () async {
      await rig.add('x');
      await rig.add('x');

      final ids = {for (final e in rig.stored) (e as Map)['id']};
      expect(ids, hasLength(2));
    });
  });

  group('a queue that cannot be read or written', () {
    test('enqueue and drain complete, and the pass reports', () async {
      await rig.add('before');
      rig.breakBox = true;

      await rig.add('after');
      await rig.queue.drain();

      expect(reasons, ['telemetry_resend_pass']);
      rig.breakBox = false;
      expect(rig.storedOps, ['before']);
    });

    test('a stored value that is not a list is replaced, not fatal', () async {
      await rig.box.put(_key, 'garbage');

      await rig.queue.drain();
      expect(rig.sent, isEmpty);
      expect(reasons, isEmpty);

      await rig.add('first');
      expect(rig.storedOps, ['first']);
      await rig.queue.drain();
      expect(rig.sentOps, ['first']);
    });

    test('an error whose text cannot be built is still queued', () async {
      await rig.queue.enqueue('op', _BadToString(), rig.queue.captureOrigin(retryCount: 0));

      final entry = rig.stored.single as Map;
      expect(entry['error'], '_BadToString');
      expect(entry['error_code'], '_BadToString');
    });

    test('a token refresh that never answers ends at the time limit',
        () async {
      await rig.add('waiting');
      rig.onPrepare = () => Completer<void>().future;

      await rig.queue.drain().timeout(const Duration(seconds: 5));

      expect(rig.sent, isEmpty);
      expect(rig.storedOps, ['waiting']);

      rig.onPrepare = null;
      await rig.queue.drain();

      expect(rig.sentOps, ['waiting']);
    });
  });

  group('field bounds', () {
    test('the retry count: 1000 is kept, 1001 and below 0 are sent as 0',
        () async {
      await rig.box.put(_key, [
        {..._old('r_neg'), 'retry_count': -1},
        {..._old('r_1001'), 'retry_count': 1001},
        {..._old('r_1000'), 'retry_count': 1000},
        {..._old('r_0'), 'retry_count': 0},
      ]);

      await rig.queue.drain();

      final byOp = {for (final b in rig.sent) b['op_type']: b['retry_count']};
      expect(byOp, {'r_0': 0, 'r_1000': 1000, 'r_1001': 0, 'r_neg': 0});
    });

    test('an empty owner is the same as no owner', () async {
      await rig.box.put(_key, [
        {..._old('empty_owner'), 'uid': ''},
      ]);

      await rig.queue.drain();

      expect(rig.sentOps, ['empty_owner']);
    });
  });

  group('origin', () {
    test('takes the live user, then remembers the last one', () {
      final owner = ValueNotifier<String?>(_a);
      rig.queue.attach(owner);

      var origin = rig.queue.captureOrigin(retryCount: 1);
      expect([origin.uid, origin.signedOut, origin.retryCount], [_a, false, 1]);

      owner.value = _b;
      owner.value = null;
      rig.live = null;

      origin = rig.queue.captureOrigin(retryCount: 0);
      expect([origin.uid, origin.signedOut], [_b, true]);
      expect(origin.queuedAt, '2026-12-01T08:30:15.250Z');
    });

    test('is seeded with the user already signed in at attach', () {
      rig.queue.attach(ValueNotifier<String?>(_b));
      rig.live = null;

      expect(rig.queue.captureOrigin(retryCount: 0).uid, _b);
    });

    test('never throws', () {
      rig
        ..version = (() => throw StateError('v'))
        ..clock = () => throw StateError('c');

      final origin = rig.queue.captureOrigin(retryCount: 2);

      expect([origin.queuedAt, origin.clientVersion], [null, null]);
    });

    test('an unreadable session is not "signed out"', () {
      rig.queue.attach(ValueNotifier<String?>(_b));
      rig.liveThrows = true;

      final origin = rig.queue.captureOrigin(retryCount: 0);

      expect([origin.uid, origin.signedOut], [_b, false]);
    });

    test('a local clock is stored as UTC', () {
      rig.clock = () => DateTime(2026, 12, 1, 14, 0);

      expect(rig.queue.captureOrigin(retryCount: 0).queuedAt, endsWith('Z'));
    });
  });
}

class _BadToString {
  @override
  String toString() => throw StateError('no text');
}
