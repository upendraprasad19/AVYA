// OI-348 Landing 1a-ii — test devices for the nutrition slot sync: each
// device is a real Hive nutrition box + config box + its own NslotSection,
// all talking to one FakeNslotServer. Local writes mimic NutritionWriteService
// (logMeal / editLog / moveMealLog / deleteLog shapes) without its singletons.
import 'dart:async';

import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/logged_amount_rules.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_engine.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_merge.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_remote.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_section.dart';
import 'package:uuid/uuid.dart';

import 'nutrition_slot_fake_server.dart';

const String kUser = 'u1';

/// The connection of one phone: writes reach [inner] unless [dropRequests] is
/// set, and their answers get lost while [loseAnswers] is. With [holdRequests]
/// the phone gives up and the write arrives at [deliver]. [beforeItArrives] and
/// [onceOnTheWay] run one time, before the write and between it and its answer;
/// with [sendTwice] the write arrives once more, and the second answer counts.
class LossyLine implements NslotRemote {
  LossyLine(this.inner);
  final FakeNslotServer inner;
  bool loseAnswers = false;
  bool dropRequests = false;
  bool holdRequests = false;
  bool sendTwice = false;
  Future<void> Function()? beforeItArrives, onceOnTheWay;
  final List<Future<NslotWriteResult> Function()> _held = [];

  Future<void> deliver() async {
    for (final call in _held) {
      await call();
    }
    _held.clear();
  }

  Future<NslotWriteResult> _send(Future<NslotWriteResult> Function() call) async {
    if (dropRequests) throw FakeNetworkError();
    if (holdRequests) {
      _held.add(call);
      throw FakeNetworkError();
    }
    final first = beforeItArrives;
    beforeItArrives = null;
    await first?.call();
    var r = await call();
    final onTheWay = onceOnTheWay;
    onceOnTheWay = null;
    await onTheWay?.call();
    if (sendTwice) {
      sendTwice = false;
      r = await call();
    }
    if (loseAnswers) throw FakeNetworkError();
    return r;
  }

  @override
  Future<String> serverNow() => inner.serverNow();

  @override
  Future<NslotWriteResult> put({
    required String date,
    required String mealType,
    required int baseRev,
    required Map<String, dynamic> totals,
    required List<Map<String, dynamic>> entries,
    required List<Map<String, dynamic>> items,
  }) =>
      _send(() => inner.put(
          date: date,
          mealType: mealType,
          baseRev: baseRev,
          totals: totals,
          entries: entries,
          items: items));

  @override
  Future<NslotWriteResult> delete({
    required String date,
    required String mealType,
    required int baseRev,
  }) =>
      _send(() => inner.delete(date: date, mealType: mealType, baseRev: baseRev));

  @override
  Future<List<Map<String, dynamic>>> rowsPage(
          {String? since, NslotRowKey? after, int limit = kNslotPageSize}) =>
      inner.rowsPage(since: since, after: after, limit: limit);

  @override
  Future<List<Map<String, dynamic>>> tombsPage(
          {String? since, NslotTombKey? after, int limit = kNslotPageSize}) =>
      inner.tombsPage(since: since, after: after, limit: limit);
}

class Dev {
  Dev._(this.name, this.server, this.nut, this.cfg, int clockOffsetMs)
      : _clock = DateTime.utc(2026, 11, 23, 4).millisecondsSinceEpoch +
            clockOffsetMs;

  static int _seq = 0;

  static Future<Dev> open(String name, NslotRemote server,
      {int clockOffsetMs = 0}) async {
    final n = ++_seq;
    final nut = await Hive.openBox<dynamic>('nut_${name}_$n');
    final cfg = await Hive.openBox<dynamic>('cfg_${name}_$n');
    final d = Dev._(name, server, nut, cfg, clockOffsetMs);
    d._build();
    return d;
  }

  final String name;
  NslotRemote server;
  final Box<dynamic> nut;
  final Box<dynamic> cfg;
  late NslotSection section;
  int _clock;
  bool ownerChanged = false;

  final List<String> failures = [];
  final List<String> lows = [];
  int invalidations = 0;

  /// Test hook (e.g. simulate a kill right after the re-baseline's writes).
  void Function()? onInvalidate;
  int pushesScheduled = 0;

  /// Push bodies that ended without sending everything (scale 2b).
  int notAllSent = 0;
  int pullsFired = 0;

  void _build() {
    section = NslotSection(
      nutritionBox: () => nut,
      configBox: () => cfg,
      remoteFor: (_) => server,
      ownerChangedSince: (_) => ownerChanged,
      reportFailure: (op, e) => failures.add(op),
      logLow: (e, m) => lows.add(e),
      invalidate: () {
        invalidations++;
        onInvalidate?.call();
      },
      clearUndoStash: () {},
      schedulePush: () => pushesScheduled++,
      notAllSent: () => notAllSent++,
    );
  }

  /// A new section (an app restart): the probe memo and caches are gone.
  void restart() => _build();

  String nowIso() {
    _clock += 1000;
    return DateTime.fromMillisecondsSinceEpoch(_clock, isUtc: true)
        .toIso8601String();
  }

  void advanceClock(Duration d) => _clock += d.inMilliseconds;

  // ---- local writes (NutritionWriteService shapes) -----------------------

  /// [unknown] marks EVERY item (and so the entry) with those macros;
  /// [unknownByItem] (index -> macros) marks only those items. A marked macro
  /// is 0 in the item and in the totals (the writer's shape, step 6d-i).
  /// [amounts] (index -> text) is written RAW, as a broken build could.
  Future<String> log(String date, String meal, List<(String, num, num)> items,
      {String? entryId,
      bool withId = true,
      List<String>? unknown,
      Map<int, List<String>>? unknownByItem,
      Map<int, String> amounts = const {}}) async {
    final marks = <int, List<String>>{
      if (unknown != null)
        for (var i = 0; i < items.length; i++) i: unknown,
      ...?unknownByItem,
    };
    final its = [
      for (final (idx, (n, q, kcal)) in items.indexed)
        {
          'name': n,
          'quantity_g': q.toDouble(),
          'calories': kcal.toDouble(),
          'protein': marks[idx]?.contains('protein') == true ? 0.0 : 10.0,
          'carbs': marks[idx]?.contains('carbs') == true ? 0.0 : 20.0,
          'fat': marks[idx]?.contains('fat') == true ? 0.0 : 5.0,
          'fiber': 1.0,
          if (marks[idx] != null && marks[idx]!.isNotEmpty)
            kItemUnknownKey: normalizeUnknownFields(marks[idx]),
          kItemAmountKey: ?amounts[idx],
        },
    ];
    final entryUnknown = entryUnknownOf(its);
    double sum(String f) =>
        its.fold<double>(0, (a, i) => a + ((i[f] as num?) ?? 0).toDouble());
    final base = NutritionWriteService.logKeyForMaps(date, meal, its);
    final key = NutritionWriteService.firstFreeLogKey(nut.containsKey, base);
    final ts = nowIso();
    final row = <String, dynamic>{
      'id': key,
      'log_key': key,
      'date': date,
      'meal_type': meal,
      'total_calories': its.fold<double>(0, (a, i) => a + ((i['calories'] as double?) ?? 0)).round(),
      'total_protein': sum('protein').round(),
      'total_carbs': sum('carbs').round(),
      'total_fat': sum('fat').round(),
      'total_fiber': sum('fiber').round(),
      'items': its,
      if (entryUnknown.isNotEmpty) kEntryUnknownKey: entryUnknown,
      'source': 'manualSearch',
      'logged_at': ts,
      'created_at': ts,
      if (withId) 'entry_id': entryId ?? const Uuid().v4(),
    };
    await nut.put(key, row);
    return key;
  }

  /// editLog: same key, new items, fresh logged_at.
  Future<void> editQty(String key, num qty) async {
    final m = Map<String, dynamic>.from(nut.get(key) as Map);
    final items = [
      for (final i in m['items'] as List)
        {...Map<String, dynamic>.from(i as Map), 'quantity_g': qty.toDouble()},
    ];
    m['items'] = items;
    m['logged_at'] = nowIso();
    await nut.put(key, m);
  }

  // ---- marker edits (step 6d-ii): each bumps logged_at ------------------

  /// Sets the ENTRY marker only (items keep what they hold).
  Future<void> setMarker(String key, List<String> fields) async {
    final m = Map<String, dynamic>.from(nut.get(key) as Map);
    withEntryUnknown(m, fields);
    m['logged_at'] = nowIso();
    await nut.put(key, m);
  }

  /// Clears the ENTRY marker only: the state a stated total leaves (items
  /// keep their `unknown`).
  Future<void> clearMarker(String key) => setMarker(key, const []);

  /// Sets (or, with an empty list, removes) ONE item's marker.
  Future<void> setItemMarker(String key, int idx, List<String> fields) async {
    final m = Map<String, dynamic>.from(nut.get(key) as Map);
    final items = [
      for (final i in m['items'] as List) Map<String, dynamic>.from(i as Map),
    ];
    final n = normalizeUnknownFields(fields);
    if (n.isEmpty) {
      items[idx].remove(kItemUnknownKey);
    } else {
      items[idx][kItemUnknownKey] = n;
    }
    m['items'] = items;
    m['logged_at'] = nowIso();
    await nut.put(key, m);
  }

  /// moveMealLog: put at the first free key of the new slot, then delete.
  Future<String> move(String key, String newMeal, {bool killBeforeDelete = false}) async {
    final m = Map<String, dynamic>.from(nut.get(key) as Map);
    final base = NutritionWriteService.logKeyForMaps(
        m['date'] as String, newMeal, m['items'] as List);
    final nk = NutritionWriteService.firstFreeLogKey(nut.containsKey, base);
    m['meal_type'] = newMeal;
    m['logged_at'] = nowIso();
    m['id'] = nk;
    m['log_key'] = nk;
    await nut.put(nk, m);
    if (!killBeforeDelete) await nut.delete(key);
    return nk;
  }

  /// moveMealItem (step 5b): splits item [idx] of [key] into a NEW entry in
  /// [newMeal], through the SAME pure functions the writer uses
  /// (`splitMealRows`, `destinationKeyFor`), then one `putAll`, new row first.
  Future<String> splitItem(String key, int idx, String newMeal) async {
    final src = Map<String, dynamic>.from(nut.get(key) as Map);
    final item = Map<String, dynamic>.from((src['items'] as List)[idx] as Map);
    final nk = NutritionWriteService.destinationKeyFor(
        src['date'] as String, newMeal, [item], nut.containsKey);
    final out = NutritionWriteService.splitMealRows(
      sourceRow: src,
      itemIndex: idx,
      newSlot: newMeal,
      newEntryId: const Uuid().v4(),
      newKey: nk,
      nowIso: nowIso(),
    );
    await nut.putAll(<String, dynamic>{nk: out.newRow, key: out.sourceRow});
    return nk;
  }

  Future<void> delete(String key) => nut.delete(key);

  /// LOG AGAIN TODAY: the writer's own rows, one `putAll`. Returns their keys.
  Future<List<String>> relog(List<String> keys, String today) async {
    final rows = NutritionWriteService.relogRows(
      sources: [
        for (final k in keys) Map<String, dynamic>.from(nut.get(k) as Map),
      ],
      todayKey: today,
      nowIso: nowIso(),
      newEntryId: const Uuid().v4,
      taken: nut.containsKey,
    );
    await nut.putAll(rows);
    return rows.keys.toList();
  }

  // ---- sync -------------------------------------------------------------

  Future<void> push() => section.pushBody(kUser);
  Future<void> pull() => section.pullBody(kUser);

  /// pull (re-baselines first time) + push, then settle.
  Future<void> sync() async {
    await pull();
    await settle();
    await push();
    await settle();
  }

  /// Waits until the section is idle: no body running or waiting, and none
  /// started by a release. It never returns while busy: after [limit] of real
  /// time it throws, so giving up cannot read as "the work finished" (it once
  /// did: CI run 46235550014).
  ///
  /// The limit is a backstop for a stall with no timeout of its own (Hive file
  /// I/O). A hung server call, a held page included, is also bounded by the
  /// engine's timeouts, after which the body fails and the section reads idle.
  /// Idle does not mean succeeded: [failures] says whether a body failed.
  Future<void> settle({Duration limit = const Duration(seconds: 20)}) async {
    final waited = Stopwatch()..start();
    for (var turn = 0;; turn++) {
      await Future<void>.delayed(Duration.zero);
      if (!section.busy) {
        await Future<void>.delayed(Duration.zero);
        if (!section.busy) return;
      }
      if (waited.elapsed >= limit) {
        throw StateError(
            '$name: nutrition section still busy after $limit. $state');
      }
      // Past the quick turns it is waiting on real file I/O: give it real time.
      if (turn >= 200) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }
  }

  /// What a failed wait or a failed convergence check reports.
  String get state => 'busy=${section.busy} meta=$meta failures=$failures '
      'lastLows=${lows.reversed.take(4).toList()}';

  // ---- views -------------------------------------------------------------

  List<Map<dynamic, dynamic>> get meals => [
        for (final k in nut.keys)
          if (nslotIsMealRow(k, nut.get(k))) nut.get(k) as Map,
      ];

  /// Canonical content: sorted `date|meal|entry_id|signature` lines.
  List<String> content() => [
        for (final m in meals)
          '${m['date']}|${m['meal_type']}|${m['entry_id']}|${nslotSignature(m)}'
              '|${nslotMarkerText(m)}',
      ]..sort();

  /// Content without identity (for legacy rows with no id).
  List<String> contentNoId() => [
        for (final m in meals)
          '${m['date']}|${m['meal_type']}|${nslotSignature(m)}',
      ]..sort();

  num dayCalories(String date) => meals
      .where((m) => m['date'] == date)
      .fold<num>(0, (a, m) => a + ((m['total_calories'] as num?) ?? 0));

  Map<String, dynamic> get meta =>
      Map<String, dynamic>.from((nut.get(kNslotMetaKey) as Map?) ?? const {});

  Future<void> close() async {
    await nut.close();
    await cfg.close();
  }
}

/// The markers of an entry as text: the entry set, then each item's set by
/// position. Step 6d-ii: shown next to the signature so a failure says WHAT
/// moved (the signature carries both sets).
String nslotMarkerText(Map<dynamic, dynamic> m) {
  final items = m['items'];
  return 'u=${m[kEntryUnknownKey]}'
      '|i=${[
    if (items is List)
      for (final i in items)
        if (i is Map) i[kItemUnknownKey],
  ]}';
}

/// Wraps a server to count or alter calls.
class SpyRemote implements NslotRemote {
  SpyRemote(this.inner);
  final NslotRemote inner;
  int puts = 0;
  int deletes = 0;
  int pages = 0;
  Future<void> Function()? beforePut;

  @override
  Future<String> serverNow() => inner.serverNow();

  @override
  Future<NslotWriteResult> put({
    required String date,
    required String mealType,
    required int baseRev,
    required Map<String, dynamic> totals,
    required List<Map<String, dynamic>> entries,
    required List<Map<String, dynamic>> items,
  }) async {
    puts++;
    final b = beforePut;
    if (b != null) await b();
    return inner.put(
        date: date,
        mealType: mealType,
        baseRev: baseRev,
        totals: totals,
        entries: entries,
        items: items);
  }

  @override
  Future<NslotWriteResult> delete({
    required String date,
    required String mealType,
    required int baseRev,
  }) {
    deletes++;
    return inner.delete(date: date, mealType: mealType, baseRev: baseRev);
  }

  @override
  Future<List<Map<String, dynamic>>> rowsPage(
      {String? since, NslotRowKey? after, int limit = kNslotPageSize}) {
    pages++;
    return inner.rowsPage(since: since, after: after, limit: limit);
  }

  @override
  Future<List<Map<String, dynamic>>> tombsPage(
      {String? since, NslotTombKey? after, int limit = kNslotPageSize}) {
    pages++;
    return inner.tombsPage(since: since, after: after, limit: limit);
  }
}

/// Unused-import guard for analyzer (FakeNslotServer is the usual server).
typedef ServerFactory = FakeNslotServer Function();
