// Seed v32 (docs/plans/2026-12-05-media-codex-v32.md): 9 rows (7 E, 2 N) gained their three media keys; E282 Doorway Isometric
// Curl left the core list and, with E283 Table Curl, lost `variant_family` (no automatic pick reaches either); E254 Doorframe Curl
// joined the core list at every level and the biceps_curl family. A test that rebuilds a bundle shipped BEFORE v32 from the current
// asset passes each row through [beforeV32] in its DIGEST expression only (compose it LAST: `... .map(withoutMediaV31).map(beforeV32)`);
// its Hive box is still seeded from the unchanged rebuild. The ids are written out by hand; library_media_codex_v32_contract_test.dart
// pins the same set with its slugs from an independent literal.
const mediaCodexRowIdsV32 = {'E132', 'E090', 'E246', 'E270', 'E080', 'E181', 'E208', 'N22', 'N05'};

/// The rows v32 changed beyond the media keys (their v31 values are restored by [beforeV32]).
const pickEligibilityRowIdsV32 = {'E282', 'E283', 'E254'};

const _mediaKeysV32 = ['media_slug', 'media_version', 'media_source'];
const _allLevels = ['beginner', 'intermediate', 'advanced'];

/// [row] as it shipped at v31: the 9 rows without the media keys; E282 back on the core list at every level with
/// `variant_family: biceps_curl`; E283 with `variant_family: biceps_curl`; E254 off the core list with no family. The family key
/// goes back where the importer writes it (right after `high_impact`, before any media key). Every other row as given.
Map<String, dynamic> beforeV32(Map<String, dynamic> row) {
  final id = row['id'];
  if (mediaCodexRowIdsV32.contains(id)) {
    return {
      for (final e in row.entries)
        if (!_mediaKeysV32.contains(e.key)) e.key: e.value
    };
  }
  if (id == 'E254') {
    return {
      for (final e in row.entries)
        if (e.key != 'variant_family') e.key: e.key == 'core_levels' ? const <String>[] : e.value
    };
  }
  if (id == 'E282' || id == 'E283') {
    final out = <String, dynamic>{};
    for (final e in row.entries) {
      out[e.key] = id == 'E282' && e.key == 'core_levels' ? _allLevels : e.value;
      if (e.key == 'high_impact') out['variant_family'] = 'biceps_curl';
    }
    return out;
  }
  return row;
}
