# Body fat step C: the Home reminder

Branch `body-fat-reminder` (cut from main after step B merges). Founder
2026-12-29/30: a free account gets ONE photo estimate, offered at the end of
week 4 (usable earlier); after that, on hold weeks, tape measurements. PRO: up
to 3 photo estimates a day, the app asks once a month. Every ask is skippable.

## What the user sees

One card on Home, in one of three forms, or nothing:

| form | who | when | tap opens |
|---|---|---|---|
| freePhoto | not PRO, free estimate not used | 25 days or more after onboarding | Edit Profile (`/profile/edit`), where the AI estimate button is |
| freeTape | not PRO, free estimate used | 28 days or more after onboarding, measurements switch ON | the measurements sheet (step B then offers the estimate) |
| proPhoto | PRO | 7 days or more after onboarding | Edit Profile |

In every form: only when the stored figure is at least 30 days old or there is
none. The figure's day is `bodyFatSourceOf(profile)?.date`, else the IST day of
`body_fat_assessed_at`, else none. A figure with a day in the future counts as
none. "Free estimate used" is `UserRepository.freeBodyFatEstimateUsed` OR a
stored `photo` source.

The card has a close X. Closing quiets ALL three forms for 30 days.

Never two asks for the same job: `freeTape` shows nothing while the
measurements banner (`measurementPromptProvider != none`) is showing, because
that banner already opens the same sheet.

Copy (lib/core/copy/body_fat_prompt_copy.dart, Wardroom tone, no price and no
upgrade wording):
- freePhoto: "Four weeks in. Your one free body fat estimate is ready."
- freeTape: "Body fat check: take your waist and neck with a tape."
- proPhoto: "Monthly body fat check. One photo."
- dismiss semantics label: "Dismiss"

## Code

- `lib/features/profile/services/body_fat_prompt_rules.dart`: pure
  `bodyFatPromptFor({isPro, freeUsed, onboardedIst, figureIst, dismissedIst,
  todayIst, measurementsOn, measurementBannerShowing})` returning
  `BodyFatPrompt {none, freePhoto, freeTape, proPhoto}`; day parsing by
  `parseIstKeyStrict`.
- `lib/features/profile/providers/body_fat_prompt_provider.dart`: a Notifier
  shaped like `measurementPromptProvider` (anonymous token first, total
  `build()`), watching `userProfileProvider`, `subscriptionInfoProvider`,
  `measurementsEnabledProvider`, `measurementPromptProvider`; `dismiss()`
  writes `body_fat_prompt_dismissed_at` (IST day) through `MigratedKey`, only
  with a Hive owner.
- The key joins `UserConfigMigrator.userScopedKeys` and whatever clears the
  measurement prompt keys at sign-out.
- `lib/features/home/widgets/body_fat_prompt_slot.dart` (slot + banner), placed
  in `home_screen.dart` right after `MeasurementDueSlot`.
- Day rollover and restore tick refresh it the way the measurements prompt is
  refreshed.

## Not in scope

No push notification, no server change, no new cloud column, no gate. No flag:
the card is additive and closable.

## Tests

Pure table over every row and boundary (24/25, 27/28, 6/7 days after
onboarding; figure 29/30 days; dismissal 29/30; future dates; PRO versus free;
banner showing). Provider: anonymous token is silent; dismiss persists and
silences. Widget: the card shows, tap opens the right thing, X removes it.
Sign-out clears the key.

## v2: changes from review 1 (these override the text above)

1. **"Free used" survives sign-out and a new phone.** For a signed-in, non-PRO
   account whose local flag is not set, a repository method reads the user's own
   `body_fat_scans.free_used_at` (RLS select policy, migration 237; no server
   change). `true` is remembered with `rememberFreeBodyFatEstimateUsed`. While
   the answer is unknown (loading, offline, error) NEITHER free form shows. PRO
   never asks. A missing row means unused.
2. **Never offer what the server refuses.** `freePhoto` needs
   `ageYearsOn(profile['date_of_birth'], now) >= 18` (`lib/core/utils/age_years.dart`);
   a minor or a missing date of birth gets no free photo card (the tape card
   still applies once the free estimate is used). PRO is not age-limited by the
   server, so `proPhoto` is not either.
3. **Refresh.** Edit Profile invalidates the prompt provider where it records
   the free estimate as used; `day_rollover_service.dart` invalidates it next to
   `bodyMeasurementsProvider` and Test I's sibling in
   `day_rollover_provider_invalidation_behavioral_test` covers it.
4. **Closing the measurements banner does not reveal the same ask.** `freeTape`
   is also quiet while `body_measurement_prompt_dismissed_at` is within 30 days
   or `body_measurement_prompt_baseline_skipped_at` within 30 days.
5. **A typed figure does not delay the photo offer.** For `freePhoto`, only a
   `photo` or `tape` figure counts as recent (a typed one, including the one
   onboarding stores, does not). `freeTape` and `proPhoto` count every source.
6. No extra sign-out code: the dismissal key goes with `userBox`.

## v3: changes from review 2 (these override v2 and the text above)

7. **The server answer has one home.** A separate async provider,
   `freeBodyFatStateProvider`, watches `authUserIdTokenProvider` (anonymous:
   unknown) and `subscriptionInfoProvider` (PRO: it does not query at all). It
   captures `HiveUserSession.currentOwnerFullId` before the query and returns
   unknown when the owner changed. A local flag already set answers "used"
   without a query. It reads `free_used_at, free_attempts` of the user's own row
   through a `UserRepository` method. Only "used" is ever persisted (and only
   for the captured owner); "unused" and errors are never stored. The prompt
   provider is a plain synchronous Notifier that watches it and treats loading
   or error as unknown (neither free form shows).
8. **It is re-read**: invalidated by the day rollover (with the prompt
   provider), by the Home restore tick and by Home's pull-to-refresh. Edit
   Profile invalidates it through the `ProviderContainer` it captured, never
   through `ref` (the screen may be closed when the answer lands).
9. **`free_attempts >= 15`** (the reserve function refuses `too_many` for good,
   migrations 237 / 238) hides `freePhoto`; the free state is then "no photo
   left", which counts as used for `freeTape` too.
10. **Tests add:** unknown and error show neither free card; an account switch
    during the read writes nothing to the next account; a failed read is read
    again after invalidation; PRO never queries; the attempts cap.

## v4: changes from review 3 (these override everything above)

11. **A stored `photo` source does NOT mean "free used"** (the OR in "Code" and
    in the form table is removed). A PRO photo stores that source without
    spending the free estimate, so a lapsed PRO account still has it. "Used" is
    only the local flag or a non-null `free_used_at`.
12. **The attempts cap is its own state, never persisted.** `free_attempts >=
    15` with no `free_used_at` means "no photo left": it hides `freePhoto` and
    allows `freeTape`, and writes nothing, so Edit Profile never says the free
    estimate was used. Only a non-null `free_used_at` is remembered.

## v5: from the code review (these override everything above)

13. The server answer carries whose it is; a value kept while the next
    account's read runs is ignored.
14. The tape card needs a sex of male or female and a height, names hips for a
    woman, and is quiet while every size the formula needs was measured in the
    last 30 days, or while the measurement history cannot be read.
15. Five tries on one IST day (`attempt_day`, `attempts`): nothing that day.
16. **A minor, or a missing date of birth, gets no body fat card**, and so
    never reaches the tape card from the free side (the photo is refused to
    them). This replaces the sentence in v2 item 2 that said otherwise.
