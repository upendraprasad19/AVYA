// AS6e-1c (OI-300): the one place that talks to the `progress-review` function.
// Plan docs/plans/athlete-state-as6e1b-review-app.md, section 3. Nothing is kept
// on the phone: the server decides who may read a stored review.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import '../services/progress_review_answer.dart';
import '../services/progress_review_findings.dart' show ReviewAsk;

class ProgressReviewRepository {
  const ProgressReviewRepository();

  static const Duration timeout = Duration(seconds: 20);

  /// Never throws. A question is sent again after a gateway error, but not after
  /// a 503 the function itself wrote: the database is slow then. A request for a
  /// review is sent once: it can have been written all the same, so the app asks
  /// where the user stands first.
  ///
  /// The one exception: a server from before the six sections (OI-793), as after
  /// a roll back, refuses the whole request for their key, before it reads or
  /// writes anything. It is asked once more without them.
  Future<ReviewAnswer> send(Map<String, Object> request) async {
    final answer = await _sendOnce(request);
    if (answer case ReviewNone(problem: ReviewProblem.refused, code: 'bad_request')
        when request.containsKey('sections')) {
      return _sendOnce({...request}..remove('sections'));
    }
    return answer;
  }

  Future<ReviewAnswer> _sendOnce(Map<String, Object> request) async {
    final writes = ReviewAsk.values
        .any((ask) => ask.writes && ask.wire == request['ask']);
    ReviewAnswer answer;
    try {
      final response = await SupabaseService.instance.callFunction(
          'progress-review',
          body: request,
          spendsQuotaPerCall: writes,
          maxColdStartRetries: 1,
          timeout: timeout);
      answer = reviewAnswerOf(response.data);
    } catch (e, st) {
      debugPrint('[ProgressReviewRepository] ${e.runtimeType}');
      answer = reviewAnswerOfError(e, signedOut: _signedOut);
      // Home asks by itself at a start: a phone without a network is no error.
      final nobodyAnswered =
          e is TimeoutException || (e is FunctionException && e.status == 0);
      if (answer case ReviewNone(problem: ReviewProblem.unreachable)
          when writes || !nobodyAnswered) {
        // A body that is no JSON: the error holds a piece of it.
        final told = e is FormatException
            ? StateError('progress-review: unreadable answer')
            : e;
        unawaited(ErrorTelemetry.recordNonFatal(told, st,
            reason: 'progress_review_send'));
      }
    }
    if (answer case ReviewNone(problem: ReviewProblem.refused, :final code)) {
      unawaited(ErrorTelemetry.recordNonFatal(
          StateError('progress-review refused: $code'), StackTrace.current,
          reason: 'progress_review_refused'));
    }
    return answer;
  }

  static bool get _signedOut {
    try {
      return SupabaseService.instance.client.auth.currentSession == null;
    } catch (_) {
      return true; // no client
    }
  }
}

final progressReviewRepositoryProvider =
    Provider<ProgressReviewRepository>((ref) => const ProgressReviewRepository());
