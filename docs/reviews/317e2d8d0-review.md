---
reviewed_at: 2026-12-31T22:31:00+05:30
staged_against: 317e2d8d02917742609b74bc710556e162e3cb0e
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink, blast_radius_mismatch, secrets_in_tree, account_switch]
findings_count: 8
verdict: accepted
---

# Code Review — 317e2d8d0 (plus the staged working tree: the promotion section)

diagnose_stanza:
  symptom: a tap on a promotion push may celebrate nothing, the wrong rank, or the same rank twice; the coach history and chat carry notes
  concept: push_tap_screen / push_note
  writers:
    - { file: lib/core/router/push_tap.dart, method: _celebrate/_note, line: 183 }
    - { file: lib/features/home/widgets/pending_promotion_gate.dart, method: celebrate, line: 56 }
    - { file: lib/shared/repositories/user_repository.dart, method: setCelebratedRankCode, line: 1042 }
    - { file: lib/features/ai_coach/repositories/coach_interaction_repository.dart, method: addPushNote, line: 112 }
  readers:
    - { file: lib/features/home/widgets/pending_promotion_gate.dart, method_or_widget: _actionFor, line: 46 }
    - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: ChatHistoryNotifier.build, line: 272 }
    - { file: lib/features/ai_coach/repositories/coach_interaction_repository.dart, method_or_widget: recentHistoryExchanges, line: 466 }
  hive_key_prefix: push_note_
  hive_key_formula: "'push_note_$id' in coachBox; userBox['celebrated_rank_code']"
  sync_methods: []
  restore_methods: [_restoreCoachInteractions]
  cloud_table: ai_coach_interactions
  cloud_columns: [user_message, ai_response]
  contract_test_path: test/contracts/push_note_writer_to_reader_test.dart
  ist_handling:
    - { file: lib/features/ai_coach/repositories/coach_interaction_repository.dart, line: 124, fn: addPushNote }
  provider_invalidations: [chatHistoryProvider]
  telemetry_op_types:
    success: [rank_promotion_celebration_shown]
    failure: [push_note_in_chat]
  cross_account_guard: true
  forbidden_patterns_checked:
    - { pattern: "invalidate\\(chatHistoryProvider", absent: true }
    - { pattern: "Hive\\.box\\(", absent: true }
  proposed_fix: see findings
  regression_test_planned: [test/router/push_tap_lands_test.dart]

Method: read the plan, the whole `git diff origin/main` (HEAD plus staged tree), the Navigator source of the pinned SDK, the server's `capCoachHistory`, `repairHistoryAlternation`, emergency/crisis/health readers, and the existing tests. No probe was run against a live project; nothing was edited.

## Answers to the nine questions (short)

1. Wrong user: no, owner is compared with `HiveUserSession.currentOwnerFullId` in the same synchronous step as the put, and `_celebrate` checks it too. Twice: yes for an OLDER rank (F1). Never: yes in two ways (F2, F3).
2. The celebration is pushed in the same frame as `GoRouter.go`. It survives from Home because the shell page is kept (the test proves that one case). From any state where `go()` removes a root page-based route, it is removed with it (F3).
3. `celebrated_rank_code` lives in the per-user `userBox`: a second account and a sign-out wipe are clean, it is not restored, a dev reset that clears the box clears it. Home's gate and `celebrationDue` read it through `_actionFor`. RatingAsk waits on `celebrationDue`, which stays true while `_open > 0` (unchanged). Weakness: one slot (F1).
4. Hiding by text only, for every channel (F4).
5. Order, limit and clear marker are right (notes are filtered by the same `clearedAt`, notes older than the kept exchanges are left out). The 2,000 cut counts UTF-16 units like the server's `slice`. Server rules read the user's last turns only, so appended note text cannot hide an emergency; the made-up user turn is only used with no exchange. Gap: only the newest note of a gap is sent (F6).
6. Old app + new server: every new field is ignored; the promotion push now carries `screen`, so an old app opens the coach (benign). New app + old server: no `chat_for`, no `rank`, no `spot`: no note, no celebration, screen opens as today. Clean.
7. Edge functions: `sendPromotionPush` throws on `refused` and `unknown`, as the old `!res.ok` did, so `proactive_coach_promotion_failed` and the 500 are unchanged; the in-app row is inserted before the push, as before. The legacy `include_external_user_ids` is replaced by `include_aliases: external_id`, which the other senders already use. No secrets in the diff.
8. See F7.
9. See F8.

## Finding 1 — P2 — guard_without_its_mirror (once per rank is once per LAST rank)
- **file:line:** lib/features/home/widgets/pending_promotion_gate.dart:46-53 and lib/shared/repositories/user_repository.dart:1034-1043
- **claim:** `_actionFor` compares the pushed rank with ONE stored code. After A then B were celebrated the slot holds B; a tap on the still-in-the-tray (or re-delivered) push of A passes `celebrated != 'SD1'`, celebrates A again and overwrites the slot with A. The plan's sentence "One rank is celebrated once" is only true for the latest rank. The test `is celebrated first` only taps the same rank twice.
- **verification:** in `push_tap_lands_test.dart` tap `{rank: 'SD1'}`, then `{rank: 'LS'}`, then `{rank: 'SD1'}` again: the third opens the celebration. Grep `celebrated_rank_code`: one reader, one writer.
- **suggested-fix:** store the set (or the highest ladder index) of celebrated ranks and refuse any rank at or below it; add that case to the test.
- **status:** fixed

## Finding 2 — P2 — writer_reader_drift (the celebration depends on the note's text and id, not on the rank)
- **file:line:** lib/core/router/push_tap.dart:80-93, 185-190
- **claim:** `rank` is kept only inside `note`, and `note` is null unless `id` is non-empty and `text` (OneSignal's `body`) is non-blank. A promotion push whose `notificationId` or `body` arrives null or empty (platform differences, a data-only delivery) opens the coach with no celebration, silently, and the rank never appears again. The celebration is the founder's first step; it should not hang on the chat note.
- **verification:** `PushTap.tapped(promoted, id: null, text: 'x')` in the test: `to.note == null` so `_celebrate` returns at `rank == null`.
- **suggested-fix:** carry `rank` and `chat_for` in the target beside, not inside, the note; celebrate on owner + rank; the note stays optional.
- **status:** fixed

## Finding 3 — P2 — blast_radius_mismatch (celebration pushed in the same frame as go(): lost with its page, and the memory is already burnt)
- **file:line:** lib/core/router/push_tap.dart:149-152 (`_go` then `_celebrate`), lib/features/home/widgets/pending_promotion_gate.dart:62
- **claim:** `GoRouter.go` rebuilds the root Navigator's pages on a later frame. The celebration is a PAGELESS route pushed on the root navigator at once. The SDK says pageless routes pushed above a page that is then removed are removed with it (`navigator.dart` ~1605, `pageRouteToPagelessRoutes`). It survives from `/home` because the shell page is kept (the only origin the tests use, plus `/train`). When the app is on a root-level page (top-level routes such as `/coach/muster`, `/coach/induction`, `/dev`, `/admin`, any page `go()` replaces) the celebration disappears with it, and `setCelebratedRankCode` has already run, so the rank is never celebrated again (the Home stamp becomes clearOnly). Same for a pushed sheet that the rebuild pops. Not proven by a probe: it follows from the SDK comment and the test setup, so please confirm with a test that starts on a root-level non-shell route.
- **verification:** add a test route outside the shell, open it, tap; expect the celebration to be visible and the slot written only then. Read `navigator.dart` lines 1600-1610 in the pinned SDK.
- **suggested-fix:** push the celebration one frame after the rebuild (second `_afterFrame`, or on `routerDelegate` change), and write `celebrated_rank_code` from the route's `initState`/`onGone` (or after the push future was attached), not before.
- **status:** fixed

## Finding 4 — P3 — writer_reader_drift (a restored row is hidden by words alone)
- **file:line:** lib/features/ai_coach/providers/ai_coach_provider.dart:272-300
- **claim:** every restored row with empty `user_message` whose `ai_response` equals ANY note's text is dropped, whatever its channel, day or whether the user tapped THAT push. "Just checking in" style texts repeat: a note from day 1 hides the day-3 row of the same words, which the user may never have seen as a note. Also an exact string compare: a whitespace or truncation difference (note cut at 2,000, push body shortened by the OS) leaves both drawn.
- **verification:** write a note with text T, restore two rows with empty `user_message` and `ai_response` T on other days: both vanish.
- **suggested-fix:** hide only a row created within a short window of the note (or share the notification id with the row); compare trimmed text.
- **status:** fixed

## Finding 5 — P3 — unawaited_no_error_sink
- **file:line:** lib/features/home/widgets/pending_promotion_gate.dart:62; lib/core/router/push_tap.dart:183-190
- **claim:** `unawaited(UserRepository.instance.setCelebratedRankCode(...))` has no `catchError`: a failing put is an unhandled async error and the slot stays empty (the rank can be celebrated twice). `_note` is wrapped in try/catch with telemetry; `_celebrate` is not, although it runs after `_go` in the same callback, so a throw there reaches the zone handler with no `push_note_in_chat`-style reason.
- **verification:** grep `setCelebratedRankCode`; the only call is wrapped in `unawaited` only.
- **suggested-fix:** `.catchError` to `ErrorTelemetry.recordNonFatal` with a reason; wrap `_celebrate` as `_note` is.
- **status:** fixed

## Finding 6 — P3 — writer_reader_drift (history takes one note per gap, the chat shows all)
- **file:line:** lib/features/ai_coach/repositories/coach_interaction_repository.dart:524-533, `_withNotes` 545
- **claim:** two notes between the same two exchanges are both drawn in the chat, but only `notes.last` is appended to the model's reply; the earlier question ("Want a dinner suggestion?") the user may answer "yes" to is not in the coach's history. Also a promotion note and a later coach note in one gap: the promotion text is lost to the model.
- **verification:** `push_note_writer_to_reader_test.dart` has no two-note-one-gap case.
- **suggested-fix:** append all notes of the gap (newest kept whole, older ones cut first), or state in the plan that one is deliberate.
- **status:** fixed

## Finding 7 — P3 — large text / 360 px (card tested at 1.3 only)
- **file:line:** lib/features/ai_coach/widgets/promotion_next_step.dart:50-64; test/ai_coach/promotion_next_step_test.dart:55
- **claim:** `WardButton(label: 'What do I need for the next rank?')` plus `RankStreakRow` inside a padded card at 360 px is tested at text scale 1.3. The app's other large-text tests go to 2.0 (see `WardTwoEnds` rule in memory). A 2.0 scale and a label of 33 characters may wrap or overflow depending on WardButton's single-line setting; unverified here.
- **verification:** run the test at `textScale: 2.0`, size 360x640.
- **suggested-fix:** raise the test to 2.0; if the button is single-line, allow it to wrap.
- **status:** fixed

## Finding 8 — P3 — test strength
- **file:line:** test/contracts/promotion_celebration_wiring_test.dart:251; test/contracts/proactive_coach_promotion_test.dart:276-282
- **claim:** two edited tests are source-grep, presence only: the first now looks for the text `PendingPromotionGate.celebrate(` after `clearPendingPromotionRankCode` (green if `celebrate` is a no-op); the second only greps `sendPush: sendPromotionPush` and `screen: "/ai_coach"` (the Deno test covers behaviour). Tests that would stay green if the thing they name were broken: "once per rank" (F1: only same-rank repeat), "of somebody else..." (uses the same notification id `n1` for four taps, so after the second tap the note write is a no-op and later entries test nothing about the note), no test for a celebration while another is open (`celebrate` ignores `_opening` / `_open`, so a tap for rank A while Home shows rank B stacks two screens), none for a root-level origin (F3), none for a tap with a null id or body (F2).
- **verification:** mutate `celebrate` to return at once and run `promotion_celebration_wiring_test.dart`: it stays green; the router test goes red (good, that one is behavioural).
- **suggested-fix:** use distinct ids in the loop; add the cases above.
- **status:** fixed

## Design of "The promotion" (judgement)
- Right: celebration first, then the coach as the place that stays; once-per-rank memory shared with Home's stamp; the card is attached to the note, not to a timer; limits apply to the button.
- Weak: (a) the tap path and the Home-stamp path end differently: only the tap path lands on the coach with the next step, a stamp-first user closes the celebration on Home and never sees the next goal; (b) with the free AI ended the user sees the celebration but no next goal (consistent, but say it in the plan); (c) the card disappears at the first message the user sends, even a failed one, and the "next goal" text is only the rank name when the streak is not the missing piece, so the motivation rests on the model's answer to the button; (d) F1-F3 above.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16). All eight read against the code; none was false.

- F1 fixed: the highest celebrated rank is kept, and that rank or one below it opens nothing.
- F2 fixed: rank and owner stand beside the note; the celebration needs no id and no words.
- F3 fixed and proven: with a page over the tabs the celebration was lost (the new test is red without the extra frame).
- F4 fixed: of the functions that write a row without a question, only the promotion also sends a push for the coach, so only a note with a rank hides a row.
- F5 fixed: a failed save is reported (`celebrated_rank_save`). `_celebrate` runs in a frame callback, whose errors reach the app's own handler; no extra try.
- F6 fixed: every note of a gap is told, newest whole.
- F7: the card holds at text size 2.0 (test raised). The overflow found there is the screen's own older header, part of OI-631.
- F8 fixed: distinct ids, and cases for a lower rank, no id or words, a page over the tabs. The two source checks stay as wiring pins beside the behavioural tests. Two celebrations at once can only be two different, rising ranks: each is due.
- Design (a) and (b): stated in the plan as meant. (c): a failed message has its own Retry line; the card is back with the next promotion.


## Tuning entry
- **2026-12-31** - blast-radius platform - 8 findings; 0 false_alarm; tuning: none.
