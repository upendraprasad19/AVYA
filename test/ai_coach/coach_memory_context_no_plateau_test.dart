// OI-538 Landing 4d-i (diagnose 65d0a1), hermes HB F3: the snapshot's coach_memory object never carries
// plateau_risk_score. The server stores NULL since migration 197, but a device that has not mirrored the row since
// keeps the old weight-plateau score in Hive, and ai-proxy puts this object into the coach prompt.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/models/coach_memory.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';

void main() {
  CoachMemory mem({double? plateau, bool private = false}) => CoachMemory(
        userId: 'u1',
        preferredName: 'Asha',
        dropoutRiskScore: 0.42,
        plateauRiskScore: plateau,
        proUpgradeProbability: 0.33,
        privateMode: private,
      );

  test('a stored plateau score is not sent; every other key is', () {
    final withScore = AiSnapshotBuilder.coachMemoryForContext(mem(plateau: 0.8))!;
    expect(withScore.containsKey('plateau_risk_score'), isFalse);
    expect(withScore['dropout_risk_score'], 0.42);
    expect(withScore['pro_upgrade_probability'], 0.33);
    expect(withScore['preferred_name'], 'Asha');
    // The same object as for a row with no score: removing the key is the only difference.
    expect(withScore, AiSnapshotBuilder.coachMemoryForContext(mem(plateau: null)));
    // The model's own map (the Hive write) keeps it: only the snapshot drops it.
    expect(mem(plateau: 0.8).toJson()['plateau_risk_score'], 0.8);
  });

  test('no row and private mode send nothing', () {
    expect(AiSnapshotBuilder.coachMemoryForContext(null), isNull);
    expect(AiSnapshotBuilder.coachMemoryForContext(mem(plateau: 0.8, private: true)), isNull);
  });

  test('the snapshot reads coach memory only through coachMemoryForContext', () {
    final src = File('lib/features/ai_coach/services/ai_snapshot_builder.dart').readAsStringSync();
    expect(src, contains('return coachMemoryForContext(CoachMemory.readFromBox(_hive.coachBox));'));
    expect(RegExp(r'mem\.toJson\(\)').allMatches(src).length, 1,
        reason: 'one toJson of the coach memory, inside coachMemoryForContext');
  });
}
