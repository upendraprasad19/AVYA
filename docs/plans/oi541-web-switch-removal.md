# OI-541: remove the web sign-out kill switch and its OFF path (programme step 8) - plan v2 (round-1 folds)

Branch `oi541-web-switch-removal`, base `main` d22dedfa (the merge of PR #388, after PR #389; the first draft named the #389 merge commit by mistake). Programme `docs/plans/2026-12-01-signout-foodlog-followups.md`
(approved 2026-12-01: merge each step once the required checks and reviews pass, short report after). Execution mode (CLAUDE.md
4.12.7, decided now): inline, one worktree, fresh Sonnet reviewers. Tier: platform (`hive_user_session.dart` is the cross-account
session owner; auth/sync-adjacent), so the full pipeline: plan review x2, the 4.12.8 gate loop, B-pass, merge via `land_pr`.

## 1. Why now

CLAUDE.md 4.6 step 4: a gate that has been rolled gets its old path deleted in the batch that rolls it. OI-526 piece 1 (diagnose
`9d5d5e`, plan `docs/plans/oi526-teardown-gap.md`) shipped ONE switch, `migrationBox['disable_web_wipe_without_delete']`, default OFF
(fix ON). The founder ran both checks on the live web build 1.0.0+51 with `d59cecaf` deployed on 2026-12-01: laptop two tabs
(sign-out quick, second tab reaches sign-in without refresh, no `Delete` console line, no `Box not found` after signing back in) and
iPhone Safari two tabs (both reach sign-in, sign-in again reaches Home, a second account's data correct). Recorded under OI-526
"Device checks of piece 1" and OI-541 "Preconditions". The founder's 2026-12-02 direction: device checks are bunched at the end, so
nothing more is owed before this removal. Pre-launch: every account is a testing account.

## 2. Writers and readers (read at base d22dedfa)

`git grep -n "webWipeKillSwitchKey\|isWebWipeKillSwitchOn\|disable_web_wipe_without_delete" -- . ':!docs/audit/closed_issues.md'`:

| Where | What |
|---|---|
| `lib/core/services/hive_user_session.dart:59` | `static const String webWipeKillSwitchKey = 'disable_web_wipe_without_delete'` |
| `hive_user_session.dart:62-72` | `static bool get isWebWipeKillSwitchOn` (reads `migrationBox`, unreadable = OFF, reports `hive_user_session_web_wipe_switch_unreadable`) |
| `hive_user_session.dart:484` | `final wipeInPlace = _isWeb && !isWebWipeKillSwitchOn;` the ONE decision the loop makes |
| `lib/core/services/cross_tab_sign_out.dart` | `shouldReloadForSignOut(disabled:)` and `attachCrossTabSignOutReload(disabled:)`; item 2 of the doc list (lines 29-38); the sentence "[disabled] and [ownSignOutRunning] are read when the event arrives" (lines 53-55) |
| `lib/core/services/supabase_service.dart:111` | `disabled: () => HiveUserSession.isWebWipeKillSwitchOn,` (the only caller) |
| `test/contracts/hive_web_signout_wipe_behavioral_test.dart` | T5, T6, T9 (switch ON/unreadable), `disabled` in T10 `decide()`, T11 `run()` and the "switch and own-sign-out flag read at the event" test, T8 presence string `final wipeInPlace = _isWeb && `, T12 wiring string `disabled: () => HiveUserSession.isWebWipeKillSwitchOn,` |
| docs | `docs/naming_conventions.md:787` (row; its term is `**web wipe** / **disable_web_wipe_without_delete**`: both the second bold term and the switch sentence go), `lib/core/services/CLAUDE.md:111` (pitfall row), `docs/sot_registry.yaml:8828` (prose), `docs/diagnoses/2026-11-30-web-signout-delete-blocks-second-tab-9d5d5e.md:58,75`, `docs/plans/oi526-teardown-gap.md`, `docs/plan-reviews/oi526-teardown-gap.md` (history: left as written, with one pointer line in the diagnose), OI-541 on the board |

No writer of the key exists in `lib/` (the switch is hand-set; `migrationBox` is not cleared by sign-out, which is why it lived
there). The telemetry reason `hive_user_session_web_wipe_switch_unreadable` is referenced only by `isWebWipeKillSwitchOn`, the T9
test and the diagnose's list (no reason allowlist exists: `git grep` finds no other hit).

## 3. Design (CLAUDE.md 4.6 step 4: delete the old path, keep the fix)

1. `hive_user_session.dart`: delete `webWipeKillSwitchKey` and `isWebWipeKillSwitchOn`; the loop's decision becomes
   `final wipeInPlace = _isWeb;`. The doc comment of the removed members goes with them. Native (Android/iOS) keeps the
   close + `Hive.deleteBoxFromDisk` branch verbatim: that is the non-web path, not the OFF path of the switch.
2. `cross_tab_sign_out.dart`: remove the `disabled` parameter of both functions and item 2 of the doc list (renumber 3 to 6 as
   2 to 5). `shouldReloadForSignOut` keeps `isWeb`, `heldSession`, `state`, `ownSignOutRunning`.
3. `supabase_service.dart`: drop the `disabled:` argument line. The `HiveUserSession` import: kept only if the file uses it
   elsewhere (read at build: line 111 is the only use of the name found by `grep -n HiveUserSession`; the import is then removed
   in the same edit or analyze reports `unused_import`).
4. A legacy `true` already stored in a tester's `migrationBox` is simply never read again (no migration, no clear: a leftover
   key in a box nobody reads is harmless and the box is device-shared).

Behaviour after: web sign-out ALWAYS empties and closes each box without deleting; a web tab that held a session and loses it
to another tab (or to its own expired session) ALWAYS reloads once. That is what the shipped default already does on every device
whose `migrationBox` does not hold `true` under the key, and the key has no writer: no behaviour change for any such device. The
removal does drop three things nobody sees: the per-auth-event `migrationBox` read (`disabled()` was evaluated eagerly on every
platform, native included), the telemetry reason `hive_user_session_web_wipe_switch_unreadable` (no allowlist or test other than T9
reads it), and the ability of a hand-set `true` to turn the fix off.

## 4. Tests (CLAUDE.md 4.4 rules 21)

Edits to `test/contracts/hive_web_signout_wipe_behavioral_test.dart`:
- Remove T5, T6, T9 (they exist only to prove the switch) AND the `user_repository.dart` import (its only use is T6, `:185`; an
  unused import is a `warning -` that aborts the push). Re-check every other import after the edit by `dart analyze` on the file.
  Keep a numbering note in the group comment.
- ADD T5': a stored legacy `true` under the old key is ignored: seed `'disable_web_wipe_without_delete'` as a LITERAL in
  `migrationBox`, run the web wipe, and assert every box is emptied (`rowsOnDisk` 0) and every file still exists (no delete), the
  T1 assertions. It FAILS if the switch were still honoured (the old code deleted the files), so it is the regression test of the
  removal. It does not run `clearAllData` first (T6's order): the key lives in `migrationBox`, which `clearAllData` does not touch.
- ADD T9': with `migrationBox` CLOSED the web wipe still empties every box, deletes none, and reports nothing (the replacement of
  T9: after the removal the wipe never reads `migrationBox`).
- ADD an absence pin: no `.dart` under `lib/` contains, comment-stripped, any of `disable_web_wipe_without_delete`,
  `webWipeKillSwitchKey`, `isWebWipeKillSwitchOn`, `hive_user_session_web_wipe_switch_unreadable`. AND a pin that
  `cross_tab_sign_out.dart` (comment-stripped) and the `_attachCrossTabSignOutReload` body of `supabase_service.dart` contain NO
  `disabled` token, so a re-added pass-through that uses none of the old names (`disabled: () => true`) turns a source test red and
  not only a compile error. Presence-only, stated so; T5' and T9' are the behavioural half.
- T8 presence: exactly `final wipeInPlace = _isWeb;` (comment-stripped), nothing more.
- T10: remove `disabled` from `decide()` and the `decide(disabled: true)` clause of "each condition alone says no".
- T11: remove `disabled` from `run()`; the "read when the event arrives" test loops over `ownSignOutRunning` only and is renamed
  ("the own-sign-out flag is read when the event arrives").
- T12: remove the `disabled: ...` wiring string.
Mutation proof (self-attested, rule 21): mutants that re-add the old decision (`_isWeb && <legacy read>` via a re-added getter), re-add
a `disabled` pass-through that returns true (source-level, not a compile error: the pin above), make the wipe loop delete on web,
make `shouldReloadForSignOut` ignore `ownSignOutRunning`, drop `isWeb` from the loop; each must turn a NAMED test red; a compile
error is not counted as red. Results recorded in the plan-review record (no diagnose doc: see section 5).

## 5. Docs and ledgers

- Commit subject `refactor(auth): ...` with `closes-oi: OI-541` (the commit-msg hook enforces the trailer). A `fix(`-prefixed subject
  would demand `closes-diagnose:` and a bug diagnose; this is a removal, not a bug fix, so there is no diagnose doc: the writer/reader
  map is section 2 here and the mutation results go in the plan-review record.
- OI-541 moves from `open_issues.md` to `closed_issues.md` with an outcome (append-only, check diff-stat deletions). The OI-526 board
  paragraph that cites `hive_user_session.dart:443-468` for `_closeAllLocked` gets the method name instead of a line range (step 9
  reads it next).
- `docs/naming_conventions.md:787`: the row becomes `**web wipe**` with the switch sentence removed.
- `lib/core/services/CLAUDE.md:111`: drop "Kill switch `migrationBox[...]`" (Gate 44 runs on the file; then
  `dart run scripts/check_context_artifact_budget.dart`, `--record` only if the shrink is the intended baseline).
- `docs/diagnoses/2026-11-30-web-signout-delete-blocks-second-tab-9d5d5e.md`: one plain body sentence (not inside a YAML scalar; the
  strict builder validates a staged diagnose) saying the switch was removed by OI-541. Its `proposed_fix` already ends "(OI-541 removes it)".
  History elsewhere (`docs/plans/oi526-teardown-gap.md`, its plan-review record) stays as written.
- Programme row 8 in `docs/plans/2026-12-01-signout-foodlog-followups.md` ("its web route") is corrected to "its OFF path": there is no
  web route in `lib/`.
- `docs/sot_registry.yaml` (the real work, mapped through the actual hunks AFTER the last edit and verified by
  `dart run scripts/check_sot_registry_parity.dart`): prose at 8828 loses the switch sentence; cites of the three files:
  `hive_user_session.dart` ranges `181-552` (8679, 8869) and `470-552` (8818) and single lines 335/467/511 (10791-10793): the block
  removed at lines 54-73 moves them by about -20 and `552` overflows the new length; `supabase_service.dart`: the import at line 13
  and the argument at line 111 move cites below them by -1 and -2 (`175-240` at 19937, singles 264/303/308/384/412 at 15514-15531;
  only the `1-9999` entries stay: the entry at 19937 (`19-29`, method `parseIssuedReferralCode`, defined at line 19 today) becomes
  `18-28` because the import at line 13 goes, and `175-240` becomes `173-238`); `cross_tab_sign_out.dart` has prose only. The gate checks ranges, not single-number cites
  (OI-180): those are re-checked by hand against the base's text (the cite is right when the text at the new line equals the base's
  text at the base's line).
- `docs/plan-reviews/oi541-web-switch-removal.md` record (platform tier: `bpass: accepted` required).
- Memory: a project retrospective at the end.

## 6. What is NOT changed

Account deletion (does not call the wipe), the native delete loop, `reload_url.dart`, `page_reload_*`, `_wipeBoxWithoutDelete`
itself and its two-attempt body, `debugIsWebForTests`/`debugBeforeWebWipeClear` seams, OI-526's remaining gaps (step 9),
OI-558 (separate steps), the web deploy (a Vercel build of `main`, not part of this change).

## 7. Risks and rollback

Rollback is a revert of the merge commit (the switch was a hand-set key; no field user ever had it set). The one thing the switch
could do that nothing else can is restore the web delete if the wipe turned out to leave data behind: the founder's checks and
the VM tests (T1, T2, T3a, T3b) cover that, and the wipe is also what runs on every web sign-out today.

## 8. Round-1 and round-2 record

Round 1 (v1): two seats, no P0, one P1 (the unused `user_repository.dart` import left by T6's removal), three P2 (a compile-error mutant is
not a proof, the missing commit trailers, the SoT mapping uncounted), the base SHA wrong; all folded into v2. Round 2 (v2): one seat,
CONVERGED, one mechanical P2 (the `19-29` cite does move) folded here. Single-number SoT cites are re-checked by hand (the gate does
not read them); `10791` cites line 335 for `notifyUserChanged` where the call is at 334 today (a pre-existing off-by-one in a map the
gate does not range-check): the new cite is computed from the TEXT, not by shifting 335.
