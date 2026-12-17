// OI-654: the Dart list of prescribed "tap APPLY" sentences equals the server's.
// A sentence the server starts to prescribe that the client does not know would
// leave a stale "Tap APPLY" line in the chat, so this reads the `.ts` sources
// and fails when they diverge.
//
//   * `write_claim_detector.ts` QUEUED_LINES, partitioned BY ENTRY NAME:
//     `apply_*` and `fc2` are `queuedApplyLines`; `confirm` and `skip` are
//     `tagLines` (OI-664); an entry of any other name fails the test;
//   * `day_swap_routing.ts`: the `PRO_CAPABLE_BLOCK_WRITE_CLAIM` replacement
//     text is in `queuedApplyLines`, and the sentence it replaces (served with
//     the write-claim rule off) is `applyExtraLines` (OI-664);
//   * `completion_tile_routing.ts`: `COMPLETION_TILE_REPLY_LINE` and
//     `COMPLETION_TILE_FC2_AUTO_TEXT` are `tileLines` (OI-664);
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

  // ── OI-664: the tag, day-swap and tile families ──────────────────────────
  Map<String, String> allDetectorEntries() {
    final block = RegExp(r'QUEUED_LINES[^=]*=\s*\[(.*?)\n\];', dotAll: true)
        .firstMatch(detector)!
        .group(1)!;
    return {
      for (final m
          in RegExp(r'\[\s*"([a-z0-9_]+)"\s*,\s*"((?:[^"\\]|\\.)*)"\s*\]')
              .allMatches(block))
        m.group(1)!: m.group(2)!.replaceAll(r"\'", "'"),
    };
  }

  test('every detector entry belongs to exactly one Dart list, by its name',
      () {
    final entries = allDetectorEntries();
    expect(entries.length, greaterThanOrEqualTo(8));
    final apply = <String>[];
    final tag = <String>[];
    for (final e in entries.entries) {
      if (e.key.startsWith('apply_') || e.key == 'fc2') {
        apply.add(e.value);
      } else if (e.key == 'confirm' || e.key == 'skip') {
        tag.add(e.value);
      } else {
        fail('QUEUED_LINES entry "${e.key}" has no Dart list: add it to a '
            'family in queued_line_settlement.dart');
      }
    }
    expect(queuedApplyLines.toSet(), apply.toSet());
    expect(tagLines.toSet(), tag.toSet());
    expect(tagLines.length, tag.length);
  });

  test('the day-swap sentence the replacement removes is applyExtraLines', () {
    final src =
        File('supabase/functions/_shared/day_swap_routing.ts').readAsStringSync();
    // Anchored on `.replace(`: the same words also sit in the prompt block.
    final m = RegExp(r'\.replace\(\s*"([^"]+)",\s*"([^"]+)"').firstMatch(src);
    expect(m, isNotNull, reason: 'the write-claim replacement call moved');
    expect(applyExtraLines, [m!.group(1)]);
    expect(queuedApplyLines, contains(m.group(2)));
  });

  test('both completion-tile constants are tileLines', () {
    final src = File('supabase/functions/_shared/completion_tile_routing.ts')
        .readAsStringSync();
    String constant(String name) {
      final m = RegExp('export const $name\\s*=\\s*"([^"]*)"').firstMatch(src);
      expect(m, isNotNull, reason: '$name is no longer a plain string literal');
      return m!.group(1)!;
    }

    expect(tileLines, [
      constant('COMPLETION_TILE_REPLY_LINE'),
      constant('COMPLETION_TILE_FC2_AUTO_TEXT'),
    ]);
  });

  test('a model reply holding each sentence of every family is matched', () {
    for (final s in [
      ...allDetectorEntries().values,
      ...applyExtraLines,
      ...tileLines,
    ]) {
      expect(findQueuedSpans('Done. $s'), isNotEmpty, reason: s);
      expect(findQueuedSpans('**Done.** ${s.toUpperCase()}'), isNotEmpty,
          reason: 'upper case: $s');
    }
  });

  test('the tile tool\'s own note still ends with the reply line (no second '
      'copy on the server)', () {
    final src = File('supabase/functions/_shared/completion_tile_routing.ts')
        .readAsStringSync();
    expect(
        src.contains(r'Say: ${COMPLETION_TILE_REPLY_LINE}`;'), isTrue,
        reason: 'COMPLETION_TILE_QUEUED_NOTE no longer embeds the constant');
  });
}
