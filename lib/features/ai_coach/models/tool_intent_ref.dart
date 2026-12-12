// OI-654: the link from a stored coach reply to the typed intents (cards) that
// reply queued. Written in the SAME Hive put as the reply's `ai_response`
// (`CoachInteractionRepository.updateInteractionWithResponse`), local only
// (like `media_save_state`): the cloud push sends a fixed column subset, so the
// key never reaches the server and a cloud-restored row has no link.
library;

import 'tool_intent.dart';

/// `{id, type}` of one queued intent. Nothing else is stored by this device:
/// the live state (pending, applied, partial) is read from the provider and
/// the coach box markers at render time.
///
/// OI-663: a row RESTORED from the cloud also carries [outcome], the card's
/// outcome as the cloud holds it (one of `CoachCardOutcome.recorded`, or
/// `unrecorded`), because the markers and the provider state did not survive
/// the sign-out. Null on every row this device wrote.
class ToolIntentRef {
  final String id;
  final String type;
  final String? outcome;

  const ToolIntentRef({required this.id, required this.type, this.outcome});

  Map<String, String> toMap() =>
      {'id': id, 'type': type, 'outcome': ?outcome};

  /// The refs a reply links: queued cards only. An auto-run intent
  /// ([kAutoRunIntentTypes]) never shows a card, so it is not a reason for a
  /// "Queued. Tap APPLY" line to wait.
  static List<ToolIntentRef> queuedOf(Iterable<ToolIntent> intents) => [
        for (final i in intents)
          if (!kAutoRunIntentTypes.contains(i.type))
            ToolIntentRef(id: i.id, type: i.type),
      ];

  /// Defensive read of a stored `tool_intents` value. Hive hands back a
  /// `List<dynamic>` of `Map<dynamic, dynamic>` (on web too); anything that is
  /// not a map with a non-empty String `id` is skipped, never thrown on.
  static List<ToolIntentRef> parseList(Object? raw) {
    if (raw is! List) return const [];
    final out = <ToolIntentRef>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final id = e['id'];
      if (id is! String || id.isEmpty) continue;
      final type = e['type'];
      final outcome = e['outcome'];
      out.add(ToolIntentRef(
        id: id,
        type: type is String ? type : '',
        outcome: outcome is String ? outcome : null,
      ));
    }
    return out;
  }
}
