// OI-654: the Dart list of prescribed "tap APPLY" sentences equals the server's.
// A sentence the server starts to prescribe that the client does not know would
// leave a stale "Tap APPLY" line in the chat, so this reads the `.ts` sources
// and fails when they diverge.
//
//   * `write_claim_detector.ts` QUEUED_LINES: the `apply_*` and `fc2` entries
//     (the legacy `confirm` / `skip` tag-card lines are NOT covered, stated);
//   * `day_swap_routing.ts` `PRO_CAPABLE_BLOCK_WRITE_CLAIM` replacement text;
//   * `tool-loop.ts` fallback: "Copy that, Recruit - " + the `fc2` sentence
//     (a substring match, so it needs no entry of its own).
//
// Mutants: a sentence dropped or reworded in the Dart list; a sixth `apply_*`
// entry added on the server.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';

void main() {
  final detector =
      File('supabase/functions/_shared/write_claim_detector.ts').readAsStringSync();

  List<String> detectorSentences() {
    final block = RegExp(r'QUEUED_LINES[^=]*=\s*\[(.*?)\n\];', dotAll: true)
        .firstMatch(detector)!
        .group(1)!;
    return [
      for (final m in RegExp(r'\[\s*"(apply_[a-z]+|fc2)"\s*,\s*"((?:[^"\\]|\\.)*)"\s*\]')
          .allMatches(block))
        m.group(2)!.replaceAll(r"\'", "'"),
    ];
  }

  test('the Dart list is exactly the detector\'s apply_* and fc2 sentences', () {
    final server = detectorSentences();
    expect(server, isNotEmpty);
    expect(queuedApplyLines.toSet(), server.toSet());
    expect(queuedApplyLines.length, server.length);
  });

  test('the day-swap routing sentence is in the list', () {
    final src =
        File('supabase/functions/_shared/day_swap_routing.ts').readAsStringSync();
    final m = RegExp(r'"Confirm below and it\x27s done\.",\s*"([^"]+)"')
        .firstMatch(src);
    expect(m, isNotNull, reason: 'the write-claim replacement text moved');
    expect(queuedApplyLines, contains(m!.group(1)));
  });

  test('the tool-loop fallback is the lead-in plus a listed sentence', () {
    final src = File('supabase/functions/_shared/tool-loop.ts').readAsStringSync();
    final m = RegExp(r'"Copy that, Recruit \S+ ([^"]+)"').firstMatch(src);
    expect(m, isNotNull, reason: 'the fallback sentence moved');
    expect(queuedApplyLines, contains(m!.group(1)));
  });

  test('a model reply holding each server sentence is matched', () {
    for (final s in detectorSentences()) {
      expect(findQueuedSpans('Done. $s'), isNotEmpty, reason: s);
    }
  });
}
