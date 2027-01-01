// OI-650 (docs/plans/coach-one-rule-batch5.md, PR 2).
//
// Wiring pins, over COMMENT-STRIPPED source: `ai-proxy` calls `serve()` at
// module scope and cannot be imported by a Deno test, so these pins prove the
// handler hands the meal-ask decision to the tool loop. The rule itself, the
// loop and the Gemini request are covered behaviourally in
// supabase/functions/_shared/{meal_ask,tool-loop_forced_first_tool,gemini_forced_function}_test.ts.

import 'package:flutter_test/flutter_test.dart';

import '../helpers/read_screen_source.dart';

int count(String haystack, String needle) =>
    RegExp(RegExp.escape(needle)).allMatches(haystack).length;

String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ');

void main() {
  final proxy =
      squash(readSourceFileStripped('supabase/functions/ai-proxy/index.ts'));
  final loop =
      squash(readSourceFileStripped('supabase/functions/_shared/tool-loop.ts'));

  test('ai-proxy decides once, from the message, the snapshot, the tier and the switch as read', () {
    expect(count(proxy, 'forcedFirstToolFor('), 1);
    expect(count(proxy, 'isSuggestMealForceDisabled('), 1);
    expect(
      proxy,
      contains('const forceFirst = forcedFirstToolFor({ message, '
          'snapshot: snapshot_json, isPro: isProUser, '
          'off: isSuggestMealForceDisabled(), });'),
    );
  });

  test('the decision is taken before the loop and passed to it as forceFirstTool', () {
    final call = proxy.indexOf('runToolLoop({');
    expect(call, isNot(-1));
    expect(proxy.indexOf('const forceFirst ='), inInclusiveRange(0, call));
    final close = proxy.indexOf('});', call);
    // Nothing but a serious health condition (OI-767) takes the forced call away.
    const kept = 'const firstTool = toldOfHealth === "serious" && !healthFirstOff() ? null : forceFirst;';
    expect(proxy.indexOf(kept), inInclusiveRange(proxy.indexOf('const forceFirst ='), call));
    expect(proxy.substring(call, close), contains('forceFirstTool: firstTool,'));
    expect(count(proxy, 'forceFirstTool:'), 1);
  });

  test('the size log line says whether a forced call was asked', () {
    expect(count(proxy, r'suggest_meal_forced=${firstTool !== null}'), 1);
  });

  test('the asked tool is forced on round 0 only, and only a tool it offers; later only the one the model named itself', () {
    expect(
      count(loop, 'const forcedNow = round === 0 ? forcedFirst : forcedNext;'),
      1,
    );
    expect(count(loop, 'forcedNext = undefined;'), 1);
    expect(count(loop, 'forcedFunction: forcedNow,'), 1);
    expect(count(loop, 'forcedFunction:'), 1);
    // OI-767 (diagnose 5e81c4): set in one place, from `planCallWritten` and the tools of this request.
    expect(count(loop, 'forcedNext = '), 2);
    expect(count(loop, 'forcedNext = named;'), 1);
    expect(
      loop,
      contains('visibleTools.some((t) => t.name === written) ? written : undefined;'),
    );
    expect(
      loop,
      contains('visibleTools.some((t) => t.name === opts.forceFirstTool)'),
    );
  });
}
