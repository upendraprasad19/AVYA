// AS6e-1c (plan docs/plans/athlete-state-as6e1b-review-app.md): every answer and
// every error of the `progress-review` function, as the app reads it. The
// answers are the real ones: supabase/functions/progress-review/index_test.ts
// writes down what its `handle` gives in
// supabase/functions/_shared/testdata/progress_review_answers.json.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/progress_review_answer.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

Map<String, dynamic> _review({Map<String, dynamic> more = const {}}) => {
      'contract_version': 1,
      'reduced': false,
      'findings': [
        {'id': 'f1', 'code': 'lift_up', 'kind': 'win', 'values': {'lift': 'Row'}},
        {'id': 'f2', 'code': 'usual_steps', 'kind': 'fact', 'values': {'steps': 8000}},
      ],
      'wins': [
        {'finding_id': 'f1', 'text': '{{lift}} improved.'},
      ],
      'watchouts': <Object>[],
      'notes': [
        {'finding_id': 'f2', 'text': 'About {{steps}} steps.'},
      ],
      'next_four_weeks': [
        {'finding_id': 'f1', 'text': 'Keep building {{lift}}.'},
      ],
      'id': 'x',
      'period_key': 'free_lifetime',
      'created_at': '2026-12-24T06:00:00.000Z',
      ...more,
    };

/// One word for an answer.
String _said(ReviewAnswer a) => switch (a) {
      ReviewStanding(reduced: true, :final review) =>
        'reduced${review == null ? '' : ' review'}',
      ReviewStanding(:final period, :final done, :final review) =>
        '$period${done ? ' done' : ''}'
            '${review == null ? '' : ' review ${review.periodKey}'}',
      ReviewWritten(:final stored, :final doc) =>
        'written ${stored ? doc.periodKey : 'for now'}'
            '${doc.reduced ? ' reduced' : ''}',
      ReviewNeedsYes() => 'needs yes',
      ReviewReducedToNothing() => 'reduced to nothing',
      ReviewNone(:final problem, :final code) =>
        '${problem.name}${code == null ? '' : ' $code'}',
    };

void main() {
  String ok(Object? data) => _said(reviewAnswerOf(data));

  test('a review: each line with its code and the values that fill it', () {
    final doc = ReviewDoc.of(_review())!;
    expect(doc.reduced, isFalse);
    final (:code, :text, :values) = doc.wins.single;
    expect((code, text), ('lift_up', '{{lift}} improved.'));
    expect(values, {'lift': 'Row'});
    expect(doc.notes.single.values, {'steps': 8000});
    expect(doc.next.single.code, 'lift_up');
    expect(doc.watchouts, isEmpty);
    expect(doc.periodKey, 'free_lifetime');
    expect(doc.createdAt, DateTime.utc(2026, 12, 24, 6));
    final passing = ReviewDoc.of(_review(more: {
      'reduced': true, 'period_key': null, 'created_at': null, //
    }))!;
    expect((passing.reduced, passing.periodKey, passing.createdAt),
        (true, null, null));
  });

  test('what is no review of this version is none', () {
    for (final more in <Map<String, dynamic>>[
      {'contract_version': 2},
      {'contract_version': null},
      {'findings': null},
      {'findings': ['x']},
      {'wins': null},
      {'watchouts': 'x'},
      {'notes': null},
      {'next_four_weeks': null},
      {'wins': [{'finding_id': 'f9', 'text': 'x'}]},
      {'wins': [{'finding_id': 'f1'}]},
      {'wins': <Object>[]},
    ]) {
      expect(ReviewDoc.of(_review(more: more)), isNull, reason: '$more');
    }
    expect(ReviewDoc.of('x'), isNull);
    // One line of watch-outs is a review too.
    expect(
        ReviewDoc.of(_review(more: {
          'wins': <Object>[],
          'watchouts': [{'finding_id': 'f1', 'text': 'x'}],
        })),
        isNotNull);
  });

  test('the answers the function gives', () {
    final answers = (jsonDecode(File(
            'supabase/functions/_shared/testdata/progress_review_answers.json')
        .readAsStringSync()) as Map)['answers'] as List;
    expect({
      for (final a in answers.cast<Map<String, dynamic>>())
        a['name']: _said(a['status'] == 200
            ? reviewAnswerOf(a['body'])
            : reviewAnswerOfError(
                FunctionException(
                    status: a['status'] as int, details: a['body']),
                signedOut: false)),
    }, {
      'switched off': 'paused',
      'stands: free, nothing written': 'free_lifetime',
      'stands: free, written': 'free_lifetime done review free_lifetime',
      'stands: PRO, nothing written': 'pro_2026-12',
      'stands: PRO, this month\'s is written':
          'pro_2026-12 done review pro_2026-12',
      'stands: PRO, the free one is there': 'pro_2026-12 review free_lifetime',
      'stands: PRO ended, the free one is not used':
          'free_lifetime review pro_2026-12',
      'stands: flagged, with a stored one': 'reduced',
      'asked without the yes': 'needs yes',
      'asked with the yes: written': 'written free_lifetime',
      'asked: written before': 'written free_lifetime',
      'asked: a finding was left out': 'written for now',
      'asked: flagged': 'written for now reduced',
      'asked: flagged, nothing left': 'reduced to nothing',
      'asked: nothing to say': 'refused insufficient_data',
      'a later version': 'update',
      'no findings': 'refused no_findings',
      'a body nobody can read': 'refused bad_request',
      'a finding nobody knows': 'refused bad_finding',
      'another method': 'refused method_not_allowed',
      'another user': 'refused other_user',
      'no user': 'signIn',
      'the tier cannot be read': 'unreachable',
      'the store fails': 'unreachable',
    });
    final body = answers.cast<Map<String, dynamic>>().firstWhere(
        (a) => a['name'] == 'stands: free, written')['body'] as Map;
    final written = ReviewDoc.of(body['review'])!;
    expect([for (final l in written.wins) l.code], ['lift_up', 'training_days']);
    expect([for (final l in written.notes) l.code], ['weight_steady']);
    expect(written.next, isNotEmpty);
    expect(written.createdAt, DateTime.utc(2026, 10, 2, 8));
  });

  test('an answer nobody can read is no answer', () {
    for (final data in [
      null, 'x', <Object>[], {}, {'status': 'x'}, //
      {'status': 'ready', 'stored': true},
    ]) {
      expect(ok(data), 'unreachable', reason: '$data');
    }
    expect(ok({'status': 'ready', 'review': _review()}), 'written for now');
    // Stored, for a period this app does not know: where they stand is asked.
    for (final period in ['pro_2026-1', 'weird', '', 5, null]) {
      expect(
          ok({
            'status': 'ready',
            'stored': true,
            'review': _review(more: {'period_key': period}),
          }),
          'unreachable',
          reason: '$period');
    }
    final later = _review(more: {'contract_version': 2});
    expect(ok({'status': 'ready', 'stored': true, 'review': later}), 'update');
    Map<String, dynamic> state(Map<String, dynamic> more) => {
          'status': 'state', 'reduced': false, 'period': 'free_lifetime', //
          'done': false, 'review': null, ...more,
        };
    expect(ok(state({'review': later})), 'update');
    expect(ok(state({'review': {'contract_version': 1}})), 'unreachable');
    expect(ok(state({'done': true})), 'free_lifetime');
    for (final period in [null, 'pro', 'pro_2026-1', 'free']) {
      expect(ok(state({'period': period})), 'unreachable',
          reason: 'whether it would be the one free review is not known');
    }
    // A flagged user gets no text, whatever else is in the answer.
    expect(ok(state({'reduced': true, 'done': true, 'review': _review()})),
        'reduced');
  });

  test('the errors', () {
    String thrown(Object e, {bool signedOut = false}) =>
        _said(reviewAnswerOfError(e, signedOut: signedOut));
    String status(int s, [Object? details]) =>
        thrown(FunctionException(status: s, details: details));
    expect(status(400, {'error': 'unsupported_version'}), 'update');
    expect(status(400, {'error': 'invalid_finding'}), 'refused invalid_finding');
    expect(status(409, {'error': 'other_user'}), 'refused other_user');
    expect(status(404), 'refused 404');
    expect(status(401, {'error': 'unauthorized'}), 'signIn');
    // 408, 425 and 429 are a gateway's "not now"; 0 is a browser without a net.
    for (final s in [500, 502, 503, 504, 546, 408, 425, 429, 0]) {
      expect(status(s, {'error': 'try_later'}), 'unreachable', reason: '$s');
    }
    expect(status(410), 'refused 410');
    expect(thrown(TimeoutException('x'), signedOut: true), 'unreachable');
    final noSession = Exception('No active session. Please sign in again.');
    expect(thrown(noSession), 'unreachable',
        reason: 'the same words come with a lost network');
    expect(thrown(noSession, signedOut: true), 'signIn');
  });
}
