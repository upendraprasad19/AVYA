@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `.claude/deploy_archive_lib.js` (archive name + prune of `deploy_via_api.js`) and
/// the call-site wiring in `deploy_via_api.js`. The lib is run black-box by node in a
/// temp dir; the wiring is a source pin (presence only: the script POSTs to prod, so
/// it is never executed here).
void main() {
  final lib = File('.claude/deploy_archive_lib.js').absolute.path;
  final script = File('.claude/deploy_via_api.js').readAsStringSync();
  late Directory tmp;

  String node(String js) {
    final r = Process.runSync('node', ['-e', 'const l=require(${jsonEncode(lib)});$js'],
        workingDirectory: tmp.path);
    if (r.exitCode != 0) fail('node failed: ${r.stderr}');
    return (r.stdout as String).trim();
  }

  setUp(() => tmp = Directory.systemTemp.createTempSync('deploy_archive_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  const list =
      "console.log(require('fs').readdirSync(l.archiveDir(process.cwd(),'fn')).sort().join(','))";
  const mk = "const fs=require('fs');"
      "const w=(s,pid)=>l.writePending(process.cwd(),'fn',[{name:'index.ts',content:s}],s,pid);"
      "const dir=()=>{const d=l.archiveDir(process.cwd(),'fn');fs.mkdirSync(d,{recursive:true});return d};";

  test('root is the checkout it runs in; name is the returned version', () {
    expect(node("console.log(l.archiveDir('/r','fn'))"), '/r/backups/edge_function_payloads/fn');
    expect(node("console.log(l.versionedName(140,'7bc7e34'))"), 'v140_7bc7e34.json');
    expect(node('console.log(l.parseVersion(\'{"version":140}\'))'), '140');
    expect(node('console.log(l.parseVersion(\'[{"version":7}]\'))'), '7');
    expect(node("console.log(l.parseVersion('not json'),l.parseVersion('{\"version\":\"9\"}'))"),
        'null null');
  });

  test('pending -> version rename, then keeps the 3 HIGHEST versions regardless of mtime', () {
    final js = '$mk'
        '''
      for (const v of [10,11,12,13]) {
        const p=w('s'+v,1);
        const t=new Date(Date.now()-v*1000); fs.utimesSync(p,t,t);
        l.finalize(p,v);
      }
    ''';
    expect(node('$js$list'), 'v11_s11.json,v12_s12.json,v13_s13.json');
  });

  test('legacy v4_<sha> files mix by version, not by mtime', () {
    final js = '$mk'
        '''
      const d=dir();
      fs.writeFileSync(d+'/v4_old1.json','[]'); fs.writeFileSync(d+'/v4_old2.json','[]');
      l.finalize(w('new',1),50);
    ''';
    expect(node('$js$list'), 'v4_old1.json,v4_old2.json,v50_new.json');
    const more = 'for (const v of [51,52]) { l.finalize(w("n"+v,1),v); }';
    expect(node('$js$more$list'), 'v50_new.json,v51_n51.json,v52_n52.json');
  });

  test('a rollback at a LOW version keeps its own archive amid legacy v4 files', () {
    final js = '$mk'
        '''
      const d=dir();
      for (const n of ['v4_a','v4_b','v4_c']) fs.writeFileSync(d+'/'+n+'.json','[]');
      const f=l.finalize(w('roll',1),1);
      console.log(fs.existsSync(f.finalPath), f.pruned.length);
    ''';
    expect(node(js), 'true 1');
  });

  test('an unknown version is kept as vunknown_<sha>, neither pruned nor counted', () {
    final js = '$mk'
        '''
      l.finalize(w('mystery',1),null);
      for (const v of [1,2,3,4,5]) l.finalize(w('x'+v,1),v);
    ''';
    final names = node('$js$list').split(',');
    expect(names, contains('vunknown_mystery_1.json'));
    expect(names.where((n) => !n.startsWith('vunknown')).toList(),
        ['v3_x3.json', 'v4_x4.json', 'v5_x5.json']);
  });

  test('overlapping deploys keep separate pending files; a rejection discards only its own', () {
    final js = '$mk'
        '''
      const a=w('same',111), b=w('same',222);
      console.log(a!==b, fs.existsSync(a), fs.existsSync(b));
      console.log(l.discard(a), fs.existsSync(a), fs.existsSync(b));
      console.log(l.finalize(b,5).finalPath.endsWith('v5_same.json'));
    ''';
    expect(node(js), 'true true true\ntrue false true\ntrue');
  });

  test('nothing is swept: an old pending file from a dead writer survives later archives', () {
    final js = '$mk'
        '''
      const old=w('crashed',2000000000);
      const t=new Date(Date.now()-48*3600*1000); fs.utimesSync(old,t,t);
      w('later',3); l.finalize(w('later2',4),9);
      console.log(fs.existsSync(old));
    ''';
    expect(node(js), 'true');
  });

  test('only a definite rejection may discard; 408/499/5xx/network may not', () {
    expect(
        node('console.log([400,401,403,404,409,413,422,429].every(l.isDefiniteRejection))'),
        'true');
    expect(
        node('console.log([200,201,408,499,500,502,503,504].some(l.isDefiniteRejection))'),
        'false');
  });

  test('the GET fallback is believed only for a function updated by THIS deploy', () {
    const body = '{"version":141,"updated_at":%T}';
    String run(int updated, int started) => node(
        "console.log(l.fallbackVersion('${body.replaceFirst('%T', '$updated')}',$started))");
    expect(run(100000, 100000), '141');
    expect(run(95000, 100000), '141'); // within the 5 s clock-skew allowance
    expect(run(94999, 100000), 'null'); // someone else's older deploy
    expect(node('''console.log(l.fallbackVersion('{"version":141,"updated_at":"2026-12-16"}',1))'''),
        'null'); // not an epoch number: refuse rather than guess
    expect(node("console.log(l.fallbackVersion('nope',1))"), 'null');
  });

  test('an unknown outcome keeps both copies when two deploys share a sha (nosha)', () {
    final js = '$mk'
        '''
      l.finalize(w('nosha',11),null); l.finalize(w('nosha',22),null);
    ''';
    expect(node('$js$list'), 'vunknown_nosha_11.json,vunknown_nosha_22.json');
  });

  test('finalize fails loudly (not silently) when the pending file vanished', () {
    final r = Process.runSync('node', [
      '-e',
      "const l=require(${jsonEncode(lib)});l.finalize('${tmp.path}/vpending_x_1.json',3)"
    ]);
    expect(r.exitCode, isNot(0));
    expect(r.stderr as String, contains('pending archive vanished'));
  });

  test('deploy_via_api.js wiring: archive before POST; only a definite rejection discards; the rest kept', () {
    int at(String x) => script.indexOf(x);
    final archive = at('const pendingArchive = archivePayload(');
    final post = at('console.log(`[deploy] POST \${url}`);');
    final threw = at("keepUnknown(pendingArchive, 'POST threw');");
    final reject = at('if (archiveLib.isDefiniteRejection(res.status)) {');
    final discard = at('archiveLib.discard(pendingArchive); // definite rejection');
    final fiveXx = at('keepUnknown(pendingArchive, `HTTP \${res.status}`);');
    final fin = at('await finalizeArchive(pendingArchive, text, fnName, projectRef, t0);');
    final all = [archive, post, threw, reject, discard, fiveXx, fin];
    expect(all.every((i) => i > 0), isTrue, reason: '$all');
    expect(archive < post, isTrue, reason: 'the copy is written BEFORE the POST');
    expect(post < threw && threw < reject && reject < discard && discard < fiveXx && fiveXx < fin,
        isTrue, reason: '$all');
    expect('archiveLib.discard('.allMatches(script).length, 1,
        reason: 'a thrown fetch or a 5xx must KEEP the copy (deploy state unknown)');
    expect(script, contains('archiveLib.fallbackVersion('));
    expect(script, contains('Archive finalize failed (non-fatal)'),
        reason: 'finalizeArchive swallows its own errors so a good deploy still exits 0');
  });
}
