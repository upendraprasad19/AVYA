import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

String _strip(String s) => s
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .replaceAll(RegExp(r'//[^\n]*'), '');

/// Pins the weekly-report fixes (diagnose c7a1f5): the EF reads the canonical
/// stored macro target instead of recomputing, and the report refreshes on open.
void main() {
  final ef = _strip(
      File('supabase/functions/weekly-report/index.ts').readAsStringSync());
  final screen = _strip(
      File('lib/features/profile/screens/reports_screen.dart').readAsStringSync());

  group('weekly report canonical target + refresh-on-open', () {
    test('EF selects the canonical stored macro columns', () {
      expect(ef.contains('daily_calories'), isTrue);
      expect(ef.contains('protein_grams'), isTrue);
    });

    // OI-538 Landing 4c (founder decision 3): the target is the one in force on each day
    // (`user_profile.target_history`, the app's Nutrition History rule), never a recomputed estimate;
    // no target is "not set" (repointed from storedCalories / storedProtein, the single current target).
    test('EF judges each day against its own recorded target, never a recompute', () {
      expect(ef.contains('target_history'), isTrue);
      expect(ef.contains('weeklyNutritionBlock('), isTrue);
      expect(ef.contains('Math.round(tdee * 0.8)'), isFalse);
      expect(ef.contains('Math.round(tdee * 1.1)'), isFalse);
      expect(ef.contains('Math.round(weight * 2)'), isFalse);
    });

    test('report refreshes on open via a silent regenerate', () {
      expect(screen.contains('_generateReport(silent: true)'), isTrue);
    });
  });
}
