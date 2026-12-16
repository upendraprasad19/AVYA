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
    expect(names, contains('vunknown_mystery.json'));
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

  test('the stale sweep removes only an old pending file whose writer is gone', () {
    final js = '$mk'
        '''
      const dead=w('crashed',2000000000), alive=w('slow',process.pid), fresh=w('live',2000000001);
      const t=new Date(Date.now()-l.PENDING_STALE_MS-5000);
      fs.utimesSync(dead,t,t); fs.utimesSync(alive,t,t);
      w('trigger',3);
      console.log(fs.existsSync(dead), fs.existsSync(alive), fs.existsSync(fresh));
    ''';
    expect(node(js), contains('false true true'));
  });

  test('finalize fails loudly (not silently) when the pending file vanished', () {
    final r = Process.runSync('node', [
      '-e',
      "const l=require(${jsonEncode(lib)});l.finalize('${tmp.path}/vpending_x_1.json',3)"
    ]);
    expect(r.exitCode, isNot(0));
    expect(r.stderr as String, contains('pending archive vanished'));
  });

  test('deploy_via_api.js wiring: archive before POST; only a 4xx discards; finalize after the guard',
      () {
    int at(String s) => script.indexOf(s);
    final archive = at('const pendingArchive = archivePayload(');
    final post = at('console.log(`[deploy] POST \${url}`);');
    final discard4xx = at('archiveLib.discard(pendingArchive); // definite rejection');
    final fin = at('await finalizeArchive(pendingArchive, text, fnName, projectRef, t0);');
    expect([archive, post, discard4xx, fin].every((i) => i > 0), isTrue,
        reason: '$archive $post $discard4xx $fin');
    expect(archive < post, isTrue, reason: 'the copy is written BEFORE the POST');
    expect(post < discard4xx && discard4xx < fin, isTrue);
    expect(script.contains('res.status >= 400 && res.status < 500'), isTrue);
    expect('archiveLib.discard('.allMatches(script).length, 1,
        reason: 'a thrown fetch or a 5xx must KEEP the pending copy (deploy state unknown)');
    expect(script, contains('updated >= deployStartedMs - 5000'),
        reason: 'the GET fallback only believes a function updated by THIS deploy');
    expect(script, contains('Archive finalize failed (non-fatal)'),
        reason: 'finalizeArchive swallows its own errors so a good deploy still exits 0');
  });
}
