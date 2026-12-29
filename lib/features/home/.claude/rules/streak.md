---
paths:
  - "providers/home_provider.dart"
  - "screens/home_screen.dart"
  - "widgets/streak_badge.dart"
  - "widgets/pending_promotion_gate.dart"
  - "widgets/streak_explainer_sheet.dart"
---

# Streak and freezes

## Single-source-of-truth contracts

| Concept | Writer | Reader (this dir) |
|---|---|---|
| `streaks` | `streak_progress_service.dart` (on workout complete / food log) | `StreakWarningEligibilityNotifier` (`home_provider.dart`) decides the streak warning through the one rule `streakWarningDue` (`lib/features/train/services/training_hour.dart`; from 3 hours after the usual training hour, never before 18 or after 23, on the IST clock; see pitfalls). |
| `streak_freeze_notice` (a5e3c7) | `StreakProgressService.commitConsume` (flag + `streak_freeze_just_used_count`, ACCUMULATED while the notice is unshown + the snapshot); in server mode `adoptServerRow`, also `streak_freeze_just_back_count` (OI-681: "Your Streak Freeze is back."); the ONE clearer `UserRepository.clearStreakFreezeNotice` | `home_screen._checkStreakFreezeUsed` → `StreakProgressService.takeFreezeNotice()` (read and clear in ONE call, so the first-mount check and the background-restore listener can never both show it) → `streakFreezeNoticeFromProgress` (`lib/core/copy/streak_freeze_copy.dart`): the number left is the LIVE `streak_freezes_available`, never the debit-time snapshot; the explainer sheet takes its freeze rules from the same file. Rule kept: a freeze is a kept stock, still spent when the streak breaks anyway, so the words never promise the streak is saved and never say "this week" (the Profile tile reads "FREEZES LEFT n / max IN RESERVE", founder's wording 2026-10-07, pinned by `streak_freeze_tile_rendered_test.dart`). Tests `streak_freeze_notice_behavioral_test.dart`, `streak_freeze_notice_copy_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Streak banner fires at 3 PM for a morning lifter | ONE rule since AS1c1 (OI-704, `c4d704`): `streakWarningDue` / `streakWarningFromHour` in `lib/features/train/services/training_hour.dart` clamp the start hour to `[18, 23]`; the notifier calls it and has no copy (the banner's `shouldShow` and the notifier's `_evaluate` are deleted). Handoff is an **evening-only** nudge. Don't re-lower the floor to 15: an early-riser (6 AM usual hour, raw 9 AM) would see the banner before dinnertime. Every hour in the rule is IST: the usual training hour (`usualTrainingHour` over `getRecentWorkoutCompletionHours`), the current hour (`istHourNow()`) and the banner's `NH LEFT` (`streakWarningHoursLeft`). Never read `DateTime.now().hour` or `toLocal().hour` for it (pins in `athlete_state_registry_test.dart`). | `docs/diagnoses/2026-12-20-training-hour-device-time-c4d704.md` |

## Tests pinning the rules here

- `test/contracts/streaks_writer_to_reader_test.dart`
- `test/contracts/training_hour_as1c1_characterisation_test.dart`, `test/contracts/training_hour_zone_probe_test.dart`, `test/features/train/training_hour_test.dart`, `test/widgets/streak_warning_banner_clock_test.dart` (the streak warning's hour rules; the file `streak_warning_banner_threshold_test.dart` this line named never existed), `test/contracts/streak_warning_eligibility_logged_test.dart`
- `test/contracts/streak_freeze_notice_behavioral_test.dart` + `streak_freeze_notice_copy_test.dart` (the freeze snackbar words, the live count, the accumulation, the explainer sheet rendered) + `streak_freeze_tile_rendered_test.dart` (the Profile service-record sheet rendered: the freeze tile)
