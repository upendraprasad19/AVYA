// Source-grep contract for the combined scan_meal + cart_auditor daily cap.
//
// OI-46 (2026-07-29) — was worse than a TOCTOU: the interaction row was
// inserted AFTER Gemini succeeded, wrapped in a swallowed `catch (_) {}`,
// so even a capped user's request completed successfully with the
// row-insert failure silently discarded. Fixed with an insert-first
// reservation pattern (mirroring food_text_analysis), backed by the
// trg_vision_analysis_rate_limit Postgres trigger (migration 111, cap=15).
// Behavioral proof lives in test/sql/oi46_daily_cap_triggers_live_verify.sql.
//
// usage-counter-race batch (2026-07-29, same day) — migration 114
// CREATE OR REPLACEs the function, raising the combined cap 15->20 to match
// the documented PRO product promise (10 scan-meals/day + 10 cart-audits/day
// independently, docs/architecture/business-rules.md) rather than silently
// under-delivering it once migration 111 made the pre-existing 15 value a
// real, always-enforced trigger for the first time.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String relPath) => File(relPath).readAsStringSync();

void main() {
  group('OI-46 vision (scan_meal + cart_auditor) combined daily cap', () {
    test('migration 111 defines trg_vision_analysis_rate_limit as a '
        'combined-channel BEFORE INSERT trigger', () {
      final src = _src(
          'supabase/migrations/111_chat_vision_daily_cap_triggers.sql');
      expect(src.contains('enforce_vision_analysis_daily_limit'), isTrue);
      expect(
        src.contains("NEW.channel NOT IN ('scan_meal', 'cart_auditor')"),
        isTrue,
        reason: 'the cap must be a single shared budget across both '
            'channels, not two independent per-channel caps.',
      );
      expect(src.contains("USING ERRCODE = 'P0001'"), isTrue);
    });

    test('migration 114 raises the combined cap from 15 to 20 via '
        'CREATE OR REPLACE on the same function', () {
      final src = _src(
          'supabase/migrations/114_raise_vision_analysis_cap_to_20.sql');
      expect(
        src.contains('CREATE OR REPLACE FUNCTION '
            'enforce_vision_analysis_daily_limit()'),
        isTrue,
        reason: 'must replace the migration-111 function in place, not '
            'create a second competing trigger.',
      );
      expect(src.contains('daily_count >= 20'), isTrue);
      expect(
        src.contains("'vision_analysis_daily_limit_reached (cap=20)'"),
        isTrue,
      );
      expect(
        src.contains("NEW.channel NOT IN ('scan_meal', 'cart_auditor')"),
        isTrue,
        reason: 'the raised cap must still be a single shared budget.',
      );
    });

    test('ai-proxy reserves a row before calling Gemini for scan_meal and '
        'cart_auditor, and updates (not inserts) on success', () {
      final src = _src('supabase/functions/ai-proxy/index.ts');
      expect(
        src.contains('vision_analysis_daily_limit_reached'),
        isTrue,
        reason: 'ai-proxy must detect the Postgres trigger\'s P0001 '
            'vision_analysis_daily_limit_reached message.',
      );
      expect(
        src.contains('visionReservationId'),
        isTrue,
        reason: 'ai-proxy must reserve a row before calling Gemini.',
      );
      // The old post-hoc insert-with-swallowed-catch pattern must be gone
      // for both handlers — no more `catch (_) {}` directly wrapping an
      // `ai_coach_interactions` insert for scan_meal/cart_auditor.
      expect(
        src.contains('channel: "scan_meal",\n            user_message: "[scan_meal] analysis"'),
        isFalse,
        reason: 'scan_meal must no longer INSERT a fresh row post-Gemini — '
            'it should UPDATE the pre-reserved row.',
      );
      expect(
        src.contains('channel: "cart_auditor",\n            user_message: "[cart_auditor] analysis"'),
        isFalse,
        reason: 'cart_auditor must no longer INSERT a fresh row post-Gemini.',
      );
    });

    test('the rules of ai-proxy document the combined cap, not two '
        'independent per-channel caps', () {
      final doc = _src('supabase/functions/.claude/rules/ai-proxy.md');
      expect(
        doc.contains('**COMBINED with `cart_auditor`') &&
            doc.contains('**COMBINED with `scan_meal`'),
        isTrue,
        reason: 'the doc must state scan_meal and cart_auditor share one '
            'combined daily budget (OI-46 correction), not two separate caps.',
      );
      expect(
        RegExp(r'\*\*COMBINED with `(?:cart_auditor|scan_meal)` \(free 4/day, PRO 20/day').allMatches(doc).length,
        2,
        reason: 'the doc must reflect the raised 20/day cap (migration 114), '
            'not the superseded migration-111 value of 15.',
      );
    });

    test('round-1 review fix: a missing/empty image is rejected BEFORE the '
        'reservation insert, not after', () {
      final src = _src('supabase/functions/ai-proxy/index.ts');
      // The vision block must reject imgB64.length === 0 (and the null/
      // undefined case) ahead of the `visionReserved = ... .insert(` call —
      // pre-fix, a missing image fell through to the reservation insert
      // and then neither the scan_meal nor cart_auditor handler ran
      // (both require `&& body.image`), orphaning a 'pending' row and
      // burning a cap slot on a malformed request.
      final capBlockStart = src.indexOf('Vision abuse cap');
      final reservationInsertIdx = src.indexOf('visionReserved = await insertVision(true)', capBlockStart);
      final emptyCheckIdx = src.indexOf('imgB64.length === 0', capBlockStart);
      expect(emptyCheckIdx, greaterThan(-1),
          reason: 'must explicitly reject an empty-string image.');
      expect(emptyCheckIdx, lessThan(reservationInsertIdx),
          reason: 'the empty/missing image check must run BEFORE the '
              'reservation insert, not after.');
    });

    test('round-1 review fix: every exit path (success, Gemini failure, '
        'invalid JSON) resolves the reservation via resolveVisionPlaceholder', () {
      final src = _src('supabase/functions/ai-proxy/index.ts');
      expect(
        src.contains('resolveVisionPlaceholder'),
        isTrue,
        reason: 'a shared placeholder-resolution helper must exist so no '
            'exit path leaves the reserved row stuck at pending forever.',
      );
      // Count call sites: 1 declaration + at least 3 call sites per handler
      // (scan_meal !content, scan_meal parse-catch, scan_meal success) x2
      // handlers = at least 6 call sites total, plus the declaration.
      final callCount = 'resolveVisionPlaceholder'.allMatches(src).length;
      expect(callCount, greaterThanOrEqualTo(7),
          reason: 'expected the declaration plus >=6 call sites (3 exit '
              'paths x 2 handlers); found $callCount occurrences — a '
              'failure branch may have been left unresolved again.');
    });
  });
}
