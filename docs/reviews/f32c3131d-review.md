---
reviewed_at: 2026-12-30T12:00:00+05:30
staged_against: f32c3131d7065348c05f9739b18561335d469301
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, claim_vs_code_truth, test_green_without_fix]
findings_count: 4
verdict: accepted
---

# Code Review - f32c3131d

## Finding 1 - P2 - claim_vs_code_truth
- **file:line:** lib/core/copy/pro_benefits.dart:16 (`coachMedia = 'Photos and videos in the coach chat'`)
- **claim:** The plan's own rule is "a line stands only while code makes it true". Photos are gated (`media_picker.dart:159`, `featurePhotoAnalysis`). Videos are not: `lib/features/ai_coach/CLAUDE.md` says there is NO video uploader and `media_picker.dart` always sends `mediaType: 'image'`. The paywall therefore promises a benefit no screen offers. `pro_benefits_test.dart:22` maps the line to `media_picker.dart` / `featurePhotoAnalysis` and so proves only the photo half.
- **verification:** `grep -n "video\|mediaType" lib/features/ai_coach/screens/ai_coach/media_picker.dart`; read `test/contracts/pro_benefits_test.dart` line 22.
- **suggested-fix:** word it `Photos in the coach chat` (or `Photo analysis in the coach chat`).
- **status:** fixed: "Photos in the coach chat"

## Finding 2 - P3 - plan_vs_code (phase sheet pitch)
- **file:line:** lib/core/copy/pro_benefits.dart:55-61 (`phasePitch`)
- **claim:** The plan (section "A true PRO list") says the phase sheet draws "new plans, Progress Review, weekly report, coach messages, suggestions". The code draws `newPlans, coachChangesPlan, progressReview, weeklyReport, coachMessages`: `suggestions` is replaced by `coachChangesPlan`. Either the plan or the code is stale. The review record says the plan converged on text that the code does not follow.
- **verification:** compare `docs/plans/2026-12-30-free-template-limit.md` with `phasePitch`.
- **suggested-fix:** make the plan match the code (the code's list is true and tested), or swap the line back.
- **status:** fixed in the plan: the code's five lines are the true ones

## Finding 3 - P3 - guard_without_its_mirror (fail-open count on a signed-out window)
- **file:line:** lib/features/train/services/template_limit_gate.dart:15 with lib/features/train/providers/train_provider.dart:3573
- **claim:** `mayCreateTemplate` counts `templatesProvider`. With token `'<anon>'` that provider returns `[]`, so the count is 0 and the gate answers true. The window is the sign-out/account-swap gap; the SAVE writes through a writer that is owner-checked elsewhere, so it is not reachable as a bypass in normal use. Likewise a free account on a new phone saving before the first restore finishes sees a short list (the restore tick, d4b7e2, fixes the list only after the restore ends). The plan states "two saves at the same instant could reach 8: harmless"; these two cases are the same class and are not written down.
- **verification:** read both files; no test covers `<anon>` or a save before the restore tick.
- **suggested-fix:** none needed for the limit itself (client-side by choice); add one sentence to the plan/diagnose-doc naming the two windows as accepted.
- **status:** accepted; both windows are written into the plan

## Finding 4 - P3 - test_green_without_fix
- **file:line:** test/features/train/free_template_limit_behavioral_test.dart (test 'SAVE: free at six, PRO at seven, an edit at nine')
- **claim:** The edit case uses `editing: 'tmpl_0'` with `_Gate(false)` and 9 held, and asserts nothing was refused. It would stay green if the `_editingTemplateId != null ||` short-circuit at `template_builder_screen.dart:430` were replaced by a gate that skips only the PAYWALL for edits but still counted them, because `gate.asked` is only checked as empty. It does check `gate.asked` isEmpty, so this is sound; the weak spot is the door test for PRO that lapsed (more than 7 held, free, edit/schedule/delete stay open): delete and SCHEDULE are not exercised at 9, only EDIT-save. The "existing ones are never removed, deleting frees a place" rule has no test that a delete at 7 reopens the door.
- **verification:** grep the test file for `deleteTemplate`; none.
- **suggested-fix:** add one test: hold 7, delete one through `TemplatesNotifier.deleteTemplate`, tap the door, expect the builder.
- **status:** fixed: 'deleting one of seven frees a place', red without the list's refresh in deleteTemplate

## Checked and found sound
- Every creation path: builder (doors + SAVE), coach `createCustomTemplate` (server `tier: "pro"` at `_shared/tools/plan/createCustomTemplate.ts:94`), sync restore (writes the box directly, correctly not limited), edit (exempt). Deleted templates are removed from Hive (`workout_write_service.dart:2064`), so the count is the list the user sees; there is no hidden/system template type in `TemplatesNotifier`.
- `_isSaving` is set before the await, so one tap is one save; it is reset when refused.
- Free tap while PRO status loads: `gateAndVerify` uses local `isPro()` first; a lapsed local state routes to the paywall; the feature is not in `_highValueFeatures`, so no network wait.
- No-sale builds: `PurchaseCopy.templateLimit(purchaseUi: _sells)` drops the PRO words; tested.
- Removed paywall cases 'Deep Analysis' and 'Voice Notes' have no remaining caller in `lib/` or `test/`.

## Founder triage notes
Triaged by the coordinator session under the standing authorisation, 2026-12-30: 1, 2 and 4 fixed, 3 accepted and written
down. After the fix: 15 tests green, one break red.

## Tuning entry
- **2026-12-30** - blast-radius account - 4 findings; 0 false_alarm; tuning: none.
