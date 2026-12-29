// First month 3b (plan docs/plans/2026-12-29-first-month-3b-sick-days.md): the
// sick days reach public.user_sick_days and a second phone or a reinstall takes
// them over; the newest change wins. The real store and service over real Hive
// against the stub PostgREST server.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _otherUserId = '6a1b24c3-eeee-ffff-0000-111111111111';
const mon = '2031-03-10', tue = '2031-03-11';

String _session(String uid) {
  final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'exp': expiry, 'sub': uid})}.sig',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expiry,
    'refresh_token': 'refresh-1',
    'user': {
      'id': uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-01-01T00:00:00Z',
    },
  });
}

/// `record_sick_days` as the migration writes it.
class _Server {
  Map<String, dynamic>? row;
  int clock = 1 << 60;
  Object? call(Map<String, dynamic> p) {
    var kept = false;
    if (p['p_days'] != null) {
      final at = (p['p_at'] as num).toInt() > clock ? clock : (p['p_at'] as num).toInt();
      if (row == null || (row!['at'] as int) < at || jsonEncode(row!['days']) == jsonEncode(p['p_days'])) {
        row = {'days': p['p_days'], 'at': at};
        kept = true;
      }
    }
    return row == null ? null : {...row!, 'kept': kept};
  }
}

void main() {
  final h = SyncHarness();
  late SupabaseClient client;
  late _Server server;
  late FutureOr<StubRpcReply> Function(StubRequest) reply;
  final store = SickDaysStore.instance;
  final service = SickDaysService.instance;

  Future<void> signIn(String uid) => client.auth.setInitialSession(_session(uid));
  List<Map<String, dynamic>> sent() => [
        for (final r in h.server.requests)
          if (r.rpcName == 'record_sick_days') Map<String, dynamic>.from(r.body! as Map),
      ];
  Map<String, dynamic> workout(String date) => {
        'date': date,
        'type': 'workout',
        'status': 'planned',
        'workout_name': 'Push',
        'exercises': [
          {'exercise_name': 'Row', 'sets': 3}
        ],
      };
  Future<void> put(Map<String, dynamic> row) =>
      HiveService.instance.workoutBox.put('schedule_${row['date']}', row);
  Map<dynamic, dynamic> row(String date) => HiveService.instance.workoutBox.get('schedule_$date') as Map;

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..rpcResponders.clear();
    server = _Server();
    reply = (r) => StubRpcReply(200, server.call(Map<String, dynamic>.from(r.body! as Map)));
    h.server.rpcResponders['record_sick_days'] = (r) => reply(r);
    client = h.server.client();
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.instance.markInitializedForTest();
    HiveUserSession.debugCurrentUidResolverForTests = () => client.auth.currentSession?.user.id;
    debugAuthUidResolverForTests = () => client.auth.currentSession?.user.id;
    store.debugReset();
    await signIn(kTestUserId);
    setTestClockTo(DateTime.utc(2031, 3, 10, 5)); // Monday, 10:30 IST
    await put(workout(mon));
    await put(workout(tue));
  });

  tearDown(() async {
    resetTestClock();
    AuthNotifier.signOutInProgress = false;
    store.debugReset();
    SupabaseService.instance.resetForTest();
    await h.tearDown();
  });

  test('sent with the workouts to put back; then quiet', () async {
    await service.add(isPro: false);
    await store.sync();
    final days = server.row!['days'] as Map;
    expect(days.keys, [mon, tue, '2031-03-12']);
    expect(((days[mon] as Map)['o'] as Map)['workout_name'], 'Push');
    final n = sent().length;
    await store.sync();
    expect(sent(), hasLength(n));
  });

  test('a reinstall asks once, takes them over, and better brings the workout back', () async {
    await service.add(isPro: false);
    await store.sync();
    final sickRow = Map<String, dynamic>.from(row(mon));
    await HiveService.instance.workoutBox.clear();
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(kTestUserId);
    store.debugReset();
    await put(sickRow); // the week's row, as the restore brings it
    h.server.clear();
    expect(await store.sync(), isTrue);
    expect(await store.sync(), isFalse);
    expect(sent().single['p_days'], isNull, reason: 'it only asks');
    expect(service.current()!.last, '2031-03-12');
    await service.better();
    expect(row(mon)['workout_name'], 'Push');
  });

  test('another phone: its sick days come here, and its better too', () async {
    await store.sync();
    server.row = {
      'days': {
        mon: {'p': true, 'o': workout(mon), 'c': 1},
        tue: {'p': false, 'c': 1},
      },
      'at': DateTime.utc(2031, 3, 10, 6).millisecondsSinceEpoch,
    };
    store.debugReset();
    final revision = store.revision.value;
    expect(await store.sync(), isTrue);
    expect(store.revision.value, greaterThan(revision), reason: 'Home hears of it');
    await service.reconcile();
    expect(isSickRestRow(Map<String, dynamic>.from(row(mon))), isTrue);
    expect((row(tue)['type'], row(tue)['reason']), ('workout', 'sick'));

    server.row = {
      'days': {
        mon: {'p': true, 'e': true, 'o': workout(mon), 'c': 2},
        tue: {'p': false, 'e': true, 'c': 2},
      },
      'at': DateTime.utc(2031, 3, 10, 7).millisecondsSinceEpoch,
    };
    store.debugReset();
    expect(await store.sync(), isTrue);
    await service.reconcile();
    expect(row(mon)['workout_name'], 'Push');
    expect(row(tue)['reason'], isNull);
  });

  test('a newer change of another phone wins over an unsent older one', () async {
    final later = DateTime.utc(2031, 3, 10, 6).millisecondsSinceEpoch;
    server.row = {
      'days': {
        for (final d in [mon, tue, '2031-03-12']) d: {'p': true, 'e': true, 'c': later},
      },
      'at': later,
    };
    await service.add(isPro: false); // 05:00
    await store.sync();
    expect(service.current(), isNull);
    await service.reconcile();
    expect((row(mon)['workout_name'], row(mon)['reason']), ('Push', null), reason: 'its workout is not lost');
  });

  test('a day of the other phone without its workout keeps the one this phone has', () async {
    await service.add(isPro: false);
    await store.sync();
    server.row = {
      'days': {
        mon: {'p': true},
      },
      'at': DateTime.utc(2031, 3, 10, 6).millisecondsSinceEpoch,
    };
    store.debugReset();
    await store.sync();
    expect(((server.row!['days'] as Map)[mon] as Map)['o'], isNotNull, reason: 'and the server gets it back');
    await service.better();
    expect(row(mon)['workout_name'], 'Push');
  });

  test('the days without a gym go with it, and come from the other phone', () async {
    await NoGymService.instance.start(mon, 3);
    await store.sync();
    expect(((server.row!['days'] as Map)['gym'] as Map)['v'], {'from': mon, 'until': '2031-03-12', 'ask': true});
    expect(store.noGym!.until, '2031-03-12', reason: 'still here after the answer');
    server.row = {
      'days': {
        'gym': {
          'c': DateTime.utc(2031, 3, 10, 6).millisecondsSinceEpoch,
          'v': {'from': mon, 'until': tue},
        },
      },
      'at': DateTime.utc(2031, 3, 10, 6).millisecondsSinceEpoch,
    };
    store.debugReset();
    expect(await store.sync(), isTrue);
    expect((store.noGym!.until, store.noGym!.asks), (tue, false));
    server.row = {
      'days': {
        'gym': {'c': DateTime.utc(2031, 3, 10, 7).millisecondsSinceEpoch},
      },
      'at': DateTime.utc(2031, 3, 10, 7).millisecondsSinceEpoch,
    };
    store.debugReset();
    expect(await store.sync(), isTrue);
    expect(store.noGym, isNull);
  });

  /// What another phone stores: [edit] on the days the server has.
  void elsewhere(int hour, void Function(Map<String, dynamic> days, int at) edit) {
    final at = DateTime.utc(2031, 3, 10, hour).millisecondsSinceEpoch;
    final days = jsonDecode(jsonEncode(server.row!['days'])) as Map<String, dynamic>;
    edit(days, at);
    server.row = {'days': days, 'at': at};
  }

  test("better on the other phone stands, whatever this one, still open, does later", () async {
    await service.add(isPro: false);
    await store.sync();
    elsewhere(6, (days, at) {
      for (final d in days.values.cast<Map<String, dynamic>>()) {
        d.addAll({'e': true, 'c': at});
      }
    });
    setTestClockTo(DateTime.utc(2031, 3, 10, 7));
    // A plan built again keeps the new workout of the day; then a period without a gym.
    final kept = service.onWrite(mon, {...workout(mon), 'workout_name': 'Legs'}, rebuild: true);
    expect(isSickRestRow(kept.row!), isTrue, reason: 'this phone does not know yet');
    await NoGymService.instance.start(tue, 2);
    await store.sync();
    expect(service.current(), isNull);
    final days = server.row!['days'] as Map;
    expect(((days[mon] as Map)['e'], ((days[mon] as Map)['o'] as Map)['workout_name']), (true, 'Legs'));
    expect(days['gym'], isNotNull);
    await service.reconcile();
    expect(row(mon)['workout_name'], 'Legs');
  });

  test('days added on both phones are all kept', () async {
    await service.add(isPro: false);
    await store.sync();
    elsewhere(6, (days, at) => days['2031-03-13'] = {'p': false, 'c': at});
    setTestClockTo(DateTime.utc(2031, 3, 10, 7));
    store.change({...store.all(), '2031-03-14': const SickDay(isProtected: false)});
    await store.sync();
    expect(store.all().keys, [mon, tue, '2031-03-12', '2031-03-13', '2031-03-14']);
    expect((server.row!['days'] as Map).keys, containsAll(store.all().keys));
    expect(service.current()!.last, '2031-03-14');
  });

  test('a phone that stays open asks again after an hour', () async {
    await store.sync();
    final n = sent().length;
    server.row = {
      'days': {
        mon: {'p': true, 'c': 1},
      },
      'at': DateTime.utc(2031, 3, 10, 5).millisecondsSinceEpoch,
    };
    setTestClockTo(DateTime.utc(2031, 3, 10, 5, 59));
    expect(await store.sync(), isFalse);
    expect(sent(), hasLength(n));
    setTestClockTo(DateTime.utc(2031, 3, 10, 6));
    expect(await store.sync(), isTrue);
    expect(service.current(), isNotNull);
  });

  test('the workout of a day that was ended and is over goes', () async {
    await service.add(isPro: false);
    await service.better();
    setTestClockTo(DateTime.utc(2031, 3, 11, 5));
    await NoGymService.instance.start(tue, 1);
    expect((store.all()[mon]!.ended, store.all()[mon]!.original), (true, null));
    expect(store.all()[tue]!.original!['workout_name'], 'Push', reason: 'today: its row may still have to come back');
  });

  test('a phone clock far ahead: the server says when, and the next change still goes', () async {
    server.clock = DateTime.utc(2031, 3, 1).millisecondsSinceEpoch;
    await service.add(isPro: false);
    await store.sync();
    server.clock += 1000;
    await service.better();
    await store.sync();
    expect(((server.row!['days'] as Map)[mon] as Map)['e'], isTrue);
  });

  test('offline, then sent; a server without the function is asked once', () async {
    reply = (_) => StubRpcReply(500, {'message': 'down'});
    await service.add(isPro: false);
    await store.sync();
    final n = sent().length;
    await store.sync();
    expect(sent(), hasLength(n), reason: 'not again within a minute');
    reply = (_) => StubRpcReply(404, {'code': 'PGRST202', 'message': 'no function'});
    setTestClockTo(DateTime.utc(2031, 3, 10, 6));
    await store.sync();
    setTestClockTo(DateTime.utc(2031, 3, 10, 7));
    await store.sync();
    expect(sent(), hasLength(n + 1));
    store.debugReset();
    reply = (r) => StubRpcReply(200, server.call(Map<String, dynamic>.from(r.body! as Map)));
    await store.sync();
    expect(server.row, isNotNull);
  });

  test('a change during the send is kept and sent', () async {
    final gate = Completer<void>();
    final real = reply;
    var first = true;
    reply = (r) async {
      final out = await real(r);
      if (first) {
        first = false;
        await gate.future;
      }
      return out;
    };
    store.change({mon: const SickDay(isProtected: true)});
    while (sent().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    store.change({mon: const SickDay(isProtected: true, ended: true)});
    gate.complete();
    await store.sync();
    await store.sync();
    expect(store.all()[mon]!.ended, isTrue);
    expect(((server.row!['days'] as Map)[mon] as Map)['e'], isTrue);
  });

  test('switched off: nothing is sent; both hold the same: nothing is taken over', () async {
    await HiveService.instance.configBox.put(SickDaysStore.killSwitch, true);
    store.change({mon: const SickDay(isProtected: true)});
    await store.sync();
    expect(sent(), isEmpty);
    await HiveService.instance.configBox.delete(SickDaysStore.killSwitch);
    await store.sync();
    expect(sent().map((r) => r['p_days'] == null), [true, false], reason: 'it looks, then sends');
    store.debugReset();
    final revision = store.revision.value;
    expect(await store.sync(), isFalse);
    expect(sent(), hasLength(3));
    expect(store.revision.value, revision);
  });

  test('never for another account', () async {
    store.change({mon: const SickDay(isProtected: true)});
    await signIn(_otherUserId);
    await store.sync();
    expect(sent(), isEmpty);
    await signIn(kTestUserId);
    AuthNotifier.signOutInProgress = true;
    await store.sync();
    expect(sent(), isEmpty);
  });
}
