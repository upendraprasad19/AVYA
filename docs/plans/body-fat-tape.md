# Body fat step B: tape measurements, and where the figure came from

Branch `body-fat-tape`. Founder 2026-12-29 (tape measurements: waist and neck,
hips for women; typing a known figure stays; source and date shown; never derived
from weight) and 2026-12-30 (merge and deploy approved). Step C (the Home
reminder) is a separate plan.

## What the user sees

1. The body-measurements sheet gets a fifth field, **Neck**.
2. After a save, when the day's sheet values plus the latest stored values give
   waist and neck (and hips for a woman), the profile has a height and the sex is
   male or female, and the waist or neck (or hips) was in this save: a dialog
   "Tape estimate: 18% body fat (you have 22%). Use it?" `Use it` / `Not now`.
   Never applied without the tap: the figure changes calorie and protein targets.
3. Edit Profile, under the Body fat field: a `Measure with tape` text button that
   opens the same sheet, and under the field where the figure came from:
   `From a photo estimate, 30 Dec 2026`, `From your tape measurements, …`,
   `Typed by you, …`. Nothing when unknown.
4. Profile tab body stats: the same short source and date under body fat.
5. No PRO gate on any of this.

## Data

- **Neck**: `body_measurements.neck numeric` (migration, additive, nullable).
  `kBodyMeasurementSites` gains `neck` (+ TS twin, spec 20–70 cm, copy); push,
  pull, chat log, AI snapshot and the parity test derive from the list. The two
  prompt lists in `_shared/write_claim_prompt.ts` gain neck (old/new parity
  handling as that file's tests require). Deploy `ai-proxy` and
  `ai-media-proxy`.
- **Source label**: one profile key and column
  `user_profile.body_fat_source text` holding `kind|percent|yyyy-mm-dd`
  (`photo`, `tape`, `typed`; percent with one decimal; IST day). Read through one
  pure function `bodyFatSourceOf(profile)` which returns null unless the stored
  percent equals `body_fat_percent`. So an older app build, a restore or any
  writer that changes the number alone makes the label disappear instead of lie.
  Pushed conditionally like `body_fat_assessed_at` in both push paths; the
  restore merge takes non-null cloud keys already.
- **Writers of the label** (each writes number and label together):
  photo (`saveBodyFatAssessment` updates in `_runBfAssessment`), tape (the new
  dialog, through the same `saveBodyFatAssessment`, which refuses a stale or
  other-account write), typed (Edit Profile `_save` when the field text changed
  and parses). Onboarding's typed figure gets `typed` too.
- `body_fat_assessed_at` keeps its meaning (a photo or tape assessment) and is
  set by photo and tape. A typed figure leaves it alone, as today.

## The estimate (`lib/core/utils/tape_body_fat.dart`, pure)

US Navy, metric (cm):

- men `495 / (1.0324 − 0.19077·log10(waist − neck) + 0.15456·log10(height)) − 450`
- women `495 / (1.29579 − 0.35004·log10(waist + hips − neck) + 0.22100·log10(height)) − 450`

Null when a value is missing or not finite, the log argument is not positive, or
the result is outside 3–60 %. Rounded to a whole number (the method's error is
several points). Sex other than male or female: null, and the sheet says nothing.

Values used: this save's, else the latest stored value of that site no older
than 30 days.

## Tests

Pure: both formulas against hand-worked numbers (man 175/38/85 → 17 %, woman
162/32/72/96 → 27 %), every null case, the label rule. Behavioural: sheet save →
dialog → profile holds percent, label and date, targets recomputed; `Not now`
writes nothing; Edit Profile typed change writes a typed label; photo writes a
photo label. Sync: push sends the label and neck; restore keeps them. Existing
measurement-site parity tests extended.

## Order of going live

Migration, `ai-proxy` and `ai-media-proxy`, merge (web). An old app ignores the
new column and key.

## v2: changes from review 1 (these override the text above)

1. **No re-push of history.** `measurementLegacyPayload` and the fingerprint
   include `neck` only when it is a finite number: a record without neck has the
   bytes it had before. So the kill-switch wire body cannot blank a stored neck.
2. **Targets.** After `Use it`, call `recalculateTargets()` through the app
   container, as Edit Profile does after a change of body fat.
3. **Dialog host.** The sheet captures the navigator's context and the provider
   container BEFORE it pops, then shows the dialog on the navigator. The
   weight-sheet route (which pops itself first) has its own test.
4. **Photo never labelled typed.** In `_save`: if `_bodyFatAssessedAt` differs
   from the seed the label is `photo`, else `typed`.
5. **Prompt.** `icbfLogInstructions` / `mediaIcbfLogInstructions` take an opt-in
   `neck` swap (as `waterSizes`), passed `true` by both proxies; the frozen OFF
   goldens stay. `neck` joins the measurement regex in `plan_change_claim.ts`.
6. **Label rule.** `bodyFatSourceOf` needs: both percents equal at one decimal;
   and for `photo` / `tape` the IST day of `body_fat_assessed_at` equal to the
   label's day. An older app typing the very same number cannot be detected.
7. **Edit Profile.** The source line REPLACES `Last assessed: …`. It is hidden
   while the field holds an unsaved edit. `Measure with tape` is hidden when
   `measurementsEnabledProvider` is off. The estimate uses the STORED height and
   sex. After `Use it` from this screen the field takes the stored value
   (`_showStoredBodyFat`), so SAVE cannot overwrite it.
8. **Three profile push paths** carry the label, each conditional:
   `sync_profile.dart`, `sync_service.dart`, `onboarding_provider.dart`.
9. **Healer.** `BodyFatDefaultHealer` leaves an 18.0 that has a valid label.
10. **Artifacts.** `live_schema_columns.json`, `applied_migrations.json`,
    `sot_registry.yaml`, `naming_conventions.md`, rule-topic `paths:`, the
    four-site regexes in `body_measurement_sites_derivation_test.dart`, card
    and sheet tests.
11. **Accepted.** A tape figure moves `body_fat_assessed_at`, so an older photo
    answer that was lost is not recovered over it (the newer figure wins). An
    older app given the new prompt ignores a `neck` tag.
12. **Dialog copy.** With no current figure: "Tape estimate: 18% body fat. Use
    it?". No dialog when the estimate equals the current figure to the whole
    number AND the label already says tape for today.

## v3: changes from review 2 (these override v2 and the text above)

13. **After `Use it`** (replaces item 2): when `saveBodyFatAssessment` returns
    true, `recalculateTargets()`, then
    `invalidateProfileDerivedSurfaces(container.invalidate, source:
    'tape_body_fat')`, then `pushSnapshot`, as Edit Profile does. When it
    returns false, say the newer value was kept and recalculate nothing.
14. **Edit Profile learns the answer.** `BodyMeasurementsSheet.show` takes
    `onBodyFatApplied`, called after the dialog's `Use it` has been stored;
    Edit Profile calls `_showStoredBodyFat` from it when mounted, which also
    replaces an unsaved typed edit of that field (the user just chose the tape
    figure). Test: unsaved edit, Measure, `Use it`, SAVE keeps the tape figure.
15. **The label's day.** Photo and tape build the label from the parsed
    `assessed_at` (in `_runBfAssessment`'s updates and in `_save`), never from
    "now"; tape writes `DateTime.now().toUtc().toIso8601String()`. A test each.
16. **Photo versus typed in `_save`** (replaces item 4): `photo` only when
    `_bodyFatAssessedAt` differs from the seed AND the parsed field equals the
    photo's own midpoint (kept in state). Otherwise `typed`, and the pending
    `body_fat_assessed_at` is not written.

## v4: adults only (founder, 2026-12-30)

17. No estimate is offered to a user under 18 or with no usable date of birth
    (`ageYearsOn`), as for the photo estimate. The measurements themselves are
    saved as before.
