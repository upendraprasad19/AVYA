import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// True when the server refused a community vote because the ITEM cannot be
/// voted on any more, so the screen must drop it from the queue instead of
/// putting it back (a put-back would be refused again on every tap).
///
/// Two refusals of the vote trigger on `community_reviews` (OI-624, migration
/// `refuse_own_community_vote`):
///  * `23503` whose message says "the item does not exist or has no owner" (its owner deleted
///    it after the list loaded). A BARE 23503 is not enough: the reviewer's own
///    foreign key (`community_reviews_reviewer_id_fkey`, a voter whose
///    `public.users` row is missing, for example mid account deletion) is a
///    23503 too, and that vote did not land for a reason that has nothing to do
///    with the item;
///  * `42501` whose message names "own item": the voter owns it (the review
///    list never offers one; this is the race of a list that is out of date).
/// A plain `42501` (row-level security, an expired token) and any transport
/// error are NOT item refusals: the vote did not land and the user may retry.
bool isCommunityVoteItemRefusal(Object error) {
  if (error is! PostgrestException) return false;
  final code = error.code;
  final message = error.message.toLowerCase();
  if (code == '23503') return message.contains('the item does not exist');
  if (code == '42501') return message.contains('their own item');
  return false;
}
