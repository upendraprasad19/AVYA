// B-5: a "Not now" leaves `intent_<id>_dismissed_at` in coachBox, so a card
// stays answered after a restart. Written by `reject`, the one function all
// three doors call (the card, the plan-change question, its sheet); the doors
// themselves are tapped in coach_answer_buttons_test.dart.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';

import '../helpers/hive_test_setup.dart';

class _Seeded extends PendingToolIntentsNotifier {
  _Seeded(this.seed);
  final List<ToolIntent> seed;
  @override
  List<ToolIntent> build() => seed;
}

void main() {
  late Directory tempDir;

  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  ToolIntent card(ToolIntentStatus status, {DateTime? at}) => ToolIntent(
        id: 'i_${status.name}${at == null ? '' : '_old'}',
        type: 'switch_goal',
        payload: const {},
        confirmationClass: ConfirmationClass.destructive,
        previewSummary: '',
        createdAt: at ?? DateTime.now(),
        status: status,
      );

  test('reject writes the marker for a card that waits for an answer', () {
    final old = DateTime.now().subtract(const Duration(hours: 2));
    final waiting = [
      card(ToolIntentStatus.pending),
      card(ToolIntentStatus.confirming),
      card(ToolIntentStatus.failed),
      card(ToolIntentStatus.pending, at: old),
    ];
    final others = [
      card(ToolIntentStatus.executing),
      card(ToolIntentStatus.executed),
    ];
    final c = ProviderContainer(overrides: [
      pendingToolIntentsProvider
          .overrideWith(() => _Seeded([...waiting, ...others])),
    ]);
    addTearDown(c.dispose);
    final notifier = c.read(pendingToolIntentsProvider.notifier);
    final box = HiveService.instance.coachBox;
    for (final i in [...waiting, ...others]) {
      notifier.reject(i.id);
    }
    notifier.reject('nobody');
    for (final i in waiting) {
      final raw = box.get(dismissedMarkerKey(i.id));
      expect(raw, isA<String>(), reason: i.id);
      expect(DateTime.tryParse(raw as String)?.isUtc, isTrue, reason: i.id);
    }
    for (final i in others) {
      expect(box.get(dismissedMarkerKey(i.id)), isNull, reason: i.id);
    }
    expect(box.get(dismissedMarkerKey('nobody')), isNull);
  });
}
