// docs/plans/leaving-the-service.md, point 2.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../services/leaving_words.dart';
import 'own_logs_back.dart';
import 'profile_provider.dart' show userProfileProvider;
import 'progress_review_inputs_provider.dart' show reviewFlagsProvider;

/// The rank, the workouts and the weeks of whoever is leaving; nothing while
/// their record is not back on this phone, or cannot be read.
final leavingFactsProvider = Provider.autoDispose<LeavingFacts>((ref) {
  try {
    if (!ownLogsAreBack(ref)) return kNoLeavingFacts;
    ref.watch(userProfileProvider); // a promotion invalidates it
    final users = UserRepository.instance;
    return leavingFactsOf(users.getProfile(), users.getProgress(), nowWall());
  } catch (e) {
    debugPrint('[leavingFactsProvider] ${e.runtimeType}');
    return kNoLeavingFacts;
  }
});

/// Whether the farewell may speak of the user's body: the flags are known and
/// there is none.
final leavingBodyTalkProvider = Provider.autoDispose<bool>(
    (ref) => ref.watch(reviewFlagsProvider)?.isEmpty ?? false);
