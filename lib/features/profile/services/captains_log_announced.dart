// AS2c (OI-705's blocker, design decision 13): which entries of the Captain's
// Log Home has announced. Plan docs/plans/athlete-state-as2c-home-news.md, D1.
//
// One map in the user's own box, `CaptainsLogKind.name` -> the IST day of the
// announcement, or [kCaptainsLogRead]. Local only: never pushed or restored,
// wiped with the box at sign-out. AS4a-2 adds one more key, [kCaptainsLogIntro]:
// Home's one word about a log that is still empty (plan
// docs/plans/athlete-state-as4a2-whats-coming.md, D3).

import 'package:icanbefitter/core/services/hive_service.dart';

import 'captains_log.dart';

/// The user has put the card away, opened the log, or had the entry before the
/// first look.
const String kCaptainsLogRead = 'read';

/// The key of the introduction; no entry has this name.
const String kCaptainsLogIntro = 'intro';

/// What a look adds to [stored]; null when there is nothing to write.
///
/// With no map stored this look is the baseline: everything known is `read`, so
/// a log that came with the user is never called new. From then on whatever
/// becomes known is news.
///
/// While neither an entry nor the introduction was ever written, a look that
/// finds nothing known introduces the log today. News wins over it: an entry
/// that becomes known on that day also marks the introduction read, so the two
/// are never both today's.
Map<String, String>? captainsLogAfterLook(
  Map<dynamic, dynamic>? stored,
  Set<CaptainsLogKind> known,
  String today,
) {
  if (stored == null && known.isNotEmpty) {
    return {for (final k in known) k.name: kCaptainsLogRead};
  }
  final news = {
    for (final k in known)
      if (!stored!.containsKey(k.name)) k.name: today,
  };
  if (news.isNotEmpty) {
    return {
      ...news,
      if (captainsLogIntroOn(stored, today)) kCaptainsLogIntro: kCaptainsLogRead,
    };
  }
  final met = stored != null &&
      (stored.containsKey(kCaptainsLogIntro) ||
          CaptainsLogKind.values.any((k) => stored.containsKey(k.name)));
  return met ? null : {kCaptainsLogIntro: today};
}

/// Whether the log is introduced on [day].
bool captainsLogIntroOn(Map<dynamic, dynamic>? stored, String day) =>
    stored?[kCaptainsLogIntro] == day;

/// The entries announced on [day], in the log's order: the card's content.
List<CaptainsLogKind> captainsLogAnnouncedOn(
        Map<dynamic, dynamic>? stored, String day) =>
    [
      for (final k in CaptainsLogKind.values)
        if (stored?[k.name] == day) k,
    ];

/// The one reader and the one writer of the map. The caller has checked the
/// account in the same synchronous stretch.
class CaptainsLogAnnounced {
  CaptainsLogAnnounced._();

  static const String key = 'captains_log_announced';

  /// [readable] false: the box threw or holds another shape. The caller then
  /// shows no card and writes nothing.
  static ({bool readable, Map<dynamic, dynamic>? map}) read() {
    try {
      final raw = HiveService.instance.userBox.get(key);
      if (raw == null) return (readable: true, map: null);
      if (raw is Map) return (readable: true, map: raw);
    } catch (_) {
      // Falls through: unreadable.
    }
    return (readable: false, map: null);
  }

  /// The box is resolved before the first await. False when the write failed:
  /// the entry is announced again at the next look, which costs one card.
  static Future<bool> write(Map<dynamic, dynamic> map) async {
    try {
      await HiveService.instance.userBox
          .put(key, Map<String, dynamic>.from(map));
      return true;
    } catch (_) {
      return false;
    }
  }
}
