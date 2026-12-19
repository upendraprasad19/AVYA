// OI-624 client half: a vote the server refuses because the ITEM cannot be
// voted on (deleted since the list loaded: 23503; the voter's own: 42501 with
// the trigger's message) is dropped from the queue and not put back; every
// other failure puts the item back for a retry, as before.
//
// Behavioural for the classifier (real PostgrestException values); the wiring
// in the screen is a source pin (presence only: pumping the screen's _vote
// needs a live Supabase client).
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/repositories/community_vote_refusal.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  group('isCommunityVoteItemRefusal', () {
    test('23503 (the item does not exist) is an item refusal', () {
      expect(
        isCommunityVoteItemRefusal(
          PostgrestException(
            message:
                'community_reviews: the item does not exist or has no owner',
            code: '23503',
          ),
        ),
        isTrue,
      );
    });

    test('42501 carrying the own-item message is an item refusal', () {
      expect(
        isCommunityVoteItemRefusal(
          PostgrestException(
            message:
                'community_reviews: a reviewer cannot vote on their own item',
            code: '42501',
          ),
        ),
        isTrue,
      );
    });

    test(
      'a 23503 from the REVIEWER foreign key is NOT an item refusal (the vote did not land)',
      () {
        expect(
          isCommunityVoteItemRefusal(
            PostgrestException(
              message:
                  'insert or update on table "community_reviews" violates foreign key constraint "community_reviews_reviewer_id_fkey"',
              code: '23503',
              details: 'Key (reviewer_id)=(x) is not present in table "users".',
            ),
          ),
          isFalse,
        );
        expect(
          isCommunityVoteItemRefusal(
            PostgrestException(message: 'x', code: '23503'),
          ),
          isFalse,
        );
      },
    );

    test('a plain 42501 (row-level security, expired token) is NOT', () {
      expect(
        isCommunityVoteItemRefusal(
          PostgrestException(
            message:
                'new row violates row-level security policy for table "community_reviews"',
            code: '42501',
          ),
        ),
        isFalse,
      );
    });

    test(
      'a duplicate vote (23505), a gateway error and a non-Postgrest error are NOT',
      () {
        expect(
          isCommunityVoteItemRefusal(
            PostgrestException(message: 'duplicate key', code: '23505'),
          ),
          isFalse,
        );
        expect(
          isCommunityVoteItemRefusal(
            PostgrestException(message: 'Bad Gateway', code: '502'),
          ),
          isFalse,
        );
        expect(
          isCommunityVoteItemRefusal(PostgrestException(message: 'x')),
          isFalse,
        );
        expect(isCommunityVoteItemRefusal(Exception('offline')), isFalse);
        expect(isCommunityVoteItemRefusal('23503'), isFalse);
      },
    );
  });

  test(
    'the screen drops a refused item BEFORE it would put it back (presence)',
    () {
      final src = File(
        'lib/features/profile/screens/submissions_screen.dart',
      ).readAsStringSync();
      final start = src.indexOf('Future<void> _vote(');
      expect(start, greaterThan(0));
      final body = src.substring(start, src.indexOf('@override', start));
      final guard = RegExp(
        r'if \(isCommunityVoteItemRefusal\(e\)\) \{[^}]*?\breturn;\s*\}',
      );
      final m = guard.firstMatch(body);
      expect(
        m,
        isNotNull,
        reason: 'the exact (non-negated) refusal guard that returns is missing',
      );
      final telemetry = body.indexOf("reason: 'submissions_community_vote'");
      final putBack = body.indexOf('_pendingItems.add(item)');
      expect(
        m!.start,
        lessThan(telemetry),
        reason: 'a refused item must not be reported as a failure',
      );
      expect(
        m.start,
        lessThan(putBack),
        reason: 'a refused item must not be put back',
      );
      expect(
        m.group(0),
        isNot(contains('_pendingItems.add')),
        reason: 'the refusal branch must not put the item back',
      );
    },
  );
}
