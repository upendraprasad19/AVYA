// test/contracts/contract_sweep_wired_test.dart
//
// Pins the OI-220 wiring of scripts/contract_sweep.dart into scripts/pre-push.sh. Since 2026-12-24 the runner skips a
// push whose branches all have an open pull request; WHICH branches the hook hands over is executed in
// test/scripts/pre_push_branch_push_skip_e2e_test.dart, the decision in contract_sweep_lib_test.dart.
//
// WHY A SOURCE PIN: the sweep is deliberately NOT a check_* gate (the
// pre-commit + CI loops enumerate check_*.dart and would spawn flutter test at
// every commit), so rule 24's ledger -- which enumerates check_* only -- has no
// entry for it and Gate 33 (check_gate_scripts_wired.dart) does not see it.
// Without this file a "tidy" could un-wire it and every gate would stay green.
//
// WHAT IT PROVES AND WHAT IT DOES NOT: source ORDER, by line index, on a
// comment-stripped read. It cannot show the line is REACHED -- an
// `if false; then ... fi` wrapper would pass here. That half is
// test/scripts/pre_push_analyze_always_e2e_test.dart's PRE_PUSH_FULL placement
// scenario, which runs the real hook and asserts the runner's skip verdict
// appears before run_full_suite()'s exit 0. Same split as
// hook_gate_placement_test (order) + pre_push_analyze_always_e2e_test (behaviour).

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Pins the OI-220 wiring: no ledger entry covers scripts/contract_sweep.dart
/// (it is not a check_* gate), so without this a "tidy" could un-wire it green.
void main() {
  test('pre-push.sh invokes contract_sweep.dart on a live line below analyze and above run_full_suite', () {
    final lines = File('scripts/pre-push.sh').readAsLinesSync();
    int idx(bool Function(String) p) => lines.indexWhere((l) => !l.trim().startsWith('#') && p(l));
    final analyze = idx((l) => l.contains('flutter analyze --no-fatal-infos'));
    final sweep = idx((l) => l.contains('run scripts/contract_sweep.dart'));
    final suite = idx((l) => l.contains('run_full_suite()'));
    expect(analyze, greaterThanOrEqualTo(0));
    expect(sweep, greaterThan(analyze), reason: 'the sweep runs after the unconditional analyze');
    expect(suite, greaterThan(sweep), reason: 'the sweep runs for every tier, above the full-suite block');
    expect(lines[sweep], contains(r'"$DART_BIN" run'), reason: 'resolved via _dart_bin.sh, not bare dart');
    expect(lines[sweep], contains(r'--pushed-branches="$PUSHED_BRANCHES"'),
        reason: 'without it the sweep never learns that the branch has an open pull request');
  });

  // PRESENCE only: on Linux Dart quotes the arguments of a shell spawn, so the e2e cannot tell the two apart; on Windows
  // cmd.exe would read a branch name such as `x&cmd` as text to run.
  test('gh is started without a shell, except for the .bat stub of the Windows e2e', () {
    final code = File('scripts/contract_sweep.dart').readAsStringSync().replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
    expect(code, contains("environment: ghEnv, includeParentEnvironment: false, runInShell: ghBin.toLowerCase().endsWith('.bat')"));
    expect('environment: ghEnv'.allMatches(code), hasLength(1), reason: 'one place starts gh');
  });

  // The sweep's `flutter test` child takes its zone from the one shared rule (diagnose
  // d0b7e4). PRESENCE only: the rule is tested in
  // test/scripts/regression_catalog_lib_test.dart, and what the child actually receives in
  // test/scripts/contract_sweep_e2e_test.dart.
  test('contract_sweep.dart takes its child zone from the shared applySuiteZone', () {
    final code = File('scripts/contract_sweep.dart')
        .readAsLinesSync()
        .where((l) => !l.trim().startsWith('//'))
        .join('\n');
    expect(code, contains('applySuiteZone(env, isWindows: Platform.isWindows)'));
    expect(code, isNot(matches(RegExp('[\'"]TZ[\'"]'))),
        reason: 'no second, hand-written zone rule, in either quote style');
  });
}
