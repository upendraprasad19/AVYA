/// Single source of truth for literal Wardroom-handoff copy strings.
///
/// Every eyebrow, hero title, CTA, chip label, empty state, and
/// microcopy phrase from
/// `Knowledgebase/Avya App redesign/design_handoff_wardroom/src/screens/*.jsx`
/// is mirrored here verbatim. Screens import from this file only; never
/// hardcode handoff copy in widgets.
///
/// Editing a string here is a one-file deploy to every screen using it.
/// QA can diff this file against the handoff jsx to audit copy drift.
///
/// Organised per screen in the order they appear in the handoff.
class WardroomCopy {
  WardroomCopy._();

  // ── DAILY (Home) ───────────────────────────────────────────────────────
  /// Header eyebrow above the display name.
  static const dailyWelcomeEyebrow = 'WELCOME BACK,';

  /// Streak warning banner — `{N}` replaced with streak day count.
  static const dailyStreakAtRiskTitle = '{n}-day streak at risk';

  /// Streak warning banner meta line — `{hours}` and `{freezes}` filled
  /// at render time.
  static const dailyStreakAtRiskMeta =
      '{hours}H LEFT · {freezes} FREEZE AVAILABLE';

  /// Streak warning banner CTA.
  static const dailyStreakAtRiskCta = 'Train Now';

  /// Section eyebrow above the workout + macros grid.
  static const dailyTodayEyebrow = 'TODAY';

  /// Hero workout card meta above the title.
  static const dailyWorkoutMetaTemplate = '{workout} · {mode}';

  /// Hero workout card CTA.
  static const dailyStartCta = '▸ Start';

  /// Right column stat tile labels.
  static const dailyFuelLabel = 'FUEL';
  static const dailyProteinLabel = 'PROTEIN';
  static const dailyStepsLabel = 'STEPS';

  /// Quick action labels.
  static const dailyQuickWorkout = 'WORKOUT';
  static const dailyQuickMeals = 'MEALS';
  static const dailyQuickWater = 'WATER';
  static const dailyQuickWeight = 'WEIGHT';

  /// AI Coach insights eyebrow — leading green dot rendered by widget.
  static const dailyCoachInsightsEyebrow = 'AI COACH · INSIGHTS';

  /// Inline "QUICK WINS" nested inset label.
  static const dailyQuickWinsLabel = 'QUICK WINS';

  /// Weight trend section eyebrow.
  static const dailyWeightTrendEyebrow = 'WEIGHT TREND';

  /// Weight trend period tabs (left-to-right, first active).
  static const dailyWeightTrendPeriods = ['7D', '30D', '3M', '1Y', 'ALL'];

  /// Personal records eyebrow.
  static const dailyPrsEyebrow = 'PERSONAL RECORDS';

  /// Recent logs eyebrow.
  static const dailyRecentLogsEyebrow = 'RECENT LOGS';

  /// Daily quote attribution prefix (the quote itself is data-driven).
  static const dailyQuoteAttributionPrefix = '— ';

  // ── TRAIN (Workout Plan) ───────────────────────────────────────────────
  /// Plan header eyebrow template.
  static const trainPhaseEyebrowTemplate = 'PHASE {n} · {name}';

  /// Plan header title template.
  static const trainWeekTitleTemplate = 'Week {n} of {total}';

  /// Plan header subtitle template.
  static const trainWeekSubtitleTemplate = '{done}/{total} done';

  /// TalkBack label of the trophy on a logged exercise row (OI-371).
  static const personalRecordSemantics = 'Personal record';

  /// Today's Workout CTA.
  static const trainStartWorkoutCta = '▸ START WORKOUT →';

  /// Week selector chip template (short form).
  static const trainWeekChipTemplate = 'W{n}';

  /// Day row status chips.
  static const trainDayDoneChip = '✓ DONE';
  static const trainDayTodayChip = '● TODAY';
  static const trainDayRestLabel = 'Rest';

  /// Phase unlock callout.
  static const trainPhaseUnlockSealLabel = 'PHASE {n}';
  static const trainPhaseUnlockSealDate = 'UNLOCK';
  static const trainPhaseUnlockTitleTemplate = 'Phase {n} unlocks in {days} days';
  static const trainPhaseUnlockMeta =
      'CAPACITY · 6 WEEKS · RECALIBRATE AVAILABLE';

  /// PR grid eyebrow.
  static const trainPrsEyebrow = 'YOUR PRs';

  /// PR tile labels.
  static const trainPrTotalVolume = 'TOTAL VOLUME';
  static const trainPrWorkouts = 'WORKOUTS';
  static const trainPrStreak = 'STREAK';
  static const trainPrAvgSession = 'AVG SESSION';

  /// Templates section eyebrow.
  static const trainTemplatesEyebrow = 'MY TEMPLATES';

  /// Create custom exercise CTA.
  static const trainCreateCustomCta = '+ Create custom exercise';

  // ── ACTIVE WORKOUT ─────────────────────────────────────────────────────
  /// End-session button label.
  static const activeEndLabel = 'END ×';

  /// Session header template.
  static const activeSessionTemplate = 'SESSION · {name}';

  /// Notes right button label.
  static const activeNotesLabel = 'NOTES';

  /// Exercise header template (1-based).
  static const activeExerciseHeaderTemplate = 'EXERCISE {n} / {total} · {muscle}';

  /// Weight / reps column labels.
  static const activeWeightLabel = 'WEIGHT · KG';
  static const activeRepsLabel = 'REPS';

  /// Sticky bottom rest label.
  static const activeRestLabel = 'REST';

  /// Sticky bottom log-set CTA.
  static const activeLogSetCta = 'LOG SET ✓';

  // The unfinished workout on Home (founder 2026-12-27;
  // docs/superpowers/specs/2026-12-27-workout-draft-resume-design.md).
  static const unfinishedTitle = 'UNFINISHED WORKOUT';
  static const unfinishedLineTemplate = '{workout} · {sets} logged';
  static const unfinishedResume = 'RESUME';
  static const unfinishedDiscard = 'DISCARD';
  static const unfinishedKeep = 'KEEP';
  static const unfinishedDiscardTitle = 'Discard this workout?';
  static const unfinishedDiscardBody = 'Your logged sets will be lost.';
  static const missedWorkoutTitle = 'WORKOUT MISSED';
  static const missedWorkoutTemplate =
      "{day}'s workout wasn't completed, so it wasn't saved.";

  // One LOG per exercise (flag `enable_log_exercise_button`, founder-approved
  // copy 2026-10-18; docs/plans/active-workout-log-exercise.md §5).
  /// LOG button, plural — `{n}` = unchecked working sets.
  static const activeLogSetsCtaTemplate = 'LOG {n} SETS ✓';

  /// LOG button, singular.
  static const activeLogOneSetCta = 'LOG 1 SET ✓';

  /// LOG button when every unchecked set is a warm-up set.
  static const activeLogCta = 'LOG ✓';

  /// The LOG area once every set of the exercise is logged. Tapping it
  /// RE-OPENS the exercise (flip batch, founder "amend log" 2026-10-20).
  static const activeLoggedLabel = 'LOGGED ✓';

  /// Subline under LOGGED when tapping re-opens (not in review mode).
  static const activeReopenSubline = 'TAP TO RE-OPEN';

  /// TalkBack: the LOGGED button's label and its tap action's hint.
  static const activeLoggedSemantics = 'Logged';
  static const activeReopenHint = 'Re-open';

  /// Coach workout parity 1c (OI-491, founder-approved 2026-11-10): an
  /// exercise the coach already logged in chat opens DONE in Active Workout
  /// with this label (button and eyebrow), and TalkBack reads the semantics.
  static const activeLoggedInChatLabel = 'LOGGED IN CHAT';
  static const activeLoggedInChatSemantics = 'Logged in chat';

  /// Founder F2 (2026-11-11): the text action on a re-opened chat exercise
  /// that puts it back to DONE while no new set is checked.
  static const activeKeepLoggedInChat = 'KEEP AS LOGGED';

  /// TalkBack announcement after a RE-OPEN.
  static const activeReopenedAnnouncementTemplate = '{exercise} re-opened';

  // Card header ⇄ swap / ⇅ move (founder-approved 2026-10-21;
  // docs/plans/active-workout-swap-move.md). TalkBack labels + tooltips.
  static const activeSwapExerciseLabel = 'Swap exercise';
  static const activeMoveExerciseLabel = 'Move exercise';

  /// Move mode: the tag on the exercise being moved, and on each target card.
  static const activeMovingTag = 'MOVING';
  static const activeMoveHereUp = '↑ MOVE HERE';
  static const activeMoveHereDown = '↓ MOVE HERE';

  /// Move mode bar above the list — `{exercise}` = the one being moved.
  static const activeMoveBarTemplate = 'Tap where {exercise} goes';
  static const activeMoveCancel = 'Cancel';

  /// After a move — `{exercise}`, `{n}` = its new 1-based position.
  static const activeMovedTemplate = 'Moved “{exercise}” to position {n}';
  static const activeUndo = 'UNDO';

  /// OI-358: a picker row whose exercise is already there, and the refusal on a
  /// path no row controls — `{exercise}` = its name.
  static const activeAlreadyInWorkoutTag = 'ALREADY IN WORKOUT';
  static const activeAlreadyInWorkoutTemplate =
      '“{exercise}” is already in this workout.';
  static const templateAlreadyAddedTag = 'ALREADY IN TEMPLATE';
  static const templateAlreadyAddedTemplate =
      '“{exercise}” is already in this template.';

  /// A new custom exercise whose name the exercise list already holds (the list's own
  /// name, one of its older names, or one of the user's own exercises): refused where it is
  /// created, so no second exercise shares the first one's name and history. Every list shows
  /// every exercise, so searching the name always finds it.
  static const customExerciseNameTakenTemplate =
      '“{exercise}” is already in the exercise list. Search its name to add it.';

  /// Delete a custom exercise (plan `docs/plans/custom-exercise-delete.md`, section 4).
  static const customExerciseDeleteButton = 'DELETE EXERCISE';
  static const customExerciseDeleteTitleTemplate = 'Delete {exercise}?';
  static const customExerciseDeleteBody =
      'Templates and planned days that use it keep it. Past workouts are unchanged. '
      'You can create it again later.';
  static const customExerciseDeleteCancel = 'CANCEL';
  static const customExerciseDeleteConfirm = 'DELETE';
  static const customExerciseApprovedLine =
      'Approved for the community. It cannot be deleted.';
  static const customExerciseGoneLine = 'This exercise was deleted.';
  static const customExerciseUpdateFailed =
      'Could not update exercise. Try again.';
  static const customExerciseDeleteFailed =
      'Could not delete exercise. Try again.';

  /// First-use hint for the two icons (shown once per account).
  static const activeSwapMoveHintTitle = 'On every exercise';
  static const activeSwapMoveHintSwap = 'Swap — use a different exercise';
  static const activeSwapMoveHintMove = "Move — change its place in today's order";
  static const activeSwapMoveHintDismiss = 'Got it';

  /// Subline under the LOG button — `{kg}` = projected volume.
  static const activeLiftedSublineTemplate = '{kg} KG LIFTED';

  /// Subline while set 1's weight is still app-filled (founder copy 2026-10-20).
  static const activePrefilledSublineTemplate = '{kg} KG · PREFILLED';

  /// TalkBack hint on a faded (app-filled, untouched) field.
  static const activePrefilledHint = 'Prefilled value';

  /// TalkBack label of a logged set's tick (LOG mode), `{n}` = set number. A
  /// logged warm-up says so, because its tick replaces the visible `W`.
  static const activeSetLoggedLabelTemplate = 'Set {n}, logged';
  static const activeWarmUpSetLoggedLabelTemplate = 'Warm-up set {n}, logged';

  /// The header tile of the focused card (M2b): the chip over the animation and
  /// the TalkBack label of the whole tile, `{name}` = the exercise.
  static const activeEnlargeChip = 'ENLARGE';
  static const activeEnlargeLabelTemplate = 'Enlarge {name}';

  /// The logging viewer (M2b Part B): the back control (shown text, and the
  /// TalkBack label, which reads as a sentence) and the four coaching sections
  /// that moved in from the FORM & CUES panel.
  static const activeViewerBackLabel = 'BACK TO WORKOUT';
  static const activeViewerBackSemantics = 'Back to workout';
  static const activeViewerFormTitle = 'FORM';
  static const activeViewerMistakesTitle = 'COMMON MISTAKES';
  static const activeViewerBreathingTitle = 'BREATHING';
  static const activeViewerWarmupTitle = 'WARM-UP';

  /// Blocked LOG button: a required field is empty.
  static const activeBlockedAddWeight = 'Add weight';
  static const activeBlockedAddReps = 'Add reps';
  static const activeBlockedAddTime = 'Add time';
  static const activeBlockedAddDistance = 'Add distance';

  /// Blocked LOG button: a value is present but invalid (e.g. reps above 60).
  static const activeBlockedFixWeight = 'Fix weight';
  static const activeBlockedFixReps = 'Fix reps';
  static const activeBlockedFixTime = 'Fix time';
  static const activeBlockedFixDistance = 'Fix distance';

  // Batch 2 (OI-356, founder-approved copy 2026-10-18;
  // docs/plans/log-exercise-batch2.md §5.4). Toast after LOG:
  // `{exercise} logged · {n} sets · {kg} KG`, built from these pieces.
  static const activeLogToastLoggedTemplate = '{exercise} logged';
  static const activeLogToastSetsTemplate = '{n} sets';
  static const activeLogToastOneSet = '1 set';
  static const activeLogToastKgTemplate = '{kg} KG';
  static const activeLogToastSeparator = ' · ';

  /// The toast's action: reverts the sets that LOG just checked.
  static const activeLogUndo = 'UNDO';

  /// Above the gold FINISH WORKOUT once every exercise is logged.
  static const activeAllExercisesLogged = 'All exercises logged.';

  // Finish panel (founder 2026-12-27;
  // docs/superpowers/specs/2026-12-27-workout-finish-panel-design.md). It opens
  // under the list once every exercise is logged; NOT YET leaves the fixed
  // FINISH button.
  static const activeFinishPanelTitle = 'All sets logged.';
  static const activeFinishPanelComplete = 'COMPLETE WORKOUT';
  static const activeFinishPanelNotYet = 'NOT YET';
  static const activeFinishButton = '✓ FINISH WORKOUT';
  static const activeAddExercise = '+ ADD EXERCISE';

  // Flip batch (docs/plans/log-exercise-flip.md §3, §3b): the FINISH dialog in
  // LOG mode. `{names}` = up to five names joined with `, ` then ` +N more`.
  static const activeFinishCountTemplate = '{saved}/{total} sets logged';
  static const activeFinishReopenedTemplate =
      'Re-opened, not logged again. Not saved: {names}';
  static const activeFinishTypedTemplate =
      'Typed, not logged. Not saved: {names}';
  static const activeFinishSkippedTemplate = 'Nothing to save for: {names}';
  static const activeFinishPartialTemplate = 'Partly logged: {items}';
  static const activeFinishPartialItemTemplate = '{name} {saved}/{working}';
  static const activeFinishMoreTemplate = ' +{n} more';

  /// OI-361 (both flag paths): COMPLETE is disabled when nothing would be saved.
  /// Names warm-ups: an all-warm-up session reads "0/N" (flip R7-04).
  static const activeFinishZeroSetBlocked =
      "No working sets logged (warm-ups don't count). Log one to complete, or cancel the workout.";

  /// Coach workout parity 1c, founder F3 (2026-11-11): FINISH on a day where
  /// EVERY exercise is already logged in chat (COMPLETE stays disabled).
  static const activeFinishAllLoggedInChat =
      'Everything today is already logged in chat. Re-open an exercise to add sets, or cancel the workout.';

  /// Coach workout parity 1c, founder F4 (2026-11-11): FINISH on a MIXED day
  /// (some exercise has a chat log, not all are chat-done, nothing new saved).
  static const activeFinishNoNewSets =
      "No new sets logged this session (warm-ups don't count). Log one to complete, or cancel the workout.";

  /// OI-361: the chat workout card's CONFIRM is disabled when no exercise has a
  /// set to write.
  static const coachDraftNoSets =
      'No sets to log. Tell the coach your sets, or discard.';

  // Chat workout card saved / partial / held states (founder-approved
  // 2026-10-21; docs/plans/train-coach-log-refresh.md). `{saved}` / `{names}`
  // are comma-joined exercise names, at most five then [activeFinishMoreTemplate].
  static const coachWorkoutLoggedHeader = 'Workout logged';
  static const coachWorkoutLogged = 'WORKOUT LOGGED';
  static const coachWorkoutLogPartialTemplate =
      'Partly logged: {saved}. Not saved: {names}. Fix the sets or tap CONFIRM to retry.';
  static const coachWorkoutLogFailed =
      'Not saved. Fix the sets or tap CONFIRM to retry.';
  static const coachWorkoutDayNotMarked = 'Sets saved. Day not marked done.';
  static const coachWorkoutDiscardRestTemplate =
      'Discard the rest? {saved} stays logged.';

  /// Verb agreement only: the same line when two or more names were saved.
  static const coachWorkoutDiscardRestManyTemplate =
      'Discard the rest? {saved} stay logged.';
  static const coachWorkoutKeepLabel = 'KEEP';
  static const coachWorkoutHeldNotice =
      'New workout waiting. Confirm or discard this one first.';
  static const coachWorkoutSkippedTemplate = 'Skipped: {names} (no usable sets).';

  // Coach workout parity 1b (OI-490) — founder-approved 2026-11-10.
  /// The chat card on a partial planned day (today).
  static const coachWorkoutAwaitingTemplate =
      "Saved {logged} of {planned}. Log the rest, or tap Complete workout when you're done.";

  /// The same line when no logged name matches a planned one (0 of N).
  static const coachWorkoutAwaitingNoCount =
      "Saved. Log the rest, or tap Complete workout when you're done.";

  /// The chat card on a rest, moved or no-plan day.
  static const coachWorkoutNotCounted =
      "Saved. Not a planned workout day, so it doesn't count as a workout.";

  /// Under the coach's line about a promotion; the second is also what is asked.
  static const nextRankEyebrow = 'NEXT RANK';
  static const nextRankAsk = 'What do I need for the next rank?';

  /// The completion tile's body (rank-neutral).
  static const coachCompletionPromptBody =
      'Log more exercises, or complete the workout?';

  /// A Complete tap refused because the day has no exercise log.
  static const coachTapNoLogs =
      "Couldn't complete. Log at least one exercise first.";

  /// A Complete tap whose write failed.
  static const coachTapFailed = "Couldn't save. Try again.";

  /// The success line after a Complete tap (unchanged from the tile).
  static const coachTapCompleted = 'Workout marked complete.';

  /// Train: today's row chip once something is logged.
  static const trainInProgressChip = 'IN PROGRESS';

  /// Train: today's expansion heading over the logged exercises.
  static const trainLoggedSoFar = 'LOGGED SO FAR';

  /// Train: today's complete button.
  static const trainCompleteWorkout = 'COMPLETE WORKOUT';

  /// Train: a not-done rest row with logs (chip) and a past not-done sheet
  /// heading.
  static const trainLoggedChip = 'LOGGED';

  /// Train: the line under a not-done rest row's logs.
  static const trainRestNotCounted = 'Rest day. Not counted as a workout.';

  /// Train: a past week that was picked on the strip but has no row left to show
  /// (docs/plans/train-past-week-in-place.md D4).
  static const trainPastWeekEmpty = 'No workouts recorded for this week.';

  /// TalkBack labels for the chat workout card.
  static const coachWorkoutEditSemanticsTemplate = 'Edit {name}';
  static const coachWorkoutConfirmSemantics = 'Confirm and log workout';
  static const coachWorkoutSavingSemantics = 'Saving workout';
  static const coachWorkoutDiscardSemantics = 'Discard';
  static const coachWorkoutDiscardRestSemantics = 'Discard the rest';
  static const coachWorkoutKeepSemantics = 'Keep';

  // ── NUTRITION (Galley) ─────────────────────────────────────────────────
  /// Letterhead eyebrow template — "NUTRITION · TUE 14 APR".
  /// Weekday and date filled at render.
  static const nutritionLetterheadEyebrowTemplate = 'GALLEY · {weekday} {day} {month}';

  /// Letterhead title.
  static const nutritionLetterheadTitle = 'Fueling the plan';

  /// Trailing meals chip template — "3/4 MEALS".
  static const nutritionMealsChipTemplate = '{done}/{total} MEALS';

  /// Calorie-remaining column label.
  static const nutritionRemainingLabel = 'REMAINING';

  /// On-track status chip.
  static const nutritionOnTrackChip = 'ON TRACK';

  /// Macros card eyebrow.
  static const nutritionMacrosEyebrow = 'MACROS';
  static const nutritionProteinLabel = 'PROTEIN';
  static const nutritionCarbsLabel = 'CARBS';
  static const nutritionFatLabel = 'FAT';

  /// Hydration eyebrow and CTA.
  static const nutritionHydrationEyebrow = 'HYDRATION · WATER';
  static const nutritionHydrationMetaTemplate = '{litres} L / {goal} L · {left} LEFT';
  static const nutritionAddGlassCta = '+ GLASS';

  /// Meal slot labels.
  static const nutritionBreakfast = 'BREAKFAST';
  static const nutritionLunch = 'LUNCH';
  static const nutritionSnack = 'SNACK';
  static const nutritionDinner = 'DINNER';
  static const nutritionLogCta = '+ LOG';

  /// AI Meal Coach card.
  static const nutritionAiCoachEyebrow = 'AI MEAL COACH';
  static const nutritionAiSuggestMealsCta = 'SUGGEST MEALS';
  static const nutritionAiDismissCta = 'DISMISS';

  /// From Your Diet Plan card.
  static const nutritionDietPlanEyebrow = 'FROM YOUR DIET PLAN';
  static const nutritionDietPlanViewCta = 'VIEW PLAN →';
  static const nutritionDietPlanMetaTemplate =
      'PHASE {phase} · WEEK {week} · DAY {day}';

  // ── COACH (Dispatch) ───────────────────────────────────────────────────
  /// Dispatch letterhead eyebrow.
  static const coachDispatchEyebrow = 'YOUR AI COACH · 24/7';

  /// Dispatch letterhead title template — "Good afternoon, {name}."
  static const coachGreetingTemplate = 'Good {timeOfDay}, {name}.';

  /// Dispatch context subtitle.
  static const coachContextLine =
      'Watching · sleep, strength, recovery · last 14 days';

  /// Today's insight eyebrow.
  static const coachTodayInsightEyebrow = "TODAY'S INSIGHT";

  /// Today's insight CTAs.
  static const coachInsightRestCta = 'REST TODAY ✓';
  static const coachInsightWhyCta = 'WHY?';

  /// Suggested actions eyebrow + new count template.
  static const coachSuggestedEyebrow = 'SUGGESTED ACTIONS';
  static const coachSuggestedNewTemplate = '{n} NEW';

  /// Category sidebar labels (vertical).
  static const coachCategoryTraining = 'TRAINING';
  static const coachCategorySleep = 'SLEEP';
  static const coachCategoryMeal = 'MEAL';
  static const coachCategoryCoach = 'COACH';

  /// Suggested action CTAs.
  static const coachApplyCta = 'APPLY →';
  static const coachSkipCta = 'SKIP';

  /// Conversation eyebrow.
  static const coachConversationEyebrow = 'CONVERSATION';

  /// Coach bubble label.
  static const coachBubbleLabel = 'COACH';

  /// Composer placeholder + send button.
  static const coachComposerPlaceholder = 'Ask your coach…';
  static const coachSendCta = 'SEND';

  /// Patterns section eyebrow.
  static const coachPatternsEyebrow = "PATTERNS I'VE NOTICED";

  /// Weekly deep analysis callout.
  static const coachDeepAnalysisTitle = 'Weekly Deep Analysis';
  static const coachDeepAnalysisMetaTemplate = 'READY · {weekday} {day} {month}';
  static const coachDeepAnalysisOpenCta = 'OPEN →';

  // ── PROFILE ────────────────────────────────────────────────────────────
  /// Identity subtitle template — "PHASE 1 · WEEK 4 · LOSE FAT · INTERMEDIATE"
  static const profileIdentitySubtitleTemplate =
      'PHASE {phase} · WEEK {week} · {goal} · {experience}';

  /// Edit pill label.
  static const profileEditPill = 'EDIT';

  /// Profile completeness label.
  static const profileCompletenessLabel = 'PROFILE COMPLETENESS';

  /// Daily goals label.
  static const profileDailyGoalsLabel = 'DAILY GOALS';

  /// Body stats tile labels.
  static const profileBodyWeight = 'WEIGHT';
  static const profileBodyTarget = 'TARGET';
  static const profileBodyBmi = 'BMI';
  static const profileBodyBodyFat = 'BODY FAT';

  /// Journey card.
  static const profileJourneyTitleTemplate = 'Phase {n} — {name}';
  static const profileJourneyWeekTemplate = 'WEEK {n} / {total}';

  /// My Targets tile labels.
  static const profileTargetsTdee = 'TDEE';
  static const profileTargetsCalories = 'CALORIES';
  static const profileTargetsProtein = 'PROTEIN';

  /// Reports row.
  static const profileReportsTitle = 'Weekly Report';
  static const profileReportsReadyTemplate = 'WEEK {n} · READY SUNDAY';

  /// Health sync row.
  static const profileHealthSyncTitle = 'Health Sync';
  static const profileHealthSyncedTemplate = '● SYNCED · {time} AGO';

  /// Share & Grow row labels.
  static const profileShareInvite = 'Invite Friends';
  static const profileShareReview = 'Review Community Items';

  /// Settings row labels.
  static const profileSettingsNotifications = 'Notifications';
  static const profileSettingsUnits = 'Units';
  static const profileSettingsPrivacy = 'Privacy & Permissions';
  static const profileSettingsExport = 'Export My Data';

  /// Subscription card.
  static const profileSubscriptionTitle = "Officer's Commission";
  static const profileSubscriptionRenewsTemplate = 'RENEWS {day} {month} {year}';
  static const profileSubscriptionManageCta = 'MANAGE SUBSCRIPTION →';

  /// Sign-out + danger.
  static const profileSignOut = 'Sign Out';

  /// The end of Profile (`leavingWords`). After a rank the first letter is small.
  static const leavingHeading = 'Leaving the service?';
  static const leavingAnswer = 'You leave with honour.';
  static const leavingPhysique = 'Happy with the physique you built?';
  static const leavingPhysiqueAnswer = 'Then you leave with honour.';
  static const leavingAlready = 'Leaving already?';
  static const leavingAlreadyAnswer = 'No hard feelings.';
  static const leavingBreak = 'If you only need a break, sign out instead. '
      'Your record comes back when you sign in again.';
  static const leavingAlerts = 'Too many alerts?';
  static const leavingAlertsHint = 'Change your notifications';
  static const leavingDelete = 'Delete account';
  static const leavingDeleteHint = 'Erases your record for good';

  // ── ONBOARDING ─────────────────────────────────────────────────────────
  /// Welcome screen.
  static const onboardingWelcomeEyebrow = 'AVYA';
  static const onboardingEstLabel = 'EST · 2026';
  static const onboardingProspectusEyebrow = 'PROSPECTUS';
  static const onboardingWelcomeHeadline = 'Train like\nsomeone serious\nis watching.';
  static const onboardingWelcomeEmphasis = 'serious';
  static const onboardingBeginCta = 'BEGIN ENLISTMENT →';
  static const onboardingSignInPrompt = 'Already a member? SIGN IN';

  /// Progress indicator template — "01 · 03".
  static const onboardingProgressTemplate = '{step} · {total}';

  /// Goal screen.
  static const onboardingGoalEyebrow = 'GOAL';
  static const onboardingQ1Label = 'QUESTION I';
  static const onboardingQ1Title = 'What are you here to do?';
  static const onboardingQ1Emphasis = 'do?';
  static const onboardingQ1Helper =
      'One answer shapes everything: your plan, targets, and coaching tone.';

  /// Goal options (key + title + subtitle).
  static const onboardingGoalBuild = [
    'B',
    'Build muscle',
    'Size and strength — surplus-driven hypertrophy.',
  ];
  static const onboardingGoalCut = [
    'C',
    'Cut',
    'Aggressive fat loss while preserving muscle.',
  ];
  static const onboardingGoalMaintain = [
    'D',
    'Maintain',
    'Hold present composition — consistency & habit.',
  ];

  static const onboardingBackCta = 'BACK';
  static const onboardingContinueCta = 'CONTINUE →';

  /// Stats screen.
  static const onboardingStatsEyebrow = 'BASELINE';
  static const onboardingQ2Label = 'QUESTION II';
  static const onboardingQ2Title = 'The baseline.';
  static const onboardingQ2Emphasis = 'baseline.';
  static const onboardingQ2Helper =
      'Measurements today. We re-calibrate every phase.';
  static const onboardingSexMale = 'MALE';
  static const onboardingSexFemale = 'FEMALE';
  static const onboardingSexOther = 'OTHER';
  static const onboardingStatWeight = 'WEIGHT · KG';
  static const onboardingStatHeight = 'HEIGHT · CM';
  static const onboardingStatAge = 'AGE · YRS';
  static const onboardingStatBodyFat = 'BODY FAT · %';
  static const onboardingActivitySedentary = 'SEDENTARY';
  static const onboardingActivityLight = 'LIGHT';
  static const onboardingActivityModerate = 'MODERATE';
  static const onboardingActivityHigh = 'HIGH';
  static const onboardingCalibrateCta = 'CALIBRATE PLAN →';

  /// Plan screen.
  static const onboardingPlanEyebrow = 'YOUR CAMPAIGN';
  /// The rows after the three of the first twelve weeks. Phases have no end
  /// (founder 2026-11-22).
  static const planLongHaulTitle = 'LONG HAUL';
  static const planLongHaulWeeks = 'WEEK 13 ON';
  static const planLongHaulWhat = 'New 4-week phases, with no end point.';
  static const planWhatIsFree =
      'Phase I is yours free. PRO takes you on from Phase II, with no end point.';
  static const onboardingCommitCta = 'I COMMIT →';

  /// Plan screen pledge card (onboarding-fuse-commit, 2026-11-14): replaces
  /// the separate Induction screen. `{name}` is the recruit's first name.
  static const onboardingPledgeGreetingTemplate =
      'Recruit {name}, welcome aboard.';
  static const onboardingPledgeGreetingNoName = 'Recruit, welcome aboard.';
  static const onboardingPledgeBody =
      "I'm your AI Coach. Show up, log honestly, tell me when something "
      "hurts. I'll handle the rest.";
  static const onboardingPledgeContract =
      'Hold the line: your first rank in the opening weeks, Petty Officer by '
      "month three, Lieutenant if you stay on it. That's the contract.";
  static const onboardingPledgeSeal = 'Tap below to seal it.';
  static const onboardingPhaseITitle = 'Foundation';
  static const onboardingPhaseIWeeks = 'WEEKS 1–4';
  static const onboardingPhaseIIITitle = 'Capacity';
  static const onboardingPhaseIIWeeks = 'WEEKS 5–8';
  static const onboardingPhaseIIITitle2 = 'Consolidation';
  static const onboardingPhaseIIIWeeks = 'WEEKS 9–12';

  // ── UTILITY ────────────────────────────────────────────────────────────
  /// Settings screen.
  static const settingsEyebrow = 'SETTINGS · AVYA';
  static const settingsTitle = 'Under the hood';
  static const settingsProBadge = 'PRO';
  static const settingsSubTitle = "Officer's Commission";
  static const settingsSubStatusTemplate =
      'ACTIVE · RENEWS {day} {month} · {price}';
  static const settingsManageCta = 'MANAGE';
  static const settingsGroupAccount = 'ACCOUNT';
  static const settingsGroupPreferences = 'PREFERENCES';
  static const settingsGroupPlan = 'PLAN & COACHING';
  static const settingsGroupHealth = 'HEALTH SYNC';
  static const settingsGroupNotifications = 'NOTIFICATIONS';
  static const settingsGroupData = 'DATA & PRIVACY';
  static const settingsSignOut = 'Sign Out';
  static const settingsBuildTemplate = 'AVYA · v{version} · WARDROOM · BUILD {build}';

  /// Edit Profile screen.
  static const editProfileBackCta = '← BACK';
  static const editProfileTitle = 'Edit Profile';
  static const editProfileSaveCta = 'SAVE';
  static const editProfileChangePhoto = 'CHANGE PHOTO';
  static const editProfileFieldName = 'DISPLAY NAME';
  static const editProfileFieldHandle = 'HANDLE';
  static const editProfileFieldBio = 'BIO';
  static const editProfileFieldDob = 'DATE OF BIRTH';
  static const editProfileFieldLocation = 'LOCATION';
  static const editProfileBodyCompEyebrow = 'BODY COMPOSITION';
  static const editProfileResetCta = 'RESET TO DEFAULTS';

  /// Weekly Report screen.
  static const reportBackCta = '← BACK';
  static const reportShareCta = 'SHARE';
  static const reportSealLabel = 'REPORT';
  static const reportSealDateTemplate = 'W{n}';
  static const reportDispatchEyebrowTemplate = 'WEEKLY DISPATCH · {range}';
  static const reportSignatureTemplate = 'Signed, Coach · auto-generated {day} {time}';
  static const reportTopWorkouts = 'WORKOUTS';
  static const reportTopVolume = 'VOLUME';
  static const reportTopStreak = 'STREAK';
  static const reportSessionLogEyebrow = 'SESSION LOG';
  static const reportCoachNoteEyebrow = "COACH'S NOTE";
  static const reportTrendsEyebrow = 'TRENDS';
  static const reportTrendWeight = 'WEIGHT';
  static const reportTrendSleep = 'SLEEP AVG';
  static const reportTrendVolume = 'VOLUME';
  static const reportTrendEnergy = 'ENERGY';

  /// Weekly Report card title (issue #78) — also the paywall feature name, so
  /// the letterhead reads "Coach's Weekly Dispatch is a PRO feature".
  static const reportCardTitle = "Coach's Weekly Dispatch";
  static const reportCardBlurb =
      'Your coach reads your week \u2014 sessions, meals, weight \u2014 and tells you what held, what slipped, and what to fix next.';
  static const reportFirstFreeLine = 'Your first dispatch is on us.';
  static const reportBackToProfileCta = '\u2190 Back to Profile';

  /// Notifications screen.
  static const notificationsEyebrow = 'INBOX';
  static const notificationsTitle = 'Notifications';
  static const notificationsMarkReadCta = 'MARK READ';
  static const notificationsFilterAll = 'ALL';
  static const notificationsFilterCoach = 'COACH';
  static const notificationsFilterPr = 'PR';
  static const notificationsFilterSystem = 'SYSTEM';
  static const notificationsGroupToday = 'TODAY';
  static const notificationsGroupYesterday = 'YESTERDAY';
  static const notificationsGroupEarlier = 'EARLIER THIS WEEK';
}
