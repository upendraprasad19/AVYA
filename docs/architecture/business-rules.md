---
source: CLAUDE.md §14
migrated: 2026-05-18
status: scaffold
---

# Business Rules — Reference

> Free vs PRO feature matrix, phase unlock formula, calorie calculation rules.
> Fetch via Read when adding/changing gated features or BMR/TDEE logic.

## FREE

Every AI line below (marked AI-4W) ends 4 weeks after the Monday of the plan's first week, a fixed date (founder 2026-12-30,
`docs/plans/2026-12-30-ai-stops-after-week-four.md`; the switch is `public.free_ai_config.is_on`). The rest is free for good.

- Phase 1 workout plan (4 weeks, auto-generated locally — workout + nutrition split)
- Workout template builder, 7 templates kept at a time (`AppConstants.freeTemplateLimit`, checked where the builder makes one; deleting one makes room); after week 4, one more week of Phase 1 at a time (hold week)
- Food database logging (5,000 items, standard portions)
- Adjustable food portions
- AI-4W: AI food text analysis — 10 text logs/day
- AI-4W: Scan meal camera — 3 scans/day
- AI-4W: Cart Auditor (grocery screenshot) — 1 scan/day
- Weight + body measurements tracking
- Streak counter + water tracking
- Steps + sleep sync (Google Fit / Health Connect)
- AI-4W: AI Coach — 7/day (Gemini 3.1 Flash Lite)
- AI-4W: AI coach photo analysis — 5 image reads LIFETIME (metered on `usage_counters`); video is PRO-only
- Voice (mic) input on the AI coach composer AND the nutrition Log sheet's AI tab, on the phone and on the web — speech recognition by the device's or the browser's own service (it may send the audio to its provider; never described as on-device); zero infra cost to us. Made free 2026-05-03 (Test #9 / F13); unified tap-to-start / tap-to-stop with Stop and Send 2026-11-14. A spoken meal goes through the existing `food_text_analysis` call and counts against its daily units (10 free / 200 PRO), nothing extra.
- Morning alert — generic push notification
- AI-4W: Weekly nutrition report — first report free (after Week 1)
- Diet plan — preview + swap + save to device + share as PDF (generated from food DB, no AI). Saved plans loadable on re-entry.
- Exercise coaching cues, common mistakes, pro tips — all visible
- Workout Receipt PNG (shareable) — after every completed workout
- Progress Review — one written review of the last four weeks, once; it stays readable (since `docs/plans/flip-progress-review.md`)

## PRO — ₹349/month or ₹2,999/year
- Auto-generate new plans after Week 4 (all phases, no end point)
- Own templates without a limit (a PRO that ended keeps all it has). What the PRO sheets promise is one list, `lib/core/copy/pro_benefits.dart`: a line stands there only while code makes it true.
- AI food text analysis — unlimited (server-side abuse ceiling 200/day)
- Scan meal camera — 10 scans/day (soft cap warning at 7/10)
- Cart Auditor — 10 scans/day (soft cap warning at 7/10)
- Weekly AI nutrition report (ongoing)
- Progress Review — a new written review each calendar month (IST; since `docs/plans/flip-progress-review.md`)
- Unlimited progress photos (free users: 1 per IST week, server-enforced; viewing free for everyone; OI-348 Landing 3c)
- Dedicated AI coaching with a higher daily limit (Gemini 3.1 Flash Lite — 20 messages/day, no trial window; NOT unlimited)
- AI coach photo / video analysis — **10 image reads + 5 video reads per IST day** (OI-153, founder decision 2026-09-12; lowered from 50/10 by Part B, founder 2026-10-01; enforced atomically server-side, reset at midnight IST, an in-app coach reply at the ceiling — not the paywall). ⚠ Not "unlimited": every copy string that promised unlimited media reads was reworded the same day, and `test/contracts/coach_replies_test.dart` pins the word absent
- Morning alert — AI-personalised message with yesterday's data
- Adaptive workout recommendations from biometric data (Phase 2)
- Weekly check: suggestion cards from the user's own log (on since `docs/plans/flip-suggestions.md`, the calorie cards since `docs/plans/flip-calorie-cards.md`; the usual training time is built and switched off behind `enable_reminder_time`). Free users get their first calorie correction (once, with the ask to log that leads to it), calories back toward the formula, the usual training time, and for 14 days after their one free Progress Review the two diet plan suggestions (on since `docs/plans/flip-progress-review.md`)

## Phase Unlock Formula
```
canUnlock = completionRate >= 0.8 AND weeksElapsed >= 4
```

## Calorie Calculation
Hybrid BMR: Katch-McArdle when body fat % available (`370 + 21.6 × lean_mass_kg`), Mifflin-St Jeor fallback. Both apply -50 BMR offset and -100 TDEE offset. Activity level derived from lifestyle + training days → TDEE.

## Streak: what protects a missed day (pause and Travel Mode removed 2026-11-30)

The pause feature (coach `pausePlan`, the `paused` status, the "paused days ×
streak" rule of 2026-09-18) and Travel Mode (the `travel` status) were removed
on 2026-11-30 by founder ruling (ADR-0023, OI-538). A pause made any number of
days invisible to the streak and to the rank completion rate, so a streak could
be kept without training. **Streak freezes are the only protection for a missed
day.** A scheduled workout day that was not trained breaks the streak unless a
freeze covers it, and it counts as scheduled-not-done in
`completionRateOverWindow`.

What stays invisible to both: the terminal `moved` / `dropped` rows that the
coach's rescheduleWeek leaves (the workout lives on another date, or the user
dropped it in a confirmed reshuffle). `WorkoutScheduleReadService
.invisibleScheduleStatuses` is exactly `{moved, dropped}`; readers:
`WorkoutRepository._calculateStreak` / `.completionRateOverWindow` and
`lapseFacts` through `isInvisibleToStreak`; server twin `_shared/rank_engine.ts`.
A leftover row that still carries one of the removed status words is a status
the app no longer knows and is read as an ordinary due day (live count on
2026-11-30: zero rows). Verify: `test/contracts/streak_terminal_rows_invisible_test.dart`
(rule index: `HOME-04A` in `docs/architecture/functionality-flow.md`).
