// coach-log-truth (OI-368 / OI-369, plan docs/plans/coach-log-truth.md §3).
//
// Wiring pins for the write-claim rule, over COMMENT-STRIPPED source, counted
// and position-scoped. `ai-proxy` and `ai-media-proxy` call `serve()` at module
// scope and cannot be imported by a Deno test, so these pins prove the
// handlers use the builders the Deno golden / tool-loop / detector tests
// cover behaviourally (supabase/functions/_shared/write_claim_*_test.ts).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/read_screen_source.dart';

int count(String haystack, String needle) =>
    RegExp(RegExp.escape(needle)).allMatches(haystack).length;

void main() {
  final proxy =
      readSourceFileStripped('supabase/functions/ai-proxy/index.ts');
  final media =
      readSourceFileStripped('supabase/functions/ai-media-proxy/index.ts');
  final loop = readSourceFileStripped('supabase/functions/_shared/tool-loop.ts');

  group('ai-proxy', () {
    test('ruleOn is read once, before the dedup read', () {
      const read = 'const ruleOn = !isWriteClaimRuleDisabled()';
      expect(count(proxy, read), 1);
      expect(proxy.indexOf(read), lessThan(proxy.indexOf('dedupCutoff')));
    });

    // OI-348 Landing 3b: the meal-items rule, read once next to ruleOn.
    test('mealOn is read once, before the dedup read, and reaches the log line',
        () {
      const read = 'const mealOn = !isCoachMealItemsRuleDisabled()';
      expect(count(proxy, read), 1);
      expect(proxy.indexOf(read), lessThan(proxy.indexOf('dedupCutoff')));
      expect(count(proxy, r'meal_items_rule=${mealOn}'), 1);
    });

    test('the prompt pieces come from the builders', () {
      expect(
          count(proxy,
              // Diet plan Unit 2b: the manual comes from captainManual()
              // (DISABLE_FOOD_TYPE_MANUAL_RULES), never the bare constant.
              // OI-348 Landing 3b: plus the meal-items rule.
              // OI-538 Landing 3d-v: both parts come from chatLeadParts
              // (_shared/ai_proxy_prompt_parts.ts: the head is the manual
              // plus the chat suffix, the ICBF block gets ruleOn / mealOn and
              // its workout ask follows the suffix switch).
              'const promptParts: string[] = chatLeadParts({\n'
              '      chatSuffixOff,\n'
              '      isChatChannel,\n'
              '      writeClaimRule: ruleOn,\n'
              '      mealItems: mealOn,\n'
              // OI-591: the app's water sizes follow the parity switch.
              '      parityTextRules: parityTextOn,\n'
              '    });'),
          1);
      expect(count(proxy, 'writeClaimSuffix(ruleOn, { mealItems: mealOn })'), 1);
      expect(count(proxy, 'writeClaimSuffix('), 1);
      expect(
          count(proxy,
              'daySwapRoutingBlock(isProUser, capabilities, ruleOn)'),
          1);
      expect(proxy, isNot(contains('FITNESS DATA LOGGING — INSTANT')));
    });

    // Coach workout parity S3 (OI-492, plan 5.1): the tile block and the
    // kill switch reach the prompt and the capability set BEFORE the loop;
    // the addendum never repeats the counted suffix call.
    test('tile block and kill switch are wired before runToolLoop({', () {
      final loopAt = proxy.indexOf('runToolLoop({');
      expect(loopAt, isNot(-1));
      expect(count(proxy, 'completionTileRoutingBlock('), 1);
      expect(count(proxy, 'applyCompletionTileKillSwitch('), 1);
      expect(proxy.indexOf('completionTileRoutingBlock('), lessThan(loopAt));
      expect(proxy.indexOf('applyCompletionTileKillSwitch('), lessThan(loopAt));
      expect(count(proxy, 'completionTileWriteClaimAddendum(capabilities, ruleOn)'), 1);
    });

    test('the tool loop gets the rule', () {
      final call = proxy.indexOf('runToolLoop({');
      expect(call, isNot(-1));
      final close = proxy.indexOf('});', call);
      expect(proxy.substring(call, close), contains('writeClaimRule: ruleOn'));
      // OI-348 Landing 3b, B-pass F4: the meal rule reaches the tool list.
      expect(proxy.substring(call, close), contains('mealItemsRule: mealOn'));
    });

    test('two detector calls: after extractLogActions and in the replay branch',
        () {
      expect(count(proxy, 'logWriteClaimDetection('), 2);
      final replay = proxy.indexOf('if (dedup === "replay_reply" && recentDup)');
      final replayCall = proxy.indexOf('logWriteClaimDetection(', replay);
      expect(proxy.substring(replay, replayCall),
          isNot(contains('return new Response(')),
          reason: 'the replay call sits inside the replay branch');
      expect(
          proxy.substring(replayCall, replayCall + 120),
          contains(
              'logWriteClaimDetection("ai-proxy", recentDup.id, ruleOn, extracted.reply, () => replayCtxOf(extracted));'));
      final main = proxy.indexOf('const extracted = extractLogActions(loop.text);');
      expect(main, isNot(-1));
      expect(proxy.indexOf('logWriteClaimDetection(', main), greaterThan(main));
      // The ctx is a thunk, so its expressions run inside the helper's try.
      expect(
          count(proxy,
              'logWriteClaimDetection("ai-proxy", chatReservationId, ruleOn, cleanReply, () => ({'),
          1);
      expect(count(proxy, 'const said = withoutCardPointer(extracted.reply, toldOfHealth), cardCut = said !== extracted.reply;\n    const helped = withCrisisLine(message, said, cappedHistory);\n    const cleanReply = withEmergencyLine(message, withDoctorLine(message, helped, '), 1);
    });

    test('the dedup read selects id as its own column', () {
      // The read lives in the shared helper since OI-757; the handler calls it.
      expect(count(proxy, 'await recentRowOfMessage('), 1);
      final helper = File('supabase/functions/_shared/chat_dedup.ts')
          .readAsStringSync();
      final at = helper.indexOf('export async function recentRowOfMessage(');
      expect(at, isNot(-1));
      final sel = RegExp(r'\.select\("([^"]*)"\)')
          .firstMatch(helper.substring(at))!;
      final columns = sel.group(1)!.split(',').map((c) => c.trim()).toList();
      expect(columns, contains('id'));
    });

    test('the size log carries the flag', () {
      expect(
          proxy, contains(r'system_prompt_size=${systemPrompt.length}'));
      expect(proxy, contains(r'write_claim_rule=${ruleOn}'));
    });
  });

  group('ai-media-proxy', () {
    test('ruleOn is read once and feeds the authored prompt', () {
      expect(count(media, 'const ruleOn = !isWriteClaimRuleDisabled()'), 1);
      expect(count(media, 'const mealOn = !isCoachMealItemsRuleDisabled()'), 1);
      final authored = media.indexOf('asAuthoredPrompt(');
      final tail = media.indexOf(
          // OI-591: + waterSizes (the app's water sizes follow the parity switch).
          'mediaIcbfLogInstructions(ruleOn, { mealItems: mealOn, workoutAsk: !mediaSuffixOff, waterSizes: mediaParityTextOn, neck: true }) +\n      writeClaimSuffix(ruleOn, { tools: false, mealItems: mealOn })');
      expect(count(media, 'const mediaParityTextOn = !isParityTextRulesDisabled();'), 1);
      final fence = media.indexOf('if (snapshot_json)');
      expect(authored, isNot(-1));
      expect(tail, greaterThan(authored));
      expect(tail, lessThan(fence),
          reason: 'the rule is authored text, before the snapshot fence');
      expect(media, isNot(contains('FITNESS DATA LOGGING — INSTANT')));
    });

    test('one detector call after extractLogActions(rawReply)', () {
      expect(count(media, 'logWriteClaimDetection('), 1);
      final ext = media.indexOf('const extracted = extractLogActions(rawReply);');
      expect(ext, isNot(-1));
      expect(media.indexOf('logWriteClaimDetection('), greaterThan(ext));
      expect(
          count(media,
              'logWriteClaimDetection("ai-media-proxy", null, ruleOn, cleanReply, () => ({'),
          1);
      expect(count(media, 'ai_response: cleanReply,'), 1);
      expect(count(media, 'let finalReply = cleanReply;'), 1);
    });
  });

  test('tool-loop: the description swap feeds the declarations', () {
    expect(
        loop,
        matches(RegExp(
            // OI-348 Landing 3b, B-pass F4: the meal rule is the third argument.
            r'applyWriteClaimDescriptions\(\s*allTools\(opts\.ctx\.isPro, opts\.capabilities\),\s*writeClaimRule,\s*\{ mealItems: opts\.mealItemsRule === true \},\s*\)\.map\(toolToFunctionDeclaration\)')));
  });
}
