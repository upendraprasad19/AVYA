// test/contracts/promotion_celebration_wiring_test.dart
//
// Contract — Theme B (closes-diagnose 9aa2c1).
//
// Pins the wiring that surfaces the pre-existing PromotionCelebrationScreen
// on a real rank promotion. Pre-fix: the widget existed at
// lib/features/profile/screens/promotion_celebration_screen.dart with a
// full implementation (animated insignia paint-on, ceremony text,
// baseline→today stats, share button, 30s auto-dismiss) but ZERO call
// sites in the codebase. Founder never saw the celebration after
// promoting from SD2 to LT.
//
// Fix wires it via a one-shot Hive flag pattern:
//   - RankService.evaluateAndPromote stamps userBox[
//     'pending_promotion_rank_code'] when a real rank change is detected.
//   - UserRepository owns getPendingPromotionRankCode /
//     setPendingPromotionRankCode / clearPendingPromotionRankCode helpers.
//   - PendingPromotionGate (round Home) reads + clears + pushes the modal
//     when the Home tab comes to the front AND on AppLifecycleState.resumed
//     (behaviour: first_month_promotion_gate_behavioral_test.dart).
//
// Source-grep with comment-stripping per
// `feedback_source_grep_strip_comments_first.md`.

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/rank_service.dart';

import '../helpers/hive_test_setup.dart';

String _stripComments(String src) => src
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'//[^\n]*'), '');

void main() {
  group('UserRepository — pending promotion helpers', () {
    final src = File('lib/shared/repositories/user_repository.dart')
        .readAsStringSync();
    final stripped = _stripComments(src);

    test('declares the pending_promotion_rank_code constant', () {
      expect(
        stripped.contains("_pendingPromotionKey = 'pending_promotion_rank_code'"),
        isTrue,
        reason:
            'UserRepository must declare a private _pendingPromotionKey '
            'constant so both setter+getter+clearer point at the same '
            'Hive slot.',
      );
    });

    test('exposes getPendingPromotionRankCode + setter + clearer', () {
      expect(
        stripped.contains('String? getPendingPromotionRankCode()'),
        isTrue,
        reason: 'must expose getter returning nullable String.',
      );
      expect(
        RegExp(r'Future<void>\s+setPendingPromotionRankCode\s*\(\s*String')
            .hasMatch(stripped),
        isTrue,
        reason: 'must expose setter accepting rankCode String.',
      );
      expect(
        stripped.contains('Future<void> clearPendingPromotionRankCode()'),
        isTrue,
        reason: 'must expose clearer for idempotent one-shot consumption.',
      );
    });

    test('helpers are top-level userBox keys, not inside the progress map',
        () {
      // Implementation detail BUT this is what keeps the field from
      // syncing to cloud (no user_progress column). If someone moves
      // it inside progress, the F-NEW syncProgressNow fix would attempt
      // to sync it and we'd need a cloud column.
      final idx = stripped.indexOf('_pendingPromotionKey');
      expect(idx, greaterThan(-1));
      // The setter must call _hive.userBox.put — not saveProgress / merge
      // into the progress map.
      final setterIdx = stripped.indexOf('setPendingPromotionRankCode');
      final setterTail = stripped.substring(setterIdx, setterIdx + 300);
      expect(
        setterTail.contains('_hive.userBox.put(_pendingPromotionKey'),
        isTrue,
        reason: 'setter must write to a top-level userBox key, not inside '
            'the progress map (avoids accidental cloud sync via the F-NEW '
            'syncProgressNow fan-out).',
      );
    });
  });

  group('RankService stamps pending promotion on real rank change', () {
    final src =
        File('lib/core/services/rank_service.dart').readAsStringSync();
    final stripped = _stripComments(src);

    test('calls setPendingPromotionRankCode inside the rank-changed branch',
        () {
      // Match the call across whitespace/newlines — the call site uses a
      // multi-line `await UserRepository.instance\n    .setPending...`
      // shape which a literal `contains` would miss.
      expect(
        RegExp(r'UserRepository\.instance\s*\.\s*setPendingPromotionRankCode')
            .hasMatch(stripped),
        isTrue,
        reason: 'RankService.evaluateAndPromote must stamp the pending '
            'promotion only when the rank actually changed. Calling it on '
            'every evaluateAndPromote would re-fire the celebration on '
            'every workout completion.',
      );
    });

    test('stamp is guarded by shouldPromote() only-promote branch', () {
      // The stamp must be physically inside the changed-branch. Match
      // the call (multi-line-tolerant) then walk backwards.
      //
      // Diagnose 3a7b9f (2026-05-27): pre-fix the guard was
      // `if (currentCode != qualified.code)` which fired on ANY change
      // including demotion. Post-fix the guard is
      // `if (shouldPromote(currentCode, qualified))` — only fires when
      // qualified.ordinal > currentOrdinal. The promotion celebration
      // stamp must live inside the new guard so it only fires on
      // legitimate upward promotions, never on a (now-prevented) demotion.
      final stampMatch =
          RegExp(r'UserRepository\.instance\s*\.\s*setPendingPromotionRankCode')
              .firstMatch(stripped);
      expect(stampMatch, isNotNull);
      final stampIdx = stampMatch!.start;
      final pre = stripped.substring(0, stampIdx);
      expect(
        RegExp(r'if\s*\(\s*shouldPromote\s*\(\s*currentCode\s*,\s*qualified\s*\)\s*\)')
            .hasMatch(pre),
        isTrue,
        reason:
            'the stamp must live INSIDE the `if (shouldPromote(currentCode, qualified))` '
            'branch — outside, it would fire on every evaluation, '
            'producing duplicate celebrations. Pre-3a7b9f guard was '
            '`currentCode != qualified.code`; updated to only-promote semantic.',
      );
    });

    // a27f04: the check awaits the network, so it can outlive a sign-out.
    test("nothing local is written into another account's boxes", () async {
      final dir = await setUpHiveForTests();
      expect(RankService.localBoxesBelongTo(kTestUserId), isTrue);
      expect(RankService.localBoxesBelongTo('someone-else'), isFalse);
      await tearDownHiveForTests(dir);
      expect(RankService.localBoxesBelongTo(kTestUserId), isFalse);

      final guard =
          stripped.indexOf('if (!localBoxesBelongTo(user.id)) return;');
      final cloud = stripped.indexOf(".from('user_profile').update(");
      expect(cloud, isNonNegative);
      expect(guard, greaterThan(cloud));
      expect(
          stripped.indexOf('updateProfileFields('), greaterThan(guard));
      expect(
          RegExp(r'shouldStampPromotionCelebration\(qualified\.code\)\)\s*\{'
                  r'\s*if \(!localBoxesBelongTo\(user\.id\)\) return;')
              .hasMatch(stripped),
          isTrue);
    });

    test('emits rank_promotion_pending_stamped telemetry', () {
      expect(
        stripped.contains("'rank_promotion_pending_stamped'"),
        isTrue,
        reason: 'must emit telemetry on every successful stamp so we can '
            'query client_errors for "did the celebration fire?" without '
            'instrumenting the device.',
      );
    });
  });

  group('the Home gate reads + clears + pushes modal', () {
    final src = File('lib/features/home/widgets/pending_promotion_gate.dart')
        .readAsStringSync();
    final stripped = _stripComments(src);

    test('mixes in WidgetsBindingObserver', () {
      expect(
        RegExp(r'class _PendingPromotionGateState[\s\S]{0,80}?with\s+WidgetsBindingObserver')
            .hasMatch(stripped),
        isTrue,
        reason: 'the gate must register WidgetsBindingObserver to catch '
            'AppLifecycleState.resumed — pending promotion may be stamped '
            'while the app is paused (background sync running RankService).',
      );
    });

    test('initState adds + dispose removes the observer', () {
      expect(
        stripped.contains('WidgetsBinding.instance.addObserver(this)'),
        isTrue,
        reason: 'initState must add observer.',
      );
      expect(
        stripped.contains('WidgetsBinding.instance.removeObserver(this)'),
        isTrue,
        reason: 'dispose must remove observer to avoid leak warnings.',
      );
    });

    test('didChangeAppLifecycleState resumes → _maybeShowPendingPromotion',
        () {
      expect(
        RegExp(r'AppLifecycleState\.resumed[\s\S]{0,200}?'
                r'_maybeShowPendingPromotion\(\)')
            .hasMatch(stripped),
        isTrue,
        reason: 'resume handler must call _maybeShowPendingPromotion so '
            'celebration fires after app backgrounds.',
      );
    });

    test('becoming visible also fires _maybeShowPendingPromotion', () {
      expect(
        RegExp(r'void didChangeDependencies\(\)[\s\S]{0,120}?'
                r'_maybeShowPendingPromotion\(\)')
            .hasMatch(stripped),
        isTrue,
        reason: 'first mount and every return to the tab must check the slot.',
      );
      expect(
        _stripComments(
                File('lib/features/home/screens/home_screen.dart')
                    .readAsStringSync())
            .contains('return PendingPromotionGate('),
        isTrue,
        reason: 'Home must be wrapped in the gate.',
      );
      expect(
        RegExp(r'takeWhenClear\(\s*'
                r'StreakProgressService\.instance\.takeFreezeNotice\)')
            .hasMatch(_stripComments(
                File('lib/features/home/screens/home_screen.dart')
                    .readAsStringSync())),
        isTrue,
        reason: 'the one-time freeze notice is not taken under a celebration.',
      );
    });

    test('_maybeShowPendingPromotion clears slot BEFORE pushing modal', () {
      // Idempotency guard — clear-then-push means re-firing resume won't
      // double-render the modal.
      final idx = stripped.indexOf('void _maybeShowPendingPromotion()');
      expect(idx, greaterThan(-1));
      final body = stripped.substring(idx);
      final clearIdx = body.indexOf('clearPendingPromotionRankCode');
      final pushIdx = body.indexOf('PendingPromotionGate.celebrate(');
      expect(clearIdx, greaterThan(-1));
      expect(pushIdx, greaterThan(-1));
      expect(clearIdx < pushIdx, isTrue,
          reason: 'must clear the slot BEFORE pushing — otherwise a '
              'resume during the celebration re-fires the modal.');
    });

    test('pushes PromotionCelebrationScreen with newRankCode', () {
      expect(
        RegExp(r'PromotionCelebrationScreen\s*\(\s*newRankCode:\s*widget\.rankCode')
            .hasMatch(stripped),
        isTrue,
        reason: 'must instantiate PromotionCelebrationScreen with '
            'newRankCode argument set to the stamped rank code.',
      );
    });

    test('telemetry emitted when celebration is shown', () {
      expect(
        stripped.contains("'rank_promotion_celebration_shown'"),
        isTrue,
        reason: 'must emit rank_promotion_celebration_shown so we can '
            'verify the wiring actually fires for real users without '
            'instrumenting their device.',
      );
    });
  });
}
