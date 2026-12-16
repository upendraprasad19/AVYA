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

  const list = "console.log(require('fs').readdirSync(l.archiveDir(process.cwd(),'fn')).sort().join(','))";
  const mk = "const fs=require('fs');const w=(s,pid)=>l.writePending(process.cwd(),'fn',[{name:'index.ts',content:s}],s,pid);";

  test('root is the checkout it runs in; name is the returned version', () {
    expect(node("console.log(l.archiveDir('/r','fn'))"), '/r/backups/edge_function_payloads/fn');
    expect(node("console.log(l.versionedName(140,'7bc7e34'))"), 'v140_7bc7e34.json');
    expect(node('console.log(l.parseVersion(\'{"version":140}\'))'), '140');
    expect(node('console.log(l.parseVersion(\'[{"version":7}]\'))'), '7');
    expect(node("console.log(l.parseVersion('not json'),l.parseVersion('{\"version\":\"9\"}'))"), 'null null');
  });

  test('pending -> version rename, then keeps the 3 HIGHEST versions regardless of mtime', () {
    // mtimes run the OPPOSITE way to versions (a checkout resets them).
    const js = '$mk'
        r"""
      for (const v of [10,11,12,13]) {
        const p=w('s'+v,1);
        const t=new Date(Date.now()-v*1000); fs.utimesSync(p,t,t);
        l.finalize(p,v);
      }
    """;
    expect(node('$js$list'), 'v11_s11.json,v12_s12.json,v13_s13.json');
  });

  test('legacy v4_<sha> files mix by version, not by mtime', () {
    const js = '$mk'
        r"""
      const d=l.archiveDir(process.cwd(),'fn'); fs.mkdirSync(d,{recursive:true});
      fs.writeFileSync(d+'/v4_old1.json','[]'); fs.writeFileSync(d+'/v4_old2.json','[]');
      const p=w('new',1); l.finalize(p,50);
    """;
    expect(node('$js$list'), 'v4_old1.json,v4_old2.json,v50_new.json');
    const more = r"""
      for (const v of [51,52]) { l.finalize(w('n'+v,1),v); }
    """;
    expect(node('$js$more$list'), 'v50_new.json,v51_n51.json,v52_n52.json');
  });

  test('overlapping deploys of one function keep separate pending files; a failure discards only its own', () {
    const js = '$mk'
        r"""
      const a=w('same',111), b=w('same',222);
      console.log(a!==b, fs.existsSync(a), fs.existsSync(b));
      console.log(l.discard(a), fs.existsSync(a), fs.existsSync(b));
      console.log(l.finalize(b,5).finalPath.endsWith('v5_same.json'));
    """;
    expect(node(js), 'true true true\ntrue false true\ntrue');
  });

  test('a stale pending file from a crashed deploy is swept; a fresh one is not', () {
    const js = '$mk'
        r"""
      const old=w('crashed',1), fresh=w('live',2);
      const t=new Date(Date.now()-l.PENDING_STALE_MS-5000); fs.utimesSync(old,t,t);
      w('trigger',3);
      console.log(fs.existsSync(old), fs.existsSync(fresh));
    """;
    expect(node(js), 'false true');
  });

  test('finalize fails loudly (not silently) when the pending file vanished', () {
    final r = Process.runSync('node', [
      '-e',
      "const l=require(${jsonEncode(lib)});l.finalize('${tmp.path}/vpending_x_1.json',3)"
    ]);
    expect(r.exitCode, isNot(0));
    expect(r.stderr as String, contains('pending archive vanished'));
  });

  test('deploy_via_api.js wires archive -> POST -> discard on failure / finalize on success', () {
    int at(String s) => script.indexOf(s);
    final archive = at('const pendingArchive = archivePayload(');
    final post = at("console.log(`[deploy] POST \${url}`);");
    final discardNet = at('if (pendingArchive) archiveLib.discard(pendingArchive);\n    throw e;');
    final discardHttp = at('if (pendingArchive) archiveLib.discard(pendingArchive);\n    process.exit(1);');
    final fin = at('await finalizeArchive(pendingArchive, text, fnName, projectRef);');
    expect([archive, post, discardNet, discardHttp, fin].every((i) => i > 0), isTrue,
        reason: '$archive $post $discardNet $discardHttp $fin');
    expect(archive < post, isTrue, reason: 'the copy is written BEFORE the POST');
    expect(discardHttp < fin, isTrue, reason: 'finalize only after the res.ok guard');
  });
}
