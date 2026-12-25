// test/contracts/ci_gradle_cache_test.dart
//
// OI-722 (diagnose e7c722). `Build Check (APK)` fetched the Gradle files of a Flutter plugin on EVERY run, because the
// stored copy was made before the plugin's bump and its key did not see the bump; Maven Central answered 429 on 4 of 66
// builds of one day. The key holds pubspec.lock now, a new key starts from the newest copy there is, and main alone saves.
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

  test('the key of the downloads sees a plugin bump and every Gradle file', () {
    final key = '${input('Restore the Gradle downloads')['key']}';
    final files = RegExp(r"^gradle-caches-\$\{\{ hashFiles\((.*)\) \}\}$")
        .firstMatch(key);
    expect(files, isNotNull, reason: key);
    expect(files!.group(1)!.split(', '), [
      "'android/**/*.gradle*'",
      "'android/**/gradle*.properties'",
      "'pubspec.lock'",
    ]);
    for (final f in [
      'pubspec.lock',
      'android/build.gradle.kts',
      'android/settings.gradle.kts',
      'android/app/build.gradle.kts',
      'android/gradle.properties',
      'android/gradle/wrapper/gradle-wrapper.properties',
    ]) {
      expect(File(f).existsSync(), isTrue, reason: f);
    }
  });

  test('a new key starts from the newest copy, never from nothing', () {
    final keys = lines(input('Restore the Gradle downloads')['restore-keys']);
    expect(keys.first, 'gradle-caches-');
    expect('${input('Restore the Gradle downloads')['key']}',
        startsWith(keys.first));
  });

  test('what is saved is what the next run asks for', () {
    for (final e in pairs.entries) {
      final restore = step(e.key), save = step(e.value);
      expect('${restore['uses']}', startsWith('actions/cache/restore@'));
      expect('${save['uses']}', startsWith('actions/cache/save@'));
      expect('${restore['uses']}'.split('@').last,
          '${save['uses']}'.split('@').last);
      expect(lines(input(e.key)['path']), lines(input(e.value)['path']));
      expect(lines(input(e.key)['path']).single, startsWith('/home/runner/'));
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
          "github.ref == 'refs/heads/main' && steps.${step(e.key)['id']}.outputs.cache-hit != 'true'");
      expect(at(e.key), lessThan(build));
      expect(at(e.value), greaterThan(build));
      expect(step(e.key).containsKey('if'), isFalse);
    }
    expect(build, greaterThan(0));
  });

  test("setup-java keeps no copy of its own beside this one", () {
    final java = steps.singleWhere(
        (s) => '${s['uses']}'.startsWith('actions/setup-java@'));
    expect((java['with'] as YamlMap).keys, isNot(contains('cache')));
  });
}
