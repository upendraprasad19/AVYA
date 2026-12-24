// AS6b-1b (plan docs/plans/athlete-state-as6b1b-card-under-reply.md, D2).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';

import '../providers/ai_coach_provider.dart' show ChatMessage;
import '../providers/coach_shown_suggestion_provider.dart';

/// The key of the reply at [index] when it is the newest one, else null: the
/// same words sent twice within a minute share one key, and the card stands once.
String? suggestionKeyAt(List<ChatMessage> messages, int index) =>
    index == messages.lastIndexWhere((m) => m.replyKey != null)
        ? messages[index].replyKey
        : null;

/// A coach reply's [bubble], and under it the card it pointed to while that
/// suggestion is still the first open one. Any other bubble is returned as it is.
class CoachReplySuggestion extends ConsumerWidget {
  const CoachReplySuggestion(
      {super.key, required this.replyKey, required this.bubble});

  final String? replyKey;
  final Widget bubble;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(coachShownSuggestionProvider);
    if (shown == null ||
        shown.replyKey != replyKey ||
        !ProposalsFlag.enabled) {
      return bubble;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bubble,
        ProposalCards(
          limit: 1,
          only: (shown.code, shown.key),
          padding: const EdgeInsets.only(top: 8),
        ),
      ],
    );
  }
}
