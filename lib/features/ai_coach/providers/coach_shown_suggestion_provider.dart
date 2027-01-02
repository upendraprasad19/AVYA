// AS6b-1b (plan docs/plans/athlete-state-as6b1b-card-under-reply.md, D1): under
// which reply the open suggestion's card stands.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';

/// The reply that pointed to the card, and the suggestion its request carried.
typedef CoachShownSuggestion = ({String replyKey, ProposalCode code, String key});

/// One at a time and in memory only: any message that is sent clears it, a
/// restart forgets it. The card itself also stands on Home.
class CoachShownSuggestionNotifier extends Notifier<CoachShownSuggestion?> {
  @override
  CoachShownSuggestion? build() {
    ref.watch(authUserIdTokenProvider); // c4055a: never another account's
    return null;
  }

  void clear() => state = null;

  void show(String replyKey, Proposal suggestion) => state =
      (replyKey: replyKey, code: suggestion.code, key: suggestion.key);
}

final coachShownSuggestionProvider =
    NotifierProvider<CoachShownSuggestionNotifier, CoachShownSuggestion?>(
        CoachShownSuggestionNotifier.new);
