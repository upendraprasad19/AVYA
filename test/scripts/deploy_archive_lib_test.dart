@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

/// `.claude/deploy_archive_lib.js` (archive name + prune of `deploy_via_api.js`) and
/// the call-site wiring in `deploy_via_api.js`. The lib is run black-box by node in a
/// temp dir; the wiring is a source pin (presence only: the script POSTs to prod, so
/// it is never executed here).
void main() {
  final lib = File('.claude/deploy_archive_lib.js').absolute.path;
  final script = File('.claude/deploy_via_api.js').readAsStringSync();
  late Directory tmp;

  String node(String js) {
    final r = runSpawn('node', ['-e', 'const l=require(${jsonEncode(lib)});$js'],
        why: 'deploy_archive_lib via node', workingDirectory: tmp.path);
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

  test('settleSuccess: a GET that THROWS still ends as vunknown_, never vpending_', () {
    final js = '$mk'
        '''
      l.settleSuccess(w('ok',7),'{"no":"version"}',async()=>{throw new Error('timeout')},1)
        .then(r=>{console.log(r.version===null, require('path').basename(r.finalPath)); console.log(fs.readdirSync(dir()).sort().join(','))});
    ''';
    expect(node(js), 'true vunknown_ok_7.json\nvunknown_ok_7.json');
  });

  test('settleSuccess: a version in the response needs no GET; a stale GET is refused', () {
    final js = '$mk'
        '''
      (async()=>{
        const a=await l.settleSuccess(w('a',1),'{"version":12}',async()=>{throw new Error('must not be called')},1);
        const b=await l.settleSuccess(w('b',2),'{}',async()=>'{"version":99,"updated_at":10}',1000000);
        const c=await l.settleSuccess(w('c',3),'{}',async()=>'{"version":13,"updated_at":1000000}',1000000);
        console.log(a.version,b.version,c.version);
      })();
    ''';
    expect(node(js), '12 null 13');
  });

  test('settleFailure: only a definite rejection discards; the rest is kept as vunknown_', () {
    final js = '$mk'
        '''
      const r1=l.settleFailure(w('rej',1),401);
      const r2=l.settleFailure(w('five',2),503);
      const r3=l.settleFailure(w('net',3),null);
      console.log(r1.discarded, r1.finalPath, r2.finalPath.endsWith('vunknown_five_2.json'), r3.finalPath.endsWith('vunknown_net_3.json'));
    ''';
    expect(node('$js$list'), 'true null true true\nvunknown_five_2.json,vunknown_net_3.json');
  });

  test('a reused pid with the same sha never overwrites an earlier unknown archive', () {
    final js = '$mk'
        '''
      l.finalize(w('nosha',5),null); l.finalize(w('nosha',5),null);
    ''';
    expect(node('$js$list').split(',').length, 2);
  });

  test('a prune that cannot delete an old entry still reports the finalized file', () {
    final js = '$mk'
        '''
      const d=dir();
      for (const v of [1,2,3]) fs.mkdirSync(d+'/v'+v+'_dir.json'); // unlink on a directory throws
      const r=l.finalize(w('new',1),9);
      console.log(require('path').basename(r.finalPath), r.pruned.length);
    ''';
    expect(node(js), 'v9_new.json 0');
  });

  test('a failed pending write (disk full) leaves nothing behind', () {
    // /dev/full makes writeFileSync fail with ENOSPC after the open succeeded, the real shape
    // of a truncated archive. A symlink stands in for the pending path.
    if (!File('/dev/full').existsSync()) return;
    final js = '$mk'
        '''
      const d=dir(); fs.symlinkSync('/dev/full', d+'/vpending_bad_1.json');
      try { w('bad',1); console.log('no throw'); } catch(e) { console.log('threw', e.code); }
      console.log(fs.existsSync(d+'/vpending_bad_1.json') || (()=>{try{fs.lstatSync(d+'/vpending_bad_1.json');return true}catch(e){return false}})());
    ''';
    expect(node(js), 'threw ENOSPC\nfalse');
  });

  test('finalize fails loudly (not silently) when the pending file vanished', () {
    final r = runSpawn('node', [
      '-e',
      "const l=require(${jsonEncode(lib)});l.finalize('${tmp.path}/vpending_x_1.json',3)"
    ], why: 'finalize of a vanished pending file');
    expect(r.exitCode, isNot(0));
    expect(r.stderr as String, contains('pending archive vanished'));
  });

  test('deploy_via_api.js wiring: archive before POST; every failure goes through settleFailedDeploy', () {
    int at(String x) => script.indexOf(x);
    final archive = at('const pendingArchive = archivePayload(');
    final post = at('console.log(`[deploy] POST \${url}`);');
    final threw = at("settleFailedDeploy(pendingArchive, null, 'POST threw');");
    final body = at("settleFailedDeploy(pendingArchive, null, 'reading the response failed');");
    final status = at('settleFailedDeploy(pendingArchive, res.status, `HTTP \${res.status}`);');
    final fin = at('await finalizeArchive(pendingArchive, text, fnName, projectRef, t0);');
    final all = [archive, post, threw, body, status, fin];
    expect(all.every((i) => i > 0), isTrue, reason: '$all');
    expect(archive < post && post < threw && threw < body && body < status && status < fin, isTrue,
        reason: '$all');
    expect(script.contains('archiveLib.discard('), isFalse,
        reason: 'the script never discards directly: settleFailure decides (definite rejection only)');
    for (final marker in [
      "settleFailedDeploy(pendingArchive, null, 'POST threw');\n    throw e;",
      "settleFailedDeploy(pendingArchive, null, 'reading the response failed');\n    throw e;",
    ]) {
      expect(script, contains(marker), reason: 'the original error must be rethrown after settling');
    }
    expect(script, contains('archiveLib.settleSuccess('));
    expect(script, contains('archiveLib.settleFailure('));
  });
}
