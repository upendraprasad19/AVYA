# Seven templates for free, and a PRO list that is true

Unit B of `2026-12-30-ai-stops-after-week-four.md`. Founder, 2026-12-30: a free user can keep 7
templates, PRO has no limit. Client only. Inline. Version 2, after review round 1.

## The limit

- `AppConstants.freeTemplateLimit = 7`; feature key `featureTemplatesPro = 'templates_unlimited'` in
  `allProFeatures` (local PRO check: it costs no server money).
- **One place: the Template Builder.** The coach's `createCustomTemplate` is `tier: "pro"`
  (`_shared/tools/plan/createCustomTemplate.ts:94`), so a free user is never offered it. The coach
  path, the manual and the server stay as they are; a note at `WorkoutRepository.createTemplate`
  says why it has no limit.
- Held = `ref.read(templatesProvider).length`, the list the Train tab shows, so the number the user
  sees and the number counted are one. No second count.
- Two moments, one function `mayCreateTemplate(context, ref)`:
  1. **Opening** the builder for a new template: the three doors `templates_section.dart:18`, `:27`
     and `plan_expired_card.dart:119`. So nobody builds a workout that cannot be kept.
  2. **Saving** a new one, `_saveTemplate` with `_editingTemplateId == null`, before `_isSaving`. The
     draft stays on screen.
- Under the limit: true. At it: `gateAndVerify(featureTemplatesPro)`; PRO goes on; free gets
  `PaywallSheet`, label "More Templates", subtitle "Free keeps 7 templates. Delete one to make room,
  or go PRO for as many as you like." In a build that sells nothing the subtitle ends after "room."
  and the neutral body follows.
- More than 7 already (PRO ended, a restore): all stay, open, can be scheduled, edited and deleted.
- Client-side by choice: a server refusal would break the sync of a lapsed PRO's own rows. Two saves
  at the same instant could reach 8: harmless.

## A true PRO list

`_proBenefits` (`paywall_sheet.dart`) and `_bullets` (`paywall_sheet_phase_variant.dart`) become one
list, `lib/core/copy/pro_benefits.dart`; both sheets and the Play and neutral bodies draw it.

Dropped, free or not existing: Reasoning tab, PRO tips on every exercise, diet plan PDF, adjustable
portions, voice notes, "Gemini Pro reasoning", "Adaptive plans from your biometrics" (its key has no
gate and no code path), "Photo transformation timeline".

| Line | What makes it true |
|---|---|
| New plans after week 4, for every phase | `featurePhases2To12` |
| 20 coach messages a day, not 7 | `proAiMessagesPerDay`, `freeAiMessagesPerDay` |
| Photos and videos in the coach chat | `featurePhotoAnalysis` |
| 10 meal scans and 10 cart scans a day, not 3 and 1 | the four scan constants |
| Weekly AI nutrition report | `featureWeeklyAiReport` (words kept: a test and the screen use them) |
| A written Progress Review every month | free gets one, once |
| Suggestions from your own logs for food, calories and training | `featureWeeklyCheck` (free sees the first) |
| As many templates as you like | `featureTemplatesPro` |
| Progress photos with no weekly limit and 3 body fat estimates a day | `featureProgressPhotos` |
| 3 day swaps a week, not 1 | `DaySwapAllowance` |
| Low carb and keto targets, and supplements in your diet plan | `featureDietStrategy`, `featureDietSupplements` |
| Protein and plateau alerts, and a morning message about your day | `NotificationPrefsRepository.proOnlyKeys`, morning-alert's PRO branch |
| 21 protected sick days in 90, not 7 | `kSickProtectedPro` |

Numbers are read from their constants. Most important first; the sheet scrolls as today.

Also: `settings_screen.dart:329` shows "30-DAY COACH TRIAL" to a free user today; it becomes
`${freeAiMessagesPerDay} COACH MESSAGES A DAY`. The subtitle cases 'Deep Analysis' and 'Voice Notes'
go: nobody opens the sheet with them. When the AI stop is switched on, the lines with "not 7" and "not
3 and 1", and this row, change with it (plan of unit D).

## Tests

- `free_template_limit_behavioral_test.dart`: 6 held opens and saves; 7 held is refused at each of
  the three doors and at SAVE, the draft stays; PRO at 7 saves; edit at 9 saves; delete, then save;
  the words with and without a purchase UI.
- `pro_benefits_test.dart`: each line's constant changes its text; every key named above has a gate
  site; none of the dropped words in either sheet; both show the one list; Settings row.
- Each guard broken once. Existing pins to update, never loosen: `telegram_surface_removed_test`
  (its count of labels), `paywall_feature_label_test`, `voice_is_free_test`, the paywall body tests,
  `business-rules.md`, `subscription.md`.
