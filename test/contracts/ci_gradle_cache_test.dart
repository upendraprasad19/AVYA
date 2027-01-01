// test/contracts/ci_gradle_cache_test.dart
//
// OI-722 (diagnose e7c722). `Build Check (APK)` fetched the Gradle files of a Flutter plugin on EVERY run, because the
// stored copy was made before the plugin's bump and its key did not see the bump; Maven Central answered 429 on 4 of 66
// builds of one day. The key holds pubspec.lock (and Flutter, and Java) now, a new key starts from the newest copy there is,
// and main alone saves.
// Pins of the workflow's shape; that GitHub finds the copy is measured on GitHub (docs/plans/oi722-gradle-cache.md).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages, in the lock file through build_runner; a hand-written YAML reader is the bigger risk
import 'package:yaml/yaml.dart';

void main() {
  final jobs = (loadYaml(File('.github/workflows/test.yml').readAsStringSync())
      as YamlMap)['jobs'] as YamlMap;
  final job = jobs.values
      .cast<YamlMap>()
      .singleWhere((j) => j['name'] == 'Build Check (APK)');
  final steps = (job['steps'] as YamlList).cast<YamlMap>();
  int at(String name) => steps.indexWhere((s) => s['name'] == name);
  YamlMap step(String name) => steps.singleWhere((s) => s['name'] == name);
  YamlMap input(String name) => step(name)['with'] as YamlMap;
  List<String> lines(Object? v) => [
        for (final l in '$v'.split('\n'))
          if (l.trim().isNotEmpty) l.trim()
      ];

  const pairs = {
    'Restore the Gradle downloads': 'Save the Gradle downloads',
    'Restore Gradle itself': 'Save Gradle itself',
  };

  YamlMap using(String action) => steps
      .singleWhere((s) => '${s['uses']}'.startsWith('$action@'));
  String keyOf(String name) => '${input(name)['key']}';
  List<String> older(String name) => lines(input(name)['restore-keys']);

  test('the key of the downloads sees a plugin bump, Flutter, Java and every '
      'Gradle file', () {
    final key = keyOf('Restore the Gradle downloads');
    final flutter = (using('subosito/flutter-action')['with']
        as YamlMap)['flutter-version'];
    final java =
        (using('actions/setup-java')['with'] as YamlMap)['java-version'];
    expect(key, startsWith('gradle-caches-flutter$flutter-java$java-'));
    final files =
        RegExp(r"-\$\{\{ hashFiles\((.*)\) \}\}$").firstMatch(key);
    expect(files, isNotNull, reason: key);
    expect(files!.group(1)!.split(', ').toSet(), {
      "'android/**/*.gradle*'",
      "'android/**/gradle*.properties'",
      "'pubspec.lock'",
    });
    expect(File('pubspec.lock').existsSync(), isTrue);
  });

  // The second of each pair goes once setup-java's copy is no longer in GitHub's store: change it here then.
  test('a new key starts from the newest copy, never from nothing', () {
    expect(older('Restore the Gradle downloads'),
        ['gradle-caches-', 'setup-java-Linux-x64-gradle-cf40b4dc']);
    expect(older('Restore Gradle itself'),
        ['gradle-wrapper-', 'setup-java-Linux-x64-gradle-wrapper-']);
    for (final n in pairs.keys) {
      expect(keyOf(n), startsWith(older(n).first));
    }
    expect(keyOf('Restore Gradle itself'),
        r"gradle-wrapper-${{ hashFiles('android/gradle/wrapper/gradle-wrapper.properties') }}");
  });

  test('a copy that is missing or refused never fails the job', () {
    for (final n in pairs.keys) {
      expect(input(n).containsKey('fail-on-cache-miss'), isFalse, reason: n);
      // It would only look whether there is a copy.
      expect(input(n).containsKey('lookup-only'), isFalse, reason: n);
    }
    for (final s in steps) {
      expect(s.containsKey('continue-on-error'), isFalse,
          reason: 'a build that failed must not reach the save: ${s['name']}');
    }
  });

  test('what is saved is what the next run asks for', () {
    for (final e in pairs.entries) {
      final restore = step(e.key), save = step(e.value);
      expect('${restore['uses']}', startsWith('actions/cache/restore@'));
      expect('${save['uses']}', startsWith('actions/cache/save@'));
      expect('${restore['uses']}'.split('@').last,
          '${save['uses']}'.split('@').last);
      expect(lines(input(e.key)['path']), lines(input(e.value)['path']));
      expect(lines(input(e.key)['path']), [
        if (e.key == 'Restore Gradle itself')
          '/home/runner/.gradle/wrapper'
        else
          '/home/runner/.gradle/caches'
      ]);
      expect(input(e.value)['key'],
          '\${{ steps.${restore['id']}.outputs.cache-primary-key }}');
    }
    expect({for (final n in pairs.keys) step(n)['id']}, hasLength(2));
  });

  test('main alone saves, after a green build, and only what it did not find',
      () {
    final build = at('Build debug APK (validates compilation)');
    for (final e in pairs.entries) {
      expect(step(e.value)['if'],
          "github.event_name == 'push' && github.ref == 'refs/heads/main' && steps.${step(e.key)['id']}.outputs.cache-hit != 'true'");
      expect(at(e.key), lessThan(build));
      // Before the checkout there is no file to hash, and the key would never change again.
      expect(at(e.key), greaterThan(steps.indexWhere((s) => '${s['uses']}'.startsWith('actions/checkout@'))));
      expect(at(e.value), greaterThan(build));
      expect(step(e.key).containsKey('if'), isFalse);
    }
    expect(build, greaterThan(0), reason: 'the build step has another name now: say it here too');
  });

  test('nothing else decides which copy is found or where Gradle writes', () {
    for (final e in pairs.entries) {
      // `enableCrossOsArchive` and the like are part of what GitHub matches.
      expect(input(e.key).keys.toSet(), {'path', 'key', 'restore-keys'});
      expect(input(e.value).keys.toSet(), {'path', 'key'});
    }
    expect(steps.where((s) => '${s['uses']}'.startsWith('actions/cache')), hasLength(4));
    // The path is that of a GitHub machine of this system.
    expect(job['runs-on'], 'ubuntu-latest');
    for (final env in [job['env'], for (final s in steps) s['env']]) {
      expect('$env', isNot(contains('GRADLE_USER_HOME')));
    }
  });

  test("setup-java keeps no copy of its own beside this one", () {
    expect((using('actions/setup-java')['with'] as YamlMap).keys,
        isNot(contains('cache')));
  });
}
