// PRESENCE-ONLY source pin (CLAUDE.md 4.4 rule 21): the Roadmap's "you are
// here" marker follows the rank held, never the program week (plan
// docs/plans/roadmap-marker-follows-rank.md, diagnose 2026-12-11, reverses
// d214ed). The behaviour is pinned by test/features/train/
// phase_roadmap_shell_test.dart (Hive profile -> screen) and
// phase_roadmap_deployment_test.dart (RoadmapBody); this file only proves the
// old week-based machinery is gone and the screen reads the canonical rank code
// through the guarded helper.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _stripped() {
  var s = File('lib/features/train/screens/phase_roadmap_screen.dart')
      .readAsStringSync();
  s = s.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  s = s.replaceAll(RegExp(r'//[^\n]*'), '');
  return s;
}

void main() {
  test('the week-based marker machinery is gone from the screen', () {
    final src = _stripped();
    for (final dead in [
      'roadmapLadderMarkerIndex',
      'roadmapAbsoluteWeek',
      'PROGRAM WEEK',
      'HOLDING AFTER',
      'getCurrentWeekNumber',
      'weekInPhase',
    ]) {
      expect(src.contains(dead), isFalse, reason: dead);
    }
  });

  test('build passes the canonical rank code and the guarded next tag', () {
    final src = _stripped();
    expect(
        RegExp(r'rankCode:\s*rank\.entry\.code').hasMatch(src), isTrue,
        reason: 'the screen must hand RoadmapBody getCurrentRank().entry.code');
    expect(
        RegExp(r'final rank = RankService\.instance\.getCurrentRank\(\);')
            .hasMatch(src),
        isTrue);
    expect(
        RegExp(r'roadmapSafeNextTag\(\s*\(\) => RankService\.instance\.getNextRank\(\)\?\.daysUntilEligible')
            .hasMatch(src),
        isTrue,
        reason: 'getNextRank has no catch; it must go through the guard');
  });
}
