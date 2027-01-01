/// UX class — drives which widget renders the confirmation.
enum ConfirmationClass {
  /// Inline card, explicit APPLY (the 5s countdown was removed, B-4). For
  /// low-stakes reversible actions.
  trivial,

  /// Inline card, explicit confirm only (no countdown). For mid-stakes actions
  /// like swapExercise where the user wants to review before committing.
  reviewable,

  /// Bottom sheet modal with full diff preview. For destructive/wide-impact
  /// actions like regeneratePlanBlock, switchGoal.
  destructive,
}

/// Lifecycle state of a queued tool intent.
enum ToolIntentStatus {
  /// Just received from server, awaiting user confirmation.
  pending,

  /// User confirmed, dispatcher about to execute.
  confirming,

  /// Dispatcher running execute().
  executing,

  /// Successfully executed.
  executed,

  /// Execution failed; retry button shown to user.
  failed,

  /// User explicitly rejected the intent.
  rejected,

  /// 1h TTL expired, intent is stale and cannot be executed.
  expired,
}

/// Coach workout parity S3 (OI-492): intent types the client runs at once,
/// with no APPLY card. `PendingToolIntentsNotifier.addIntents` never puts
/// them in its state (a card in state renders a "Logged" pill once
/// executed), and `AiCoachScreen.filterVisibleIntents` drops them too. Mirror
/// of the server's `AUTO_RUN_INTENT_TYPES`
/// (`supabase/functions/_shared/completion_tile_routing.ts`).
const Set<String> kAutoRunIntentTypes = {'request_completion_tile'};

/// How long an executed pill that carries an outcome note stays in the chat
/// (a plain "Applied" pill goes after 2 minutes; see
/// `AiCoachScreen.filterVisibleIntents`).
const Duration kPartialPillVisibleFor = Duration(minutes: 30);

/// How long after [ToolIntent.createdAt] an intent can still be applied.
const Duration kToolIntentTtl = Duration(hours: 1);

/// The coachBox key [ToolDispatcher] stamps once an intent's action ran
/// (`intent_<id>_dispatched_at`, an ISO instant). ONE formula for every
/// reader: the dispatcher's replay guard, the chat screen's card filter and
/// `PendingToolIntentsNotifier.confirm`'s replay check (OI-538 Landing 3c).
String dispatchedMarkerKey(String intentId) => 'intent_${intentId}_dispatched_at';

/// The coachBox key `ToolConfirmCard._skip` stamps when the user dismisses a
/// card (`intent_<id>_dismissed_at`). ONE formula for the writer and the
/// readers (the chat screen's card filter, OI-654's settled reply line).
String dismissedMarkerKey(String intentId) => 'intent_${intentId}_dismissed_at';

/// A typed write intent emitted by the server-side AI coach tool registry.
/// The client confirms with the user, then [ToolDispatcher.execute]s it
/// against the right Hive repository.
class ToolIntent {
  /// Stable unique ID assigned server-side. Used for lifecycle tracking,
  /// concurrent-edit guards, and dedup if a chat is retried.
  final String id;

  /// Tool name that emitted this intent (e.g. 'swap_exercise', 'log_set').
  /// The dispatcher's switch statement keys off this.
  final String type;

  /// Validated payload — exactly the shape the tool's Zod schema parsed.
  final Map<String, dynamic> payload;

  /// Drives which widget renders the confirmation.
  final ConfirmationClass confirmationClass;

  /// Server-supplied human-readable summary. Client may compute a richer
  /// version from local Hive (e.g. exercise names instead of IDs).
  final String previewSummary;

  /// ISO 8601. The dispatcher enforces a 1h TTL.
  final DateTime createdAt;

  /// Current lifecycle state. Mutated by PendingToolIntentsNotifier; never
  /// mutate directly — use copyWith.
  final ToolIntentStatus status;

  /// Set when status == failed. Human-readable error for retry button.
  final String? errorMessage;

  /// b3d5f8: set together with `status == executed` when the action changed
  /// something but left part of what it offered undone. [outcomeLabel] is the
  /// applied pill's label (`Applied in part`), [outcomeNote] names what was
  /// left out (`Tue 1 Dec (already completed)`). Both null for a full
  /// success. Only a success sets them, and an executed intent is never
  /// retried, so they never outlive the result they describe. Provider state
  /// only (like [status]): gone on app restart.
  final String? outcomeLabel;
  final String? outcomeNote;

  /// OI-654: set together with `status == executed` when the dispatcher's
  /// `nothing_changed` flag says the success changed nothing at all (the card
  /// reads "No changes were made"). Provider state only, like [outcomeNote].
  final bool nothingChanged;

  /// The line its card shows once it ran (`executedMessageFor` with the result),
  /// set together with `status == executed`: the card itself is rebuilt by the
  /// chat list and cannot keep it. Provider state only, like [outcomeNote].
  final String? executedLine;

  const ToolIntent({
    required this.id,
    required this.type,
    required this.payload,
    required this.confirmationClass,
    required this.previewSummary,
    required this.createdAt,
    this.status = ToolIntentStatus.pending,
    this.errorMessage,
    this.outcomeLabel,
    this.outcomeNote,
    this.nothingChanged = false,
    this.executedLine,
  });

  /// Parse from the server's JSON shape returned by ai-proxy.
  factory ToolIntent.fromJson(Map<String, dynamic> json) {
    return ToolIntent(
      id: json['id'] as String,
      type: json['type'] as String,
      payload: Map<String, dynamic>.from(json['payload'] as Map),
      confirmationClass:
          _parseConfirmationClass(json['confirmationClass'] as String?),
      previewSummary: (json['previewSummary'] as String?) ?? '',
      createdAt: DateTime.parse(json['createdAt'] as String),
      status: ToolIntentStatus.pending,
    );
  }

  static ConfirmationClass _parseConfirmationClass(String? raw) {
    switch (raw) {
      case 'trivial':
        return ConfirmationClass.trivial;
      case 'reviewable':
        return ConfirmationClass.reviewable;
      case 'destructive':
        return ConfirmationClass.destructive;
      default:
        return ConfirmationClass.reviewable; // safe fallback
    }
  }

  ToolIntent copyWith({
    ToolIntentStatus? status,
    String? errorMessage,
    Map<String, dynamic>? payload,
    String? previewSummary,
    String? outcomeLabel,
    String? outcomeNote,
    bool? nothingChanged,
    String? executedLine,
  }) {
    return ToolIntent(
      id: id,
      type: type,
      payload: payload ?? this.payload,
      confirmationClass: confirmationClass,
      previewSummary: previewSummary ?? this.previewSummary,
      createdAt: createdAt,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
      outcomeLabel: outcomeLabel ?? this.outcomeLabel,
      outcomeNote: outcomeNote ?? this.outcomeNote,
      nothingChanged: nothingChanged ?? this.nothingChanged,
      executedLine: executedLine ?? this.executedLine,
    );
  }

  /// True if [createdAt] is more than 1 hour old.
  bool get isExpired =>
      DateTime.now().difference(createdAt) > kToolIntentTtl;

  /// True if user can still act on this intent (not executed/rejected/expired).
  bool get isActionable {
    if (isExpired) return false;
    return status == ToolIntentStatus.pending ||
        status == ToolIntentStatus.failed;
  }
}
