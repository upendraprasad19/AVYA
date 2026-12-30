// The user's answers about low food days (services/low_food_days.dart), kept in
// their own box: local only, so a new phone asks again.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';

import '../services/daily_burn.dart' show kBurnWindows;
import '../services/low_food_days.dart';

const String kLowFoodDayAnswersKey = 'low_food_day_answers';

class LowFoodDaysNotifier extends Notifier<Map<String, LowDayAnswer>> {
  String? _owner;

  @override
  Map<String, LowDayAnswer> build() {
    final token = ref.watch(authUserIdTokenProvider);
    _owner = HiveUserSession.currentOwnerFullId;
    if (token == '<anon>' || _owner == null) return const {};
    try {
      return lowDayAnswersOf(
          HiveService.instance.userBox.get(kLowFoodDayAnswersKey));
    } catch (_) {
      return const {}; // no box: every low day is asked about again
    }
  }

  /// False when it could not be kept: the question then stays.
  Future<bool> answer(LowFoodDay day, {required bool all}) async {
    final owner = _owner;
    if (owner == null || owner != HiveUserSession.currentOwnerFullId) {
      return false;
    }
    try {
      final box = HiveService.instance.userBox;
      final oldest = dayKeyOf(parseDayKey(istTodayStr())!
          .subtract(Duration(days: kBurnWindows.first)));
      final next = lowDayAnswersWith(
          lowDayAnswersOf(box.get(kLowFoodDayAnswersKey)),
          day.date,
          (kcal: day.kcal, all: all),
          keepFromKey: oldest);
      await box.put(kLowFoodDayAnswersKey, next);
      if (ref.mounted && owner == HiveUserSession.currentOwnerFullId) {
        state = lowDayAnswersOf(next);
      }
      return true;
    } catch (e, st) {
      // Its type alone: the text of an error can hold a value of the user's.
      unawaited(ErrorTelemetry.recordNonFatal(
          StateError('low food day answer: ${e.runtimeType}'), st,
          reason: 'low_food_day_answer'));
      return false;
    }
  }
}

final lowFoodDaysProvider =
    NotifierProvider<LowFoodDaysNotifier, Map<String, LowDayAnswer>>(
        LowFoodDaysNotifier.new);
