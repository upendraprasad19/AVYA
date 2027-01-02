import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/week_offer_provider.dart';

import 'home_provider.dart';

/// Fewer than this is no number to be proud of: the sentence is left out.
const kFreeAiMealsShownFrom = 3;

/// How many meals of the four weeks before [endsAt] were logged with AI, or
/// null when the number would be small, or too low: a row that came back from
/// the cloud without its source could be one more.
int? aiMealsInFreeWeeks(Iterable<Object?> rows, DateTime endsAt) {
  final end = istDateOf(endsAt);
  final from = istDateStr(DateTime.utc(end.year, end.month, end.day - 28));
  final ai = {
    NutritionWriteSource.aiText.name,
    NutritionWriteSource.scan.name,
    NutritionWriteSource.cart.name,
    NutritionWriteSource.aiCoachTool.name,
  };
  var meals = 0;
  for (final row in rows) {
    if (row is! Map || row['is_saved_meal'] == true) continue;
    final date = row['date'];
    if (date is! String || date.compareTo(from) < 0) continue;
    final source = row['source'];
    if (source == 'cloud_restore' || source == 'cloud_pull') return null;
    if (ai.contains(source)) meals++;
  }
  return meals < kFreeAiMealsShownFrom ? null : meals;
}

/// Home's card from the Wednesday of week 4: null = none. It gives way to the
/// "one more week, free" card, and stays away once closed for this end date.
class FreeAiEnding extends Notifier<({int? meals})?> {
  static const closedKey = 'free_ai_card_closed_for';

  @override
  ({int? meals})? build() {
    ref.watch(authUserIdTokenProvider);
    if (ref.watch(freeAiStateProvider) != FreeAiState.endsSoon) return null;
    if (ref.watch(weekOfferProvider) != null ||
        ref.watch(weekBookedShownProvider(WeekSurface.home))) {
      return null;
    }
    ref.watch(nutritionSummaryProvider); // a meal logged now counts
    final endsAt = FreeAiWindow.instance.endsAt;
    if (endsAt == null ||
        MigratedKey.read<String>(closedKey) == endsAt.toIso8601String()) {
      return null;
    }
    return (
      meals: aiMealsInFreeWeeks(
          HiveService.instance.nutritionBox.values, endsAt)
    );
  }

  Future<void> close() async {
    final endsAt = FreeAiWindow.instance.endsAt;
    if (endsAt == null || HiveUserSession.currentOwnerFullId == null) return;
    await MigratedKey.write(closedKey, endsAt.toIso8601String());
    ref.invalidateSelf();
  }
}

final freeAiEndingProvider =
    NotifierProvider.autoDispose<FreeAiEnding, ({int? meals})?>(
        FreeAiEnding.new);
