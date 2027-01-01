// test/contracts/mutants_workflow_shape_test.dart
//
// .github/workflows/mutants.yml (docs/plans/remote-tests.md). A verdict from it is a proof under CLAUDE.md §4.4 rule 21, so
// its machine must be set up like the one that runs the suite, it must have no rights, and its jobs must never pass for a
// required check. Text pins of a workflow; that it WORKS is proved by its own self-test on every pull request that changes it.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages, in the lock file through build_runner; a hand-written YAML reader is the bigger risk
import 'package:yaml/yaml.dart';

import '../../scripts/safe_pr_merge_lib.dart' show requiredSuccessJobs, skippedOkJobs;

YamlMap workflow(String name) => loadYaml(File('.github/workflows/$name').readAsStringSync()) as YamlMap;
List<YamlMap> steps(YamlMap w, String job) => List<YamlMap>.from(((w['jobs'] as YamlMap)[job] as YamlMap)['steps'] as YamlList);

void main() {
  final w = workflow('mutants.yml');
  final jobs = w['jobs'] as YamlMap;
  final src = File('.github/workflows/mutants.yml')
      .readAsLinesSync()
      .where((l) => !l.trimLeft().startsWith('#'))
      .join('\n');

  test('starts by hand with a spec, or on a pull request that changes the runner; nothing else', () {
    final on = w['on'] as YamlMap;
    expect(on.keys, unorderedEquals(['workflow_dispatch', 'pull_request']));
    expect(((on['workflow_dispatch'] as YamlMap)['inputs'] as YamlMap).keys, ['spec']);
    expect((on['pull_request'] as YamlMap)['paths'],
        ['.github/workflows/mutants.yml', 'scripts/run_mutants*', 'test/fixtures/mutants/**']);
  });

  test('reads only: no write permission, no secret, no stored login', () {
    expect(w['permissions'], {'contents': 'read'});
    expect(jobs.values.where((j) => (j as YamlMap).containsKey('permissions')), isEmpty);
    expect(src, isNot(contains('secrets.')));
    expect(src, isNot(contains('github.token')));
    for (final j in jobs.keys) {
      for (final s in steps(w, j as String).where((s) => '${s['uses']}'.startsWith('actions/checkout@'))) {
        expect((s['with'] as YamlMap)['persist-credentials'], isFalse, reason: '$j');
      }
    }
  });

  test('no expression is pasted into a shell script', () {
    for (final j in jobs.keys) {
      for (final s in steps(w, j as String)) {
        expect(s['run'] ?? '', isNot(contains(r'${{')), reason: '$j / ${s['name']}');
      }
    }
  });

  test('no job can be taken for a check the merge waits for', () {
    final names = [for (final j in jobs.values) (j as YamlMap)['name'] as String];
    expect(names.every((n) => n.startsWith('Mutants ')), isTrue, reason: '$names');
    expect([...requiredSuccessJobs, ...skippedOkJobs].any(names.contains), isFalse);
    expect(w['name'], isNot(workflow('test.yml')['name']));
  });

  test('the run job is set up exactly like a unit test shard of test.yml', () {
    final ci = workflow('test.yml');
    expect((w['env'] as YamlMap)['TZ'], 'Asia/Kolkata');
    List<Object?> setup(YamlMap wf, String job) => [
          for (final s in steps(wf, job))
            if ('${s['uses']}'.startsWith('subosito/flutter-action@'))
              {'uses': s['uses'], 'with': s['with']}
            else if (s['run'] == 'flutter pub get' || '${s['run']}'.contains('build_local_indexes'))
              s['run'],
        ];
    final want = setup(ci, 'unit-test');
    expect(want, hasLength(3));
    expect(setup(w, 'run'), want);
    expect(File('scripts/run_mutants.dart').readAsStringSync(), contains("'--exclude-tags', 'golden'"));
    expect(File('.github/workflows/test.yml').readAsStringSync(), contains('--exclude-tags golden'));
  });

  test('the runner is told when the job started, by its first step', () {
    expect(steps(w, 'run').first['run'], r'echo "JOB_STARTED=$(date +%s)" >> "$GITHUB_ENV"');
    expect(steps(w, 'run').singleWhere((s) => s['name'] == 'Break, test, restore')['run'], endsWith(r'--started "$JOB_STARTED"'));
  });

  test('the job limit is above the runner\'s own', () {
    final own = int.parse(RegExp(r'const _jobMinutes = (\d+);').firstMatch(File('scripts/run_mutants.dart').readAsStringSync())!.group(1)!);
    expect((jobs['run'] as YamlMap)['timeout-minutes'] as int, greaterThanOrEqualTo(own + 5));
  });

  test('the self-test is chosen by the event, and compared with its known verdicts', () {
    final plan = steps(w, 'plan').singleWhere((s) => s['id'] == 'plan');
    expect((plan['env'] as YamlMap)['EVENT_NAME'], r'${{ github.event_name }}');
    expect('${plan['run']}', contains('if [ "\$EVENT_NAME" = "pull_request" ]; then\n  cp test/fixtures/mutants/selftest.json spec.json'));
    final print = steps(w, 'verdict').singleWhere((s) => s['name'] == 'Print the verdicts');
    expect(print['run'] as String, contains('--expect test/fixtures/mutants/selftest_expected.json'));
  });

  test('a report is kept even when the job fails', () {
    final up = steps(w, 'run').singleWhere((s) => '${s['uses']}'.startsWith('actions/upload-artifact@'));
    expect(up['if'], 'always()');
    expect((up['with'] as YamlMap)['name'], r'mutants-report-${{ matrix.shard }}');
    expect((up['with'] as YamlMap)['overwrite'], isTrue, reason: 'a second attempt must not leave the first report');
    expect((jobs['verdict'] as YamlMap)['if'], r"${{ !cancelled() && needs.plan.result == 'success' }}",
        reason: 'the verdicts are printed when a shard broke, too');
    expect(steps(w, 'verdict').last['run'], contains(r'"$RUNNER_TEMP/reports/" || true'), reason: 'no report at all is answered by `check`');
  });
}
