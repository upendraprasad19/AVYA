part of 'screen.dart';

// Round-2 review (2026-07-30) — same analyzer limitation media_picker.dart
// already carries this exact ignore for: `setState` is @protected on State,
// and the analyzer doesn't model "extension on the same State subclass" as an
// allowed access site even though the runtime semantics are fine. Needed once
// _onSaveCoachMedia/_onDeclineCoachMedia
// started calling setState for the isSavingMedia in-flight UI signal.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatArea on _AiCoachScreenState {

  // ────────────────────────────────────────────────────────────────
  // CHAT AREA — clean, messages only
  // ────────────────────────────────────────────────────────────────

  Widget _buildChatArea(List<ChatMessage> messages, bool isSending) {
    // If no messages yet, show welcome
    if (messages.isEmpty) {
      return _buildWelcomeView();
    }

    // Pending log actions (instant: water, weight, food, sleep, measurement)
    final pendingActions = ref
        .watch(pendingLogActionsProvider)
        .where((a) => !a.isDismissed)
        .toList();
    // Workout draft (multi-turn workout confirmation)
    final workoutDraft = ref.watch(workoutDraftProvider);
    final hasWorkoutDraft = hasWorkoutDraftSlot(workoutDraft);
    // OI-664: the facts a "Queued. Tap CONFIRM ..." sentence is worded from.
    // The UNFILTERED card list (a dismissed card is closed, not absent).
    final allLogActions = ref.watch(pendingLogActionsProvider);
    final tagExpected = ref.watch(coachTagExpectedProvider);
    final tagCovered = ref.watch(coachTagCoveredProvider);

    // Phase A.11 — typed tool intents (pending + recently-settled, kept by prune)
    // C-6: secondary filter on the Hive `intent_<id>_dispatched_at` marker.
    // Routed through static AiCoachScreen.filterVisibleIntents so the contract
    // is unit-testable (B-5 dispatched_card_filter_test). Primary state of
    // truth remains ToolIntent.status.
    final allIntents = ref.watch(pendingToolIntentsProvider);
    final visibleIntents = AiCoachScreen.filterVisibleIntents(allIntents);

    // The coach speaks first, but never into a turn under way.
    final opening = isSending ? null : ref.watch(coachOpeningProvider);

    // Diagnose a4d6f1: a card or result pill sits directly under the reply that
    // links it, never after a later message (the order is `layoutChatRows`).
    final rows = layoutChatRows(
      messages: messages,
      visibleIntents: visibleIntents,
      legacyActionCount: pendingActions.length,
      hasWorkoutDraft: hasWorkoutDraft,
      hasOpening: opening != null,
    );

    final list = ListView.builder(
      controller: _scrollController,
      // A short thread sits at the bottom, over the text box. Under this
      // bounded height only the rows in view are built, as before.
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        if (row is ChatIntentRow) {
          final intent = row.intent;
          if (intent.confirmationClass == ConfirmationClass.destructive) {
            return _buildDestructiveIntentTile(context, intent);
          }
          return ToolConfirmCard(key: ValueKey(intent.id), intent: intent);
        }
        if (row is ChatLegacyActionRow) {
          // By its id: when the card above it goes, this one moves into its
          // place, and must not take over its stopped timer.
          final action = pendingActions[row.index];
          return LogConfirmCard(key: ValueKey(action.id), action: action);
        }
        if (row is ChatWorkoutDraftRow) {
          return const WorkoutDraftSlot();
        }
        if (row is ChatOpeningRow) {
          final day = _openingDayLabel(messages);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (day != null) CoachDayLabel(day),
              CoachOpeningBubble(opening: opening!, onAsk: _sendMessage),
            ],
          );
        }
        if (row is ChatMessageRow) {
          final message = messages[row.index];
          if (message.isWelcome && opening != null) {
            return const SizedBox.shrink();
          }

          // Unit 1 (coach-completion-tap-card) — a completion-prompt row
          // renders a dedicated two-button coach tile, NOT a chat bubble.
          if (message.kind == 'completion_prompt' &&
              message.promptData != null) {
            final data = message.promptData!;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: CompletionPromptCard(
                planned: data.planned,
                logged: data.logged,
                isBusy: _completingPromptDate == data.date,
                onComplete: () => _onCompleteWorkoutFromPrompt(data.date),
                onLogMore: () => _onLogMoreFromPrompt(data.date),
              ),
            );
          }

          // OI-502: the stored time is UTC (`Z`); show it on the device's clock.
          final time = chatClockLabel(message.timestamp);

          // Bug #19 — Wire Retry button on failed AI bubbles. The provider
          // will reuse the same coachBox row (via existingCoachKey) so
          // history doesn't duplicate on retry.
          // Not while a turn is under way: it would do nothing.
          final canRetry = !isSending &&
              message.isError &&
              !message.isUser &&
              message.retryUserMessage != null &&
              message.retryUserMessage!.isNotEmpty &&
              message.coachKey != null;

          final text = coachBubbleText(
            message: message,
            intents: allIntents,
            expected: tagExpected,
            covered: tagCovered,
            actions: allLogActions,
            draft: workoutDraft,
          );
          // An answer of the coach (only that has the key) can be held: copied,
          // marked.
          final replyKey = message.replyKey;
          final marked =
              CoachInteractionRepository.instance.helpfulOf(replyKey).helpful;
          Widget hold(ChatBubble bubble) => replyKey == null
              ? bubble
              : CoachAnswerHold(
                  replyKey: replyKey,
                  text: text,
                  onMarked: () {
                    _redraw();
                    if (row.index == messages.length - 1) _scrollToBottom();
                  },
                  child: bubble,
                );

          final bubble = Padding(
            padding: const EdgeInsets.only(bottom: 10),
            // AS6b-1b: with the suggestion's card under it, when it points to it.
            child: CoachReplySuggestion(
              replyKey: suggestionKeyAt(messages, row.index),
              bubble: hold(ChatBubble(
                helpful: marked,
                // OI-654: a "Queued. Tap APPLY ..." sentence is worded from the
                // state of the cards it points at (watched above, so a settle
                // rebuilds this bubble). Any other text is returned unchanged.
                text: text,
                isUser: message.isUser,
                isLoading: message.isLoading,
                isError: message.isError,
                timestamp: time,
                mediaUrl: message.mediaUrl,
                mediaType: message.mediaType,
                // Bug 2026-05-16 photo-analysis-500 — wire `mediaFailed` so
                // the bubble swaps the broken-image icon for the explicit
                // "PHOTO FAILED — Tap to retry" tile when upload didn't
                // complete or `ai-media-proxy` returned error_type='storage'.
                mediaFailed: message.mediaFailed,
                // Tapping the failed tile re-opens the gallery picker so the
                // user can pick the photo again without retyping the caption.
                onMediaRetry: message.mediaFailed
                    ? () => _pickImage(ImageSource.gallery)
                    : null,
                onRetry: canRetry
                    ? () {
                        if (!aiOpenOrOffer(context, ref)) return;
                        ref.read(sendMessageProvider.notifier).send(
                              message.retryUserMessage!,
                              existingCoachKey: message.coachKey,
                            );
                      }
                    : null,
                // Unit 8 (coach-media-consent, OI-25) — save-consent chip.
                mediaAnalysisComplete: message.mediaAnalysisComplete,
                mediaSaveState: message.mediaSaveState,
                onSaveMedia: (message.isUser &&
                        message.coachKey != null &&
                        message.mediaStoragePath != null)
                    ? () => _onSaveCoachMedia(
                        message.coachKey!, message.mediaStoragePath!)
                    : null,
                onDeclineMedia: (message.isUser && message.coachKey != null)
                    ? () => _onDeclineCoachMedia(message.coachKey!)
                    : null,
                // Round-2 review — in-flight visual state for the chip.
                isSavingMedia: message.coachKey != null &&
                    _savingCoachMediaKeys.contains(message.coachKey),
              )),
            ),
          );
          // Until the user says something: then he has his next step.
          final rank = message.promotionRank;
          final asksNext = rank != null &&
              !isSending &&
              row.index == messages.length - 1;
          final asksWhy = marked == false &&
              !isSending &&
              row.index == messages.length - 1;
          final day = _dayLabelAt(messages, row.index);
          if (!asksNext && !asksWhy && day == null) return bubble;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (day != null) CoachDayLabel(day),
              bubble,
              if (asksWhy) const CoachQuietLine(text: kCoachNotHelpfulLine),
              if (asksNext) PromotionNextStep(rank: rank, onAsk: _sendMessage),
            ],
          );
        }

        // Defensive fallback — every ChatRow kind is handled above.
        return const SizedBox.shrink();
      },
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.metrics.axis == Axis.vertical && mounted) {
          _threadIsLong.value = n.metrics.maxScrollExtent > 0;
        }
        return false;
      },
      child: Align(alignment: Alignment.bottomCenter, child: list),
    );
  }

  /// The day over a message that is the first of its day, else null. On the
  /// device's own clock, like the time in the bubble.
  String? _dayLabelAt(List<ChatMessage> messages, int index) {
    final label = chatDayLabel(messages[index].timestamp, now: nowWall());
    if (index == 0) return label;
    final before = chatDayLabel(messages[index - 1].timestamp, now: nowWall());
    return label == before ? null : label;
  }

  /// The day over the coach's first line, null when the thread is of today.
  String? _openingDayLabel(List<ChatMessage> messages) {
    final today = chatDayLabel(nowWall(), now: nowWall());
    final turns = messages.where((m) => !m.isWelcome);
    return turns.isNotEmpty &&
            chatDayLabel(turns.last.timestamp, now: nowWall()) == today
        ? null
        : today;
  }

  // Unit 8 (coach-media-consent, OI-25) — consent-chip handlers.

  /// Copies the chat-media photo into coach-media (long-term retention) and
  /// records the decision on the coach_* row. Guards against a rapid
  /// double-tap re-firing the copy while the first attempt is in flight.
  /// On failure, leaves `mediaSaveState` untouched so the chip re-offers a
  /// retry rather than silently pretending the save happened.
  Future<void> _onSaveCoachMedia(
      String coachKey, String mediaStoragePath) async {
    if (_savingCoachMediaKeys.contains(coachKey)) return;
    // Synchronous add, before any await — the check above and this add
    // together form an atomic check-then-act on Dart's single-threaded
    // event loop, so a rapid second tap in the same frame can't slip
    // through. setState so the chip's isSavingMedia spinner renders
    // immediately (round-2 review — the prior version mutated the set
    // with no visual signal, so a slow network read as "did nothing").
    setState(() => _savingCoachMediaKeys.add(coachKey));
    try {
      final saved =
          await CoachMediaRepository.instance.saveForLater(mediaStoragePath);
      if (saved) {
        await AiCoachRepository.instance
            .recordMediaSaveDecision(coachKey, saved: true);
      }
      if (!mounted) return;
      ref.read(chatHistoryProvider.notifier).updateMessageMediaState(
            coachKey,
            mediaSaveState: saved ? 'saved' : null,
          );
      if (!saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Couldn\'t save that photo — please try again.',
              style: AppTypography.body.copyWith(color: AppColors.bad),
            ),
            backgroundColor: AppColors.card,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _savingCoachMediaKeys.remove(coachKey));
      } else {
        _savingCoachMediaKeys.remove(coachKey);
      }
    }
  }

  /// Records a decline so the chip doesn't re-prompt on rebuild. No Storage
  /// call — the chat-media source is left exactly as-is (still governed by
  /// the existing 30-day free-tier cleanup / PRO retention).
  ///
  /// Round-1 review (coach-media-consent, 2026-07-30) — guarded against a
  /// race with an in-flight `_onSaveCoachMedia` for the SAME coachKey: if a
  /// user taps SAVE then NO THANKS before the copy resolves, the save's own
  /// completion unconditionally writes `saved` and would silently clobber
  /// an already-recorded decline the user explicitly made. The interactive
  /// chip is only ever visible while `mediaSaveState == null` (ChatBubble's
  /// gate), so this guard's window exactly covers the time a decline tap
  /// could physically land — the save's completion updates
  /// mediaSaveState to 'saved' before releasing this guard, which flips
  /// the UI to the non-interactive badge before any further tap is
  /// possible. No-ops (silently ignores the tap) rather than queuing it —
  /// proportionate for a sub-second network-round-trip window; the chip
  /// remains visible so the user can decline again once the save settles
  /// if they still want to.
  ///
  /// Round-2 review (2026-07-30) — the guard above was one-directional: it
  /// stopped decline-during-save, but nothing stopped the reverse. This
  /// handler's own `recordMediaSaveDecision` write (a sub-millisecond Hive
  /// `put`) plus the state-update `await` left a narrow window where a SAVE
  /// tap landing in between would start a copy that later overwrites the
  /// decline back to `'saved'`. Now takes the SAME `_savingCoachMediaKeys`
  /// lock `_onSaveCoachMedia` does — full mutual exclusion, not one-sided —
  /// and `isSavingMedia` on the chip disables BOTH tap targets during the
  /// (now slightly longer, but still sub-second) window, closing the race
  /// at the UI layer too.
  Future<void> _onDeclineCoachMedia(String coachKey) async {
    if (_savingCoachMediaKeys.contains(coachKey)) return;
    setState(() => _savingCoachMediaKeys.add(coachKey));
    try {
      await AiCoachRepository.instance
          .recordMediaSaveDecision(coachKey, saved: false);
      if (!mounted) return;
      ref
          .read(chatHistoryProvider.notifier)
          .updateMessageMediaState(coachKey, mediaSaveState: 'declined');
    } finally {
      if (mounted) {
        setState(() => _savingCoachMediaKeys.remove(coachKey));
      } else {
        _savingCoachMediaKeys.remove(coachKey);
      }
    }
  }
}

/// "Today" over the first message of a day, on its own ground over the picture.
class CoachDayLabel extends StatelessWidget {
  const CoachDayLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Center(
          child: CoachGround(
            radius: AppRadius.sharp,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              child: Text(
                label,
                style: AppTypography.body.copyWith(
                    fontSize: 12, height: 1.2, color: AppColors.textDim),
              ),
            ),
          ),
        ),
      );
}
