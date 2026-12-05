// Batch M1 (plan R10, R1): CI-run links between the committed media provenance table
// (`scripts/data/library_media_v16.json`), the committed media map
// (`scripts/data/library_batch_c_media_map.json`) and the committed library
// (`assets/data/exercise_library.json`).
//
// CI has no Wardroom ledger and no animation files, so `webp_sha256`, `webp_bytes` and `frames`
// are SHAPE-checked here and verified against the real files only by the builder
// (`scripts/build_library_media_v16.js`) and by the live verify of the upload tool. What this file
// proves is that the table, the map and the library cannot drift apart unnoticed: a row mapped to
// the wrong animation, two files claiming one gif number, a released held row that would ship
// without media, a taken-down file that is still mapped.
//
// Every leg is also run against a deliberately broken copy of the real data: a leg that passes when
// its input is absent would guard nothing.
//
// R10 (c) is checked on both sides here: every `rows` id's library row carries the table's slug, `media_version`
// and `media_source`, and a library row with any media key is a `rows` id with all three.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/migration_ledger_hash_lib.dart' show sha256Hex;
import '../helpers/library_media_table_checks.dart';
import '../helpers/library_old_rows_input_checks.dart';

Json _readObject(String path) => jsonDecode(File(path).readAsStringSync()) as Json;

T _copy<T>(T v) => jsonDecode(jsonEncode(v)) as T;

void main() {
  final table0 = _readObject('scripts/data/library_media_v16.json');
  final map0 = _readObject('scripts/data/library_batch_c_media_map.json');
  final lib0 = jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List<dynamic>;

  late Json table;
  late Json map;
  late List<dynamic> lib;
  setUp(() {
    table = _copy(table0);
    map = _copy(map0);
    lib = _copy(lib0);
  });

  Json files() => table['files'] as Json;
  Json rows() => table['rows'] as Json;
  Json meta() => table['_meta'] as Json;
  String slugOf(String id) => rows()[id] as String;

  /// Makes the library agree with the table's mapping (keys on every rows id, none elsewhere), the state the importer produces.
  void syncLibraryToTable() {
    final r = rows().cast<String, String>();
    for (final row in lib.cast<Json>()) {
      for (final k in ['media_slug', 'media_version', 'media_source']) {
        row.remove(k);
      }
      final slug = r[row['id']];
      if (slug != null) {
        row['media_slug'] = slug;
        row['media_version'] = 1;
        row['media_source'] = 'wardroom';
      }
    }
  }

  Json libRow(String id) => lib.cast<Json>().firstWhere((r) => r['id'] == id);

  final oldId = RegExp(r'^E\d+$');

  /// The table and library as they were BEFORE the old-rows release (Batch M1's state): no E row, no E-only file (leg (h) would
  /// call it active and unused), no old_rows meta, no media key on an E row. The (f) tests below build their scenarios on it, so
  /// they keep proving what they name now that the real table carries E rows.
  void stripOldRows() {
    final r = rows();
    final eIds = r.keys.where(oldId.hasMatch).toList();
    final eSlugs = {for (final id in eIds) r[id] as String};
    for (final id in eIds) {
      r.remove(id);
    }
    final stillUsed = r.values.toSet();
    for (final s in eSlugs) {
      if (!stillUsed.contains(s)) files().remove(s);
    }
    meta()['old_rows'] = null;
    syncLibraryToTable();
  }

  /// [has], when given, must appear in the text of a violation of that leg, so a twin proves ITS sub-clause and not any other.
  void expectLeg(String leg, {String? has}) {
    final v = tableViolations(table, map, lib);
    final ofLeg = v.where((s) => s.startsWith('($leg)')).toList();
    expect(ofLeg, isNotEmpty, reason: 'leg ($leg) stayed green on a broken copy; all: $v');
    if (has != null) {
      expect(ofLeg.any((s) => s.contains(has)), isTrue, reason: 'no ($leg) violation names "$has"; got $ofLeg');
    }
  }

  Json fileOf(String id) => files()[slugOf(id)] as Json;
  Json versionOf(String id) => (fileOf(id)['versions'] as List).first as Json;

  group('the committed table against the committed map and library', () {
    test('every leg of R10 (a)-(h) and R1 holds on the real data', () {
      expect(tableViolations(table0, map0, lib0), isEmpty);
    });

    test('the table has the G/N shape (644 rows on 643 files: 617 on 616 from M1, the four Batch C2b twins, the two library v30 rows, the 19 N rows of library v31 and N22 / N05 of library v32) plus the old rows: every file is referenced, all active, nothing held back', () {
      final newRows = rows().keys.where((k) => !oldId.hasMatch(k)).toList();
      final newSlugs = {for (final k in newRows) slugOf(k)};
      expect(newRows.length, 644, reason: 'the G/N rows: M1 base 617, the four Batch C2b twins (G1368 G1489 G2567 G0474), library v30 (G0592 G0979), the 19 N rows of library v31 and N22 / N05 of library v32');
      expect(newSlugs.length, 643);
      expect(files().keys.toSet(), rows().values.toSet(), reason: 'every file is referenced by a row and every row names a file');
      expect(files().values.every((f) => (f as Json)['status'] == 'active'), isTrue);
      final eCount = rows().keys.where(oldId.hasMatch).length;
      expect((meta()['old_rows'] as Json)['entries'], eCount);
      expect(meta()['taken_down'], isEmpty);
      expect(meta()['bucket'], 'exercise-media');
      expect(meta()['webp_bytes_max'], 1500000);
    });

    test('N06 and G3643 share one slug and one files entry (one gif number, one file)', () {
      expect(slugOf('N06'), slugOf('G3643'));
      expect(slugOf('N06'), startsWith('3643-'));
    });

    // Library v32 (docs/plans/2026-12-05-media-codex-v32.md) gave N22 and N05, the last two shipped G/N rows without a gif, their
    // Codex animation: every shipped G/N row is now mapped. Leg (e) below still proves a gif-less row is refused.
    test('every shipped G/N row has a gif and is in rows (none was left without an animation by library v32)', () {
      final shipped = [for (final r in lib) if ((r as Json)['source'] == 'exercise-gif-set') r['id'] as String];
      expect(shipped.length, greaterThan(600), reason: 'denominator');
      final noGif = [for (final id in shipped) if (gifOfMap(map, id).isEmpty) id];
      expect(noGif, isEmpty);
      for (final id in shipped) {
        expect(rows().containsKey(id), isTrue, reason: id);
      }
    });
  });

  group('each leg turns red on a broken copy of the real data (a leg green on absent input guards nothing)', () {
    test('(b) two slugs with one gif number', () {
      final slug = slugOf('G0103');
      final copy = _copy(files()[slug]);
      files()['${slug.substring(0, 4)}-another-name'] = copy;
      expectLeg('b');
    });

    test('(a) a rows slug whose prefix is another number', () {
      rows()['G0103'] = (rows()['G0103'] as String).replaceFirst(RegExp(r'^\d{4}'), '9999');
      expectLeg('a');
    });

    test('(g) a slug name part edited (key renamed in files and rows)', () {
      final slug = slugOf('G0103');
      final renamed = '$slug-x';
      files()[renamed] = files().remove(slug);
      for (final k in rows().keys.toList()) {
        if (rows()[k] == slug) rows()[k] = renamed;
      }
      expectLeg('g');
    });

    test('(d) webp_bytes over the cap', () {
      (files()[slugOf('G0103')] as Json)['webp_bytes'] = 1500001;
      expectLeg('d');
    });

    // N05 has its gif since library v32, so the gif-less row is made on the copy: its map entry loses `_gif` while rows keeps it.
    test('(e) an N05 row whose map entry has no gif', () {
      (map['N05'] as Json).remove('_gif');
      expectLeg('e');
      expectLeg('c');
    });

    test('(e) one rows entry deleted', () {
      rows().remove('G0103');
      expectLeg('e');
    });

    test('(e) a library row added with a map gif and no table row', () {
      lib.add({'id': 'G9999', 'source': 'exercise-gif-set'});
      map['G9999'] = {'_gif': '0001'};
      expectLeg('e');
    });

    test('(c) a rows id that is not a row of the library (a held row)', () {
      rows()['G9998'] = slugOf('G0103');
      map['G9998'] = {'_gif': slugOf('G0103').substring(0, 4)};
      expectLeg('c');
    });

    test('(c) a triple stripped from a mapped library row', () {
      for (final k in ['media_slug', 'media_version', 'media_source']) {
        libRow('G0103').remove(k);
      }
      expectLeg('c');
    });

    test('(c) a media_version changed on a library row', () {
      libRow('G0103')['media_version'] = 2;
      expectLeg('c');
    });

    test('(c) a triple on a library row the table does not map', () {
      final unmapped = lib.cast<Json>().firstWhere((r) => !rows().containsKey(r['id']));
      unmapped['media_slug'] = slugOf('G0103');
      unmapped['media_version'] = 1;
      unmapped['media_source'] = 'wardroom';
      expectLeg('c');
    });

    test('(c) a partial triple on a mapped library row', () {
      libRow('G0103').remove('media_source');
      expectLeg('c');
    });

    test('(c) a media_source other than wardroom on a library row', () {
      libRow('G0103')['media_source'] = 'elsewhere';
      expectLeg('c');
    });

    test('(c) a partial triple on an unmapped library row', () {
      final unmapped = lib.cast<Json>().firstWhere((r) => !rows().containsKey(r['id']));
      unmapped['media_slug'] = slugOf('G0103');
      expectLeg('c');
    });

    test('(c) a wrong slug on a library row', () {
      libRow('G0103')['media_slug'] = slugOf('G0104');
      expectLeg('c');
    });

    test('(R1) a files entry dropped while a row still maps to it', () {
      files().remove(slugOf('G0103'));
      expectLeg('R1');
    });

    test('(R1) a slug that breaks the regex', () {
      final slug = slugOf('G0103');
      files()['${slug.substring(0, 4)}-Bad_Slug'] = files().remove(slug);
      rows()['G0103'] = '${slug.substring(0, 4)}-Bad_Slug';
      expectLeg('R1');
    });

    test('(h) a taken_down slug listed in _meta without its status', () {
      meta()['taken_down'] = [slugOf('G0103')];
      expectLeg('h');
    });

    test('(h) a taken_down status that _meta does not list', () {
      (files()[slugOf('G0103')] as Json)['status'] = 'taken_down';
      expectLeg('h');
    });

    test('(h) taken down properly: listed, status set, rows removed, the gif subtracted by (e) - green', () {
      final slug = slugOf('G0103');
      meta()['taken_down'] = [slug];
      (files()[slug] as Json)['status'] = 'taken_down';
      for (final k in rows().keys.toList()) {
        if (rows()[k] == slug) rows().remove(k);
      }
      syncLibraryToTable();
      expect(tableViolations(table, map, lib), isEmpty);
    });

    test('(f) an E id in rows while _meta.old_rows is null', () {
      stripOldRows();
      rows()['E050'] = slugOf('G0103');
      expectLeg('f');
    });

    test('(f) _meta.old_rows.entries off by one', () {
      stripOldRows();
      rows()['E050'] = slugOf('G0103');
      meta()['old_rows'] = {'entries': 2, 'omitted': 0, 'sha256': 'a' * 64};
      expectLeg('f');
    });

    test('(f) the E row, its count and its hash all agree - green', () {
      stripOldRows();
      rows()['E050'] = slugOf('G0103');
      meta()['old_rows'] = {'entries': 1, 'omitted': 0, 'sha256': 'a' * 64};
      syncLibraryToTable();
      expect(tableViolations(table, map, lib), isEmpty);
    });

    test('(g) the founder file is accepted only as its exact gif, ledger id and slug', () {
      expect(rows()['E264'], '9001-table-row-clean', reason: 'positive control');
      expect(tableViolations(table, map, lib).where((s) => s.startsWith('(g)')), isEmpty);
    });

    test('(g) the founder gif with another ledger id', () {
      (files()['9001-table-row-clean'] as Json)['ledger_id'] = 'xxxxxrow-clean';
      expectLeg('g', has: 'founder file');
    });

    test('(g) the founder ledger id under another gif', () {
      fileOf('G0103')['ledger_id'] = 'table-row-clean';
      expectLeg('g', has: 'founder file');
    });

    test('(g) the founder file under another slug', () {
      files()['9001-row-clean'] = files().remove('9001-table-row-clean');
      rows()['E264'] = '9001-row-clean';
      expectLeg('g', has: '9001-row-clean');
    });

    test('(h) versions[0].file outside webp-720/', () {
      final f = files()[slugOf('G0103')] as Json;
      ((f['versions'] as List).first as Json)['file'] = '../outside/${slugOf('G0103')}.webp';
      expectLeg('h');
    });

    test('(h) an active file nothing maps to', () {
      rows().remove('G0103');
      expectLeg('h');
    });

    test('(h) media_version other than 1', () {
      final f = files()[slugOf('G0103')] as Json;
      ((f['versions'] as List).first as Json)['media_version'] = 2;
      expectLeg('h');
    });

    test('(h) a malformed sha256', () {
      (files()[slugOf('G0103')] as Json)['thumb_sha256'] = 'xyz';
      expectLeg('h');
    });
  });

  // Each sub-clause of (d), (f) and (h) has its own broken copy, and the violation must name the clause it is about: a clause
  // nobody exercises could be dropped and every other test would stay green (B-pass of Batch M1).
  group('each sub-clause of (d), (f) and (h) turns red on its own broken copy', () {
    test('(h) versions[0].file that does not start with webp-720/', () {
      versionOf('G0103')['file'] = 'thumbnails-192/${slugOf('G0103')}.webp';
      expectLeg('h', has: 'must start webp-720/');
    });

    test('(h) versions[0].file that does not end with .webp', () {
      versionOf('G0103')['file'] = 'webp-720/${slugOf('G0103')}.png';
      expectLeg('h', has: 'must start webp-720/');
    });

    test('(h) versions[0].file that holds .. inside webp-720/', () {
      versionOf('G0103')['file'] = 'webp-720/a..b.webp';
      expectLeg('h', has: 'must start webp-720/');
    });

    test('(h) two versions in M1', () {
      (fileOf('G0103')['versions'] as List).add(_copy(versionOf('G0103')));
      expectLeg('h', has: 'exactly one entry');
    });

    test('(h) no versions list', () {
      fileOf('G0103').remove('versions');
      expectLeg('h', has: 'exactly one entry');
    });

    test('(h) versions[0] sha that differs from the top-level sha', () {
      versionOf('G0103')['webp_sha256'] = 'b' * 64;
      expectLeg('h', has: 'differ from the top-level');
    });

    test('(h) versions[0] bytes that differ from the top-level bytes', () {
      versionOf('G0103')['webp_bytes'] = (fileOf('G0103')['webp_bytes'] as int) - 1;
      expectLeg('h', has: 'differ from the top-level');
    });

    test('(h) an unknown status', () {
      fileOf('G0103')['status'] = 'archived';
      expectLeg('h', has: 'unknown status');
    });

    for (final k in ['webp_sha256', 'thumb_sha256', 'source_gif_sha256']) {
      test('(h) a malformed $k', () {
        fileOf('G0103')[k] = 'XYZ' * 21 + 'a';
        expectLeg('h', has: '$k is not a sha256');
      });
      test('(h) a $k that is absent', () {
        fileOf('G0103').remove(k);
        expectLeg('h', has: '$k is not a sha256');
      });
    }

    for (final bad in <Object>[0, -3, '12', 1.5]) {
      test('(h) frames of $bad', () {
        fileOf('G0103')['frames'] = bad;
        expectLeg('h', has: 'frames is not a positive integer');
      });
      test('(h) thumb_bytes of $bad', () {
        fileOf('G0103')['thumb_bytes'] = bad;
        expectLeg('h', has: 'thumb_bytes is not a positive integer');
      });
    }

    for (final bad in <Object>[0, -1, '900', 12.5]) {
      test('(d) webp_bytes of $bad', () {
        fileOf('G0103')['webp_bytes'] = bad;
        expectLeg('d', has: 'webp_bytes is not a positive integer');
      });
    }

    for (final bad in <Object?>[0, -1, '1500000', null]) {
      test('(d) _meta.webp_bytes_max of $bad', () {
        meta()['webp_bytes_max'] = bad;
        expectLeg('d', has: '_meta.webp_bytes_max is not a positive integer');
      });
    }

    test('(f) old_rows set while no E row exists', () {
      stripOldRows();
      meta()['old_rows'] = {'entries': 0, 'omitted': 0, 'sha256': 'a' * 64};
      expectLeg('f', has: 'no E row exists');
    });

    test('(f) old_rows.sha256 malformed', () {
      stripOldRows();
      rows()['E050'] = slugOf('G0103');
      meta()['old_rows'] = {'entries': 1, 'omitted': 0, 'sha256': 'not-a-hash'};
      expectLeg('f', has: 'old_rows.sha256 is not a sha256');
    });

    test('(f) old_rows.sha256 absent', () {
      stripOldRows();
      rows()['E050'] = slugOf('G0103');
      meta()['old_rows'] = {'entries': 1, 'omitted': 0};
      expectLeg('f', has: 'old_rows.sha256 is not a sha256');
    });

    for (final bad in <Object?>['0', 1.5, null]) {
      test('(f) old_rows.omitted of $bad', () {
        stripOldRows();
        rows()['E050'] = slugOf('G0103');
        meta()['old_rows'] = {'entries': 1, 'omitted': bad, 'sha256': 'a' * 64};
        expectLeg('f', has: 'old_rows.omitted is not an integer');
      });
    }
  });

  // OI-443 data step: the old-row pairs are a RULE over the founder's picks (docs/plans/2026-11-01-library-old-rows-media.md,
  // Task 1), checked here from committed data only, and each rule is proved on its own broken copy.
  group('the old-rows input: the pairs are a rule over the founder picks and the table carries exactly them', () {
    final input0 = _readObject('docs/audit/library-old-rows-media-input.json');
    final picks0 = _readObject('docs/audit/library-old-rows-picks-2026-10-17.json');
    final check0 = _readObject('docs/audit/library-old-rows-equipment-check.json');
    late Json input;
    late Json picks;
    late Json check;
    setUp(() {
      input = _copy(input0);
      picks = _copy(picks0);
      check = _copy(check0);
    });

    List<Json> bucket(String name) => (input[name] as List).cast<Json>();

    /// Removes the pair of [id] from a bucket and returns it.
    Json take(String name, String id) {
      final list = bucket(name);
      return list.removeAt(list.indexWhere((e) => e['id'] == id));
    }

    List<String> violations() =>
        oldRowsInputViolations(input: input, picks: picks, check: check, library: lib, table: table);

    void expectRule(String rule, {String? has}) {
      final v = violations().where((s) => s.startsWith('($rule)')).toList();
      expect(v, isNotEmpty, reason: 'rule ($rule) stayed green on a broken copy');
      if (has != null) expect(v.any((s) => s.contains(has)), isTrue, reason: 'no ($rule) violation names "$has"; got $v');
    }

    test('the real data: every pick is in one bucket, every parked bucket is in its record, the table carries the entries', () {
      expect(oldRowsInputViolations(input: input0, picks: picks0, check: check0, library: lib0, table: table0), isEmpty);
    });

    test('the input hash is the table old_rows hash, and the file holds no CR byte', () {
      final bytes = File('docs/audit/library-old-rows-media-input.json').readAsBytesSync();
      expect(bytes.contains(13), isFalse, reason: 'the hash must not depend on the line endings of a checkout');
      expect(sha256Hex(bytes), (meta()['old_rows'] as Json)['sha256'],
          reason: 'any edit of the input file, even only a parked bucket or the _note, changes this hash: run '
              'node scripts/build_library_media_v16.js --old-rows docs/audit/library-old-rows-media-input.json --write');
    });

    test('the pairs the founder named are in: Face Pull (E014) and Barbell Curl (E031)', () {
      final ids = bucket('entries').map((e) => e['id']).toSet();
      expect(ids, containsAll(['E014', 'E031']));
    });

    test('(P1) a pick dropped from the input', () {
      take('entries', 'E050');
      expectRule('P1', has: 'E050');
    });

    test('(P1) a pick in two buckets', () {
      bucket('held').add(_copy(bucket('entries').firstWhere((e) => e['id'] == 'E050')));
      expectRule('P1', has: 'E050');
    });

    test('(P2) a gif changed on an entry', () {
      bucket('entries').firstWhere((e) => e['id'] == 'E050')['gif'] = '9999';
      expectRule('P2', has: 'E050');
    });

    test('(P2) an entry with no pick', () {
      (picks['picks'] as List).removeWhere((p) => (p as Json)['exercise_id'] == 'E050');
      expectRule('P2', has: 'E050');
    });

    test('(P3) a pick moved into held without the record naming it', () {
      bucket('held').add(take('entries', 'E050'));
      expectRule('P3', has: 'held E050');
    });

    test('(P3) a pick moved into left_out without the record naming it', () {
      bucket('left_out').add(take('entries', 'E050'));
      expectRule('P3', has: 'left_out E050');
    });

    test('(P3) a pick moved into retag_waits without the export naming it', () {
      bucket('retag_waits').add(take('entries', 'E050'));
      expectRule('P3', has: 'retag_waits E050');
    });

    // Library v32 released E132, the last held pair, so `held` ships empty; the pair is put back on the copy first.
    test('(P3) a held pair whose record entry is gone', () {
      final e132 = take('entries', 'E132');
      bucket('held').add({'id': 'E132', 'gif': e132['gif']});
      expect(violations().where((v) => v.startsWith('(P3)')), isEmpty, reason: 'positive control: the held pair has its record entry');
      ((check['held'] as Json)['rows'] as List).remove('E132');
      expectRule('P3', has: 'held E132');
    });

    // Batch C2b (OI-462) removed the last five removal-slated rows (E084 E111 E162 E169 E211), so the bucket ends EMPTY and both
    // P4 legs are proven on a synthetic copy: E050 is made to look like a row C2 drops, or placed in the bucket while it keeps
    // its core levels.
    test('(P4) an entry whose row has the removal-slated shape (no core level, no variant family)', () {
      libRow('E050')['core_levels'] = <String>[];
      libRow('E050').remove('variant_family');
      expectRule('P4', has: 'entry E050');
    });

    // docs/plans/2026-12-02-media-codex-95.md R1/T4: eight rows C2 kept still have the shape and take an animation, so the entry leg
    // fires only without a recorded decision. Library v32: E254 left the shape (core list, biceps_curl) and E208 Hip Circles, which
    // has it, took its animation: E221 E148 E261 E281 E119 E234 E271 E208. Mirror cases below.
    List<String> p4() => violations().where((s) => s.startsWith('(P4)')).toList();

    test('(P4) mirror: a shaped entry WITH a released_by decision is no violation (the eight real rows are the positive control)', () {
      for (final id in ['E221', 'E148', 'E261', 'E281', 'E119', 'E234', 'E271', 'E208']) {
        expect(libRow(id)['core_levels'], isEmpty, reason: '$id has the shape');
        expect(libRow(id)['variant_family'], isNull, reason: '$id has the shape');
        expect(bucket('entries').firstWhere((e) => e['id'] == id)['released_by'], isA<String>(), reason: id);
      }
      expect(p4(), isEmpty);
      libRow('E050')['core_levels'] = <String>[];
      libRow('E050').remove('variant_family');
      bucket('entries').firstWhere((e) => e['id'] == 'E050')['released_by'] = 'founder 2026-12-02: a decision';
      expect(p4(), isEmpty);
    });

    test('(P4) the entries that have the removal-slated shape are exactly those eight rows (a ninth needs a deliberate edit here)', () {
      final shaped = {
        for (final e in bucket('entries'))
          if (isRemovalSlatedShape(libRow(e['id'] as String))) e['id'] as String
      };
      expect(shaped, {'E221', 'E148', 'E261', 'E281', 'E119', 'E234', 'E271', 'E208'});
    });

    for (final bad in <Object?>['', '   ', 7, null]) {
      test('(P4) mirror: a shaped entry whose released_by is ${bad == null ? 'absent' : "\"$bad\""} still violates', () {
        libRow('E050')['core_levels'] = <String>[];
        libRow('E050').remove('variant_family');
        final e = bucket('entries').firstWhere((e) => e['id'] == 'E050');
        if (bad == null) {
          e.remove('released_by');
        } else {
          e['released_by'] = bad;
        }
        expectRule('P4', has: 'entry E050');
      });
    }

    test('(P4) a removal-slated pair whose row still has core levels forces a decision', () {
      final gif = bucket('entries').firstWhere((e) => e['id'] == 'E050')['gif'];
      bucket('removal_slated').add({'id': 'E050', 'gif': gif});
      expectRule('P4', has: 'removal_slated E050');
    });

    test('(P5) an entry that was not equipment-checked', () {
      bucket('entries').firstWhere((e) => e['id'] == 'E050')['equipment_checked'] = false;
      expectRule('P5', has: 'E050');
    });

    test('(P6) an entry the table does not map', () {
      rows().remove('E050');
      expectRule('P6', has: 'E050');
    });

    test('(P6) a table E row the input has no entry for', () {
      take('entries', 'E050');
      expectRule('P6', has: 'E050');
    });

    test('(P6) a slug that does not start with the entry gif', () {
      rows()['E050'] = slugOf('G0103');
      expectRule('P6', has: 'E050');
    });

    // The later founder decisions are pinned here: editing a repick and its entry together would otherwise stay green. The three
    // of 2026-11-26, the 76 of 2026-12-02 (the Codex set reviewed in docs/plans/2026-12-02-media-codex-95.md) and the 7 of 2026-12-05
    // (docs/plans/2026-12-05-media-codex-v32.md); the pairs below are written out by hand, not read from the record.
    test('the repicks are exactly the decisions of 2026-11-26 (3), 2026-12-02 (76) and 2026-12-05 (7): 86 pairs', () {
      final r = picks0['repicks'] as Json;
      expect({for (final e in r.entries) e.key: (e.value as Json)['gif_id']}, const {
        'E010': '9151', 'E030': '9133', 'E080': '9169', 'E090': '9110', 'E132': '9105', 'E181': '9174', 'E208': '9205', 'E246': '9137', 'E270': '9152', 'E051': '0108', 'E054': '9106', 'E064': '9157', 'E066': '9101', 'E074': '9164', 'E077': '9175', 'E078': '9172', 'E085': '9165', 'E093': '9132', 'E095': '9138', 'E109': '0228', 'E110': '9125', 'E112': '9177', 'E114': '9198', 'E119': '9195', 'E121': '9142', 'E122': '9190', 'E124': '9136', 'E134': '9103', 'E136': '9163', 'E139': '9156', 'E143': '9127', 'E145': '9126', 'E147': '9129', 'E148': '9180', 'E149': '9179', 'E152': '9170', 'E159': '9166', 'E166': '9168', 'E176': '9108', 'E177': '9104', 'E182': '9173', 'E186': '9197', 'E189': '9176', 'E190': '9191', 'E191': '9200', 'E200': '9171', 'E202': '9206', 'E205': '9203', 'E206': '9208', 'E207': '9209', 'E209': '9207', 'E213': '9204', 'E214': '9161', 'E216': '9162', 'E219': '9159', 'E220': '9158', 'E221': '9160', 'E226': '9178', 'E234': '9196', 'E251': '9107', 'E252': '9130', 'E253': '9113', 'E254': '9184', 'E257': '9122', 'E261': '9183', 'E262': '9148', 'E264': '9001', 'E266': '9189', 'E267': '9135', 'E268': '9143', 'E269': '9146', 'E271': '9201', 'E272': '9188', 'E273': '9153', 'E274': '9140', 'E275': '9185', 'E276': '9144', 'E277': '9141', 'E278': '9147', 'E280': '9139', 'E281': '9193', 'E284': '9154', 'E286': '9155', 'E289': '9150', 'E290': '9187', 'E292': '9128'
      });
    });

    Json repick(String id) => (picks['repicks'] as Json)[id] as Json;

    test('(P8) no repicks map fails closed', () {
      picks.remove('repicks');
      expectRule('P8', has: 'no repicks map');
    });

    for (final bad in <Object?>[null, '', '   ', 7]) {
      test('(P8) decided_by of "$bad"', () {
        repick('E051')['decided_by'] = bad;
        expectRule('P8', has: 'E051 has no decided_by');
      });
    }

    test('(P8) replaces that is not the original pick', () {
      repick('E051')['replaces'] = '0108';
      expectRule('P8', has: 'E051 replaces');
    });

    test('(P8) replaces null on a row that had a pick', () {
      repick('E264')['replaces'] = null;
      expectRule('P8', has: 'E264 replaces');
    });

    test('(P8) an absent replaces on a row that had no pick', () {
      repick('E109').remove('replaces');
      expectRule('P8', has: 'E109 replaces');
    });

    test('(P8) a repick that changes nothing', () {
      repick('E051')['gif_id'] = '0605';
      expectRule('P8', has: 'E051 changes nothing');
    });

    test('(P8) a repick with no gif_id', () {
      repick('E051').remove('gif_id');
      expectRule('P8', has: 'E051 has no gif_id');
    });

    test('(P8) a repick on a row that is not a library E row', () {
      (picks['repicks'] as Json)['G0103'] = {'gif_id': '0001', 'replaces': null, 'decided_by': 'x'};
      expectRule('P8', has: 'G0103 is not an E row');
    });

    test('(P8) a repick parked in a bucket instead of applied', () {
      bucket('held').add(take('entries', 'E051'));
      expectRule('P8', has: 'E051 is not applied');
    });

    for (final bad in <Object?>[null, '  ']) {
      test('(P8) a repicked entry with released_by "$bad"', () {
        bucket('entries').firstWhere((e) => e['id'] == 'E109')['released_by'] = bad;
        expectRule('P8', has: 'E109 is not applied');
      });
    }

    test('(P2) a repicked entry must carry the repicked gif, not the original pick', () {
      bucket('entries').firstWhere((e) => e['id'] == 'E051')['gif'] = '0605';
      expectRule('P2', has: 'E051');
    });

    test('(P1) a repick with no original pick is still partitioned: its entry removed is a violation', () {
      take('entries', 'E109');
      expectRule('P1', has: 'E109');
    });

    // (P7) releasing a held or retag-decided pair needs a recorded decision. P7's ids come from the equipment check's
    // `equipment_mismatch` / `movement_mismatch` rows. E132 Pallof Press (its pick 0979 is a band picture, the row is a cable) was the
    // held example until library v32 released it with the Codex cable animation 9105 and a `released_by` decision; it stays in
    // `equipment_mismatch`, so P7 still reads it (E095 was the example until library v31). E230 is the founder's decided retag, released
    // into `entries` by Batch C2c (OI-474) with its decision recorded in `released_by` (the input keeps `retag_waits` as an empty list).
    List<String> p7() => violations().where((s) => s.startsWith('(P7)')).toList();

    test('(P7) a held pair released into entries with no decision (P8 fires too: E132 is a repick)', () {
      final e132 = bucket('entries').firstWhere((e) => e['id'] == 'E132');
      expect(e132['released_by'], isA<String>(), reason: 'positive control: the shipped input records the decision');
      expect(p7(), isEmpty, reason: 'positive control');
      e132.remove('released_by');
      expectRule('P7', has: 'entry E132');
      expectRule('P8', has: 'E132 is not applied');
    });

    test('(P7) the decided retag, now in entries, needs its recorded decision: without released_by it is a violation', () {
      final e230 = bucket('entries').firstWhere((e) => e['id'] == 'E230');
      expect(e230['released_by'], isA<String>(), reason: 'positive control: the shipped input records the decision');
      expect(p7(), isEmpty, reason: 'positive control: with the decision recorded it is no violation');
      e230.remove('released_by');
      expectRule('P7', has: 'entry E230');
    });

    test('(P7) E230 is no longer a retag wait once released into entries (the list stays a list: the builder reads it as one)', () {
      expect(bucket('retag_waits').where((e) => e['id'] == 'E230'), isEmpty);
    });

    test('(P7) mirror: the same release WITH a released_by decision is not a P7 violation', () {
      expect(bucket('entries').firstWhere((e) => e['id'] == 'E132')['released_by'], isA<String>());
      expect(p7(), isEmpty);
    });

    test('(P7) mirror: a blank released_by is no decision', () {
      bucket('entries').firstWhere((e) => e['id'] == 'E132')['released_by'] = '  ';
      expectRule('P7', has: 'entry E132');
    });

    test('(P7) mirror: an ordinary entry needs no released_by', () {
      expect(bucket('entries').any((e) => e['id'] == 'E050' && !e.containsKey('released_by')), isTrue);
      expect(p7(), isEmpty);
    });

    test('(P7) fails closed: a record that lists no mismatch rows', () {
      check
        ..remove('equipment_mismatch')
        ..remove('movement_mismatch');
      expectRule('P7', has: 'lists no equipment_mismatch');
    });
  });
}
