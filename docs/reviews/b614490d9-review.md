---
reviewed_at: 2026-12-27T04:29:23+05:30
staged_against: b614490d917fd291162ddfb7d518ffc7f517f57b
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, moved_prose, inserted_lines_registry_cites, mutation_probe]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all six findings answered
---

# Code Review — b614490d9 (new-user-walk, base b30f3d57c)

Result in one line: no P0, no P1, no P2. Six P3 (four test or guard gaps, one accessibility gap, one dating slip in the closure docs). Nothing in harms (a) to (d) was found; one mutation (inviteDaysLeft lower bound) and two layout mutations were caught by their tests; four stayed green and are findings or notes below.

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/restore_health.dart:152-170 (the `end()` switch), test/sync/restore_health_test.dart ("a first reload")
- **claim:** The debt flag `_firstOwed` stays set after a run that ended `cancelled` or threw (`case RestoreOutcome.cancelled: case null: break;`). That is the right behaviour: the launch restore of a new account is cancelled on the way to onboarding, so a `firstReload` that was skipped because that run was still going must stay owed. No test pins it.
- **verification:** Break run in my own copy: in `end()` the `cancelled`/`null` arm made to also set `_firstOwed = false;` -> `test/sync/restore_health_test.dart` stays green (45 passed). Also: removing `_firstOwed = false;` from the `partial`/`failed` arm stays green (equivalent in effect: the issue then holds the retry, and the next success clears the flag).
- **suggested-fix:** one rig test: `begin(_a)` running, `firstReload()` (skipped, owed), `end(token, outcome: cancelled)`, then `wait(10 min)`, `resume()` -> expects one restore.
- **status:** fixed: a test holds the debt through a stopped run and one that broke off. The break is red.

## Finding 2 — P3 — a11y (lens: screen reader label lost)
- **file:line:** lib/features/auth/widgets/confirmation_sent_notice.dart:13-40, lib/features/auth/screens/sign_in_screen.dart:205-216
- **claim:** The line that replaced the 4 s bar has no `Semantics(liveRegion: true)`. A SnackBar is announced by a screen reader when it appears; the notice appears as part of a step swap and nothing is announced, so a screen-reader user hears no word that the mail was sent (and focus stays on the old, now gone, CREATE ACCOUNT control).
- **verification:** `grep -n "Semantics" lib/features/auth/widgets/confirmation_sent_notice.dart` finds nothing; the Home banner of the same family (`restore_issue_banner.dart:46`) wraps its line in `Semantics(liveRegion: true)`.
- **suggested-fix:** wrap the notice in `Semantics(liveRegion: true, container: true)`.
- **status:** fixed: the notice is a live region, and its test asks for it.

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** lib/features/onboarding/providers/onboarding_provider.dart:763-775 (first path) vs 785-790 (retry)
- **claim:** The ten-second retry now stops when the account is another one (`currentUser?.id != owner`), the immediate path does not: `_firstReload()` stands behind `await _syncOnboardingToSupabase(profile)` with no check that the account is still the one that committed. If the user signs out or switches in those seconds, `firstReload` is asked for nobody (restore returns `failed('No authenticated user')`, `end()` ignores a null uid, one `_autoAttempts++` is spent) or for the new live account (a reload of an account that has its own restore). No data is touched, which is why this is P3.
- **verification:** read `restoreFromCloudForUser` (sync_service.dart:2693-2750) and `RestoreHealth.end` (restore_health.dart:134-143): the uid guards stop any report; the flag is cleared by the next `ownerChanged`.
- **suggested-fix:** the same one-line owner check before `_firstReload()` in the first path (and extend `reload_after_onboarding_test.dart`'s pin).
- **status:** fixed: the check stands in `_firstReload` itself, so both ways have it; its pin is extended.

## Finding 4 — P3 — blast_radius (export, large data, browser)
- **file:line:** lib/features/profile/services/share_user_data_export.dart:25-30
- **claim:** In a browser where `navigator.canShare(files)` is false, share_plus 12.0.2 falls back to `_download`, which reads the bytes and sets `href = Uri.dataFromBytes(bytes).toString()` on an anchor (`share_plus_web.dart`, `_download`). A very large export is then held as the JSON string, its UTF-8 bytes, a second byte copy and a base64 string, and a browser that refuses the data URL does not throw: the click is silent, which is the "nothing happens" this change set out to remove. The record says the size limit is not measured.
- **verification:** `sed -n 192,212p ~/.pub-cache/hosted/pub.dev/share_plus-12.0.2/lib/src/share_plus_web.dart`. The content of the file itself is unchanged (`userDataExport`), read at tap time before any await, so no other account's data can enter.
- **suggested-fix:** measure once with a test account that holds a year of logs; if a limit shows, build a Blob URL through `package:web` for the web branch.
- **status:** no change needed: Chrome and Firefox take data links of 512 MB, Safari more (MDN, read 2026-12-27); an account's logs are a few MB. Said in the record.

## Finding 5 — P3 — guard_without_its_mirror (test gap)
- **file:line:** lib/features/profile/services/share_user_data_export.dart:38, test/profile/share_user_data_export_test.dart
- **claim:** `if (!context.mounted) return;` is not pinned. Without it a failure after the user left Profile calls `ScaffoldMessenger.of` on a deactivated element inside the `catch`, which throws out of the function and out of the unawaited `onTap`.
- **verification:** break in my copy: the line deleted -> `share_user_data_export_test.dart` green (4 passed).
- **suggested-fix:** a test that pumps a replacement widget before the failing `share` completes.
- **status:** fixed: a test takes the page away before the share fails. The break is red.

## Finding 6 — P3 — docs (E10: a statement that is not so)
- **file:line:** docs/audit/closed_issues.md (new entry OI-772, line "**Status**: CLOSED (2026-12-26, ..."), docs/plan-reviews/new-user-walk.md:2-3, docs/diagnoses/2026-12-26-new-user-walk-2f7b90.md `date:`
- **claim:** The IST clock says the work was closed and reviewed on 2026-12-27 (commits `843e324e2` 01:17, `95dc75142` 02:53, `0eca7504c` 03:42, merge `b614490d9` 03:47, all +0530 on 2026-12-27), and the plan and the record themselves say "On 2026-12-27 a second new account ..." and "Round 1 (2026-12-27 ...)"; yet the closure entry says `CLOSED (2026-12-26` and the record's front matter says `date: 2026-12-26`. The same class as the memory note "Board timestamps: read the clock".
- **verification:** `git log --format='%h %ci' b30f3d57c..b614490d9`; `TZ=Asia/Kolkata date`.
- **suggested-fix:** date the closure 2026-12-27 (keep 2026-12-26 for "Verified", which is the walk).
- **status:** fixed: the closure and the record are dated 2026-12-27; the diagnosis keeps the day of the walk, on which the faults were found.

## Seat notes

E1 restore_health.dart — checked line by line, no defect found. States: owner change (`ownerChanged` clears `_firstOwed`, `_retrying`, the note timer; a stale `finally` is stopped by `generation`), sign-out (owner null clears it; a late `firstReload` with nobody signed in costs one probe and one failed restore, harmless), busy workout (returns silently with the debt kept; a resume passes because `_lastEnd` is old), running reload (`isRestoring` twice: before the probe and after it, result `overtaken`), failed probe (`_lastEnd` set, so a resume waits 7-13 min: by design, accepted in round 2 answer 3), resume (`first=false` goes through the auto gap), kill switches (both return before any work; test covers both). No double run: `_retrying` is set before the first await; the shared-run path in `restoreFromCloudForUser` returns the running future for the same account; the old launch run holds `isRestoring`. The flag clears on success/partial/failed of a run of the live owner, on owner change; it stays after cancelled/threw (deliberate, Finding 1) and is retried at most once per resume with a growing gap capped at 6 h. Result: PASS with Finding 1 (test gap).

E2 onboarding_provider.dart — PASS. `owner` is read before the first await; the retry returns before `_syncOnboardingToSupabase` when the account changed, leaving `pending_onboarding_sync` in the first account's box (replayed at its next launch, verified in the catch comment and the bootstrap note). Half-way states: killed after the local writes -> the flag replays at next launch and that launch's restore runs; sync done but `MigratedKey.delete` throws -> the retry repeats an idempotent upsert, then `_firstReload`; `_firstReload` cannot throw (`ownLogsBackForCurrentUser` reads inside a try in `OwnLogsBackMarks.complete`). The referral redeem runs after the block and is independent of the reload (its own `verifyFromServer`; `refreshUnlessJustAnswered` covers the race). Restore effects on what was just made: `_restoreUserProfile` merges per key and never wipes local-only keys (sync_profile.dart:942-960), weight/measurement restores are put-if-absent, the plan restore reads nothing without a plan row and merges per week, owed pushes go first (`_pushOwedFirst`, 8 s). One asymmetry: Finding 3.

E3 sign_in_screen.dart / auth_provider.dart — PASS with Findings 2 (a11y). Every `AuthStatus.info` source: `resendConfirmationEmail` (sign-in step only) and the sign-up with no session (sign-up step only), so the new branch cannot catch the resend word; every error keeps the snackbar (the new branch returns before it only for info). Back clears the notice, the resend flag and the password; the email stays so a new CONTINUE re-checks. A stale `_emailStep` on the main view cannot meet an info (no producer there), so dropping the `_currentView` condition is equivalent (break stayed green, noted in E9).

E4 share_user_data_export.dart + export_data.dart — PASS with Findings 4 and 5. `data()` is called first, synchronously, so the boxes are the tapping account's; failure is caught, reported (`export_data`) and said; the old caller's unhandled throw is gone. The `dart:io` import compiles for the web as before.

E5 theme / `.bare` — PASS. All 15 `.bare` sites read: each sits in a box that has its own fill (checked paywall, identity, stats, weight, custom food x2, food logger, search, swap sheets, create-exercise x3, coach composer), none has a validator or `errorText` (so losing `errorBorder` hides nothing), `counterText` and hint styles are kept by `copyWith`. No `InputBorder.none` is left outside lib/core/theme. The theme hint (`textDim`) merges with the field's inline style, so the font stays DM Sans. Snackbar theme: every SnackBar with its own colour sets an `AppTypography` style (which carries a colour), so none turns light-on-light; the only effect is on snackbars without style (now card + primary text). Note: `textPrimary` on `AppColors.bad` is about 3.4:1, below 4.5:1 for 13 px text (the same pairing is used by identity_screen and edit_profile_screen already).

E6 other widgets, one line each: ai_insight_card/protein_cheat_sheet - every number is held to `food_database.json` by the test (checked eight rows by hand: 13/31/24/36/23/17/17/27); until the profile loads the default food type is non-veg, so a vegetarian may see chicken for a frame (P3-, not filed). mission_brief - dark letters on gold fine; "The one who can is you." is grammatical but reads thin. stats_screen - CTA fixed under an Expanded scroller; the test holds it at the bottom with the keyboard up; at 2.0 text on a 320 phone with keyboard the scroller is short but scrolls (not measured by me). hydration_sheet/log_food_sheet/SheetHandle - 48 dp spacer mirrors the close button; "LOG HYDRATION" can wrap to two lines at 320/2.0 (no overflow: Expanded without maxLines). health_sync_sheet - `SingleChildScrollView` shrink-wraps to its child up to the screen, so it is as tall as the card and scrolls beyond; test covers 2.0 on a small phone. template_builder - long press moves a card on every platform; the key sits on the listener as `ReorderableListView` requires; move-up/down semantics come from the list, not the handle. hero_cards/badges_grid - two lines, no fixed height. invite_friends_sheet - `inviteDaysLeft` ceil + clamp(0,7), lower bound is pinned (break caught). edit_profile - `DateFormat('d MMM yyyy')` reads the same fields as before. privacy dialog - Health Connect weight is real (`health_sync_service.dart:32`, manifest READ_WEIGHT). profile section header/weekly report/profile_nudge - gutter constants only. danger_zone - `Border()` shapes only.

E7 rules — PASS. No Hive/Supabase call added in a widget (the profile part-file already built the export from `HiveService` before; kept as it was, only moved into a closure); no new IST key; `unawaited` uses all sit on futures that catch inside (`_retry` has try/catch/finally; `recordNonFatal` is the sink in the export); the one catch in the export reports and says; colours and fonts come from the theme (the one `const TextStyle(color:)` in the theme is merged with the field's DM Sans style); no regex lookbehind in lib/ in the diff.

E8 answers of both plan reviews — all in the code: round 1 #1 (guards) = `firstReload` through `_retry`; #2 (words about "owed") = plan text; #3 = two landings, regex-pinned; #5 eggs = test reads the number; #7 register = both registry rows exist (checked); round 2 #5 = owner check in the retry (code line 785-786, pinned by `contains`); #4 = health sheet scrolls. No answer opened a new hole beyond Finding 3 (the same check missing on the first path) and Finding 2.

E9 breaks (own copy, put back; `git status` clean afterwards; 8 runs):
- B1 `end()` partial/failed arm without `_firstOwed = false` -> restore_health_test GREEN (equivalent in effect, see Finding 1)
- B2 `end()` cancelled/null arm also clears `_firstOwed` -> GREEN (Finding 1)
- B3 new listener branch without `authNotifier.resetState()` -> sign_up_confirmation_notice_test GREEN (the state stays `info` in the provider; no visible effect found; test gap, not filed)
- B4 new listener branch without `_currentView == email` -> GREEN (equivalent, no info producer on the main view)
- B5 export without `if (!context.mounted) return;` -> share_user_data_export_test GREEN (Finding 5)
- B6 `inviteDaysLeft` `.clamp(0, 7)` -> `.clamp(-9, 7)` -> new_user_walk_details_test RED (1)
- B7 hydration title spacer removed -> RED (new_user_walk_details_test)
- B8 `SheetHandle` top padding 10 -> 0 -> GREEN (cosmetic gap, not filed)
Also run unbroken and green: restore_health_test (45), sign_in_screen_resend_confirmation_test (5), boot_onboarding_hive_first_test (2), reload_after_onboarding_test (1), health_sync_sheet_open_test (4). Runs used: 13 of 20.

E10 docs — spot-checked 10+ ranges of `docs/sot_registry.yaml`: a script mapped every unchanged and every changed cite of every diffed file through `git diff -U0` hunks (only the `1-9999` sentinels moved; all 40-odd changed cites equal the expected new line), then by hand: sign_in_screen 191/253, profile/screen.dart 247-268 and 361, onboarding_provider `resolveOnboardingDietPreference` 1009-1010, `_syncOnboardingToSupabase` 924, home_screen 801-958, edit_profile 2028-2542. Diagnosis front matter lines (firstReload 194, listener 205, shareUserDataExport 17, bare 8, ownLogsBackForCurrentUser 2550, _exportData 7) are right. The rule rows (sync-restore.md, onboarding CLAUDE.md, functionality-flow ONB-06) match the code. Wrong: the dates, Finding 6. OI-773's claim that all three fonts are OFL is true as far as I know.

## Not done

- No web or device run: the browser export, the notice, the sheets and the 320 / 1.3 / 2.0 layouts are judged from code and the changed tests, not seen. The large-export size limit (Finding 4) is not measured.
- The full suite, `flutter analyze`, the gates and `deno check` were not run (not allowed here); out-of-scope compile and lint findings were not looked for.
- Not run unbroken: test/profile/share_user_data_export_test.dart, test/auth/sign_up_confirmation_notice_test.dart, test/widgets/new_user_walk_details_test.dart (each only with a break; the break runs that stayed green show they pass as shipped, the red one is not a baseline). Not run at all: test/nutrition/protein_cheat_sheet_test.dart (read only; the brief's test/home/protein_cheat_sheet_test.dart does not exist).
- Not read: the full diff of the unchanged-looking sheets beyond the hunks (swap sheets, coach composer beyond the changed lines), the record's "ground truth read at eaafe3596" and the diagnosis break tables (69 tests) were not re-derived.
- Only 8 breaks, none of the mutants on the server side (nothing server-side changed).

## Triage

Five are answered in the same branch, one needs no change. None of them harmed data or a sign-up.

## Tuning entry
- **2026-12-27** - blast-radius account - 6 findings; 0 false_alarm; tuning: none (a mapped-hunk script for registry cites worked well and found no stale range; the dating-by-IST-clock check on closure docs is worth one line in the lens "inserted-lines" if it recurs).
