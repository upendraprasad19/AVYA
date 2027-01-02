---
name: code-review
description: Adversarial review pass over the staged diff. Run when blast-radius is ≥ account, or invoke manually. Dispatches a FRESH Sonnet subagent (no conversation context) prompted to find bugs not validate. Writes structured findings to docs/reviews/.
type: process
priority: high
self-evolving: true
---

# Code Review (B-pass) — Fresh-agent Adversarial Pass

> Track 1 of the 2026-05-28 six-industry-gap closure batch. **Per-commit lightweight reviewer.** Different from `/hermes-pass` (per-batch deep cross-lens pass).

## 0. When to invoke

- **Reminder-triggered** by `scripts/pre-commit.sh` — it PRINTS a `NOTE: blast-radius=<tier> (>=account) — run /code-review (B-pass)` nudge when the staged blast-radius is ≥ `account` (per `docs/blast_radius.yaml`). Git hooks **cannot invoke Claude skills**, so this is a printed reminder; run `/code-review` **manually** when you see it. (Corrected lean-workflow batch 2026-06-01 — the prior "auto-triggered" wording described behaviour the hook never had.)
- **Required** for blast-radius `catastrophic`. The MERGE is refused without an `accepted` verdict that names the exact code (`reviewed_commit`, §1). On a branch with `reviewFirst false` it runs after `ci-green`, on the committed diff; everywhere else the gate `check_code_review_pass_exists.dart` still blocks the commit (CLAUDE.md §4.12.8)
  - **Branch sync (landing C1, OI-413).** While a merge of an ancestor of `origin/main` is pending, the gate grades only the staged paths whose index entry matches NEITHER HEAD's NOR `origin/main`'s: what main already holds, or the branch already holds, is not reviewed again. A review file is demanded only when a graded path reaches `catastrophic` (by its path or by `SECURITY DEFINER` content): a sync that adds nothing of its own needs none, and hand edits to feature-tier paths need none; when one is demanded it covers the graded paths only, and the file is still named for the hash of the FULL staged diff. Re-run `dart run scripts/check_code_review_pass_exists.dart` while the merge is pending to read the NOTE (it names the first 20 graded paths; a FAIL lists every one, and the pre-commit loop shows a gate's output only when the gate FAILS, so a passing run's NOTE is not shown). If the NOTE says "scoping not applied", the full staged list is graded, as before.
- **Manual**: `/review` any time, including pre-push and pre-batch-finalization
- **Skip**: commits with blast-radius `feature` (cost > value)
- **Skip**: a bare version bump (OI-275 B2: ONLY `pubspec.yaml` + `app_constants.dart`, decided by content, all-or-nothing). Both files are `platform` tier, so the pre-commit NOTE above still prints for it; ignore it. CI's keystone gate exempts the merge from the record and the B-pass (`/build-apk` Gate 2 is the flow).

## 1. The contract

This skill produces a structured findings file at `docs/reviews/<staging-hash-or-sha>-review.md`.

### Output format

```markdown
---
reviewed_at: 2026-05-28T14:32:00+05:30
staged_against: <git-sha-or-stage-hash>
blast_radius: <feature|account|platform|catastrophic>
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 3
verdict: pending  # → accepted | rejected (after founder triage)
---

# Code Review — <staging-hash>

## Finding 1 — P0 — writer_reader_drift
- **file:line:** lib/features/auth/foo.dart:142
- **claim:** `getUserProfile()` reads `profile['email']` but `ProfileWriteService.update` writes `profile['user_email']` per writer/reader drift pattern.
- **verification:** `grep -n "profile\\['email'\\]" lib/` to confirm read sites
- **suggested-fix:** rename read to `profile['user_email']` OR migrate writer
- **status:** pending

## Finding 2 — P2 — secrets_in_tree
- **file:line:** lib/foo.dart:23
- **claim:** Hardcoded API key suffix visible
- **verification:** `git check-ignore -v lib/foo.dart`
- **status:** pending

[…]

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **YYYY-MM-DD** - blast-radius <tier> - N findings; M false_alarm; tuning: <what changed, or none>.
```

**Keep the `verdict:` line BARE once it is `accepted` (2026-10-26, Batch C1).** The merge-to-main CI job `check_plan_review_record_exists.dart` reads the review file a plan-review record cites as `bpass_review` and requires a line matching `^verdict:\s*accepted\s*$`. A trailing `# comment` on that line (as the template above shows for `pending`) fails it, and NO commit-time gate reads that field, so the first reader is CI on `main` after the merge. Put the comment in a `verdict_note:` line. Before merging a branch that carries a plan-review record, run the regex yourself against the cited file.

**Catastrophic tier: `reviewed_commit: <full sha>` in the frontmatter (2026-12-27).** The commit the verdict covers; the Hermes report carries its own. Every merge script refuses when code changed after it (`scripts/review_binding_lib.dart`). Today the commit gate still wants the review staged with the code, so the sha is added in a second, records-only commit. After a later fix: read the delta, note it here, move the value in both files.

The `## Tuning entry` section is REQUIRED (gate `scripts/check_skill_tuning_history.dart`): the heading at column 0 outside any code fence or HTML comment, and its FIRST non-blank line the dated bullet. The date equals this file's `reviewed_at`, and the blast-radius word equals the frontmatter `blast_radius` (when both are one of feature, account, platform, catastrophic). The tuning entry lives INSIDE the review file so two parallel PRs never edit the same line of a shared archive (that archive conflicted on 35 of 52 main-sync merges). `tuning-history.md` is frozen: a non-merge commit that adds a dated entry to it is blocked.

## 2. Lens set (8 lenses, fast)

Each lens has a focused prompt the dispatched agent runs against the staged diff:

1. **writer_reader_drift** — for every Hive write in the diff, find every cloud reader; for every cloud write, find every Hive reader. Look for field-name or semantic drift. Source: `feedback_writer_reader_field_drift_recurring.md`.
   - **Moved-prose sub-check (2026-09-29, context-lean).** When the diff MOVES text between files, ask of the OLD location: *what enforcement swept it?* A full-sweep gate keyed on file names (e.g. `check_no_deferral_euphemism.dart`'s `_governingDocs()`) goes blind to text relocated to a file it does not list, while its diff-scoped half still looks healthy. Also check the tier (`docs/blast_radius.yaml`) of the NEW location — binding prose that was `platform` inline can land in a `feature` doc.
   - **Moved-reads sub-check (2026-12-19, AS1a B-pass, P2).** When a diff moves the READS of a function to another file, grep the old home for any list or comment that names "the keys this function reads" (`derivedTargetInputKeys` said: add a `profile[...]` read to `recomputeDerivedTargets` and add the key here). The instruction then points at a function that reads nothing, and the next input lands in the new file unseen: a mutant adding `profile['burn_correction']` there left seven test files green. Re-point the comment from both ends and hold the two sets equal by a test that scans the new function for literal-key reads and fails on any other kind of read (`athlete_state_registry_test.dart` "reads exactly the keys the restore gate watches", review `docs/reviews/b68c860a4-review.md`).
   - **Inserted-lines sub-check (2026-11-01, OI-443 B-pass).** When a diff inserts or deletes lines in a file, re-open by hand every `docs/sot_registry.yaml` `line_range` that cites it: `check_sot_registry_parity.dart` checks BOUNDS only for a prose `method:`, so a stale range passes. Same for a changed count: grep the OLD figures across `docs/operations/` and the board. Bare single-number cites (`line_range: 332`, `line: 913`) count too: the gate skips them (OI-180) and a range-only `+N` shift misses them (2026-11-12, OI-479 B-pass: 13 bare cites unshifted). A bare cite is right when the text at the cited line equals the base branch's text at the base's cited line; a range is right when its start is at the method's doc comment or signature, not merely around it (three spans were stale on `main` and passed, OI-262). Method that scales (2026-11-25, OI-348 Landing 3a: the seat listed 11, the sweep moved 35): map EVERY structured `line_range:` / `line:` cite of EVERY diffed file through the `git diff -U0 origin/main HEAD -- <file>` hunks (skip `1-9999` whole-file sentinels; re-cite by hand any cite that falls inside a hunk), and run it again after the fix commit's own edits.
   - **Every file type (2026-11-28, PR 349 B-pass).** A cite shifter or sweep must recognise a `file:` of ANY extension: one that matched only `.dart` applied the previous Dart file's offset to `.ts` entries (the parity gate caught only the range that ran past the file end; a one-line shift of two others passed it). After a sweep, list the changed cite lines and check that no file the batch never touched is among them.
   - **History-reader sub-check (2026-11-06, Batch C2c B-pass).** When a diff changes a library row's value that is COPIED into user history at write time (`logging_type` into `exlog_*`, `equipment_needed` into planned rows), sweep the readers of the HISTORY keyed by the stored copy, not only the readers of the library. C2c retagged E230 `weight_reps` to `bodyweight_reps` and the plan named one reader (`workout_write_service`); the B-pass found seven more (the LAST and TRY lines, which are two files, the progression resolver, the periodization cue, the boot heal, the repair migrator, the core-list tier rule). Then READ each repair path before calling it a repair: the boot heal reaches only in-memory rows (OI-394) and keeps `weight_kg`, the migrator is one-shot per device, and one seat's claim that the heal zeroes the weight was false.
2. **function_exception_swallow** — for every `.functions.invoke(` in the diff, confirm catch + `e.status` + `e.details` is used. Source: `feedback_function_exception_class.md`.
3. **blast_radius_mismatch** — `docs/blast_radius.yaml` says path `X` is tier `T`. Does the diff treat it that way? E.g. catastrophic-tier changes must have rollback documented.
4. **secrets_in_tree** — credential-shaped literals (`sk-`, `rzp_live_`, `AKIA`, `-----BEGIN`) anywhere in the staged diff. Source: `feedback_secrets_pattern_audit_before_first_push.md`.
5. **unawaited_no_error_sink** — every `unawaited(` in the diff has either an inner `.catchError` or sits inside a function with declared error sink. Source: `feedback_observability_silent_drop.md`.
   - **Refactor-onto-a-shared-helper sub-check (2026-09-27, 3 instances in one batch).** When a diff moves N per-domain call sites onto one shared helper (e.g. `SyncSkipIndex.pushIfChanged`), the helper's OWN handling is not a substitute for what each site did on top of it. Take the pre-change file (`git show <base>:<path>`) and diff the SET of per-site extras before vs after: every `_reportSyncFailure(<opType>)` / `recordNonFatal(<reason>)` op-type string, and every inline guard (e.g. the literal `ownerChangedSince(` sink guard a contract test pins adjacent to each write). Any member missing afterwards is a finding, even if the helper "already does something similar". Instances: day-swapper Task 13 (exlog/nlog failure reports dropped), Task 16 (`upsert_template_exercise` report dropped), Task 17 (inline sink guard dropped, caught only by the full `test/contracts/` run), Task 17 again (per-table opTypes `upsert_custom_exercise`/`upsert_custom_food` collapsed into one generic `sync_custom_items` string — the 4th instance in the same batch; fixed in the Task 17 fix round, `b503bcd6`/`745fdb98`, with a coordinator-found MIRROR gap: the fix's own `if (failed == 1)` reported only the first failure per pass, so two different tables failing in one pass under a shared index would report only one — closed with a distinct-opType-once report, diagnose `docs/diagnoses/2026-09-26-sync-write-amplification-a9d3f6.md`).
6. **guard_without_its_mirror** — for every guard, existence check, early return, or narrowed match ADDED in the diff, name its **mirror case** and check whether that is guarded too: local vs remote, present vs absent, too-narrow vs too-wide, first-of-N vs the rest. Then ask the sharper question: **is the new code WORSE than what it replaced for the mirror case?** A guard written for the failure the author just hit routinely breaks the symmetric case that the previous code handled fine. Source: `feedback_mistake_guard_without_its_mirror.md`.
   **Do NOT accept the diff's own tests as evidence for this lens** — they are written from the same mental model as the code and will cover the same side. Ask instead: what does *every* test in this file silently assume?
   **Method (added 2026-08-11 after this lens found its third consecutive escape in ONE guard):** do not read the guard — *mutate it and run it*. Two rules that came out of that:
   - **Mutate the way a real regression re-enters**, not the way that is convenient to write. The escapes that mattered were "someone restores the old line in place" and "someone types it slightly differently" — not "delete it" or "move it somewhere absurd", which is what the author had tested.
   - **FOLLOW THE RETURN VALUE TO ITS CALL SITE.** A guard can be perfectly correct and still be defeated by the code that consumes it. Added 2026-08-17 after two independent review rounds each fixed this file's escape-hatch predicate — correctly — and both stopped at the predicate; the B-pass then found that the CALLER reduced the per-statement result to one command-wide boolean, re-opening the exact hole both rounds had just closed. **A predicate that returns `bool` cannot carry a binding it just established** — that shape is the tell, and it is visible without running anything. Ask: what does the caller do with this, and does the answer still mean what the function meant?
   - **If the guard is a SOURCE GREP, assume it is defeatable and try indirection** — a helper function, a variable-built argument, an alias, `eval`. A grep is bounded by what its author could imagine writing, so tightening the pattern never converges. The finding is not "the regex is wrong", it is "this needs a runtime test that observes the behaviour". Check whether one is feasible before accepting a grep: hooks and scripts can usually be run with the expensive dependency stubbed on `PATH`, and an early-abort stub keeps it fast.
   - **Installed-copy sub-check (2026-10-24, landing A2, found by the B-pass).** When the diff changes a file that is INSTALLED as a COPY and lags the tree (git hooks put in place by `scripts/setup-hooks.sh`, a tool on a second machine), the mirror of "new code on the new tree" is **the OLD copy on the NEW tree**. Fixtures almost always run only the current copy, so that cell is invisible, and the diff's own docs will claim it is harmless. Freeze the previous copy (`git show origin/main:scripts/<hook>.sh`, stored as a `.txt` fixture so no loop scans it) and run it against a tree with the new layout; say what it does. Instance: the A0 `pre-commit` BLOCKED a merge commit in a fresh worktree of an A2 tree with a message about failing tests, while the batch's own diagnose doc said old hooks "do not block" (`test/scripts/fixtures/pre_a2_hooks/`, diagnose `eeca32`). Prefer making the TREE safe for every old copy over asking for a reinstall.
   - **Analyze-scope sub-check (2026-10-24, same batch).** A gate loop that analyzes `lib/` cannot see a warning in `test/` or `scripts/`, and `pre-push` runs `flutter analyze --no-fatal-infos` on the WHOLE project (a warning aborts every push; the CI `Analyze` job and `safe_pr_merge.sh` follow). Each seat runs `dart analyze` on every staged `.dart` file; the author runs `flutter analyze --no-fatal-infos` on the whole project before dispatch. Instance: `unnecessary_non_null_assertion` in a new test (P1).
   - **Fallback-masks-the-mutant sub-check (2026-11-17, generator-killswitch-3a3c).** A fixture whose expected outcome a FALLBACK can reproduce stays green when the guarded mechanism is deleted: the rank-0 reservation fixture kept passing with the reservation removed because the allocator fell back to the capped world, which seated the same sets. For every crafted fixture ask which path produced the outcome and whether a pin names it (here `statsA().leadWorld == 'lead'`); run the mutant, because reading the fixture does not show it. The twin of this lens-1 trap: after a fixture is re-recorded on another tree, grep headers and test names for the OLD anchor ("= main", a commit sha), because the pin stays right while its description goes false (10 stale anchors in that batch, all comment or name text).

   - **Filter-replaced-by-a-note sub-check (2026-12-18, coach one-rule Batch 5 PR 3 B-pass, P2).** When a diff removes a hard filter and puts a sentence to the model in its place ("prefer the lower-carb ones"), ask whether the model can ACT on it from what the tool still returns. `suggestMeal` returns five picks ranked by protein alone: with the 25 g carbs cap gone, a Low carb caller's five picks were protein shakes of 36 to 140 g carbs, and no lower-carb option was in the answer to prefer. Run the real handler over real data for the mirror caller and read the picks; the fix was a ranking preference (never empties the answer) plus a note that states what the tool did (`suggestMeal_app_diet_filter_test.ts` "B-pass 1", review `docs/reviews/65c7ef288-review.md`).
   - **Async-put-window sub-check (2026-12-06, weight photo timeline slice 1 B-pass).** A guard keyed on a counter or flag that is updated AFTER an awaited write (`await box.put(...)` then `revision++`) is open for the whole write: a second caller that reads and checks during it sees the old counter. (Corrected 2026-12-21, AS2c: a Hive 2.2.3 `Box.put` itself is readable at once, `BoxImpl._writeFrames` fills the key store before it awaits the disk; the window is every OTHER await between the read and the counter. An in-memory overlay of "pending" puts guards nothing.) Tests that await the first call before starting the second never enter the window. Start the second caller WITHOUT awaiting the first, and mutate by removing the queue or lock, not the check (`progress_photo_index_writer_to_reader_test.dart`, review `docs/reviews/d10e36af7-review.md`). Same batch, UI: a snackbar shown while a modal bottom sheet is open sits BEHIND the sheet; ask of every new snackbar which route is on top when it fires.
   - **Dropped once-only request sub-check (2026-12-06, weight photo timeline slice 2b-i B-pass, P2).** A guard that DROPS a request when a precondition is false (`if (!route.isCurrent) return;` in a close helper, `if (!mounted) return;` before a cleanup) is right only when the request comes again. Ask who raises it and how often: a `ref.listen` callback fires once per change, a post-frame callback once per build. Here a viewer asked to close on an account change while another route was on top stayed open on the next account's session. Either perform the request another way in the mirror state (`Navigator.removeRoute` from under the top route) or remember it and consume it when the precondition returns. Test shape: put another route on top, THEN raise the reason; count `didRemove` as well as `didPop`. A `pops == 1` assertion guarded by two independent conditions pins neither: mutate each alone (`test/profile/photo_timeline_viewer_test.dart`, review `docs/reviews/c4ec62fa4-review.md`).
   - **Return-before-the-follow-up sub-check (2026-12-30, PR 748 delta review, P1).** A follow-up set as a flag inside a `try` and run AFTER the block never runs when the branch that sets it ends in `return`: the fix shipped dead and left the user with no message at all, where the old code showed a paywall. Run it from the `finally`, and demand a test of the branch that sets the flag, not of its sibling (`test/profile/edit_profile_target_impact_test.dart` "a phone that still says PRO", review `docs/reviews/d65c0c28b-review.md`).
   - **Ship-dark flag sub-check (2026-12-20, AS1b2 B-pass, PR 579).** For a change behind a default-OFF flag, three cells the diff's own tests miss. (a) The flag's WRITER: a debug toggle that stores a value the reader does not read as ON (`'true'` against `== true`) shows ON and leaves every reader OFF, so the device check before the flip tests nothing; mutate the stored value, and prefer the write beside the read with a round-trip test over a pattern on the toggle's source. (b) An OFF body that CASTS (`as String?`): store one value of another type and pin what the old code did (it throws), or a stringifying rewrite passes as "identical". (c) A profile or snapshot key the coach snapshot passes to the model is prompt-visible (`docs/snapshot_contract.yaml`, `prompt_passthrough: true`): the change ships dark even when no screen shows it. Review `docs/reviews/ef3fff329-review.md`; tests `goal_change_stamp_flag_off_identity_test.dart`, `closeout_snapshot_keys_test.dart`.
   - **Pin-regex sub-check (2026-12-02, OI-545/542 B-pass).** A source pin written as an UNANCHORED regex is a guard with a mirror: `_lateInitDisabled ? a : b` also matched `!_lateInitDisabled ? a : b`, so a polarity swap of a kill switch stayed green until the mutant was run (the first mutation run of the fix survived). Mutate the polarity and the arm, not only the text; anchor the match (`(?<![!\w])`); strip comments before matching. A pin that compares `indexOf` results (`at(needle) < call`) is vacuous when the needle is absent (-1): assert it exists first.
   - **One-caller gate sub-check (2026-12-19, AS1a B-pass, P2 and P3).** A source gate for "X has exactly one caller" that matches the call TEXT (`Class.method(`) is passed by a tear-off (`final f = Class.method;`) and by an unqualified call from a sibling static: both mutants stayed green. Count the bare identifier instead (definition plus the one call) and put both spellings in the gate's own fixture. Same review, same shape: a gate that checks a named argument's LABEL is present (`bodyFatCalcDisabled:`) passes a literal `false`; pin what the argument may BE (a read of the stored switch, a parameter handed on, a local assigned from the read). And a comparison loop needs a count of the pairs it compared: `for (c in columns.take(2))` reports no difference (`athlete_state_registry_test.dart`, `target_recompute_call_site_gating_test.dart`, `target_inputs_characterisation_test.dart`).
   - **Value-pinned-use-not-pinned sub-check (2026-12-05, OI-538 4f-ii, seven review rounds).** A parity test that reads a constant's DECLARATION proves nothing about the lines that USE it: `FREE_LIMIT + 1`, `(isPro ? A : B) * 2`, `c_window * 2`, `: MONTHLY_PAISE` on the yearly arm, `amount: amountPaise * 2`, `v_days := 30 + 1` all kept every shape pin green. Every hand-written use pin was open on one side (an unanchored left, a one-armed ternary, a right edge with no closing token, a prefilter narrower than its regex, a sibling constant such as `c_scan` beside `c_window`), and each fold of the previous round opened the next hole (seven rounds, 1 to 9 P1 each). For every use pin ask: what may sit LEFT and RIGHT of the match; are BOTH arms read; is there a second writer or echo of the same number (a reply field, a log, a derived `discounted*` price); does a mutant hit the right function (a `p_days > 30` mutant landed in the `_direct` twin). When the second round finds the same shape, stop extending the shapes and pin every comment-free line that mentions the number (whole, whitespace-collapsed) plus a fingerprint of each SQL function body: closed on both sides by construction. Prove the new mechanism by neutering it: its mutant tests must redden, and the first mutant of each must report an EMPTY problem list (the old pins missed it). Regression: `test/contracts/server_constants_parity_test.dart` (`kUseLines`, `kSqlFingerprints`, the use-line mutants).
   - **Negative-assertion and decision-placement sub-check (2026-12-03, OI-563 B-pass; a P1 from the read-only seat, three more holes from the mutation seat).** (1) A test that asserts "nothing happened" (no session opened, no write) right after it SEES the skip is vacuous when the thing it guards finishes later than the observation: two silent openers (no log witness) hoisted out of the guard stayed green because the owner is set only after real I/O, and the committed test was run against the mutant to prove it. A negative assertion needs a settle AFTER the point the effect could have completed, and a witness that does not depend on wall time (here the synchronous uid-resolver call count of `ensureOpenedForCurrentSession`; the wall-time wait alone had a 2.5x margin: 12 of 30 loops). Measure the margin by cutting the wait down until the case goes green. (2) A decision taken ONCE must be taken after the LAST wait that can outlive the guarded condition: the decider moved above the seed stayed green because every parked case held an earlier wait. For every once-only decision ask which `await` sits between it and the guarded steps, and write a case that holds THAT await. (3) A flag recorded from a derived value is a guard with mirrors on its INPUT: `|| widget.next != null` and `= isAuthenticated` both stayed green; mutate the expression with a value that is equal in the tested cases, and ask whether a text pin passes an unused variable.
   - **Self-inclusion sub-check (2026-10-26, Batch C1 B-pass).** A builder, generator or checker that READS a file the same pipeline later WRITES into changes meaning at the commit that first ships output into it. `build_library_injury_additions_v15.js` took "same-family originals" from the whole library file: right while the file held only the 285 original rows, wrong once it held the shipped rows and the row being built. For every script in the diff that reads a file the diff also adds rows or fields to, ask what its filter assumed about the file's contents on the day it was written, and whether a from-scratch re-run still reproduces the committed output. Also the explicit-spelling mirror of a default (`--out supabase/migrations` against an absent `--out`): a refusal keyed on "flag absent" is hollow when the flag can name the default.

   - **Sentinel sub-check (2026-11-07, OI-483 B-pass, three probe forms in one review).** A probe that decides whether to run something for real must fail on every outcome of that real run, and a fix to a probe is itself a guard with a mirror. An exit status as the "yes" answer collides with that same status from the thing probed, and it leaves the `if`, so an errexit shell dies on the probe; a sentinel on stdout inside an `if` or after `&&`/`||` runs with `set -e` ignored, so the probe survives what the real source dies of. Keep the rejected forms as permanent mutants, and give every fix to a guard its own fresh seat: here each of the first two fixes opened a hole the next seat measured.
   - **Build-define sub-check (2026-11-20, play-billing-fallback B-pass, found independently by two seats).** A `bool.fromEnvironment` / `String.fromEnvironment` / `int.fromEnvironment` that is NOT `const` is only guaranteed in a const context; a release (AOT) build has no run-time environment, so it silently returns the default while every `flutter test` (JIT) run still sees the define. A release-default or kill-switch decided through it is then inverted on the real binary and every test is green. For every `fromEnvironment` in a diff, grep `-rn fromEnvironment lib` and require `const` on each (the repo precedent is `ist_date.dart` `_isReleaseBuild`, `app_constants.dart`); pin it with a regex that requires the keyword and anchors each argument to its separator, and mutate the keyword away. Regression: `test/contracts/purchase_mode_current_wiring_test.dart`.
   - **Whole-text pin sub-check (2026-11-06, OI-199 Hermes seat D, three P2 in one rewritten checker).** A source pin for a catastrophic-tier function that checks only the part its author was thinking about (the inside of a `NOT IN (...)` list; one spelling of a `GRANT`; "any later migration that mentions the name") is blind to everything around it and false-reds on benign edits. The mirror cases are cheap to write: `) OR started_at < now() - interval '30 days'` appended after the list (the hard cap the header refuses), `GRANT ... cleanup_cron_call_log() TO anon` with no schema, a later `SELECT public.cleanup_cron_call_log();` (a call is not DDL), one combined `REVOKE ... FROM PUBLIC, anon, authenticated`. Pin the WHOLE function text, whitespace- and comment-insensitive, so a deliberate change has to edit the pin on purpose; read every `GRANT`/`REVOKE` statement whatever the spelling; make a "nothing newer touches it" tripwire DDL-only. And ask of every label in a harness: *which mutant turns this red?* A label true by construction is vacuous (`has_function_privilege('postgres', ...)` for a superuser; "the 169 keep-set survives" on rows that retention keeps anyway). Regression: `test/contracts/cleanup_cron_call_log_per_function_keep_test.dart` (B1 to B4, A7 to A10, P1, P2, `functionDdlMentions`), `test/sql/cleanup_cron_call_log_per_function_verify.sql` (H2, K).

   - **Mutation-runner verdict sub-check (2026-12-01, OI-559).** A runner that calls a mutation "red" when the test run exits non-zero or prints `-N` also counts a FILE THAT FAILED TO LOAD as red: a compile error prints `+0 -1: loading <file> [E]`, exactly one failure. Of 46 mutations 31 showed one failure, so each was re-run and the failing TEST name read (all 31 named a real test). Make the runner report the name of the first failing test, and treat `loading ... [E]` or `Failed to load` as a compile error, never as proof. Method for a pure-Dart queue: mutate every guard one at a time, incl. the mirror (a rule applied twice needs a mutant that removes only the SECOND check).
   - **Hand-rolled-reader sub-check (2026-11-22, OI-520 B-pass; plan review round 3 found the same class from the other side).** A contract test that reads a structured file (YAML, SQL, a workflow) with a HAND-WRITTEN reader is a guard whose mirror is "the spelling the reader does not know". A reader that merges a line it cannot parse into its neighbour is silently blind to it: here a flow-style step `- {name: X, run: ...}` or `-  name:` was folded into the previous step's `with:`, so a neutering step (`git update-index --assume-unchanged pubspec.lock`) before the guarded step kept the real test green. Three rules. (1) The reader FAILS CLOSED: every line of the region it judges is either interpreted or reported (`[unparsed]`), never absorbed. (2) Every tolerance the reader grants (comments, quotes, `key :` spacing, a column-0 stop, id-versus-`name:`) needs a mutant that dies without it or a control that stays green with it; ask of each helper "which mutant turns this red?". (3) MUTATE THE READER'S OWN HELPERS and run the test (copies in a scratch worktree, never the checkout): the author's 55-mutation harness found four survivors after two review rounds and a B-pass had called the file hardened. Also derive any literal the fixture shares with the real file (a Flutter pin, a checkout line) from that file, so a legitimate edit does not turn the test red with "the mutant would be vacuous". Regression: `test/contracts/ci_lockfile_enforced_test.dart` (`[unparsed]`, `[unparsed-jobs]`, the tolerance controls).

   - **Argument-order sub-check (2026-11-16, Unit 3D-a B-pass).** For a call site the diff pins by SOURCE, swap
     every pair of same-typed arguments (two date strings, two ids) and drop every hand-off of its result to the next
     line (`x = result.map` -> `x = new Map()`). A pin that checks each argument's PRESENCE passes a swapped window;
     a stub that records `gte` / `lte` but does not apply them cannot fail on one. The fix is a helper the behavioural
     test calls end to end, with a stub that applies the filters it records (`_shared/hold_week.ts`
     `recapHoldsForBatch` / `reportWeekLineFor`, test `_shared/hold_week_test.ts`, diagnose `c4e8b1`).

   - **Orphaned-body sub-check (2026-11-25, OI-348 Landing 3a B-pass).** `Future.timeout` does not cancel the
     body: the caller's `on TimeoutException` runs, then the body resumes when its await returns. For every NEW
     `state =` (or any write) placed after an `await` inside a body bounded by `.timeout(` / a ceiling helper,
     ask what it overwrites when it runs AFTER the caller's timeout handler. Here a new "Email confirmed" stage
     emit replaced the timeout error screen when the link check returned late, and a late load failure then left
     a spinner. Fix shape: a per-call attempt counter bumped in the timeout handler, the write guarded on it, and
     a fakeAsync test that holds the awaited call past the ceiling and then releases it
     (`confirm_email_verified_stage_behavioral_test.dart` (i), diagnose `918045`).

7. **missing_input** — for every path, package, or asset the work reads that **no step in this
   same change creates** — a vendored directory, a package's internals, a generated tree, a
   downloaded catalogue, *or a repo file the diff simply assumes is already there* — prove **two
   separate things**: that it EXISTS where the code looks, and that it has the SHAPE the code
   assumes. They fail independently, and the second is the one that survives
   review, because a plausible path reads as a checked one.
   **Method:** `find` / `ls` the literal path, then read one real file out of it and confirm the
   field, extension, or key the code indexes on is actually there. Never reason from the name.
   ⚠ **"Shape" includes the DISTRIBUTION of values, not just the schema.** A guard that hard-fails
   on an input class the author believes is rare is only correct if someone COUNTED. Instance
   2026-08-29, same batch: an asset pipeline raised on SVG path commands `A`/`S`/`T` on the theory
   they were exotic. Against the real catalogue **every one of the 292 files uses them** — `s`
   alone appears 20,917 times — so the tool would have processed zero files and the guard read as
   a safety feature right up until it refused everything. **One command settles it:** extract the
   class from the real corpus and count, before deciding whether to handle it or refuse it. The
   same measurement then tells you whether handling it is cheap; here `S`/`T` turned out to be
   exact arithmetic and only arcs needed real geometry.
   **Source (2026-08-29, plate pipeline, caught in self-review before dispatch):** a build script
   read `<src>/<slug>/frame-N.png` to measure an image's bounds. The vendored catalogue was in the
   repo **nowhere** — a session-temp directory held 94 samples, not the 906-frame source — and
   upstream ships **SVG only**: all 906 frames in its own manifest are `"format": "svg"`, so the
   PNG could not have existed even had the tree been present. Two independent fatal assumptions in
   one line, both invisible to any amount of re-reading, both answered by one `find`.
   ⚠ **Widened 2026-08-29, same batch, third instance:** the lens was written as
   *out_of_repo_dependency* and would have missed the worst case of the three — a plan instructing
   `git add docs/plans/<x>.json` for a file that existed in **no branch, tracked or untracked**,
   and on which six of its ten tasks depended. In-repo is not a proof of existence. The question is
   not *where does this live* but **does anything in this change create it, and if not, did anyone
   look?**

   **The tell:** a path assembled from a variable and a literal (`os.path.join(SRC, slug, "frame-%s.png")`)
   where nothing upstream of it ever listed the directory; or a `git add` of a path the diff never
   writes. Ask what would happen on the *first*
   iteration, and whether anything in the diff would say so out loud.
   **Also check the fallback:** a default like `SRC = sys.argv[1] if len(sys.argv) > 1 else "<some/path>"`
   encodes a guess as a default. If the guess is wrong the tool runs against nothing, and a
   zero-file result must be a hard stop rather than a quiet success — otherwise this lens's failure
   mode is a green run that produced no output.

8. **asserted_fixture_value** — for every test whose expected value is a LITERAL about real data —
   a name, a count, a derived string, a field's contents — compute it from the data and compare.
   Do not read the implementation and reason forward to what it "should" return; that reproduces
   the author's assumption instead of testing it.
   **Method:** run the function over the real input, or query the data file, and diff against the
   literal in the test. One command per assertion.
   **Two instances, 2026-08-29, one batch:**
   `expect(monogramFor("Captain's Chair Leg Raise"), 'CCL')` actually returned `CSC` — stripping
   the apostrophe leaves a bare `s` token that the author never pictured. And a test asserting a
   *numeric* `breathing_cue` was suppressed named an exercise whose cue reads "Inhale down, exhale
   on press" — a real cue, so the assertion was about the wrong row entirely and would have failed.
   **Distinct from lens 6:** that one asks whether the tests share the code's blind spot about
   BEHAVIOUR. This asks whether a specific asserted VALUE is simply factually wrong. A test can be
   perfectly designed and still assert `CCL` about a function that returns `CSC`.
   **The sharper question:** for a suppression or absence test — *would this pass if the feature
   did nothing at all?* Pair it with a positive case, or it asserts nothing.
   **Second sharper question, added 2026-09-05 (OI-162 slice 2):** *does this assertion depend on
   state the test does not CONTROL?* A status code, a count, or a "success" against a SHARED,
   rate-limited, or quota-bearing resource is not a fixture value — it is a reading of live
   mutable state. Three `ai_proxy_test.dart` tests asserted a bare `200` from a live chat as one
   shared QA account; they were green for months because the daily cap was broken, and went red
   the moment a migration repaired it. **The tell is an assertion about an outcome that another
   test, another CI run, or a real user could have changed.** The fix is not to loosen it: accept
   both outcomes and pin the CONTRACT of each, which usually adds an assertion (the refusal path
   here had none). ⚠ Paired lens for the diff side: when a change repairs an enforcement, grep the
   test tree for anything exercising the now-enforced path and asserting success — those tests are
   untouched by the diff and invisible to a targeted run.

   **Test-double sub-check (2026-11-14, voice-input B-pass delta round).** When a fake models a PLATFORM rule (a status filter, an event order, an error timing), read BOTH sides of the real rule (here the Android Kotlin that decides what to send AND the Dart that filters it) before judging the fake right, and say which real order each fake path stands for. A fake that over-applies a filter withholds an order the device DOES produce: the first version swallowed every `done` until a final, but Android sends `doneNoResult` for a silent session and Dart delivers it as `done`, so the main silence path was untested while five comments said the device never produces it. Count which tests still reach the production branch the fake gates.
   **Constant-coincidence sub-check (2026-11-07, OI-482 B-pass).** For every number a test pins about OUTPUT (a count, a line limit, a cap), name the fixtures that produce a number and ask whether a WRONG constant in the code would still make the assertion pass because another fixture prints the same figure (`contains('30 lines omitted')` over a whole output, while two fixtures print 30 and 20). Assert it inside the one block that owns it, give the fixtures distinct values, and pin the BOUNDARY the doc states (50, 60 and 61 lines for a "<= 60" rule), not only a value far from it. Mutate the constant (`- 50` to `- 40`, `60` to `20`/`69`) and see which test reddens.
   **Third question, added 2026-09-06 (OI-162 slice 3a) — the one that catches a fix's own
   fallout: *does this change alter the SHAPE of a read or write, and if so, what are the NEW
   outcome states?*** A `count: "exact"` query has two (a number, an error). A value-select has
   THREE — row, error, and `data: null, error: null`, the successful read of an absent row. A
   rule written for two states silently assigns the third to whichever branch reads more
   naturally, and that is usually the strict one. Here a "fail CLOSED on an unreadable counter"
   rule — itself added to satisfy an earlier review round — would have swallowed the absent case
   and refused EVERY first-time free user permanently, because at cutover every user is in the
   empty state. ⚠ **Check the cold-start state first**: a bug that only affects users with no
   rows affects all of them on day one. ⚠ And note the shape of the miss — the mirror did not
   exist in the original design; **the remediation created it**, so "I already checked the
   mirror" was true of the old code and false of the new.
   **Fourth question, added 2026-10-26 (Batch C1 B-pass): do TWIN rows agree?** A per-row picture or identity triage reads each row alone, so two rows that show the same thing can disagree and both pass. G1431 (read, weight-stack assist machine) and G1432 (not read, pull-up bar and a box) shared a machine and an adjacent source id; the second shipped the wrong equipment. For every field that is a fact about the movement (equipment, bilateral, difficulty vocabulary), group rows by picture, adjacent ids and one-word name differences and diff the field inside each group. And recompute every number in the batch's own documents from the files: eight were wrong or ambiguous after the author's self-review (a share quoted against the wrong denominator, a count of slots against a count of rows).
   **Fifth question, added 2026-11-05 (Batch C2a, PR 215 CI): what does a pinned COUNT actually count?** A test that pins a count ("rotation adds or drops nothing", "N slots per day") is only as wide as the stat behind it. `AllocationStats.slotsSeen` counts BUDGETED rows only, so a rotated-in isometric hold (not budgeted) dropped it 9 to 8 on a day whose exercise count did not change; the claim was about all rows, the stat was about some. Passed for months until a library change shifted one pick. For every pinned count in the diff or in a test the diff can reach: name the stat's source line, say what it excludes, and check that the claim in the test's name is about the same set. Pair it with the pool question: a count that falls after a removal needs the POOL measured (here 63 against 65 horizontal-pull rows, not thin) before the cause is named. Also run the guard tests that scan the class of file you touched (`spawn_sites_guard_test`, `*_frozen_reference_test`, sot parity), not only the feature tests: all three CI reds on that PR were of this kind.
   **Redundant-path sub-check (2026-11-18, OI-191 B-pass, P2).** A guard added so something happens on EVERY outcome ("invalidate even when the plan regeneration fails") is invisible to a success-path test when an older success tail already does the same thing: the test stayed green with the new call deleted, and the only pin was a source-order grep that a no-op argument (`(_) {}`) also satisfies. For every "on every outcome" or "even on failure" guard in a diff, name the OLD path that covers the success case, then require a test that takes the FAILURE branch (a bad input that makes the tail not run) and asserts the observable effect. Mutate the call's argument, not its text.
   **Sibling shape — the check that matches ITSELF.** A test or gate that NAMES the thing it
   forbids, then scans a tree containing its own source, always finds itself and can never pass.
   Found 2026-08-29 in a plan whose dead-field scan was widened from `lib/` to `lib/`+`test/` — a
   correct widening that made the file scan its own `const _dead = [...]`. **This repo already has
   an answer, so use it rather than inventing one:** `check_no_deferral_euphemism.dart:105-109`
   exempts a line carrying a `deu-quote` marker, chosen so every exemption stays auditable by
   `grep -rn deu-quote` (three live in CLAUDE.md). Prefer a visible marker to a silent path-skip;
   a skip is invisible the day someone adds a second file that should have been covered.

## 3. Dispatch protocol

When invoked, this skill should:

0. **Refuse to dispatch while the index and the working tree disagree.** Run
   `git status --porcelain | grep -E '^(MM|AM|MD|AD) '` — any hit means a file has edits on
   top of what is staged, and the reviewer reads the STAGED blob while every `Read` and
   `flutter test` the author ran saw the working tree. Stage or discard first, then dispatch.
   Added 2026-09-12 (author side of the 2026-09-11 `regen-wave-unit2` F1, a P0): the fix for
   a sub-defect and its widened test were verified working-tree-only and never `git add`-ed;
   the reviewer caught it by resetting to `git show :<path>` content. Lens 10 is the
   reviewer-side half; this is the check that makes the author's "done" mean the index.
   **Review CI (2026-11-11, catastrophic tier too since 2026-12-27, CLAUDE.md §4.12.8):** the draft is COMMITTED and its full suite
   comes from CI (`sh scripts/land_pr.sh <pr> --ci-only` → `result: ci-green`; its `sweeps:` line says whether
   the plan-generator sweeps ran or were out of scope for the diff) before dispatch, so the reviewer reads
   the committed three-dot diff (`origin/main...HEAD`) of the head that went green; this index check then only
   guards against uncommitted leftovers. Name the file after the reviewed head (`docs/reviews/<sha9>-review.md`) and skip
   steps 1 and 3 below. Only a fix of an open security weakness (`reviewFirst true`) is reviewed STAGED, with its
   pre-review full suite from `sh scripts/run_full_suite.sh`: nothing of it is pushed before the review.
0b. **Refuse to dispatch on a stale base.** After `git fetch origin main`, run
   `git rev-list --left-right --count HEAD...origin/main`; if the right-hand number is non-zero, run
   `git diff --name-status $(git merge-base HEAD origin/main) origin/main` and intersect it with the
   branch's own file list. A file the branch edits that main deleted, renamed or untracked is a certain
   merge conflict, and the reviewers' three-dot diff (`origin/main...HEAD`) is a merge-base diff, so it
   CANNOT show it. Bring the branch up to date FIRST (unpushed branch: rebase; pushed: merge), re-run the
   gate loop, THEN dispatch, and name the reviewed SHA in every brief. Added 2026-10-25
   (`drop-beat-my-coach` B-pass, a P1 found independently by two reviewers): main had made
   `docs/audit/OPEN_INDEX.md` a gitignored local build product while the branch edited it, and the session
   banner "local main is 7 commit(s) behind origin/main" was in the author's context and read as background.
1. Run `git diff --cached --name-only` and `git diff --cached` to assemble the diff. In a branch sync (section 0) review `git diff --cached -- <the graded paths>` only: the rest of the staged diff is main's, already reviewed.
2. Compute blast-radius via `dart run scripts/blast_radius_from_diff.dart`.
3. Generate the staging hash **exactly the way the gate does**, or the file you write
   will not be the one it looks for:
   ```bash
   git diff --cached --ignore-submodules=none -- ':(top)' ':(top,exclude)docs/reviews' ':(top,exclude).claude/skills/code-review/SKILL.md' ':(top,exclude).claude/skills/code-review/tuning-history.md' | git hash-object --stdin
   ```
   then truncate to 12 chars (`--ignore-submodules=none` changes the output only where a `.gitmodules` `ignore` setting would hide a staged gitlink; the gate passes it, since landing C1, so that the hash binds the gitlink). Three details are load-bearing and this step used to document
   only two — corrected 2026-09-14, telegram-admin-bot batch, after a session chased a
   FALSE hash-fixed-point across 3 renames believing SKILL.md's own content moved the
   hash (it does not — `check_code_review_pass_exists.dart`'s real exclusion set already
   dropped SKILL.md too, per the OI-162 slice 4 addendum that `tuning-history.md` documents at length; this step's code block had simply never been updated to
   match):
   - It is git's **sha1 `hash-object`**, not `sha256`.
     `scripts/check_code_review_pass_exists.dart` has always used `git hash-object`, so
     a review named by following the old text could never match. (Found by round-1B
     review of the gate-input-family batch, 2026-07-27.)
   - `docs/reviews/` is **excluded** from the hash (OI-72, same batch). The gate now
     reads the review from the STAGED blob, so the file must be `git add`ed — and
     without the exclusion, staging it would move the hash and rename the very file it
     is meant to satisfy.
   - `.claude/skills/code-review/tuning-history.md` is **excluded too** (2026-09-29,
     context-lean batch): the Tuning history moved there out of SKILL.md, and a legacy
     entry staged in THAT file must not move the hash. Since the merge-conflict-treadmill
     A1 landing the archive is FROZEN and a new review carries its entry inside the review
     file (`docs/reviews/` is already excluded), so the exclusion stays only for a commit
     that still touches the archive. Same reasoning as the next bullet; the command above
     has FOUR pathspecs and the gate uses the same four.
   - `.claude/skills/code-review/SKILL.md` is **also excluded** (OI-162 slice 4
     addendum, 2026-09-11) — a skill-template edit that lands in the SAME commit as a
     new review file would otherwise move the hash exactly the way staging the review
     itself would have, with no clean iterative fix. Use the four-pathspec command
     above, not the older two-pathspec form.
   - **`docs/plan-reviews/` is NOT excluded, and citing this review's filename from
     there is a fourth hash-fixed-point source** (found 2026-09-21,
     `observation-batch-and-digest-redesign` batch, Round 2): the plan-review
     record's `bpass_review:` field must name this file, but staging that
     citation moves the hash the citation names, exactly like staging
     `docs/reviews/` itself would if it weren't excluded. Unlike the review file
     and this SKILL.md, the plan-review record is NOT hash-excluded by design —
     excluding it would let the record's OWN content (branch, verdict,
     review_rounds) go unreviewed as part of "the diff". **Break the cycle by
     landing the plan-review record in its own separate, later commit** (this
     file's own 2026-09-11 "second entry today" precedent, generalized): the
     catastrophic-tier code commit's review file settles to a stable name with
     `docs/plan-reviews/` left OUT of that commit entirely, then the
     plan-review record — citing that now-stable name — lands as its own
     small, typically feature-tier follow-on commit. `check_plan_review_record_exists.dart`
     only requires the record to exist on the branch BY THE MERGE COMMIT
     (keyed on branch name, not staged-diff hash), so this split is always safe.
4. **Dispatch a FRESH Sonnet subagent** via `Agent({subagent_type: 'general-purpose', model: 'sonnet', ...})` with:
   - The diff inline (or list of changed files to Read)
   - The 6 lens prompts
   - Explicit instruction: "find bugs, do not validate; if you find nothing, list what you specifically checked and why each lens returned clean"
   - Output schema (the markdown above)
   - The plan's REJECTED alternatives and the founder's scope decisions, quoted (2026-11-12, OI-479: both false alarms of five re-opened a recorded decision, a read-time clamp that plan-review round 1 rejected and a Home-tip change outside the founder's "only in the chat"). A suggested fix that reverses a recorded decision is a finding against the decision, and must say why it is wrong.
   - An EXHAUSTIVE list of the commands the reviewer may run (read-only `git`, file reads, the named `flutter test` file(s), `dart analyze <staged .dart file>`), stated as exhaustive, plus an explicit ban on `dart run scripts/*`, `scripts/*.sh` and every network tool and database statement (§6: a class such as "gates that only read" is not enforceable by its reader). A lens-6 reviewer NEVER breaks code in a session's worktree (a reviewer's `git checkout --` once wiped uncommitted fixes there): it breaks a copy of its own, or hands over a spec `{"tests": [...], "mutants": [{"name", "file", "from", "to"}]}` that the coordinator runs on GitHub (`sh scripts/remote_mutants.sh <spec.json>`). Run it AFTER the fixes from any earlier reviewer, on the post-fix code.
5. Subagent returns findings — write to `docs/reviews/<staging-hash>-review.md` (including its
   `## Tuning entry` section, §1), then **`git add` it**. An unstaged review no longer satisfies the catastrophic gate: it
   never enters history, so nothing in the commit records that a review happened.
6. Surface the file path in the main conversation; instruct founder to triage.

## 4. Triage workflow

For each finding:
- **accepted** — fix in same batch per `feedback_no_deferrals.md`. Update `status:` field.
- **false_alarm** — annotate `status: false_alarm` with reason. Helps tune the skill via self-evolution.
- **spawn_followup_task** — emit a new task via `TaskCreate`; status becomes `spawned`.

When ALL findings have non-`pending` status, founder sets `verdict: accepted` and the merge can proceed (catastrophic: with `reviewed_commit` in this file and in the Hermes report).

## 5. False-positive tracking (self-evolution)

After each invocation, count `false_alarm` findings as a percentage of total. If > 30% on a single pass, that lens is too noisy. Update the lens prompt OR remove the lens entirely. Document the tuning in the review file's own `## Tuning entry` section (see §1). Do NOT append to `tuning-history.md`: it is frozen (legacy entries only).

## 6. Anti-patterns (DO NOT)

- Pass conversation context to the subagent. It must be FRESH — context-blind reviewers catch what the writer missed.
- Default to "no findings found" when uncertain — force structure ("I checked X with grep Y, returned 0 hits").
- Skip the `verification:` field. Every finding must have a one-line verification command.
- Bundle this with `/hermes-pass`. That's a different skill (per-batch, all 53 lenses, Opus, slower).
- Tell a reviewer it may "run the gates that only read". `scripts/check_*.dart` includes gates that POST SQL to the LIVE project (`check_onconflict_live_arbiter.dart`). Name the exact commands a reviewer may run, and say "no writing statement, even inside BEGIN…ROLLBACK". 2026-10-03: a reviewer swept the glob and the live arbiter ran (rolled back, 0 residue rows).

## 7. Tuning history

Since 2026-10-24 each review carries its OWN `## Tuning entry` section (template in §1). The older
history lives in [`tuning-history.md`](tuning-history.md) (moved out of this file 2026-09-29 to keep
the skill's per-invocation load small), now FROZEN: do not append to it. Read the current entries on
demand with `grep -h -A3 '^## Tuning entry' docs/reviews/*.md | grep '^- \*\*'`, and the legacy ones
by grepping that file for a branch or lens name; do not load either whole. Gate:
`scripts/check_skill_tuning_history.dart`. When a commit is blocked, re-run
`dart run scripts/check_skill_tuning_history.dart` on the staged state to read its message again (the
pre-commit loop prints the output of the first 8 FAILING gates; a passing or SKIPPED gate's output is not shown).
