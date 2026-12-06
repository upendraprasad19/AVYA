// OI-428 (diagnose 5b1e0a): where ai-proxy asks the replay question and what the two
// reservation INSERTs must never be. index.ts cannot be imported (serve() at module
// scope), so these are source reads; the behaviour of the pieces is
// _shared/request_replay_test.ts, request_replay_db_test.ts and the docker harness
// test/sql/ai_request_replay_local.sh (C5, C5d, C14).
//
// Mutants that must redden it: move the lookup after the INSERT; use an upsert /
// ignoreDuplicates on a reservation; read the secret straight from index.ts; drop the
// pending condition on a failure stamp; change the exact "success" stamp text.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('supabase/functions/ai-proxy/index.ts').readAsStringSync();
  final db =
      File('supabase/functions/_shared/request_replay_db.ts').readAsStringSync();

  final foodStart = src.indexOf('const truncatedText = text.substring(0, 500);');
  final predictionStart = src.indexOf('// ── Prediction handler');
  final visionStart = src.indexOf('Vision abuse cap');
  if (foodStart < 0 || visionStart < foodStart || predictionStart < visionStart) {
    throw StateError('ai-proxy section markers moved: re-anchor this pin');
  }
  final food = src.substring(foodStart, visionStart);
  final vision = src.substring(visionStart, predictionStart);

  // Code only: a comment may name the forbidden words (it explains why they are forbidden).
  String code(String s) => s.replaceAll(RegExp(r'//[^\n]*'), '');

  int at(String s, String needle, [int from = 0]) {
    final i = s.indexOf(needle, from);
    expect(i, greaterThan(-1), reason: 'missing: $needle');
    return i;
  }

  test('the id is read only with the switch on, in both branches, and the secret is read in ONE place', () {
    const read =
        'isRequestReplayEnabled() ? parseRequestId(body.client_request_id) : null';
    expect(RegExp(RegExp.escape(read)).allMatches(src).length, 2);
    expect(code(src).contains('ENABLE_REQUEST_REPLAY'), isFalse,
        reason: 'index.ts must call isRequestReplayEnabled(), not read the secret itself');
    expect(
      RegExp(r'Deno\.env\.get\("ENABLE_REQUEST_REPLAY"\) === "true"')
          .allMatches(code(db))
          .length,
      1,
    );
  });

  test('food: the lookup runs before the 60 s dedup SELECT and before the INSERT; a verdict answers before any reservation is opened', () {
    final lookup = at(food, 'lookupRequestRows(supabaseClient, userId, "food_text_analysis"');
    final dedup = at(food, 'const dedupSince');
    final insert = at(food, 'insertFood(true)');
    final answer = at(food, 'return answerFor(verdict, corsHeaders)!;');
    final open = at(food, 'openReservation = { id: reservationId, tag: "food" }');
    expect(lookup, lessThan(dedup));
    expect(dedup, lessThan(insert));
    expect(answer, lessThan(insert));
    expect(insert, lessThan(open));
    // in_progress is the ONE verdict that falls through (to the existing pending dedup)
    expect(food.contains('verdict.kind !== "fresh" && verdict.kind !== "in_progress"'), isTrue);
  });

  test('vision: the lookup and its answer come before the INSERT and before the reservation is opened', () {
    final lookup = at(vision, 'lookupRequestRows(supabaseClient, userId, type,');
    final answer = at(vision, 'if (answered) return answered;');
    final insert = at(vision, 'insertVision(true)');
    final open = at(vision, 'openReservation = { id: visionReservationId, tag: "vision" }');
    expect(lookup, lessThan(answer));
    expect(answer, lessThan(insert));
    expect(insert, lessThan(open));
  });

  test('a duplicate (23505) answers from the first run in BOTH branches and never proceeds to the model', () {
    for (final part in [food, vision]) {
      final dup = at(part, 'isDuplicateRequestError(');
      final tail = part.substring(dup, dup + 1400);
      expect(tail.contains('answerFor(verdict, corsHeaders) ?? conflictResponse("in_progress", corsHeaders)'), isTrue);
      expect(tail.contains('return answerFor'), isTrue);
    }
  });

  test('NO upsert on a reservation: a duplicate must RAISE so the trigger\'s unit is rolled back (harness C14)', () {
    final forbidden = RegExp(r'\.upsert\(|onConflict|ignoreDuplicates|ignore-duplicates|\bON CONFLICT\b',
        caseSensitive: false);
    expect(forbidden.hasMatch(code(food)), isFalse, reason: 'food reservation');
    expect(forbidden.hasMatch(code(vision)), isFalse, reason: 'vision reservation');
    expect(forbidden.hasMatch(code(db)), isFalse, reason: 'request_replay_db.ts');
    // and both reservations ARE plain inserts of the table
    expect(RegExp(r'\.insert\(\{').allMatches(food).length, 1);
    expect(RegExp(r'\.insert\(\{').allMatches(vision).length, 1);
  });

  test('the success stamp keeps its exact text; replay_body rides in the update, never in ai_response', () {
    expect(
      RegExp(RegExp.escape('resolveVisionPlaceholder(labelForModel(modelUsed), "success", tokensUsed)'))
          .allMatches(vision)
          .length,
      2,
    );
    expect(food.contains('replay_body: foodReplayEnvelope'), isTrue);
    expect(vision.contains('replay_body: visionReplayEnvelope'), isTrue);
    // never for a failure stamp
    expect(RegExp(r'!finalModel\.startsWith\("failed"\)').allMatches(food).length, 1);
    expect(RegExp(r'!finalModel\.startsWith\("failed"\)').allMatches(vision).length, 1);
  });

  test('an id\'d request closes its row to a FAILURE only while it is still pending', () {
    const allowed = 'stamp = stamp.in("model_used", ["pending", "failed_gemini"])';
    expect(food.contains('(foodIdOnRow || (reservationReused && foodRequestId)) && finalModel.startsWith("failed")'), isTrue);
    expect(food.contains(allowed), isTrue);
    expect(vision.contains('if (visionIdOnRow && finalModel.startsWith("failed")) $allowed;'), isTrue);
    // the allowed set must never include a finished label
    expect(RegExp(r'\["pending", "failed_gemini"\]').allMatches(food).length, 1);
    expect(RegExp(r'\["pending", "failed_gemini"\]').allMatches(vision).length, 1);
  });

  test('a missing column falls back to the id-less INSERT, matched on the column name', () {
    expect(food.contains('isRequestIdColumnMissing(inserted.error)'), isTrue);
    expect(vision.contains('isRequestIdColumnMissing(visionReserved.error)'), isTrue);
    expect(db.contains('msg.includes("client_request_id")'), isTrue);
  });
}
