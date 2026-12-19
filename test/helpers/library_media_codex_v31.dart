// Seed v31 (docs/plans/2026-12-02-media-codex-95.md): 95 rows (76 E, 19 N) gained their three media keys. A test that rebuilds a
// bundle shipped BEFORE v31 from the current asset removes them in its DIGEST expression only; its Hive box is still seeded from the
// unstripped rebuild, so "every other row is unchanged" stays true across the upgrade. Compose it AFTER withoutMediaV29:
// `.map(withoutMediaV29).map(withoutMediaV31)`. The ids are written out by hand; library_media_codex_95_contract_test.dart pins the
// same set with its slugs from an independent literal.
const mediaCodexRowIdsV31 = {
  'E010', 'E030', 'E054', 'E064', 'E066', 'E074', 'E077', 'E078', 'E085', 'E093', 'E095', 'E110', 'E112', 'E114', 'E119',
  'E121', 'E122', 'E124', 'E134', 'E136', 'E139', 'E143', 'E145', 'E147', 'E148', 'E149', 'E152', 'E159', 'E166', 'E176',
  'E177', 'E182', 'E186', 'E189', 'E190', 'E191', 'E200', 'E202', 'E205', 'E206', 'E207', 'E209', 'E213', 'E214', 'E216',
  'E219', 'E220', 'E221', 'E226', 'E234', 'E251', 'E252', 'E253', 'E254', 'E257', 'E261', 'E262', 'E266', 'E267', 'E268',
  'E269', 'E271', 'E272', 'E273', 'E274', 'E275', 'E276', 'E277', 'E278', 'E280', 'E281', 'E284', 'E286', 'E289', 'E290',
  'E292', 'N01', 'N02', 'N03', 'N04', 'N07', 'N08', 'N09', 'N10', 'N11', 'N12', 'N13', 'N14', 'N15', 'N16', 'N17', 'N18',
  'N19', 'N20', 'N21',
};
const _mediaKeysV31 = ['media_slug', 'media_version', 'media_source'];

/// [row] as it shipped before v31: a copy without the media keys for the 95 rows, every other row as given.
Map<String, dynamic> withoutMediaV31(Map<String, dynamic> row) => mediaCodexRowIdsV31.contains(row['id'])
    ? {
        for (final e in row.entries)
          if (!_mediaKeysV31.contains(e.key)) e.key: e.value
      }
    : row;
