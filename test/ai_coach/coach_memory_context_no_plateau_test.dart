// OI-538 Landing 4d-i (diagnose 65d0a1), hermes HB F3: the snapshot's coach_memory object never carries
// plateau_risk_score. OI-606 removed the field from CoachMemory (and the column from the cloud): a device's Hive
// copy, or a daily-snapshot answer from before the drop, may still hold the key, and parsing it must drop it so
// neither the Hive write (toJson) nor the coach prompt (coachMemoryForContext) carries it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/models/coach_memory.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';

void main() {
  Map<String, dynamic> row({Object? plateau, bool private = false}) => {
        'user_id': 'u1',
        'preferred_name': 'Asha',
        'dropout_risk_score': 0.42,
        if (plateau != null) 'plateau_risk_score': plateau,
        'pro_upgrade_probability': 0.33,
        'private_mode': private,
      };

  test('an old row holding a plateau score parses without it; every other key survives', () {
    final parsed = CoachMemory.fromJson(row(plateau: 0.8));
    final json = parsed.toJson();
    expect(json.containsKey('plateau_risk_score'), isFalse, reason: 'the Hive write must not keep the retired key');
    expect(json['dropout_risk_score'], 0.42);
    expect(json['pro_upgrade_probability'], 0.33);
    expect(json['preferred_name'], 'Asha');
    // Identical to a row that never had the key.
    expect(json, CoachMemory.fromJson(row()).toJson());

    final context = AiSnapshotBuilder.coachMemoryForContext(parsed)!;
    expect(context.containsKey('plateau_risk_score'), isFalse);
    expect(context, AiSnapshotBuilder.coachMemoryForContext(CoachMemory.fromJson(row())));
  });

  test('no row and private mode send nothing', () {
    expect(AiSnapshotBuilder.coachMemoryForContext(null), isNull);
    expect(AiSnapshotBuilder.coachMemoryForContext(CoachMemory.fromJson(row(plateau: 0.8, private: true))), isNull);
  });

  test('the snapshot reads coach memory only through coachMemoryForContext', () {
    final src = File('lib/features/ai_coach/services/ai_snapshot_builder.dart').readAsStringSync();
    expect(src, contains('return coachMemoryForContext(CoachMemory.readFromBox(_hive.coachBox));'));
    expect(RegExp(r'mem\.toJson\(\)').allMatches(src).length, 1,
        reason: 'one toJson of the coach memory, inside coachMemoryForContext');
  });
}
