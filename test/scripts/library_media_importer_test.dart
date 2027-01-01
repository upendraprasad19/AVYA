// Batch M1 (plan R4, R13): the media stage of scripts/add_library_batch_c_v15.js. It appends
// `media_slug`, `media_version` and `media_source` (last, in that order) to the library rows the
// provenance table maps, and removes them from any row it does not map.
//
// Every test runs the REAL scripts on COPIES of the real committed files in a temp tree (plan
// R12), text-mutated where a case needs it; nothing here touches the committed library.
//
// Run: flutter test test/scripts/library_media_importer_test.dart
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/library_media_table_checks.dart';
import '../helpers/spawn.dart';

const _importer = 'scripts/add_library_batch_c_v15.js';
const _builder = 'scripts/build_library_media_v16.js';
const _libRel = 'assets/data/exercise_library.json';
const _srcRel = 'scripts/data/library_batch_c_source.json';
const _injRel = 'scripts/data/library_injury_additions_v15.json';
const _mediaRel = 'scripts/data/library_media_v16.json';
const _mapRel = 'scripts/data/library_batch_c_media_map.json';
const _e230Rel = 'scripts/data/library_e230_retag.json';
const _e027Rel = 'scripts/data/library_e027_retag.json';
const _e120Rel = 'scripts/data/library_e120_retag.json';
const _s1Rel = 'scripts/data/library_s1_core_levels.json';
const _s1b2Rel = 'scripts/data/library_s1b2_suitable_for.json';
const _s1b3MergesRel = 'scripts/data/library_s1b3_merges.json';
const _v25InjRel = 'scripts/data/library_injury_additions_v25.json';
const _f2CopyRel = 'scripts/data/library_overlay_copy_v27.json';
const _v33RepsRel = 'scripts/data/library_v33_default_reps.json';
const _mediaKeys = ['media_slug', 'media_version', 'media_source'];

Json _readJson(String path) => jsonDecode(File(path).readAsStringSync()) as Json;

/// A mirror of the repo layout in a temp directory: a COPY of the importer under scripts/, its
/// data files under scripts/data/ and the library under assets/data/. The script resolves its
/// defaults from its own directory, so a run with no --library or no --media can only ever touch
/// this tree, never the committed library.
class _Tree {
  _Tree() : dir = Directory.systemTemp.createTempSync('lmi_') {
    Directory('${dir.path}/scripts/data').createSync(recursive: true);
    Directory('${dir.path}/assets/data').createSync(recursive: true);
    File(script).writeAsStringSync(File(_importer).readAsStringSync());
    for (final e in {src: _srcRel, inj: _injRel, media: _mediaRel, lib: _libRel, retag: _e230Rel, retagE027: _e027Rel, retagE120: _e120Rel, coreLevels: _s1Rel, suitableFor: _s1b2Rel, merges: _s1b3MergesRel, injuryTags: _v25InjRel, overlayCopy: _f2CopyRel, defaultReps: _v33RepsRel}.entries) {
      File(e.key).writeAsStringSync(File(e.value).readAsStringSync());
    }
  }

  final Directory dir;
  String get script => '${dir.path}/scripts/add_library_batch_c_v15.js';
  String get lib => '${dir.path}/assets/data/exercise_library.json';
  String get src => '${dir.path}/scripts/data/library_batch_c_source.json';
  String get inj => '${dir.path}/scripts/data/library_injury_additions_v15.json';
  String get media => '${dir.path}/scripts/data/library_media_v16.json';
  String get retag => '${dir.path}/scripts/data/library_e230_retag.json';
  String get retagE027 => '${dir.path}/scripts/data/library_e027_retag.json';
  String get retagE120 => '${dir.path}/scripts/data/library_e120_retag.json';
  String get coreLevels => '${dir.path}/scripts/data/library_s1_core_levels.json';
  String get suitableFor => '${dir.path}/scripts/data/library_s1b2_suitable_for.json';
  String get merges => '${dir.path}/scripts/data/library_s1b3_merges.json';
  String get injuryTags => '${dir.path}/scripts/data/library_injury_additions_v25.json';
  String get overlayCopy => '${dir.path}/scripts/data/library_overlay_copy_v27.json';
  String get defaultReps => '${dir.path}/scripts/data/library_v33_default_reps.json';

  List<String> get base => ['--library', lib, '--source', src, '--table', inj];

  Future<ProcessResult> run(List<String> args, {String? script, String? why}) => runSpawnAsync(
        'node',
        [script ?? this.script, ...args],
        why: why ?? 'importer ${args.join(' ')}',
        report: (_) {},
      ).timeout(const Duration(seconds: 90), onTimeout: () => throw TimeoutException('script run timed out'));

  /// The importer with every path explicit (the tree's own files).
  Future<ProcessResult> importer({List<String> extra = const []}) => run([...base, '--media', media, ...extra]);

  /// The REAL builder in --prune-only mode on the tree's table and library.
  Future<ProcessResult> prune({List<String> extra = const []}) =>
      run(['--prune-only', '--write', '--table', media, '--library', lib, ...extra], script: _builder);

  String readLibText() => File(lib).readAsStringSync();
  List<Json> readLib() => (jsonDecode(readLibText()) as List).cast<Json>();
  Json readMedia() => _readJson(media);
  void writeMedia(Json m) => File(media).writeAsStringSync(jsonEncode(m));
  Json readSrc() => _readJson(src);
  void writeSrc(Json s) => File(src).writeAsStringSync(jsonEncode(s));
  void writeLibText(String t) => File(lib).writeAsStringSync(t);

  void dispose() => dir.deleteSync(recursive: true);
}

String _out(ProcessResult r) => '${r.stdout}\n${r.stderr}';

String _err(ProcessResult r) => '${r.stderr}';

/// The library rows keyed by id.
Map<String, Json> _byId(List<Json> lib) => {for (final r in lib) r['id'] as String: r};

bool _hasMediaKey(Json row) => _mediaKeys.any(row.containsKey);

/// Inserts the three media keys (a wrong slug, in the wrong place) right after the row's id line.
String _withStrayKeys(String text, String id) {
  final re = RegExp('^    "id": "$id",\n', multiLine: true);
  expect(re.hasMatch(text), isTrue, reason: 'row $id must be in the library text');
  return text.replaceFirst(
    re,
    '    "id": "$id",\n    "media_slug": "0000-stray",\n    "media_version": 9,\n    "media_source": "stray",\n',
  );
}

void main() {
  late _Tree t;
  setUp(() => t = _Tree());
  tearDown(() => t.dispose());

  final table0 = _readJson(_mediaRel);
  final tableRows = (table0['rows'] as Json).cast<String, String>();
  final tableFiles = table0['files'] as Json;

  group('the media stage (R4)', () {
    test('mapped rows get the three keys last and in order; unmapped rows get none', () async {
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final lib = t.readLib();
      var mapped = 0;
      for (final row in lib) {
        final slug = tableRows[row['id']];
        if (slug == null) {
          expect(_hasMediaKey(row), isFalse, reason: '${row['id']} is unmapped but carries a media key');
          continue;
        }
        mapped++;
        final keys = row.keys.toList();
        expect(keys.sublist(keys.length - 3), _mediaKeys, reason: '${row['id']}: media keys last and in order');
        final versions = (tableFiles[slug] as Json)['versions'] as List;
        expect(row['media_slug'], slug);
        expect(row['media_version'], (versions.last as Json)['media_version']);
        expect(row['media_source'], 'wardroom');
      }
      expect(mapped, tableRows.length);
    });

    test('a second run is byte-identical and --check is byte equality (a one-character edit fails it)', () async {
      expect((await t.importer()).exitCode, 0);
      final first = t.readLibText();
      final again = await t.importer();
      expect(again.exitCode, 0, reason: _out(again));
      expect(t.readLibText(), first);
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
      expect(first, contains('"media_slug": "'));
      t.writeLibText(first.replaceFirst('"media_slug": "0', '"media_slug": "9'));
      final bad = await t.importer(extra: ['--check']);
      expect(bad.exitCode, isNot(0), reason: _out(bad));
    });

    test('a library whose one media_version differs from the table fails --check', () async {
      expect((await t.importer()).exitCode, 0);
      final text = t.readLibText();
      expect(text, contains('"media_version": 1'));
      t.writeLibText(text.replaceFirst('"media_version": 1', '"media_version": 2'));
      final r = await t.importer(extra: ['--check']);
      expect(r.exitCode, isNot(0), reason: _out(r));
    });

    test('a run with no --media dies naming the missing media table (no silent skip)', () async {
      File(t.media).deleteSync();
      final before = t.readLibText();
      final r = await t.run(t.base, why: 'the importer with no --media and no default table');
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), contains('library_media_v16.json'));
      expect(t.readLibText(), before, reason: 'a refused run must not write');
    });

    test('--media none with --library runs and leaves no media key on any new row', () async {
      expect((await t.importer()).exitCode, 0);
      expect(t.readLib().where(_hasMediaKey), isNotEmpty);
      final r = await t.run([...t.base, '--media', 'none']);
      expect(r.exitCode, 0, reason: _out(r));
      final fresh = t.readLib().where((row) => row['source'] == 'exercise-gif-set');
      expect(fresh, isNotEmpty);
      expect(fresh.where(_hasMediaKey), isEmpty);
    });

    test('--media none without --library is refused and touches nothing (the default library of the tree)', () async {
      expect((await t.importer()).exitCode, 0);
      final before = File(t.lib).readAsBytesSync();
      final r = await t.run(['--media', 'none', '--source', t.src, '--table', t.inj]);
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), contains('--library'));
      expect(File(t.lib).readAsBytesSync(), before, reason: 'the keys on the default library must survive a refused run');
    });

    test('a table row whose id is not in the new library (a newly held mapped row) is refused, naming the id', () async {
      final s = t.readSrc();
      final srcRows = (s['rows'] as List).cast<Json>();
      final victim = srcRows.firstWhere((r) => r['hold'] == null && tableRows.containsKey(r['id']));
      victim['hold'] = {'class': 'picture', 'reason': 'test', 'owner': 'founder'};
      t.writeSrc(s);
      final before = t.readLibText();
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), contains(victim['id'] as String));
      expect(t.readLibText(), before, reason: 'a refused run must not write');
    });

    test('the refusal for a newly held mapped row names a document that exists, and its section', () async {
      final s = t.readSrc();
      final victim = (s['rows'] as List).cast<Json>().firstWhere((r) => r['hold'] == null && tableRows.containsKey(r['id']));
      victim['hold'] = {'class': 'picture', 'reason': 'test', 'owner': 'founder'};
      t.writeSrc(s);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      final m = RegExp(r'(docs/[A-Za-z0-9_/.-]+\.md), "([^"]+)"').firstMatch(_err(r));
      expect(m, isNotNull, reason: 'the error must cite a document and a section: ${_err(r)}');
      final doc = File(m!.group(1)!);
      expect(doc.existsSync(), isTrue, reason: '${m.group(1)} named by the error does not exist');
      expect(doc.readAsStringSync(), contains(m.group(2)!), reason: 'the section the error names is not in the document');
    });

    for (final c in <String, Object?>{'an empty rows map': <String, Object>{}, 'a null rows': null}.entries) {
      test('a table with ${c.key} is refused and writes nothing (it would strip the media keys from every row)', () async {
        final m = t.readMedia();
        m['rows'] = c.value;
        t.writeMedia(m);
        final before = t.readLibText();
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: _out(r));
        expect(_err(r), contains('maps no rows'));
        expect(t.readLibText(), before, reason: 'a refused run must not write');
      });
    }

    test('a rows slug with no files entry stops the run, naming the slug', () async {
      final m = t.readMedia();
      final id = tableRows.keys.first;
      (m['rows'] as Json)[id] = '0001-no-such-file';
      t.writeMedia(m);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), contains('0001-no-such-file'));
    });

    for (final c in <String, Object?>{'an empty versions list': <Object>[], 'no versions key': null}.entries) {
      test('a files entry with ${c.key} stops the run, naming the slug (no partial triple)', () async {
        final m = t.readMedia();
        final id = tableRows.keys.first;
        final slug = (m['rows'] as Json)[id] as String;
        final f = (m['files'] as Json)[slug] as Json;
        if (c.value == null) {
          f.remove('versions');
        } else {
          f['versions'] = c.value;
        }
        t.writeMedia(m);
        final before = t.readLibText();
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: _out(r));
        expect(_err(r), contains(slug));
        expect(t.readLibText(), before);
      });
    }

    /// Old rows (E ids) the committed table does NOT map, read from the real library. Since the OI-443 data step the table maps
    /// 137 of the 285, so a fixed id such as E003 would be a MAPPED row; the premise "the table does not map it" is asserted.
    List<String> unmappedOldIds() => [
          for (final r in t.readLib())
            if (RegExp(r'^E\d+$').hasMatch(r['id'] as String) && !tableRows.containsKey(r['id'])) r['id'] as String,
        ];

    test('an old row that still carries media keys and that the table does not map loses them', () async {
      final id = unmappedOldIds().first;
      expect(tableRows.containsKey(id), isFalse, reason: 'the premise: the table does not map $id');
      t.writeLibText(_withStrayKeys(t.readLibText(), id));
      expect(_hasMediaKey(_byId(t.readLib())[id]!), isTrue);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_hasMediaKey(_byId(t.readLib())[id]!), isFalse);
    });

    test('an old row the table maps gets the keys last and in order (delete-then-set, not assignment)', () async {
      final id = unmappedOldIds()[1];
      t.writeLibText(_withStrayKeys(t.readLibText(), id));
      final m = t.readMedia();
      final slug = tableRows['G0103']!;
      (m['rows'] as Json)[id] = slug;
      t.writeMedia(m);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final row = _byId(t.readLib())[id]!;
      final keys = row.keys.toList();
      expect(keys.sublist(keys.length - 3), _mediaKeys);
      expect(row['media_slug'], slug);
      expect(row['media_version'], 1);
      expect(row['media_source'], 'wardroom');
    });

    test('an old-row entry mapping E001 does not trip the 40-key sentinel, on the first run or the second', () async {
      final m = t.readMedia();
      // The real table maps E001 since the OI-443 data step, so its library row already carries the keys. Unmap it and run
      // once, so the first run below starts from a row WITHOUT keys, the state this test was written for.
      (m['rows'] as Json).remove('E001');
      t.writeMedia(m);
      final strip = await t.importer();
      expect(strip.exitCode, 0, reason: _out(strip));
      expect(_hasMediaKey(_byId(t.readLib())['E001']!), isFalse, reason: 'the premise: E001 carries no media key');
      (m['rows'] as Json)['E001'] = tableRows['G0103']!;
      t.writeMedia(m);
      final first = await t.importer();
      expect(first.exitCode, 0, reason: _out(first));
      expect(_byId(t.readLib())['E001']!['media_slug'], tableRows['G0103']);
      // The sentinel only sees E001's media keys on the SECOND run.
      final second = await t.importer();
      expect(second.exitCode, 0, reason: _out(second));
      expect(_byId(t.readLib())['E001']!.keys.where(_mediaKeys.contains).length, 3);
    });
  });

  group('table maintenance chains on the real files (R13)', () {
    test('hold chain: importer --media none, --prune-only, importer; the table-side legs are red in between and green at the end', () async {
      final map = _readJson(_mapRel);
      final s = t.readSrc();
      final srcRows = (s['rows'] as List).cast<Json>();
      final slugUse = <String, int>{};
      for (final slug in tableRows.values) {
        slugUse[slug] = (slugUse[slug] ?? 0) + 1;
      }
      final victim = srcRows.firstWhere((r) =>
          r['hold'] == null && tableRows.containsKey(r['id']) && slugUse[tableRows[r['id']]] == 1);
      final id = victim['id'] as String;
      final slug = tableRows[id]!;
      victim['hold'] = {'class': 'picture', 'reason': 'test', 'owner': 'founder'};
      t.writeSrc(s);

      final s1 = await t.run([...t.base, '--media', 'none']);
      expect(s1.exitCode, 0, reason: _out(s1));
      expect(t.readLib().where((r) => r['id'] == id), isEmpty, reason: 'the held row leaves the library');
      expect(tableViolations(t.readMedia(), map, t.readLib()).where((v) => v.startsWith('(c)')), isNotEmpty,
          reason: 'between steps 2 and 3 the table still maps a row the library lost');

      final s2 = await t.prune();
      expect(s2.exitCode, 0, reason: _out(s2));
      final pruned = t.readMedia();
      expect((pruned['rows'] as Json).containsKey(id), isFalse);
      expect(((pruned['files'] as Json)[slug] as Json)['status'], 'unmapped');

      final s3 = await t.importer();
      expect(s3.exitCode, 0, reason: _out(s3));
      expect(tableViolations(t.readMedia(), map, t.readLib()), isEmpty);
      expect(t.readLib().where(_hasMediaKey).length, tableRows.length - 1);
    });

    test('takedown chain up to the importer: the file is taken_down, its rows keep no keys, the legs stay green', () async {
      final map = _readJson(_mapRel);
      final slug = tableRows['G3643']!;
      expect(tableRows['N06'], slug, reason: 'a slug shared by two rows is the interesting case');
      final m = t.readMedia();
      (m['_meta'] as Json)['taken_down'] = [slug];
      t.writeMedia(m);

      final p = await t.prune();
      expect(p.exitCode, 0, reason: _out(p));
      final after = t.readMedia();
      expect(((after['files'] as Json)[slug] as Json)['status'], 'taken_down');
      expect((after['rows'] as Json).values.contains(slug), isFalse);

      final imp = await t.importer();
      expect(imp.exitCode, 0, reason: _out(imp));
      final lib = _byId(t.readLib());
      for (final id in ['G3643', 'N06']) {
        expect(lib.containsKey(id), isTrue, reason: '$id stays in the library');
        expect(_hasMediaKey(lib[id]!), isFalse, reason: '$id loses its keys');
      }
      expect(_hasMediaKey(lib['G0103']!), isTrue, reason: 'a row on another slug keeps its keys (the stage ran)');
      expect(lib.values.where(_hasMediaKey).length, tableRows.length - 2);
      expect(tableViolations(t.readMedia(), map, t.readLib()), isEmpty);
    });
  });

  // Batch C2c (OI-474): the retag stage. The tree copies the real record, so every run above also exercises the
  // equal-after no-op on the shipped library; here the library is put back to the record's `before` first.
  group('the retag stage (Batch C2c, E230)', () {
    // The removals file joins the tree: without it a row rebuilt from the source loses the name_aliases that file adds, so a
    // run could never reproduce the shipped library. With it, a run on the library at `before` IS the real pipeline.
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    Json record() => _readJson(t.retag);
    Json rec(String k) => (record()[k] as Map).cast<String, dynamic>();

    /// The tree's library with E230's nine keys set back to the record's `before` (Dart round trip; the importer's own
    /// round-trip guard proves this encoding reproduces the file's bytes, so a drift fails loudly in every case below).
    String libAtBefore() {
      final lib = t.readLib();
      final i = lib.indexWhere((r) => r['id'] == 'E230');
      lib[i] = {...lib[i], ...rec('before')};
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    String encodeWith(void Function(Json e230) edit) {
      final lib = t.readLib();
      edit(lib.singleWhere((r) => r['id'] == 'E230'));
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    test('(a) a library at before is retagged: E230 takes after in place, every other row is untouched, a rerun and --check agree', () async {
      final beforeText = libAtBefore();
      final beforeRows = _byId((jsonDecode(beforeText) as List).cast<Json>());
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final rows = t.readLib();
      final byId = _byId(rows);
      final after = rec('after');
      for (final k in after.keys) {
        expect(jsonEncode(byId['E230']![k]), jsonEncode(after[k]), reason: 'E230.$k');
      }
      expect(byId['E230']!.keys.toList(), beforeRows['E230']!.keys.toList(), reason: 'key positions are kept (a delete-then-set would move the nine keys last)');
      for (final e in beforeRows.entries.where((e) => e.key != 'E230')) {
        expect(jsonEncode(byId[e.key]), jsonEncode(e.value), reason: '${e.key} must be untouched');
      }
      expect(rows.length, beforeRows.length);
      expect(t.readLibText(), File(_libRel).readAsStringSync(), reason: 'the retagged library is the shipped library, byte for byte');
      final first = t.readLibText();
      final again = await t.importer();
      expect(again.exitCode, 0, reason: _out(again));
      expect(t.readLibText(), first, reason: 'a second run is byte-identical');
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
    });

    test('(b) --check on the library at before fails: a fresh import would retag E230', () async {
      t.writeLibText(libAtBefore());
      final r = await t.importer(extra: ['--check']);
      expect(r.exitCode, isNot(0), reason: _out(r));
    });

    test('(c) a foreign E230 value (or one key already at after) is refused, naming E230 and the key, and nothing is written', () async {
      final foreign = encodeWith((e) => e['logging_type'] = 'timed');
      t.writeLibText(foreign);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('E230'), contains('logging_type')));
      expect(t.readLibText(), foreign, reason: 'a refused run must not write');

      // MIRROR: a half-applied row (one key at after, the rest at before) is neither state.
      final half = encodeWith((e) {
        for (final k in rec('before').keys) {
          e[k] = rec('before')[k];
        }
        e['pro_tip'] = rec('after')['pro_tip'];
      });
      t.writeLibText(half);
      final h = await t.importer();
      expect(h.exitCode, isNot(0), reason: _out(h));
      expect(_err(h), contains('E230'));
      // The message names the key that moved, on the after side, and not the other eight on the before side.
      expect(_err(h), contains('key(s) at after: pro_tip'));
      expect(_err(h), isNot(contains('key(s) at after: equipment_needed')));
      expect(t.readLibText(), half);
    });

    test('(d) the record absent is a printed no-op: exit 0, the library at before stays at before', () async {
      final beforeText = libAtBefore();
      File(t.retag).deleteSync();
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_out(r), contains('retag stage skipped'));
      expect(t.readLibText(), beforeText);
    });

    test('(e) a record naming a row that is not in the library, or whose before and after name different keys, is refused', () async {
      final bad = record()..['id'] = 'E999';
      File(t.retag).writeAsStringSync(jsonEncode(bad));
      final beforeText = libAtBefore();
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), contains('E999'));

      final typo = _readJson(_e230Rel);
      final afterMap = (typo['after'] as Map).cast<String, dynamic>();
      typo['after'] = {for (final e in afterMap.entries) e.key == 'pro_tip' ? 'pro_tpi' : e.key: e.value};
      File(t.retag).writeAsStringSync(jsonEncode(typo));
      final t2 = await t.importer();
      expect(t2.exitCode, isNot(0), reason: _out(t2));
      expect(_err(t2), contains('same keys'));
      expect(t.readLibText(), beforeText, reason: 'a refused run must not write');
    });
  });

  // Library v30 (OI-443): the stage reads a LIST of records; E027 and E120 joined E230.
  group('the retag stage (library v30, E027 and E120)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    Json recordAt(String path) => _readJson(path);

    /// The tree's library with [id]'s recorded keys set back to the record's `before`.
    String libAtBefore(String id, String recordPath, {void Function(Json row)? edit}) {
      final lib = t.readLib();
      final i = lib.indexWhere((r) => r['id'] == id);
      lib[i] = {...lib[i], ...(recordAt(recordPath)['before'] as Map).cast<String, dynamic>()};
      edit?.call(lib[i]);
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    for (final (id, rel) in [('E027', _e027Rel), ('E120', _e120Rel)]) {
      String pathOf() => id == 'E027' ? t.retagE027 : t.retagE120;

      test('$id at before is retagged back to the shipped bytes; a rerun and --check agree', () async {
        final beforeText = libAtBefore(id, rel);
        t.writeLibText(beforeText);
        expect(beforeText, isNot(File(_libRel).readAsStringSync()), reason: 'the fixture really is at before');
        final check = await t.importer(extra: ['--check']);
        expect(check.exitCode, isNot(0), reason: 'a fresh import would retag $id: ${_out(check)}');
        final r = await t.importer();
        expect(r.exitCode, 0, reason: _out(r));
        expect(t.readLibText(), File(_libRel).readAsStringSync());
        final ok = await t.importer(extra: ['--check']);
        expect(ok.exitCode, 0, reason: _out(ok));
      });

      test('$id with a foreign value is refused, naming the row and the key, and nothing is written', () async {
        final foreign = libAtBefore(id, rel, edit: (row) => row['equipment_needed'] = ['cables']);
        t.writeLibText(foreign);
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: _out(r));
        expect(_err(r), allOf(contains(id), contains('equipment_needed')));
        expect(t.readLibText(), foreign);
      });

      test('without its record $id stays at before (each list entry is load-bearing)', () async {
        final beforeText = libAtBefore(id, rel);
        t.writeLibText(beforeText);
        File(pathOf()).deleteSync();
        final r = await t.importer();
        expect(r.exitCode, 0, reason: _out(r));
        expect(_out(r), contains('retag stage skipped'));
        expect(jsonEncode(_byId(t.readLib())[id]!['equipment_needed']), '["barbell"]');
      });
    }

    test('two records naming one row are refused and nothing is written', () async {
      File(t.retagE120).writeAsStringSync(File(t.retagE027).readAsStringSync());
      final text = t.readLibText();
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('E027'), contains('another retag record')));
      expect(t.readLibText(), text);
    });
  });

  group('the core-levels stage (Library Batch S1a)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    List<Json> recRows() => (_readJson(t.coreLevels)['rows'] as List).cast<Json>();

    /// The tree's library with every record id's core_levels set back to `before` (Dart round trip, as the retag group).
    String libAtBefore() {
      final lib = t.readLib();
      for (final e in recRows()) {
        final i = lib.indexWhere((r) => r['id'] == e['id']);
        lib[i] = {...lib[i], 'core_levels': e['before']};
      }
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    test('(a) a library at before takes after for every record id, E274 keeps its Mid Back fix, nothing else moves, rerun and --check agree', () async {
      final beforeText = libAtBefore();
      final beforeRows = _byId((jsonDecode(beforeText) as List).cast<Json>());
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final byId = _byId(t.readLib());
      final ids = {for (final e in recRows()) e['id'] as String};
      for (final e in recRows()) {
        expect(jsonEncode(byId[e['id']]!['core_levels']), jsonEncode(e['after']), reason: '${e['id']}');
        expect(byId[e['id']]!.keys.toList(), beforeRows[e['id']]!.keys.toList(), reason: 'key positions kept');
      }
      // E274 is in the record AND carries the Upper Back -> Mid Back rewrite: the stage must not undo it.
      expect(ids, contains('E274'));
      expect(byId['E274']!['target_focus'], contains('Mid Back'));
      expect(byId['E274']!['target_focus'], isNot(contains('Upper Back')));
      for (final e in beforeRows.entries.where((e) => !ids.contains(e.key))) {
        expect(jsonEncode(byId[e.key]), jsonEncode(e.value), reason: '${e.key} must be untouched');
      }
      expect(t.readLibText(), File(_libRel).readAsStringSync(), reason: 'the result is the shipped library, byte for byte');
      final first = t.readLibText();
      final again = await t.importer();
      expect(again.exitCode, 0, reason: _out(again));
      expect(t.readLibText(), first, reason: 'a second run is byte-identical');
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
    });

    test('(b) --check on the library at before fails', () async {
      t.writeLibText(libAtBefore());
      final r = await t.importer(extra: ['--check']);
      expect(r.exitCode, isNot(0), reason: _out(r));
    });

    test('(c) a foreign value is refused naming the id, and nothing is written', () async {
      final lib = t.readLib();
      final id = recRows().first['id'] as String;
      lib.singleWhere((r) => r['id'] == id)['core_levels'] = ['advanced', 'beginner'];
      final foreign = const JsonEncoder.withIndent('  ').convert(lib);
      t.writeLibText(foreign);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains(id), contains('core-levels record')));
      expect(t.readLibText(), foreign, reason: 'a refused run must not write');
    });

    test('(d) the record absent is a printed no-op: the library at before stays at before', () async {
      final beforeText = libAtBefore();
      File(t.coreLevels).deleteSync();
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_out(r), contains('core-levels stage skipped'));
      expect(t.readLibText(), beforeText);
    });

    test('(e) a record naming a source id or an unknown id, or repeating an id, is refused', () async {
      final base = _readJson(_s1Rel);
      final rows = (base['rows'] as List).cast<Json>();
      for (final bad in [
        [...rows, {'id': 'G0413', 'before': <String>[], 'after': <String>['advanced']}],
        [...rows, {'id': 'E999', 'before': <String>[], 'after': <String>['advanced']}],
        [...rows, rows.first],
      ]) {
        File(t.coreLevels).writeAsStringSync(jsonEncode({...base, 'rows': bad}));
        final text = t.readLibText();
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: _out(r));
        expect(t.readLibText(), text, reason: 'a refused run must not write');
      }
    });
  });

  group('the suitable_for stage (Library Batch S1b-2)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    List<Json> recRows() => (_readJson(t.suitableFor)['rows'] as List).cast<Json>();

    String libAtBefore() {
      final lib = t.readLib();
      for (final e in recRows()) {
        final i = lib.indexWhere((r) => r['id'] == e['id']);
        lib[i] = {...lib[i], 'suitable_for': e['before']};
      }
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    test('(a) a library at before takes after for E010 and E045, key positions kept, nothing else moves, --check agrees', () async {
      expect({for (final e in recRows()) e['id']}, {'E010', 'E045'});
      final beforeText = libAtBefore();
      final beforeRows = _byId((jsonDecode(beforeText) as List).cast<Json>());
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final byId = _byId(t.readLib());
      final ids = {for (final e in recRows()) e['id'] as String};
      for (final e in recRows()) {
        expect(jsonEncode(byId[e['id']]!['suitable_for']), jsonEncode(e['after']), reason: '${e['id']}');
        expect(byId[e['id']]!.keys.toList(), beforeRows[e['id']]!.keys.toList(), reason: 'key positions kept');
      }
      for (final e in beforeRows.entries.where((e) => !ids.contains(e.key))) {
        expect(jsonEncode(byId[e.key]), jsonEncode(e.value), reason: '${e.key} must be untouched');
      }
      expect(t.readLibText(), File(_libRel).readAsStringSync(), reason: 'the result is the shipped library, byte for byte');
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
    });

    test('(b) --check on the library at before fails', () async {
      t.writeLibText(libAtBefore());
      final r = await t.importer(extra: ['--check']);
      expect(r.exitCode, isNot(0), reason: _out(r));
    });

    test('(c) a foreign value is refused naming the id, and nothing is written', () async {
      final lib = t.readLib();
      lib.singleWhere((r) => r['id'] == 'E045')['suitable_for'] = ['Advanced'];
      final foreign = const JsonEncoder.withIndent('  ').convert(lib);
      t.writeLibText(foreign);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('E045'), contains('suitable_for record')));
      expect(t.readLibText(), foreign, reason: 'a refused run must not write');
    });

    test('(d) the record absent is a printed no-op: the library at before stays at before', () async {
      final beforeText = libAtBefore();
      File(t.suitableFor).deleteSync();
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_out(r), contains('suitable_for stage skipped'));
      expect(t.readLibText(), beforeText);
    });

    test('(e) a record naming a source id or an unknown id, or repeating an id, is refused', () async {
      final base = _readJson(_s1b2Rel);
      final rows = (base['rows'] as List).cast<Json>();
      for (final bad in [
        [...rows, {'id': 'N14', 'before': <String>[], 'after': <String>['Advanced']}],
        [...rows, {'id': 'E999', 'before': <String>[], 'after': <String>['Advanced']}],
        [...rows, rows.first],
      ]) {
        File(t.suitableFor).writeAsStringSync(jsonEncode({...base, 'rows': bad}));
        final text = t.readLibText();
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: _out(r));
        expect(t.readLibText(), text, reason: 'a refused run must not write');
      }
    });
  });

  // Generator Unit 1B-F2 (OI-495, seed v27): the 26 kept overlay rows take the record's after and lose both overlay keys.
  // Mutations (rule 21, each reddens a test below): the stage call removed from main() ((a) and (b)); a partial match
  // accepted ((c)); an unnamed overlay key left on the row ((c2)); the after-is-the-overlay check in readOverlayCopy
  // removed ((e), its refusal text).
  group('the overlay-copy stage (Unit 1B-F2, seed v27)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    List<Json> recRows() => (_readJson(t.overlayCopy)['rows'] as List).cast<Json>();

    /// The library with the 26 kept rows at the record's `before` (target fields in place, overlay keys after
    /// variant_family, slot_focus first: the v26 layout).
    String libAtBefore() {
      final lib = t.readLib();
      for (final e in recRows()) {
        final i = lib.indexWhere((r) => r['id'] == e['id']);
        final b = (e['before'] as Map).cast<String, dynamic>();
        final out = <String, dynamic>{};
        for (final kv in lib[i].entries) {
          out[kv.key] = b.containsKey(kv.key) ? b[kv.key] : kv.value;
          if (kv.key == 'variant_family') {
            if (b.containsKey('slot_focus')) out['slot_focus'] = b['slot_focus'];
            if (b.containsKey('slot_pattern')) out['slot_pattern'] = b['slot_pattern'];
          }
        }
        lib[i] = out;
      }
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    test('(a) a library at before takes after on the 26 rows, overlay keys removed, nothing else moves, --check agrees', () async {
      expect(recRows(), hasLength(26));
      final beforeText = libAtBefore();
      expect(beforeText, contains('"slot_pattern"'), reason: 'precondition: the overlays are back');
      final beforeRows = _byId((jsonDecode(beforeText) as List).cast<Json>());
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final byId = _byId(t.readLib());
      final ids = {for (final e in recRows()) e['id'] as String};
      for (final e in recRows()) {
        final row = byId[e['id']]!;
        final after = (e['after'] as Map).cast<String, dynamic>();
        expect(jsonEncode(row['movement_pattern']), jsonEncode(after['movement_pattern']), reason: '${e['id']}');
        expect(jsonEncode(row['target_focus']), jsonEncode(after['target_focus']), reason: '${e['id']}');
        expect(row.containsKey('slot_pattern') || row.containsKey('slot_focus'), isFalse, reason: '${e['id']}');
      }
      for (final e in beforeRows.entries.where((e) => !ids.contains(e.key))) {
        expect(jsonEncode(byId[e.key]), jsonEncode(e.value), reason: '${e.key} must be untouched');
      }
      expect(t.readLibText(), File(_libRel).readAsStringSync(), reason: 'the result is the shipped library, byte for byte');
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
    });

    test('(b) --check on the library at before fails (a hand edit of a kept row cannot pass)', () async {
      t.writeLibText(libAtBefore());
      final r = await t.importer(extra: ['--check']);
      expect(r.exitCode, isNot(0), reason: _out(r));
    });

    test('(c) a partial match is refused naming the id and the key, and nothing is written', () async {
      final lib = (jsonDecode(libAtBefore()) as List).cast<Json>();
      // E048 at before, but its pattern already copied while the overlay key stays: neither before nor after.
      lib.singleWhere((r) => r['id'] == 'E048')['movement_pattern'] = ['hip_dominant'];
      final partial = const JsonEncoder.withIndent('  ').convert(lib);
      t.writeLibText(partial);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('E048'), contains('movement_pattern'), contains('overlay-copy record')));
      expect(t.readLibText(), partial, reason: 'a refused run must not write');
    });

    test('(c2) an overlay key the record does not name is refused (E015 has no slot_focus)', () async {
      final lib = (jsonDecode(libAtBefore()) as List).cast<Json>();
      lib.singleWhere((r) => r['id'] == 'E015')['slot_focus'] = ['Front Delts'];
      t.writeLibText(const JsonEncoder.withIndent('  ').convert(lib));
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('E015'), contains('slot_focus')));
    });

    test('(d) the record absent is a printed no-op: the library at before stays at before', () async {
      final beforeText = libAtBefore();
      File(t.overlayCopy).deleteSync();
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_out(r), contains('overlay-copy stage skipped'));
      expect(t.readLibText(), beforeText);
    });

    test('(e) a record naming a source id or an unknown id, repeating an id, or whose after is not its overlay, is refused, naming why', () async {
      final base = _readJson(_f2CopyRel);
      final rows = (base['rows'] as List).cast<Json>();
      final bogus = {
        'before': {'movement_pattern': ['x'], 'target_focus': ['y'], 'slot_pattern': ['z']},
        'after': {'movement_pattern': ['z'], 'target_focus': ['y']},
      };
      final e015 = rows.firstWhere((e) => e['id'] == 'E015');
      final notOverlay = {
        ...e015,
        'after': {...(e015['after'] as Map).cast<String, dynamic>(), 'movement_pattern': ['vertical_push']},
      };
      for (final (bad, says) in [
        ([...rows, {'id': 'N20', ...bogus}], 'not kept rows'),
        ([...rows, {'id': 'E999', ...bogus}], 'not kept rows'),
        ([...rows, rows.first], 'repeats ${rows.first['id']}'),
        ([for (final e in rows) e['id'] == 'E015' ? notOverlay : e], 'E015 after is not the overlay'),
      ]) {
        File(t.overlayCopy).writeAsStringSync(jsonEncode({...base, 'rows': bad}));
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: _out(r));
        expect(_out(r), contains(says), reason: says);
      }
    });
  });

  // Unit 1B-F, Ruling 12 (founder d19): the five lower-body jump E-rows gain `hip`. Mutations (rule 21, each reddens a
  // test below): the stage call removed from main() ((a) and (b)); a `before` mismatch accepted, the row left as it is
  // ((c)); the record ignored by --check (the stage skipped when CHECK is set: (b)).
  group('the default_reps stage (library v33, OI-766)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    List<Json> recRows() => (_readJson(t.defaultReps)['rows'] as List).cast<Json>();

    /// The kept rows of the record at `before` (G1368 is rebuilt from the source, whatever the library holds).
    String libAtBefore() {
      final lib = t.readLib();
      for (final e in recRows()) {
        final i = lib.indexWhere((r) => r['id'] == e['id']);
        lib[i] = {...lib[i], 'default_reps': e['before']};
      }
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    test('a library at before takes after for the seven rows: the shipped bytes; --check fails before and agrees after', () async {
      expect({for (final e in recRows()) e['id']}, {'E055', 'E067', 'E083', 'E085', 'E135', 'E136', 'G1368'});
      t.writeLibText(libAtBefore());
      expect((await t.importer(extra: ['--check'])).exitCode, isNot(0));
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(t.readLibText(), File(_libRel).readAsStringSync());
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
    });

    test('a foreign value is refused naming the id, and nothing is written', () async {
      final lib = t.readLib();
      lib.singleWhere((r) => r['id'] == 'E055')['default_reps'] = '12 each';
      final foreign = const JsonEncoder.withIndent('  ').convert(lib);
      t.writeLibText(foreign);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('E055'), contains('default_reps')));
      expect(t.readLibText(), foreign);
    });

    test('a record that names a row twice, or lacks a text, is refused', () async {
      final text = File(t.defaultReps).readAsStringSync();
      final rec = _readJson(t.defaultReps);
      final before = t.readLibText();
      for (final (rows, says) in [
        ([...recRows(), recRows().first], 'repeats E055'),
        for (final text in ['id', 'before', 'after'])
          ([{...recRows().first}..remove(text), ...recRows().skip(1)], 'every row needs id, before and after'),
      ]) {
        File(t.defaultReps).writeAsStringSync(jsonEncode({...rec, 'rows': rows}));
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: says);
        expect(_err(r), contains(says));
        expect(t.readLibText(), before);
      }
      File(t.defaultReps).writeAsStringSync(text);
    });

    test('a new row in the record whose source text is not at after is refused', () async {
      final src = File(t.src).readAsStringSync();
      expect(src, contains('"default_reps": "20-30 sec each"'), reason: 'G1368');
      final id = src.indexOf('"id": "G1368"');
      final at = src.indexOf('"default_reps": "20-30 sec each"', id);
      expect(id >= 0 && at > id, isTrue);
      File(t.src).writeAsStringSync(src.replaceFirst('"20-30 sec each"', '"10 each direction each foot"', at));
      final before = t.readLibText();
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('default_reps record'), contains('G1368')));
      expect(t.readLibText(), before);
    });

    test('the record absent is a printed no-op: the kept rows at before stay at before', () async {
      t.writeLibText(libAtBefore());
      File(t.defaultReps).deleteSync();
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_out(r), contains('default_reps stage skipped'));
      expect(t.readLib().singleWhere((r) => r['id'] == 'E055')['default_reps'], '8-10 each');
    });
  });

  group('the injury-tag stage (Unit 1B-F, seed v25)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    List<Json> recRows() => (_readJson(t.injuryTags)['rows'] as List).cast<Json>();

    String libAtBefore() {
      final lib = t.readLib();
      for (final e in recRows()) {
        final i = lib.indexWhere((r) => r['id'] == e['id']);
        lib[i] = {...lib[i], 'injury_contraindications': e['before']};
      }
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    test('(a) a library at before takes after for the five E-rows, key positions kept, nothing else moves, --check agrees', () async {
      expect({for (final e in recRows()) e['id']}, {'E063', 'E065', 'E066', 'E193', 'E202'});
      for (final e in recRows()) {
        expect([...(e['after'] as List)], [...(e['before'] as List), 'hip']..sort(), reason: '${e['id']}: after = before + hip');
      }
      final beforeText = libAtBefore();
      final beforeRows = _byId((jsonDecode(beforeText) as List).cast<Json>());
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final byId = _byId(t.readLib());
      final ids = {for (final e in recRows()) e['id'] as String};
      for (final e in recRows()) {
        expect(jsonEncode(byId[e['id']]!['injury_contraindications']), jsonEncode(e['after']), reason: '${e['id']}');
        expect(byId[e['id']]!.keys.toList(), beforeRows[e['id']]!.keys.toList(), reason: 'key positions kept');
      }
      for (final e in beforeRows.entries.where((e) => !ids.contains(e.key))) {
        expect(jsonEncode(byId[e.key]), jsonEncode(e.value), reason: '${e.key} must be untouched');
      }
      expect(t.readLibText(), File(_libRel).readAsStringSync(), reason: 'the result is the shipped library, byte for byte');
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
    });

    test('(b) --check on the library at before fails (a hand edit of an E-row cannot pass)', () async {
      t.writeLibText(libAtBefore());
      final r = await t.importer(extra: ['--check']);
      expect(r.exitCode, isNot(0), reason: _out(r));
    });

    test('(c) a foreign value is refused naming the id, and nothing is written', () async {
      final lib = t.readLib();
      lib.singleWhere((r) => r['id'] == 'E193')['injury_contraindications'] = ['knee'];
      final foreign = const JsonEncoder.withIndent('  ').convert(lib);
      t.writeLibText(foreign);
      final r = await t.importer();
      expect(r.exitCode, isNot(0), reason: _out(r));
      expect(_err(r), allOf(contains('E193'), contains('injury-tag record')));
      expect(t.readLibText(), foreign, reason: 'a refused run must not write');
    });

    test('(d) the record absent is a printed no-op: the library at before stays at before', () async {
      final beforeText = libAtBefore();
      File(t.injuryTags).deleteSync();
      t.writeLibText(beforeText);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_out(r), contains('injury-tag stage skipped'));
      expect(t.readLibText(), beforeText);
    });

    test('(e) a record naming a source id or an unknown id, or repeating an id, is refused', () async {
      final base = _readJson(_v25InjRel);
      final rows = (base['rows'] as List).cast<Json>();
      for (final bad in [
        [...rows, {'id': 'G1472', 'before': <String>['ankle', 'hip', 'knee'], 'after': <String>['ankle', 'hip', 'knee']}],
        [...rows, {'id': 'E999', 'before': <String>[], 'after': <String>['hip']}],
        [...rows, rows.first],
      ]) {
        File(t.injuryTags).writeAsStringSync(jsonEncode({...base, 'rows': bad}));
        final text = t.readLibText();
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: _out(r));
        expect(t.readLibText(), text, reason: 'a refused run must not write');
      }
    });
  });

  group('the merge stage (Library Batch S1b-3, OI-147)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    Json recFile() => _readJson(t.merges);
    void writeRec(List<Json> rows) => File(t.merges).writeAsStringSync(jsonEncode({...recFile(), 'rows': rows}));

    /// The library before the merge: E053 back at its v23 index (the restated v23 row) and G1373 without the two keys.
    String preMerge() {
      final fx = _readJson('test/fixtures/library_e053_row_v23.json');
      final lib = t.readLib();
      final i = lib.indexWhere((r) => r['id'] == 'G1373');
      lib[i] = Map<String, dynamic>.from(lib[i])..remove('name_aliases')..remove('merged_ids');
      lib.insert((fx['_meta'] as Json)['v23_index'] as int, (fx['row'] as Json));
      return const JsonEncoder.withIndent('  ').convert(lib);
    }

    test('(a) a library before the merge loses E053 and G1373 gains the alias and merged_ids: the shipped bytes; a second run and --check agree', () async {
      expect(recFile()['rows'], [
        {'id': 'E053', 'name': 'Donkey Calf Raise', 'into': 'G1373', 'merged_in': 's1b3'},
      ]);
      t.writeLibText(preMerge());
      final r1 = await t.importer();
      expect(r1.exitCode, 0, reason: _out(r1));
      expect(_out(r1), contains('1 merged away'));
      expect(t.readLibText(), File(_libRel).readAsStringSync(), reason: 'run 1 (E053 present) gives the shipped library, byte for byte');
      final r2 = await t.importer();
      expect(r2.exitCode, 0, reason: _out(r2));
      expect(t.readLibText(), File(_libRel).readAsStringSync(), reason: 'run 2 (E053 absent) is byte-identical');
      final g = _byId(t.readLib())['G1373']!;
      expect(g['name_aliases'], ['Donkey Calf Raise']);
      expect(g['merged_ids'], ['E053']);
      final keys = g.keys.toList();
      expect(keys.sublist(keys.length - 5), ['name_aliases', 'merged_ids', ..._mediaKeys], reason: 'name_aliases then merged_ids, the media keys last');
      final ok = await t.importer(extra: ['--check']);
      expect(ok.exitCode, 0, reason: _out(ok));
    });

    test('(b) --check on the library before the merge fails', () async {
      t.writeLibText(preMerge());
      final r = await t.importer(extra: ['--check']);
      expect(r.exitCode, isNot(0), reason: _out(r));
    });

    test('(c) the record is authoritative: a second record row for an id that is already absent is appended too (nothing is read back from into)', () async {
      writeRec([
        ...(recFile()['rows'] as List).cast<Json>(),
        {'id': 'E998', 'name': 'Kneeling Calf Raise', 'into': 'G1373', 'merged_in': 's1b3'},
      ]);
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final g = _byId(t.readLib())['G1373']!;
      expect(g['name_aliases'], ['Donkey Calf Raise', 'Kneeling Calf Raise']);
      expect(g['merged_ids'], ['E053', 'E998']);
    });

    test('(d) the record absent is a printed no-op: E053 stays and G1373 carries neither key', () async {
      File(t.merges).deleteSync();
      t.writeLibText(preMerge());
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_out(r), contains('merge stage skipped'));
      final byId = _byId(t.readLib());
      expect(byId.containsKey('E053'), isTrue);
      expect(byId['G1373']!.containsKey('merged_ids'), isFalse);
      expect(byId['G1373']!.containsKey('name_aliases'), isFalse);
    });

    test('(e) refusals name the id and write nothing: a source row, a missing target, a wrong name, an alias equal to a row name, no merged_in, a repeated id, a chain', () async {
      final row = (recFile()['rows'] as List).cast<Json>().single;
      for (final (bad, says, pre) in [
        ([{'id': 'G0742', 'name': 'Forward Angled Calf Raise', 'into': 'G1373', 'merged_in': 's1b3'}], 'names a source row', false),
        ([{...row, 'into': 'G9999'}], 'G9999', false),
        ([{...row, 'name': 'Donkey Calf Raises'}], 'the library row is', true),
        ([{'id': 'E999', 'name': 'Seated Calf Raise', 'into': 'G1373', 'merged_in': 's1b3'}], 'equals a row name', false),
        ([{...row}..remove('merged_in')], 'lacks merged_in', false),
        ([row, row], 'repeats E053', false),
        ([{'id': 'E998', 'name': 'Kneeling Calf Raise', 'into': 'E053', 'merged_in': 's1b3'}, row], 'E053 is itself merged away', false),
        ([row, {'id': 'E998', 'name': 'Kneeling Calf Raise', 'into': 'E053', 'merged_in': 's1b3'}], 'E053 is itself merged away', false),
      ]) {
        writeRec(bad.cast<Json>());
        if (pre) t.writeLibText(preMerge());
        final text = t.readLibText();
        final r = await t.importer();
        expect(r.exitCode, isNot(0), reason: '$says: ${_out(r)}');
        expect(_err(r), contains(says));
        expect(t.readLibText(), text, reason: 'a refused run must not write ($says)');
      }
    });
  });

  group('the LINK pass-through (Library Batch S1b-2)', () {
    setUp(() => File('${t.dir.path}/scripts/data/library_batch_c2_removals.json')
        .writeAsStringSync(File('scripts/data/library_batch_c2_removals.json').readAsStringSync()));

    test('same_movement_as reaches the library from the source, after the ladder keys and before the media keys', () async {
      // Library v32 mapped N22, the last unmapped LINK row; the temp table drops its row (and its file) so the run still shows an
      // unmapped row's key order.
      final table = _readJson(t.media);
      final slug = (table['rows'] as Map).remove('N22');
      expect(slug, isA<String>(), reason: 'precondition: N22 is mapped in the committed table');
      (table['files'] as Map).remove(slug);
      File(t.media).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(table));
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      final byId = _byId(t.readLib());
      expect(byId['N14']!['same_movement_as'], 'E147');
      expect(byId['N20']!['same_movement_as'], 'E050');
      // Unit 1B-F2 (seed v27): N20's overlay moved into its own movement_pattern; LINK no longer carries slot_pattern.
      expect(byId['N20']!['movement_pattern'], ['hip_dominant']);
      expect(byId['N20']!.containsKey('slot_pattern'), isFalse);
      expect(byId['N19']!['movement_pattern'], ['hip_isolation'], reason: 'N19 keeps its pattern (founder, 2026-11-09)');
      final keys = byId['N20']!.keys.toList();
      expect(keys.indexOf('same_movement_as'), greaterThan(keys.indexOf('variant_family')));
      // N20 has its animation since library v31 (media keys come last); N22 is unmapped in this run's temp table, so it keeps
      // `same_movement_as` as its last key.
      expect(keys.last, 'media_source', reason: 'a mapped row carries its media keys after same_movement_as');
      final unmapped = byId['N22']!.keys.toList();
      expect(unmapped.last, 'same_movement_as', reason: 'an unmapped row carries no media keys after it');
    });

    test('a slot_pattern key in the source no longer reaches the library (Unit 1B-F2 removed it from LINK)', () async {
      final src = _readJson(t.src);
      final n20 = (src['rows'] as List).cast<Json>().firstWhere((r) => r['id'] == 'N20');
      n20['slot_pattern'] = ['hip_dominant'];
      File(t.src).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(src));
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_byId(t.readLib())['N20']!.containsKey('slot_pattern'), isFalse);
    });

    test('a source key outside REQUIRED, LADDER and LINK is still dropped', () async {
      final src = _readJson(t.src);
      final rows = (src['rows'] as List).cast<Json>();
      rows.singleWhere((x) => x['id'] == 'N14')['a_future_key'] = 'x';
      File(t.src).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(src));
      final r = await t.importer();
      expect(r.exitCode, 0, reason: _out(r));
      expect(_byId(t.readLib())['N14']!.containsKey('a_future_key'), isFalse);
    });
  });
}
