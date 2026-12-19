import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Regression test for Bug C (APK Test #3, 2026-04-26).
///
/// ai-proxy/index.ts had no day-of-week injection in the system prompt,
/// so Gemini guessed (called Sunday "Monday" + invented "100% skip" stat).
///
/// The "100% skip" stat was not invented: its writer was
/// WorkoutRepository.getDayOfWeekCompletionRates (a weekday with nothing
/// scheduled read as 0%), fixed by OI-390 (diagnose 132315). See
/// test/contracts/day_of_week_completion_writer_to_reader_test.dart.
void main() {
  test('ai-proxy injects IST day-of-week into system prompt', () {
    final source = File(
      'supabase/functions/ai-proxy/index.ts',
    ).readAsStringSync();

    // Day-of-week injection
    expect(
      source.contains('Asia/Kolkata') &&
          (source.contains('weekday') || source.contains('day_of_week')),
      isTrue,
      reason: 'ai-proxy must compute current weekday in Asia/Kolkata '
          'timezone and inject it into the system prompt. Bug C.',
    );

    // Anti-fabrication rule must be present. OI-538 Landing 3d-iii moved
    // the text unchanged into _shared/ai_proxy_prompt_parts.ts; ai-proxy
    // imports it and calls it exactly once, in the system prompt line.
    final parts = File(
      'supabase/functions/_shared/ai_proxy_prompt_parts.ts',
    ).readAsStringSync();
    // OI-538 Landing 3d-v: the same import also brings chatPromptHead, so the
    // pin reads the import's name list, not one exact line.
    expect(
      RegExp(r'import \{[^}]*\bantiFabricationRule\b[^}]*\} from "\.\./_shared/ai_proxy_prompt_parts\.ts";')
          .hasMatch(source),
      isTrue,
      reason: 'ai-proxy must import the anti-fabrication rule. Bug C.',
    );
    expect(
      'antiFabricationRule('.allMatches(source).length,
      1,
      reason: 'ai-proxy must call antiFabricationRule(...) exactly once.',
    );
    expect(
      source.contains(
        'systemPrompt + "\\n\\n" + antiFabricationRule(parityTextOn) +',
      ),
      isTrue,
      reason: 'the rule is appended to the system prompt. Bug C.',
    );
    expect(
      parts.contains('NEVER cite percentages') &&
          parts.contains('Do NOT invent statistics'),
      isTrue,
      reason: 'ai-proxy system prompt must include an anti-fabrication '
          'rule warning Gemini not to cite percentages/trends without '
          'data support. Bug C ("100% skip Monday workouts" hallucination).',
    );
  });
}
