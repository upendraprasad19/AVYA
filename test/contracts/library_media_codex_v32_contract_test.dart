// test/contracts/library_media_codex_v32_contract_test.dart
//
// Library v32 (docs/plans/2026-12-05-media-codex-v32.md, founder 2026-12-05): nine more Codex animations the founder approved in the
// review gallery (104 of the 107 rows that had none), and the three left out kept away from every automatic pick. The slugs are
// written out here as data, independent of the media table and of the digest helper (test/helpers/library_media_codex_v32.dart).
//
// Run: flutter test test/contracts/library_media_codex_v32_contract_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/library_media_codex_v32.dart';

const _slugs = {
  'E132': '9105-pallof-press',
  'N22': '9109-weighted-russian-twist',
  'E090': '9110-suitcase-carry',
  'E246': '9137-machine-low-row',
  'E270': '9152-self-resisted-triceps-extension',
  'E080': '9169-hip-flexor-stretch',
  'E181': '9174-zercher-carry',
  'N05': '9202-90-90-hip-switch',
  'E208': '9205-hip-circles',
};

/// Left out by the founder: rejected artwork (E282) or "remove" (E263, E283). None has media.
const _leftOut = ['E282', 'E263', 'E283'];

Map<String, dynamic> _json(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  final lib = {
    for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>())
      r['id'] as String: r,
  };
  final table = _json('scripts/data/library_media_v16.json');
  final rows = (table['rows'] as Map).cast<String, dynamic>();
  final files = (table['files'] as Map).cast<String, dynamic>();

  test('the nine rows carry exactly their three media keys, last, and the table maps them to active files with bundled stills', () {
    expect(_slugs.keys.toSet(), mediaCodexRowIdsV32, reason: 'the digest helper names exactly these rows');
    for (final e in _slugs.entries) {
      final row = lib[e.key]!;
      expect(row['media_slug'], e.value, reason: e.key);
      expect(row['media_version'], 1, reason: e.key);
      expect(row['media_source'], 'wardroom', reason: e.key);
      final keys = row.keys.toList();
      expect(keys.sublist(keys.length - 3), ['media_slug', 'media_version', 'media_source'], reason: e.key);
      expect(rows[e.key], e.value, reason: e.key);
      final f = files[e.value] as Map<String, dynamic>;
      expect(f['status'], 'active', reason: e.value);
      expect((f['webp_bytes'] as int) <= 1500000, isTrue, reason: e.value);
      expect(File('assets/exercise_stills/${e.value}.webp').existsSync(), isTrue, reason: e.value);
    }
  });

  test('the three left out have no animation', () {
    for (final id in _leftOut) {
      expect(lib[id]!.containsKey('media_slug'), isFalse, reason: id);
      expect(rows.containsKey(id), isFalse, reason: id);
    }
  });

  // Founder 2026-12-05 "Block both": core_levels [] and no variant_family is the library's retired shape, which the core-list pool
  // cannot reach (no core level, no family to fill from) and the core-list gate's hard zero forbids picking.
  test('E282 and E283 have the retired shape (no core level, no family); both stay active and findable', () {
    for (final id in ['E282', 'E283']) {
      expect(lib[id]!['core_levels'], isEmpty, reason: id);
      expect(lib[id]!.containsKey('variant_family'), isFalse, reason: id);
      expect(lib[id]!['is_active'], isTrue, reason: id);
    }
  });

  test('E254 Doorframe Curl took E282\'s place: core at every level, biceps_curl, same doorway kit and elbow tag, animated', () {
    final e254 = lib['E254']!;
    expect(e254['core_levels'], ['beginner', 'intermediate', 'advanced']);
    expect(e254['variant_family'], 'biceps_curl');
    expect(e254['equipment_needed'], lib['E282']!['equipment_needed']);
    expect(e254['injury_contraindications'], lib['E282']!['injury_contraindications']);
    expect(e254['movement_pattern'], lib['E282']!['movement_pattern']);
    expect(e254['media_slug'], '9184-doorframe-curl');
  });
}
