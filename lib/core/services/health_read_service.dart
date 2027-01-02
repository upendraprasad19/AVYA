import '../constants/body_measurement_sites.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import '../constants/body_measurement_specs.dart';
import '../utils/ist_date.dart';
import '../utils/readiness.dart';
import 'health_write_service.dart' show sleepRowDateFor;
import 'steps_reread.dart' show StepsReread;
import 'hive_service.dart';

/// Canonical READ service for health-domain Hive surfaces.
///
/// Mirrors `HealthWriteService` on the writer side. Sleep/weight/water
/// readers previously each grovelled through `healthBox.values` with
/// slightly different filter predicates — centralising here pins the
/// semantic and surfaces drift instantly.
///
/// closes-OI: OI-02 (architecture-gap — no symmetric ReadServices)
///
/// Hive key shapes (from `HealthWriteService`):
///   - `sleep_log_<istDate>`  : Map { date, sleep_hours, duration_hrs, quality, ... }
///   - `weight_<istDate>`     : Map { date, weight_kg, type:'weight_log', ... }
///   - `water_ml_<istDate>`   : int (bare total ml — legacy shape preserved)
///   - `hydration_<istDate>`  : Map { date, water_ml, urine_color_index, hydration_score, ... }
///   - `urine_color_<istDate>`: Map { date, label, index, ... }
///   - `measurement_<istDate>`: Map { date, chest, waist, hips, arms, neck (cm, any may be
///     null or absent), source, updated_at_ms, ... }
class HealthReadService {
  HealthReadService._();
  static final HealthReadService instance = HealthReadService._();

  /// Returns the most recent logged bodyweight (kg): the last entry of the ONE
  /// weigh-in list (`weightEntriesOf`, OI-538 Landing 3b), so it equals the
  /// latest point of Home's weight chart; null when no weight was logged.
  double? latestWeightKg() {
    final entries = weightEntriesOf(HiveService.instance.healthBox.toMap());
    return entries.isEmpty ? null : entries.last.weight;
  }

  /// Returns logged sleep hours for the IST date containing [date], or
  /// null if no `sleep_log_<istDate>` entry exists.
  ///
  /// Reads both `sleep_hours` (canonical, written by HealthWriteService)
  /// and `duration_hrs` (the cloud's name, the only one a restored row has).
  double? sleepHoursForDate(DateTime date) {
    final box = HiveService.instance.healthBox;
    final key = 'sleep_log_${sleepRowDateFor(date)}';
    return sleepHoursOfRow(box.get(key));
  }

  /// Every night with hours: the IST day of its row -> hours, oldest first.
  /// One pass over the `sleep_log_<istDate>` keys [sleepHoursForDate] reads one
  /// at a time, by the same row rule.
  Map<String, double> sleepHoursByDay() {
    const prefix = 'sleep_log_';
    final box = HiveService.instance.healthBox;
    final out = <String, double>{};
    for (final key in box.keys) {
      if (key is! String || !key.startsWith(prefix)) continue;
      final day = key.substring(prefix.length);
      final hours = sleepHoursOfRow(box.get(key));
      if (hours != null && _isRealIstDateKey(day)) out[day] = hours;
    }
    return {for (final day in out.keys.toList()..sort()) day: out[day]!};
  }

  /// The hours of a stored night, or null. A restored row holds `duration_hrs`
  /// only (diagnose 9e47d1); hours outside a day are no hours. The ONE row
  /// rule: every reader of a `sleep_log_*` row's hours calls it.
  static double? sleepHoursOfRow(Object? row) {
    if (row is! Map) return null;
    for (final field in ['sleep_hours', 'duration_hrs']) {
      final v = row[field];
      if (v is num && v > 0 && v <= 24) return v.toDouble();
    }
    return null;
  }

  /// Returns total water (ml) logged for the IST date containing [date].
  /// Reads the bare-int `water_ml_<istDate>` key written by
  /// `HealthWriteService.setWaterMl`. Returns 0 (not null) when the key
  /// is absent — water is an additive total and "0 ml logged" and
  /// "haven't touched the water card today" are the same state for UI.
  int waterMlForDate(DateTime date) {
    final box = HiveService.instance.healthBox;
    final key = 'water_ml_${istDateStr(date)}';
    final raw = box.get(key);
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return 0;
  }

  /// Every day with water logged: IST day -> ml (> 0). One pass over the
  /// `water_ml_<istDate>` keys [waterMlForDate] reads one at a time; the
  /// Nutrition History screen needs them all.
  Map<String, int> waterMlByDay() {
    const prefix = 'water_ml_';
    final box = HiveService.instance.healthBox;
    final out = <String, int>{};
    for (final key in box.keys) {
      final k = key.toString();
      if (!k.startsWith(prefix)) continue;
      final raw = box.get(key);
      final ml = raw is num ? raw.toInt() : 0;
      if (ml > 0) out[k.substring(prefix.length)] = ml;
    }
    return out;
  }

  /// ⑥ Batch 6 (W2.3) — the readiness check-in for the IST date containing
  /// [date], or null if none logged that day. Drives the active-workout
  /// re-entry gate (skip the sheet + re-apply the SAME mode on resume — never
  /// re-prompt) and the session adjustment.
  ReadinessCheckin? readinessForDate(DateTime date) {
    final box = HiveService.instance.healthBox;
    final raw = box.get('readiness_${istDateStr(date)}');
    if (raw is! Map) return null;
    return ReadinessCheckin.fromMap(raw);
  }

  /// ⑥ Batch 6 (W3.7) — every logged readiness check-in, NEWEST FIRST (scans
  /// `readiness_<istDate>` keys). Feeds the PRO Weekly-Report readiness trend.
  List<ReadinessCheckin> readinessHistory() {
    final box = HiveService.instance.healthBox;
    final out = <ReadinessCheckin>[];
    for (final entry in box.toMap().entries) {
      if (!entry.key.toString().startsWith('readiness_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      out.add(ReadinessCheckin.fromMap(raw));
    }
    out.sort((a, b) => b.date.compareTo(a.date)); // lexical YYYY-MM-DD desc
    return out;
  }

  /// Every VALID body-measurement record, NEWEST FIRST (L2b Landing A, OI-297;
  /// scans the `measurement_<istDate>` keys).
  ///
  /// The read path for what a person sees or the coach is told: the AI snapshot
  /// goes through [latestBySite], and the Landing B history provider (and so
  /// the sheet and the prompt) goes through this list. (The sync push and the restore handle the raw records
  /// themselves; Landing A does not change them.)
  ///
  /// A record is valid when its `date` is a real IST calendar day written
  /// `YYYY-MM-DD` that is not later than today (a wrong device clock stored a
  /// future date: it would otherwise be the "newest" value and shadow every
  /// real entry until the day came), and an entry keeps only the sites whose
  /// value, rounded to 0.1 cm the way the writer rounds it, is inside the
  /// [kBodyMeasurementSpecs] bounds, and holds that rounded value (a waist an
  /// older build stored as 49.96 reads as the 50.0 the writer would store, so
  /// the writer and this reader accept the same inputs); a record with no such
  /// site is dropped. Order: `date` descending, then `updated_at_ms` descending
  /// (a non-number counts as 0: restored and pulled records carry none), then
  /// the Hive key descending, so two records with one date still sort the same
  /// way on every run. Every read is a type test, never a cast: a malformed
  /// record is skipped, it cannot throw.
  List<MeasurementEntry> measurementHistory() {
    final box = HiveService.instance.healthBox;
    final today = istTodayStr();
    final rows = <_MeasurementRow>[];
    for (final key in box.keys) {
      if (key is! String || !key.startsWith('measurement_')) continue;
      final raw = box.get(key);
      if (raw is! Map) continue;
      final date = raw['date'];
      if (date is! String || !_isRealIstDateKey(date)) continue;
      if (date.compareTo(today) > 0) continue;
      final sites = <String, double>{};
      for (final site in kBodyMeasurementSites) {
        final v = raw[site];
        if (v is! num) continue;
        final cm = roundMeasurementToTenth(v.toDouble());
        if (isValidBodyMeasurementCm(site, cm)) sites[site] = cm;
      }
      if (sites.isEmpty) continue;
      final stamp = raw['updated_at_ms'];
      rows.add(_MeasurementRow(
        key: key,
        updatedAtMs: stamp is num ? stamp : 0,
        entry: MeasurementEntry(date: date, sites: sites),
      ));
    }
    rows.sort((a, b) {
      final byDate = b.entry.date.compareTo(a.entry.date);
      if (byDate != 0) return byDate;
      final byStamp = b.updatedAtMs.compareTo(a.updatedAtMs);
      if (byStamp != 0) return byStamp;
      return b.key.compareTo(a.key);
    });
    return [for (final r in rows) r.entry];
  }

  /// The newest valid value of each site, with the day it was logged
  /// (`latestBySiteOf(measurementHistory())`). A site never measured is absent.
  Map<String, ({double cm, String date})> latestBySite() =>
      latestBySiteOf(measurementHistory());

  /// PURE: the newest value per site in [newestFirst], which MUST be ordered
  /// newest first (the order [measurementHistory] returns; a debug build
  /// asserts that no date is later than the one before it, because an
  /// oldest-first list would silently return the OLDEST value per site). The
  /// result is built by walking [kBodyMeasurementSites], so its key order is
  /// the registry's and not the order the records happen to sit in the box. A
  /// site whose newest record holds no valid value falls through to the newest
  /// older record that does.
  static Map<String, ({double cm, String date})> latestBySiteOf(
      List<MeasurementEntry> newestFirst) {
    assert(() {
      for (var i = 1; i < newestFirst.length; i++) {
        if (newestFirst[i].date.compareTo(newestFirst[i - 1].date) > 0) {
          return false;
        }
      }
      return true;
    }(), 'latestBySiteOf needs its input newest first');
    final out = <String, ({double cm, String date})>{};
    for (final site in kBodyMeasurementSites) {
      for (final entry in newestFirst) {
        final cm = entry.sites[site];
        if (cm == null) continue;
        out[site] = (cm: cm, date: entry.date);
        break;
      }
    }
    return out;
  }

  /// PURE: the OLDEST value per site in [newestFirst] (the first entry that
  /// holds the site), with the day it was logged (L2b Landing C: the Progress
  /// comparison card's "change since" baseline). [newestFirst] MUST be ordered
  /// newest first, the order [measurementHistory] returns; the scan therefore
  /// starts at the END of the list, and a debug build asserts the order because
  /// a release build would silently return the newest value as the "first"
  /// (the only producer of the list is [measurementHistory]). Like
  /// [latestBySiteOf] the result is built by walking [kBodyMeasurementSites], so
  /// its key order is the registry's, and a site never measured is absent.
  static Map<String, ({double cm, String date})> firstBySiteOf(
      List<MeasurementEntry> newestFirst) {
    assert(() {
      for (var i = 1; i < newestFirst.length; i++) {
        if (newestFirst[i].date.compareTo(newestFirst[i - 1].date) > 0) {
          return false;
        }
      }
      return true;
    }(), 'firstBySiteOf needs its input newest first');
    final out = <String, ({double cm, String date})>{};
    for (final site in kBodyMeasurementSites) {
      for (var i = newestFirst.length - 1; i >= 0; i--) {
        final cm = newestFirst[i].sites[site];
        if (cm == null) continue;
        out[site] = (cm: cm, date: newestFirst[i].date);
        break;
      }
    }
    return out;
  }

  /// Every past or present day with steps above 0: the IST day -> the count.
  /// One pass over the `step_<istDate>` rows (`type` `step_log`), the ones
  /// `todayStepLogOf` reads for today.
  Map<String, double> stepsByDay() {
    const prefix = 'step_';
    final box = HiveService.instance.healthBox;
    final out = <String, double>{};
    for (final key in box.keys) {
      if (key is! String || !key.startsWith(prefix)) continue;
      final raw = box.get(key);
      if (raw is! Map || raw['type'] != 'step_log') continue;
      final steps = raw['steps'];
      final day = key.substring(prefix.length);
      if (steps is num && steps > 0 && _isRealIstDateKey(day)) {
        out[day] = steps.toDouble();
      }
    }
    return out;
  }

  /// The stored [StepsReread.markerKey] as it is: the day of the last pass that
  /// had every past day answered. Null before the first.
  Object? stepsCheckedOn() =>
      HiveService.instance.healthBox.get(StepsReread.markerKey);
}

/// One valid body-measurement day as [HealthReadService.measurementHistory]
/// returns it: the IST day (`YYYY-MM-DD`) and the sites of that record whose
/// value is within bounds (centimetres, registry tokens only).
class MeasurementEntry {
  const MeasurementEntry({required this.date, required this.sites});

  final String date;
  final Map<String, double> sites;
}

/// A [MeasurementEntry] with the two tie-break keys the sort needs.
class _MeasurementRow {
  const _MeasurementRow({
    required this.key,
    required this.updatedAtMs,
    required this.entry,
  });

  final String key;
  final num updatedAtMs;
  final MeasurementEntry entry;
}

final RegExp _istDateKeyShape = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// True when [s] is exactly `YYYY-MM-DD` AND names a day that exists. Dart
/// normalises an impossible date instead of failing (`DateTime.utc(2026, 13,
/// 45)` is a valid object, and so is `DateTime.tryParse('2026-02-30')`), so
/// the check is numeric: the three parts must come back unchanged from a
/// `DateTime.utc`. Not a string rebuilt with `padLeft` (the date-key drift
/// gate bans that).
bool _isRealIstDateKey(String s) {
  if (!_istDateKeyShape.hasMatch(s)) return false;
  final y = int.parse(s.substring(0, 4));
  final m = int.parse(s.substring(5, 7));
  final d = int.parse(s.substring(8, 10));
  final t = DateTime.utc(y, m, d);
  return t.year == y && t.month == m && t.day == d;
}
