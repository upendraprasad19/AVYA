// OI-746 (rule 25, plan docs/plans/coach-memory-loose-ends.md): the coach's paragraph about forgetting names places of the
// app. Each one it names is a label the app draws; whoever renames or removes one meets this test.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => File(path)
    .readAsLinesSync()
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

void main() {
  final rule = RegExp('export const FORGET_RULE = `([^`]*)`')
      .firstMatch(_code('supabase/functions/_shared/forget_rule.ts'))![1]!;

  // What the coach says, and where the app draws it.
  const places = <String, List<(String, String)>>{
    'at the bottom of Profile: Delete account': [
      ('lib/core/copy/wardroom_copy.dart', "leavingDelete = 'Delete account'"),
      ('lib/features/profile/widgets/leaving_section.dart', 'WardroomCopy.leavingDelete,'),
      ('lib/features/profile/screens/profile/danger_zone.dart', 'LeavingSection('),
    ],
    'Clear conversation': [
      ('lib/features/ai_coach/screens/ai_coach/compact_header.dart', "'Clear conversation'"),
    ],
    'Edit Profile': [
      ('lib/features/profile/screens/edit_profile_screen.dart', 'Injuries / Areas to Avoid'),
      ('lib/features/profile/screens/edit_profile_screen.dart', 'Food type'),
      ('lib/features/profile/screens/edit_profile_screen.dart', 'Diet strategy'),
    ],
    'Nutrition tab': [
      ('lib/features/nutrition/screens/nutrition_screen.dart', '_confirmAndDeleteFoodLog(logId)'),
    ],
  };

  for (final MapEntry(key: said, value: drawn) in places.entries) {
    test('"$said" is a place of the app', () {
      expect(rule, contains(said));
      for (final (file, label) in drawn) {
        expect(_code(file), contains(label), reason: file);
      }
    });
  }

  test('no other place is named', () {
    final named = RegExp(r'\b[A-Z][a-z]+ (?:tab|screen|Zone|Profile)\b')
        .allMatches(rule)
        .map((m) => m[0]!)
        .toSet();
    expect(named, {'Edit Profile', 'Nutrition tab'});
  });
}
