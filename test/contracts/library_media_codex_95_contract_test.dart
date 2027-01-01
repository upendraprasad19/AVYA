// test/contracts/library_media_codex_95_contract_test.dart
//
// Library v31 (docs/plans/2026-12-02-media-codex-95.md): the 95 Codex animations the founder reviewed on 2026-12-02 (76 E rows, 19 N
// rows). The id -> slug pairs below are written out by hand, independently of the media table, the picks record and the seed
// helper (test/helpers/library_media_codex_v31.dart), so editing one of those together with its counterpart cannot turn this red
// test green. The twelve rows still in review at Codex (and E132 Pallof Press, the cable artwork) must have NO animation yet.
//
// A plain test(), not testWidgets (CLAUDE.md section 4.9).
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/library_media_codex_v31.dart';
import '../helpers/library_media_codex_v32.dart';

const _slugs = <String, String>{
  'E010': '9151-pike-push-up',
  'E030': '9133-chest-supported-row',
  'E054': '9106-plank',
  'E064': '9157-rowing-machine',
  'E066': '9101-box-jump',
  'E074': '9164-dragon-flag',
  'E077': '9175-baithak-hindu-squat',
  'E078': '9172-surya-namaskar',
  'E085': '9165-cat-cow-stretch',
  'E093': '9132-band-pull-apart',
  'E095': '9138-preacher-curl',
  'E110': '9125-lateral-band-walk',
  'E112': '9177-box-squat',
  'E114': '9198-landmine-press',
  'E119': '9195-chest-squeeze-press',
  'E121': '9142-renegade-row',
  'E122': '9190-spider-curl',
  'E124': '9136-inverted-row',
  'E134': '9103-copenhagen-plank',
  'E136': '9163-crab-walk',
  'E139': '9156-battle-ropes',
  'E143': '9127-skater-squat',
  'E145': '9126-lateral-lunge',
  'E147': '9129-sumo-squat',
  'E148': '9180-reverse-nordic-curl',
  'E149': '9179-jefferson-squat',
  'E152': '9170-squat-to-stand',
  'E159': '9166-child-s-pose',
  'E166': '9168-hamstring-stretch-standing',
  'E176': '9108-v-up',
  'E177': '9104-hollow-body-hold',
  'E182': '9173-yoke-walk',
  'E186': '9197-kettlebell-goblet-press',
  'E189': '9176-banded-hip-thrust',
  'E190': '9191-trx-row',
  'E191': '9200-trx-pushup',
  'E200': '9171-hindu-warrior-flow',
  'E202': '9206-jumping-jacks',
  'E205': '9203-arm-circles',
  'E206': '9208-neck-rotations',
  'E207': '9209-torso-twists',
  'E209': '9207-leg-swings',
  'E213': '9204-dead-hang',
  'E214': '9161-slow-walking',
  'E216': '9162-standing-quad-stretch',
  'E219': '9159-cross-body-shoulder-stretch',
  'E220': '9158-chest-doorway-stretch',
  'E221': '9160-deep-breathing',
  'E226': '9178-frog-pumps',
  'E234': '9196-floor-press',
  'E251': '9107-side-plank',
  'E252': '9130-wall-sit',
  'E253': '9113-bodyweight-good-morning',
  'E254': '9184-doorframe-curl',
  'E257': '9122-glute-kickback',
  'E261': '9183-bodyweight-rear-delt-raise',
  'E262': '9148-elevated-pike-push-up',
  'E266': '9189-sliding-lat-pull',
  'E267': '9135-doorway-isometric-lat-pull',
  'E268': '9143-self-resisted-bicep-curl',
  'E269': '9146-towel-bicep-curl',
  'E271': '9201-wall-triceps-extension',
  'E272': '9188-prone-y-raise',
  'E273': '9153-towel-lateral-raise',
  'E274': '9140-prone-t-raise',
  'E275': '9185-doorway-isometric-row',
  'E276': '9144-standing-towel-pull-apart',
  'E277': '9141-prone-w-raise',
  'E278': '9147-towel-lat-pulldown',
  'E280': '9139-prone-lat-pull-hold',
  'E281': '9193-towel-hammer-curl',
  'E284': '9154-towel-triceps-extension',
  'E286': '9155-wall-triceps-press',
  'E289': '9150-isometric-lateral-raise',
  'E290': '9187-prone-shoulder-extension',
  'E292': '9128-sliding-leg-curl',
  'N01': '9102-bird-dog',
  'N02': '9181-spanish-squat',
  'N03': '9182-tibialis-raise',
  'N04': '9167-couch-stretch',
  'N07': '9194-zottman-curl',
  'N08': '9123-hamstring-walkout',
  'N09': '9114-clamshell',
  'N10': '9112-backpack-squat',
  'N11': '9111-backpack-romanian-deadlift',
  'N12': '9131-backpack-bent-over-row',
  'N13': '9149-incline-pike-push-up',
  'N14': '9120-dumbbell-sumo-squat',
  'N15': '9118-dumbbell-split-squat',
  'N16': '9121-dumbbell-walking-lunge',
  'N17': '9117-dumbbell-lateral-lunge',
  'N18': '9116-dumbbell-hip-thrust',
  'N19': '9115-dumbbell-glute-bridge',
  'N20': '9119-dumbbell-sumo-deadlift',
  'N21': '9124-kettlebell-romanian-deadlift',
};

// The twelve rows whose Codex artwork was still in review at v31. Library v32 (docs/plans/2026-12-05-media-codex-v32.md) released
// nine of them (library_media_codex_v32_contract_test.dart pins those); the founder left out the other three (9134 E282 Doorway
// Isometric Curl, 9186 E263 Prone Reverse Snow Angel, 9192 E283 Table Curl), which still have no media.
const _waiting = ['E282', 'E263', 'E283'];

Map<String, dynamic> _json(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  final lib = {
    for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>())
      r['id'] as String: r,
  };
  final table = _json('scripts/data/library_media_v16.json');
  final rows = (table['rows'] as Map).cast<String, dynamic>();
  final files = (table['files'] as Map).cast<String, dynamic>();

  test('the set is 95 rows: 76 E and 19 N, gif numbers 9101-9209, every one distinct', () {
    expect(_slugs.length, 95);
    expect(_slugs.keys.where((k) => k.startsWith('E')).length, 76);
    expect(_slugs.keys.where((k) => k.startsWith('N')).length, 19);
    final gifs = {for (final s in _slugs.values) s.substring(0, 4)};
    expect(gifs.length, 95);
    expect(gifs.every((g) => int.parse(g) >= 9101 && int.parse(g) <= 9209), isTrue);
  });

  test('every row of the set carries exactly its three media keys, last, in order', () {
    for (final e in _slugs.entries) {
      final row = lib[e.key]!;
      expect(row['media_slug'], e.value, reason: e.key);
      expect(row['media_version'], 1, reason: e.key);
      expect(row['media_source'], 'wardroom', reason: e.key);
      final keys = row.keys.toList();
      expect(keys.sublist(keys.length - 3), ['media_slug', 'media_version', 'media_source'], reason: '${e.key}: media keys come last');
    }
  });

  test('the table maps the same rows to the same slugs, and each file is active with its first frame bundled as a still', () {
    for (final e in _slugs.entries) {
      expect(rows[e.key], e.value, reason: e.key);
      final f = files[e.value] as Map<String, dynamic>;
      expect(f['status'], 'active', reason: e.value);
      expect(f['gif'], e.value.substring(0, 4));
      expect((f['webp_bytes'] as int) <= 1500000, isTrue, reason: e.value);
      expect(File('assets/exercise_stills/${e.value}.webp').existsSync(), isTrue, reason: e.value);
    }
  });

  test('no other row gained a 91xx/92xx animation (v32 added its nine), and the helper ids are the same 95 rows', () {
    final mapped = {for (final e in rows.entries) if ((e.value as String).startsWith('91') || (e.value as String).startsWith('92')) e.key};
    expect(mapped.difference(mediaCodexRowIdsV32), _slugs.keys.toSet());
    expect(mapped.intersection(mediaCodexRowIdsV32), mediaCodexRowIdsV32, reason: 'denominator: the v32 rows are mapped too');
    expect(mediaCodexRowIdsV31, _slugs.keys.toSet(), reason: 'the digest-strip helper names exactly these rows');
  });

  test('the rows the founder left out have no animation', () {
    for (final id in _waiting) {
      expect(lib.containsKey(id), isTrue, reason: 'precondition $id');
      expect(lib[id]!.containsKey('media_slug'), isFalse, reason: id);
      expect(rows.containsKey(id), isFalse, reason: id);
    }
  });
}
