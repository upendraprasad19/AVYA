# Plan: reuse what exists (UI pieces and the rule)

Status: approved by the founder 2027-01-01, with the second pass. Reviews: round 1 (3 P1), round 2 (1 P1), round 3 on PR 1a and 1b (no P0 or P1; 3 P2, all on 1b, answered below). PR 1a is in main (PR 777). Round 4 read PR 1b's draft diff: converged (PR 778). Each later PR branch at account tier or above gets its own record in `docs/plan-reviews/`.
Execution mode: inline, one worktree per PR, in the order below.
Inventory: `docs/audit/2027_01_01_ui_reuse_inventory.md`. A closure ledger `docs/audit/ui_reuse.closure.yaml` is written with the last PR, when every row is terminal (Gate 40 runs on each commit).

## Existing code checked

| Need | Found | Decision |
|---|---|---|
| Blank strings and comments before counting | `blankStringsAndComments` in `scripts/snackbar_persist_lib.dart` | reuse |
| A ratchet | `scripts/check_context_artifact_budget.dart` (byte sizes), `check_god_screen_max_lines.dart` (allow list) | neither counts calls: new gate |
| Reading `main` from a gate | `check_oi_numbering_unique.dart`, `check_migration_number_reserved.dart` (CI job has `fetch-depth: 0`) | same way, no stored baseline |
| Every sheet has a way out, every opener is listed | `test/contracts/sheet_close_ratchet_test.dart`, `sheet_close_bar_test.dart`, `sheet_close_part2_test.dart` | keep, repoint in PR 1b |
| An UNDO bar that goes away | `scripts/check_snackbar_action_persist.dart` | keep |
| A field required from a date on | `_newRequiredFieldsSince` in `scripts/validate_diagnose_doc_lib.dart` | extend |
| Sheet body, bar, handle; card; button | `SheetFrame`, `SheetTopBar`, `SheetHandle`; `WardCard`; `WardButton` | reuse |
| Month and weekday names | private lists in `chatDayLabel`, `lib/core/utils/date_utils.dart` | make them the shared ones |
| Auth header | `AuthHeader` | reuse |
| Message, sheet opener, dialog | nothing shared, only private `_snack`/`_say` helpers | new |

## PR 1a: the rule (platform tier; no app code)

1. CLAUDE.md §4.4 rule 26 in the founder's words; heading count 26, also in `docs/architecture/process-invariants-detail.md` and `docs/naming_conventions.md`.
2. Catalogue "Need -> use" at the top of `lib/shared/widgets/wardroom/CLAUDE.md`, one pointer line in `lib/CLAUDE.md` (the wardroom file loads only in its own folder), one §5 row: a new shared piece adds its catalogue line.
3. "Existing code checked":
   - every diagnose-doc dated from the landing date on carries `existing_code_checked:`, slim ones too (the founder asked for every one; "searched X, reuses Y, nothing new" is a full answer). `_newRequiredFieldsSince` becomes a map field -> date; the existing field keeps its date;
   - the field template in `.claude/commands/diagnose-bug.md` and the slim-template text of rule 22 name it;
   - a plan has the section (no script reads plans; the reviewer is the check); the reviewer confirms it with `existing_code_checked: true` in the plan-review record, required by `_validateRecord` for every landing it judges. No date exemption: the check judges only landings in the pushed range, so old records are never read again. Open branches with a record (`scale4-bundle-time`) need the line before they land; said in the PR. Test fixtures that write a record get the line: `land_pr_replay_test`, `gate_input_family_e2e_test`, `plan_review_record_gate_e2e_test`, `safe_merge_test`, and whatever else `git grep ground_truth_verified -- test` names; one new case shows a record without it refused.
4. `scripts/discipline_hook.dart`: one line in the hot-set and in the skill reminder; a build-shaped prompt ("add", "build", "create", "implement", "new screen/card/sheet/widget") gets that one line. Still one JSON document per event; a prompt that is both gets it once, inside the hot-set. Alone it comes without the index nudge, as any prompt that is no bug. Own e2e cases. The header's "7" becomes 8. The same line in `docs/agent_brief_preamble.md`.
5. Context budget checked and recorded.

## PR 1b: the gate and the three missing pieces (no screen changes)

The gate blocks raw calls, so what to use instead has to exist from the first day. The three pieces are added here, exported by the wardroom barrel (so they are reachable), with their widget tests and catalogue lines, and with no caller moved: that waits until the gate blocks (§4.11).

```dart
// ward_message.dart
enum WardMessageTone { plain, ok, bad }
SnackBar wardMessage(String text, {WardMessageTone tone = WardMessageTone.plain, bool floating = false,
    Duration duration = const Duration(seconds: 4), SnackBarAction? action, VoidCallback? onVisible, Key? key});
// `persist: false` is written literally, always: without an action that is Flutter's default, and
// check_snackbar_action_persist.dart accepts only the literal. Text and bar come from the theme
// (app_theme.dart:88); ok and bad set the background only.

// ward_sheet.dart
enum WardSheetSurface { card, page, clear }   // card and page: 6 px top corners; clear: the child paints itself
Future<T?> showWardSheet<T>(BuildContext context, {required WidgetBuilder builder,
    WardSheetSurface surface = WardSheetSurface.card, bool tall = true, bool enableDrag = true});
// tall -> isScrollControlled: true AND useSafeArea: true, always together.

// ward_dialog.dart
class WardDialog extends StatelessWidget {   // AlertDialog: card background, 6 px corners, 1 px line2 border (the commonest of today's looks)
  const WardDialog({super.key, this.title, required this.content, this.actions, this.scrolls = false});
  final Widget? title; final Widget content; final List<Widget>? actions; final bool scrolls;
}
Future<T?> showWardDialog<T>(BuildContext context, {required WidgetBuilder builder, bool barrierDismissible = true});
Future<bool?> wardConfirm(BuildContext context, {required String title, required String body,
    required String confirm, required String cancel, bool danger = false, bool barrierDismissible = true,
    Key? key, Key? confirmKey, Key? cancelKey});
// null = put away without an answer; false = cancel. A caller decides what null means.
```

The two plain `Dialog` users stay as they are until the picture page.

`sheet_close_ratchet_test.dart` lists every sheet opener and would be red with `ward_sheet.dart` in the tree; it and `sheet_close_bar_test.dart` are repointed HERE: `sheet_close_ratchet_test.dart` and `sheet_close_bar_test.dart` leave out that one exact path, find openers by either name, and the line that forbids `showWardSheet(` goes. The 9/16 list also keys on a literal `tall: false` (a variable there fails the test); where `sheet_close_bar_test.dart:260` wants the two scroll arguments in the call, a `showWardSheet` call must not say `tall: false`. The "starts below the status bar" scan keeps the raw openers; for the new one it becomes a widget test of `showWardSheet`. `sheet_close_part2_test.dart` is read for the same. Shown to fail when a sheet loses its close button, under both names.

Gate `scripts/check_ui_reuse.dart`, pure part `scripts/ui_reuse_lib.dart`. There is no stored baseline: the code on `main` is the baseline.

```dart
enum ReuseKind { message, sheet, dialog, handle, cardCopy, goldButton, monthList, weekdayList, unusedFile }
const owners = <ReuseKind, Set<String>>{...};      // exact paths: the shared file(s) of each kind, never counted
typedef Counts = Map<ReuseKind, Map<String, int>>; // kind -> path -> count
Counts scan(Map<String, String> sources);          // every lib/**.dart, except *.g.dart
Set<String> unreachable(Map<String, String> sources, {required Set<String> roots});
List<Raise> raised(Counts now, Counts base);       // kinds whose TOTAL rose, with the files that rose
```

- Now = the working tree. Base = the tree of one commit, read with `git archive <base> lib` (0.1 s):
  - CI (`GITHUB_ACTIONS=true`), a PR check: `HEAD^1` of its merge commit;
  - CI, a push (`GITHUB_EVENT_NAME`), or one parent: the start of the pushed range, read the way `check_plan_review_record_exists.dart` reads it (`PUSH_BEFORE`, then the event file), else `HEAD^`;
  - local, a merge under way (`MERGE_HEAD`) of something that `origin/main` holds: `MERGE_HEAD`, so what main brought in is not blamed on the branch and the branch's own rise is still seen;
  - local, anything else: the merge base of HEAD and `origin/main` (on a fresh branch and in the primary folder that is HEAD).
- A kind fails when its total is higher than in the base. A move, a split and a deletion pass without any command; branches that land one after the other cannot add up to a rise (unusedFile can: one PR uses a file while another deletes its last other user; the next PR check shows it); there is no file to edit by hand, to conflict or to go stale. When a file rose but the total did not (one removed, one added), the gate passes and prints the file, for the reviewer.
- Base not readable: a printed SKIP and exit 0 locally, exit 1 in CI (`GITHUB_ACTIONS=true`), where the history is always there. No sources or no `lib/main*.dart`: exit 1.
- The way out, printed with a failure and in the catalogue: when the shared piece cannot express what a screen needs, extend the shared piece in the same PR (its file is not counted), so the next screen has it too. The reviewer judges whether it was needed.
- The flip is a commit, not a clock. PR 1b carries `const warnOnly = true` (a rise prints `::warning::` on stdout, exit 0). PR 1c, at least 24 hours after 1b landed, takes the warning mode out. (2027-01-02: the founder shortened this to about 12 hours.) Its reviews added: locally the gate reads what is staged, a revert has a way through (`reuse-gate-approved: message +23: <why>` in a commit message, with the founder's yes), clearer messages. No moving PR starts before 1c is in, so it cannot be forgotten.
- It always prints the totals: that is the end report.
- Detectors, by argument and not by line, strings and comments blanked:
  - message `\bSnackBar(` and `SnackBar.new(`; sheet `showModalBottomSheet(`, `showBottomSheet(`, `ModalBottomSheetRoute(`, `showCupertinoModalPopup(`; dialog `showDialog(`, `showGeneralDialog(`, `showAdaptiveDialog(`, `showCupertinoDialog(`, `DialogRoute(`, `RawDialogRoute(`; each with a word boundary in front and any generics, records included;
  - handle: a box whose arguments hold a literal width 24 to 64, a literal height 2 to 6 and a `BoxDecoration`, in any order;
  - cardCopy: a `BoxDecoration` with exactly `color: AppColors.card`, `border: Border.all(color: AppColors.line2[, width: 1])` and a circular radius of 6 (`AppRadius.card/cardL/cardM/cardS/row` or `6`);
  - goldButton: a `BoxDecoration` with exactly `color: AppColors.accent` and `BorderRadius.circular(AppRadius.sharp)`;
  - monthList `'Jan', 'Feb'` and weekdayList `'Mon', 'Tue'`, also over a line break, with only comments blanked (a second mode of `blankStringsAndComments`);
  - unusedFile: not reachable from `lib/main*.dart` by import, export, part or conditional import. Judged only in CI, on the PR as a whole: a local commit may add a file before its first use, and locally the total is printed without a verdict.
  - A reader who wants to dodge it (an alias, a tear-off) can; it catches habit, and the reviewer catches the rest.
- Expected first totals: message 133, sheet 78, dialog 28 (27 `showDialog` and the saving dialog of `unsent_before_sign_out.dart:27`), handle 11, cardCopy 22 (the inventory's 21 and `promotion_next_step.dart:37`, which writes `6`), goldButton 21 (3 of the inventory's 24 have a shadow too), monthList 35, weekdayList 13 (36 and 14 with `date_utils.dart`, the shared file, which is not counted), unusedFile 28. The first run gave exactly these. Any other number is explained in the PR.
- Ledger entry (`mutation_proven`), `GATE_INDEX.md` rebuilt, `docs/blast_radius.yaml` rows for the two scripts. Tests: the pure part on small sources; the command in a temporary git repository for each base rule, the unreadable base, and a merge under way where main raised or lowered a number; `GITHUB_ACTIONS` is set or removed explicitly in every spawn.
- Breaks to run: each kind dropped, an owner path widened to its folder, totals compared per file, each base rule swapped, SKIP in CI, the conditional import not followed, unusedFile judged nowhere.

No refactor PR before the gate blocks and is green.

## PR 2: unused files (first, so nothing dead is migrated)

28 files (3,186 lines) cannot be reached. Kept: the video-share pair (deferred feature, `docs/architecture/database.md:33`), the two generic Hive migrators, and `pro_locked_overlay.dart` until PR 7 (purchase tests use it). Deleted: 23 files, 2,392 lines.
What names them and changes with them:
- `test/scripts/rule_topic_files_test.dart` `_generalOnly`; the `paths:` lists in `lib/features/home/.claude/rules/food-steps-water.md`, nutrition `water.md` and `meals.md`, profile `rank.md`, train `prs-and-suggestions.md`; `lib/features/home/CLAUDE.md`;
- `two_ended_rows_guard_test.dart`, `start_button_inventory_test.dart`, `rank_widget_migration_test.dart`, `count_label_one_or_many_behavioral_test.dart`, `audit_2026_06_07_batch5_regression_test.dart`, `profile_screen_layout_test.dart`: the row of the gone file goes, the rule stays for the live files;
- `deployments_complete_writer_to_reader_test.dart` -> `rank_ladder_screen` only; `exercise_media_viewer_routing_test.dart` and `exercise_plate_badge_sites_test.dart` -> the live sites;
- `compact_achievements_row_test.dart` goes with its widget;
- `docs/sot_registry.yaml`: reader rows of `service_record_section` and `day_card`, and the exempt rows.
The list is checked again with `git grep` including dot folders before the deletion.

## PR 3: month and weekday names

35 and 13 files read two shared lists from `date_utils.dart`, which holds one of each already (8 and 1 of them write the list over several lines). Only identical lists; every screen keeps its own format. 46 of the 48 moved: the paywall's waits for PR 7 and one file went with PR 2. Each list and each index was compared by script before and after; the tests hold the two lists and four formatters that use them.

## PR 4: moves without a visible change

Messages: 56 of 133 match `wardMessage` exactly (40 plain fixed, 8 plain floating, 5 red fixed, 3 red floating).
Sheets: only openers whose background, corners and height equal a surface. `showModalBottomSheet` without a shape draws Flutter's own 28 px corners (and every sheet keeps the 640 maximum width); such a sheet is not "6 px" and waits for the picture.
Dialogs: of the 19 with the app's look, only those whose texts and buttons match. Each caller is read for what null, false and a tap outside do today: `session_length_question.dart:79` stores nothing on null; `edit_profile_screen.dart:2529` and `unsent_before_sign_out.dart:29` refuse a tap outside.
Cards: the exact `WardCard.standard` copies where padding, margin, constraints and clipping carry over.
Split by piece into 4a messages, 4b sheets, 4c dialogs, 4d cards, each landed alone.
`paywall_sheet.dart:41` (its own animation) is not movable before PR 7. `unsent_before_sign_out.dart:27` keeps its route: it is removed by reference, which a `showDialog` cannot do. Numbers are counted again after PR 2.
29 test files name these calls and read source text; each is read before its PR, and repointed where needed, never loosened.

## The picture page, then PR 5

One before/after page for everything that changes to the eye: 70 messages, the other sheet corners, 8 handles, 8 dialogs, near-copy cards, 24 hand-drawn gold buttons. After the founder's yes, PR 5a to 5e, one per piece. No style options are added to keep 35 looks alive.

Founder's yes to all six on 2027-01-02 (page "AVYA Screen Pieces"): messages 14 px, dark text on green and red, a failure red, a thing done green, the rest and every UNDO plain; sheets 6 px; the standard handle; the app's dialog; cards 6 px; gold buttons through `WardButton`. Home's gold-edged cards keep their look as a `WardCard` variant; the two-line swap message stays. So 4a and 5a land as one PR, and the others the same way, piece by piece.

## PR 6: repeated screen parts

The onboarding frame, progress line and button row (`goal`, `identity`, `stats`, `details`) in one shared file of that folder; the crest and header of `reset_password`, `confirm_email` and `sign_in` through `AuthHeader` where equal; the day rows of `regenerate_plan_diff` and `switch_goal_diff`. Split by folder; auth alone (account tier).

## PR 7: paywall and payment (starts only on the founder's yes)

Tier by `blast_radius_from_diff.dart` on the real diff, Hermes if it says catastrophic. 7 messages (`razorpay_service.dart` 4, `paywall_sheet.dart` 3), 2 sheets, `pro_locked_overlay.dart` with its purchase tests and `docs/architecture/subscription.md:100`.

## Left alone on purpose

Copies in sync, the schedule reader, the tool dispatcher and the plan engine: a merge there can lose data or change a plan to save a few dozen lines. OI-796, filed with PR 1b, and a ledger row `verified_clean` for this batch: looked at, and kept as it is with this reason. `diet_plan_catalog.dart` and `equipment_vocab.dart` look alike but are data.

## Tests

Behaviour: a message leaves by itself also with UNDO, UNDO runs once, a second message queues, a long Hindi text at large text size; a sheet closes by button and swipe, respects a `PopScope`, stays above the keyboard and below the status bar; `wardConfirm` gives true, false, and null on a tap outside, and nothing on a tap outside when that is refused. Each is broken once to see it go red. Before each merge: the changed screens opened once on the local web rig.

## End report

Raw uses left per kind (from the gate), lines removed and added per PR (`git diff --shortstat`, app code apart from tests).
