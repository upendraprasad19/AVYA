// test/scripts/run_mutants_lib_test.dart
//
// scripts/run_mutants_lib.dart: the spec, the shard plan, how a test is identified and the verdict for one mutant
// (docs/plans/remote-tests.md). The report rules run over REAL reports recorded from flutter 3.41.4
// (test/fixtures/mutants/report_*.jsonl; only the checkout path, the error text and the stack traces were replaced).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/run_mutants_lib.dart';

String fixture(String name) => File('test/fixtures/mutants/$name').readAsStringSync();
TestReport recorded(String name) => parseReport(fixture('report_$name.jsonl'), root: '/w');

Map<String, Object?> mutant({String name = 'm', String file = 'lib/a.dart', Object? from = 'a', Object? to = 'b'}) =>
    {'name': name, 'file': file, 'from': from, 'to': to};
String spec({Object? tests = const ['test/a_test.dart'], Object? mutants}) =>
    jsonEncode({'tests': tests, 'mutants': mutants ?? [mutant()]});

String? refusal(String text) {
  try {
    parseSpec(text);
    return null;
  } on SpecError catch (e) {
    return e.message;
  }
}

/// A finished report with these results; the key is `<suite>|<name>`.
TestReport report(Map<String, TestResult> r, {bool complete = true, Set<String> notLoaded = const {}}) =>
    TestReport({for (final e in r.entries) '${e.key}|1': e.value}, notLoaded, complete);
const pass = TestResult.passed, fail = TestResult.failed, skip = TestResult.skipped;

void main() {
  group('parseSpec', () {
    test('reads a good spec', () {
      final s = parseSpec(spec(mutants: [mutant(), mutant(name: 'n', file: 'scripts/x.sh', to: '')]));
      expect(s.tests, ['test/a_test.dart']);
      expect(s.mutants.map((m) => '${m.name} ${m.file} ${m.from}>${m.to}'), ['m lib/a.dart a>b', 'n scripts/x.sh a>']);
    });

    final bad = <String, (String, String)>{
      'an empty text (a dispatch without a spec)': ('', 'not JSON'),
      'a list': ('[]', 'not a JSON object'),
      'an unknown key': (jsonEncode({'tests': ['test/a_test.dart'], 'mutants': [mutant()], 'x': 1}), 'unknown key in the spec: x'),
      'no tests': (spec(tests: <String>[]), '"tests" must be'),
      'a folder instead of a test file': (spec(tests: ['test/']), 'not a test file path'),
      'a flag as a test file': (spec(tests: ['--plain-name_test.dart']), 'not a test file path'),
      'a test path that climbs out': (spec(tests: ['test/../x_test.dart']), 'not a test file path'),
      'the same test file twice': (spec(tests: ['test/a_test.dart', 'test/a_test.dart']), 'listed twice'),
      'no mutants': (spec(mutants: <Object>[]), '"mutants" must be'),
      'too many mutants': (spec(mutants: [for (var i = 0; i <= maxMutants; i++) mutant(name: '$i')]), 'at most 90'),
      'a mutant that is text': (spec(mutants: ['x']), 'not a JSON object'),
      'an unknown key in a mutant': (spec(mutants: [{...mutant(), 'form': 'a'}]), 'unknown key in a mutant: form'),
      'a mutant without a name': (spec(mutants: [mutant(name: ' ')]), 'one-line name'),
      'a name over two lines': (spec(mutants: [mutant(name: 'a\nresult: all-caught')]), 'one-line name'),
      'two mutants with one name': (spec(mutants: [mutant(), mutant(from: 'c')]), 'two mutants are named "m"'),
      'a file outside the code folders': (spec(mutants: [mutant(file: 'test/a_test.dart')]), 'must be under'),
      'a file path that climbs out': (spec(mutants: [mutant(file: 'lib/../.github/x.sh')]), 'must be under'),
      'a file kind without a known comment': (spec(mutants: [mutant(file: 'lib/a.json')]), 'files can be broken'),
      'a TypeScript file, which a Flutter test can only read': (spec(mutants: [mutant(file: 'scripts/a.ts')]), 'files can be broken'),
      'a file without an ending': (spec(mutants: [mutant(file: 'scripts/tool')]), 'files can be broken'),
      'the runner itself': (spec(mutants: [mutant(file: 'scripts/run_mutants_lib.dart')]), 'cannot break itself'),
      'an empty "from"': (spec(mutants: [mutant(from: '')]), 'must be text'),
      'a "to" that is no text': (spec(mutants: [mutant(to: 1)]), 'must be text'),
      '"from" equal to "to"': (spec(mutants: [mutant(to: 'a')]), 'equals'),
      'a spec that is too large': (spec(mutants: [mutant(to: 'x' * maxSpecBytes)]), 'larger than'),
    };
    bad.forEach((what, c) => test('refuses $what', () => expect(refusal(c.$1), contains(c.$2))));

    test('90 mutants are allowed', () {
      expect(refusal(spec(mutants: [for (var i = 0; i < maxMutants; i++) mutant(name: '$i')])), isNull);
    });
  });

  group('the shard plan', () {
    test('one shard per 15 mutants, at most 6', () {
      expect([1, 15, 16, 30, 31, 90].map(shardCount), [1, 1, 2, 2, 3, 6]);
    });

    test('every mutant is in exactly one shard', () {
      final all = [for (var i = 0; i < 31; i++) Mutant('$i', 'lib/a.dart', 'a', 'b')];
      final got = [for (var s = 1; s <= 3; s++) ...shardMutants(all, s, 3).map((m) => m.name)];
      expect(got, hasLength(31));
      expect(got.toSet(), all.map((m) => m.name).toSet());
    });
  });

  group('the edit', () {
    test('is made only where "from" occurs exactly once', () {
      expect(applyMutant('x a y', const Mutant('m', 'f', 'a', 'b')), 'x b y');
      expect(applyMutant('a a', const Mutant('m', 'f', 'a', 'b')), isNull);
      expect(applyMutant('x', const Mutant('m', 'f', 'a', 'b')), isNull);
      expect(applyMutant('aaa', const Mutant('m', 'f', 'aa', 'b')), isNull, reason: 'overlapping places count');
    });

    test('the control adds one comment in the file\'s own style and line ending', () {
      expect(applyControl('a\n', 'lib/a.dart'), 'a\n// mutation control: a comment, nothing else\n');
      expect(applyControl('a', 'scripts/a.sh'), 'a\n# mutation control: a comment, nothing else\n');
      expect(applyControl('a\r\nb', 'scripts/a.py'), 'a\r\nb\r\n# mutation control: a comment, nothing else\r\n');
    });
  });

  group('a recorded report', () {
    test('equal names in two files, and twice in one file, stay apart; a set-up failure hides its tests', () {
      final r = recorded('setup_fails');
      expect(r.complete, isTrue);
      expect(r.tests, {
        'test/a_test.dart|same|1': pass,
        'test/a_test.dart|same|2': pass,
        'test/a_test.dart|only|1': pass,
        'test/a_test.dart|skipme|1': skip,
        'test/b_test.dart|same|1': pass,
        'test/b_test.dart|bb|1': pass,
        'test/c_test.dart|(setUpAll)|1': fail,
        'test/c_test.dart|(tearDownAll)|1': pass,
      });
      expect(r.notLoaded, {'test/d_test.dart'}, reason: 'the file that does not compile');
    });

    test('a compile error of a file is no test', () {
      final r = recorded('compile_errors');
      expect(r.notLoaded, hasLength(2));
      expect(r.withResult(fail), isEmpty);
      expect(r.withResult(skip), hasLength(1));
    });

    test('a run that was stopped is not complete', () {
      final r = recorded('cut_off');
      expect(r.complete, isFalse);
      expect(r.withResult(fail), hasLength(1), reason: 'the hanging test is reported as failed all the same');
    });

    test('an assertion failure is a failed test in a loaded file', () {
      final r = recorded('two_failures');
      expect(r.complete, isTrue);
      expect(r.notLoaded, isEmpty);
      expect(r.withResult(fail).single, endsWith('f_test.dart|f|1'));
    });

    test('a test that is NAMED like a loading entry is a test', () {
      String line(Map<String, Object> e) => '${jsonEncode(e)}\n';
      final r = parseReport(
          line({'type': 'suite', 'suite': {'id': 0, 'path': '/w/test/a_test.dart'}}) +
              line({'type': 'testStart', 'test': {'id': 1, 'suiteID': 0, 'name': 'loading the profile'}}) +
              line({'type': 'testDone', 'testID': 1, 'result': 'failure', 'skipped': false}) +
              line({'type': 'done'}),
          root: '/w');
      expect(r.notLoaded, isEmpty);
      expect(r.withResult(fail), {'test/a_test.dart|loading the profile|1'});
    });
  });

  group('the unbroken run and the control', () {
    test('a good unbroken run has no problem', () => expect(baselineProblem(report({'t|a': pass, 't|b': skip})), isNull));
    test('refused: cut off, not loaded, red, empty', () {
      expect(baselineProblem(report({'t|a': pass}, complete: false)), contains('did not finish'));
      expect(baselineProblem(report({'t|a': pass}, notLoaded: {'t'})), contains('do not load'));
      expect(baselineProblem(report({'t|a': pass, 't|b': fail})), contains('tests fail: t|b|1'));
      expect(baselineProblem(report({'t|a': skip})), contains('no test ran'));
      expect(baselineProblem(report({'t|(setUpAll)': pass})), contains('no test ran'));
    });

    test('a test counts only when it passed in both', () {
      final base = report({'t|a': pass, 't|b': pass, 't|c': skip, 't|d': pass});
      final ctl = report({'t|a': pass, 't|b': fail, 't|c': pass, 't|d': skip});
      expect(countedTests(base, ctl), {'t|a|1'});
      expect(controlProblem(base, ctl), isNull);
    });

    test('a control that proves nothing is a problem', () {
      final base = report({'t|a': pass, 't|(setUpAll)': pass});
      expect(controlProblem(base, report({'t|a': pass}, complete: false)), contains('did not finish'));
      expect(controlProblem(base, report({'t|a': pass}, notLoaded: {'u'})), contains('do not load'));
      expect(controlProblem(base, report({'t|a': fail, 't|(setUpAll)': pass})), contains('mere comment'));
    });
  });

  group('the verdict', () {
    const counted = {'t|a|1', 't|b|1'};
    final healed = report({'t|a': pass, 't|b': pass});
    MutantResult judge(TestReport first, [TestReport? second, TestReport? restored]) =>
        judgeMutant('m', first: first, counted: counted, second: second, restored: restored ?? healed);

    test('caught: a counted test failed twice and passes on the restored code', () {
      final r = judge(report({'t|a': fail, 't|b': pass}), report({'t|a': fail}));
      expect(r.verdict, Verdict.caught);
      expect(r.notes, ['t|a|1']);
    });
    test('caught: a set-up that passed before and fails now', () {
      final r = judgeMutant('m',
          first: report({'t|(setUpAll)': fail}), counted: {'t|a|1', 't|(setUpAll)|1'}, second: report({'t|(setUpAll)': fail}), restored: report({'t|(setUpAll)': pass}));
      expect(r.verdict, Verdict.caught);
    });
    test('survived: the test fails on the restored code too (by chance, or because it has run before)', () {
      final f = report({'t|a': fail, 't|b': pass});
      final r = judge(f, f, f);
      expect(r.verdict, Verdict.survived);
      expect(r.notes.join(), contains('fails on the restored code too: t|a|1'));
      expect(judge(f, f, report({'t|b': pass})).verdict, Verdict.survived, reason: 'it did not run there: no proof');
      expect(judge(f, f, report({'t|a': skip})).verdict, Verdict.survived);
      final both = report({'t|a': fail, 't|b': fail});
      expect(judge(both, both, report({'t|a': fail, 't|b': pass})).notes, ['t|b|1'], reason: 'only b is a proof');
    });
    test('survived: it failed only once', () {
      final r = judge(report({'t|a': fail, 't|b': pass}), report({'t|a': pass}));
      expect(r.verdict, Verdict.survived);
      expect(r.notes.join(), contains('failed only once: t|a|1'));
    });
    test('survived: another counted test failed the second time', () {
      expect(judge(report({'t|a': fail, 't|b': pass}), report({'t|a': pass, 't|b': fail})).verdict, Verdict.survived);
    });
    test('survived: only a test that reacts to any edit failed, and it is named', () {
      final r = judge(report({'t|a': pass, 't|b': pass, 't|z': fail}));
      expect(r.verdict, Verdict.survived);
      expect(r.notes.join(), contains('failed but not counted: t|z|1'));
    });
    test('survived, with the tests that disappeared', () {
      expect(judge(report({'t|a': pass})).notes.join(), contains('1 tests of the unbroken run did not appear'));
    });
    test('did not compile wins over a failed test', () {
      expect(judge(report({'t|a': fail}, notLoaded: {'u'}), report({'t|a': fail})).verdict, Verdict.didNotCompile);
    });
    test('never caught: a cut-off first run, no second run, a cut-off or broken second run', () {
      final f = report({'t|a': fail});
      expect(judge(report({'t|a': fail}, complete: false), f).verdict, Verdict.notRun);
      expect(judge(f).verdict, Verdict.notRun);
      expect(judge(f, report({'t|a': fail}, complete: false)).verdict, Verdict.notRun);
      expect(judge(f, report({'t|a': fail}, notLoaded: {'u'})).verdict, Verdict.notRun);
    });
    test('never caught: no run on the restored code, a cut-off or a broken one', () {
      final f = report({'t|a': fail});
      expect(judgeMutant('m', first: f, counted: counted, second: f).verdict, Verdict.notRun);
      expect(judge(f, f, report({'t|a': pass}, complete: false)).verdict, Verdict.notRun);
      expect(judge(f, f, report({'t|a': pass}, notLoaded: {'u'})).verdict, Verdict.notRun);
    });
    test('no test ran: all skipped', () {
      expect(judge(report({'t|a': skip, 't|b': skip})).verdict, Verdict.noTestRan);
      expect(judge(report({'t|a': skip, 't|(setUpAll)': pass})).verdict, Verdict.noTestRan);
    });
  });

  group('all shards together', () {
    final s = MutantSpec(const ['test/a_test.dart'], [for (var i = 0; i < 16; i++) Mutant('$i', 'lib/a.dart', 'a', 'b')]);
    ShardReport shard(int n, {Verdict v = Verdict.caught, String? error, int drop = 0}) => ShardReport(
        n, 2, [for (final m in shardMutants(s.mutants, n, 2).skip(drop)) MutantResult(m.name, v)], error: error);

    test('all caught only when every name is caught', () {
      expect(allCaught(s, [shard(1), shard(2)]), isTrue);
      for (final v in Verdict.values.where((v) => v != Verdict.caught)) {
        expect(allCaught(s, [shard(1), shard(2, v: v)]), isFalse, reason: v.name);
      }
    });
    test('a problem: no report, a missing one, one twice, an error, a missing mutant', () {
      expect(runProblem(s, []), contains('instead of 1,2'));
      expect(runProblem(s, [shard(1)]), contains('instead of 1,2'));
      expect(runProblem(s, [shard(1), shard(1)]), contains('instead of 1,2'));
      expect(runProblem(s, [shard(1), shard(2, error: 'boom')]), 'shard 2: boom');
      expect(runProblem(s, [shard(1), shard(2, drop: 1)]), contains('exactly the mutants'));
      expect(allCaught(s, []), isFalse);
      expect(allCaught(s, [shard(1), shard(2, drop: 1)]), isFalse);
    });
    test('a report survives its file, and an unreadable one is left out aloud', () {
      final said = <String>[];
      final r = ShardReport(1, 1, const [MutantResult('m', Verdict.survived, ['a\nresult: all-caught'])],
          error: 'e', reactsToAnyEdit: const ['t|z|1']);
      final back = decodeReports([r.encode(), '{'], said.add);
      expect(back.single.encode(), r.encode());
      expect(said.single, contains('unreadable report'));
      final lines = reportLines(back);
      expect(lines, ['reacts to any edit, not counted: t|z|1', 'survived       m', contains('a | result: all-caught')]);
      expect(lines.where((l) => l.startsWith('result:') || l.contains('\n')), isEmpty);
    });
  });

  test('the self-test spec is readable and still fits the code it breaks', () {
    final s = parseSpec(fixture('selftest.json'));
    final want = jsonDecode(fixture('selftest_expected.json')) as Map;
    expect(want.keys, s.mutants.map((m) => m.name));
    expect(want.values.toSet(), {'caught', 'survived', 'didNotCompile'});
    for (final t in s.tests) {
      expect(File(t).existsSync(), isTrue, reason: t);
    }
    for (final m in s.mutants) {
      expect(applyMutant(File(m.file).readAsStringSync(), m), isNotNull,
          reason: '"${m.name}" no longer finds its text in ${m.file}: update test/fixtures/mutants/selftest.json');
    }
  });
}
