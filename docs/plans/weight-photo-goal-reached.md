# Weight photo timeline, slice 3, PR 3b: the goal-reached card

Programme board `docs/plans/weight-photo-timeline.md`, founder decision **D14**: "Goal milestone:
ONE celebration card (first + latest photo) when the user reaches the target weight. No per-kg
milestones." (D17: no per-kg milestone cards.) Slice 3 is three PRs: 3a then vs now (PR 456),
**3b this plan**, 3c report rings and the export rule.

Tier: `account` (one literal added to `lib/core/services/user_config_migrator.dart`, one new
copy file under `lib/core/copy/`); the rest is `lib/features/profile/**` and
`lib/features/home/**` (feature). Execution inline, one worktree (`weight-photo-goal-reached`),
branched from `main` AFTER PR 456 (3a) has merged (the card opens 3a's screen). Not a bug fix.
No migration, no Edge Function, no server change, nothing pushed to the cloud.

## 1. What the user gets

- On Home, once, a card when the latest weigh-in has reached the target weight of a Cut
  (`lose_fat`) or Build (`build_muscle`) goal:
  **Target reached** / `86.4 kg → 78.0 kg` / `−8.4 kg since 12 Oct 2026`, and, when the user
  has two or more progress photos, the first and the latest photo side by side.
- With two or more photos, tapping the card opens then vs now (3a's screen, which starts on the
  first and the latest photo). A close X dismisses the card. Either way it does not come back
  for that goal and target.
- A new target (or the other goal) can be celebrated once again when it is reached.
- No push, no sound, no modal, no paid-tier wording. Free for everyone.

Readings for the founder (not blocking; they go on the board):
1. "Reached" means the latest weigh-in is AT or PAST the target in the goal's direction (Cut: at
   or below; Build: at or above), compared in tenths of a kg, and the user's first weigh-in was
   on the other side of it. Maintain has no card.
2. The card appears only while the weigh-in that reached the target is at most 6 days old (so
   an old achievement is not announced weeks later, for example after signing in on a new
   phone). The "seen" mark is kept on the phone only.
3. It is a Home card (like the referral credit card), not a full-screen celebration.

## 2. Ground truth (base `main` at `cf69430f8`; verify every line)

- Profile keys `primary_goal` (`lose_fat` / `build_muscle` / `general_fitness`) and
  `target_weight_kg`, read through `userProfileProvider`
  (`lib/features/profile/providers/profile_provider.dart`). The viewer reads them type-checked
  (`rawGoal is String`, `rawTarget is num`), never cast.
- Weigh-ins: `weightHistoryProvider` (`lib/features/home/providers/home_provider.dart`), oldest
  first; one per day through `photoTimelineWeighIns` (`lib/features/profile/services/
  photo_timeline_stats.dart`, which wraps `weighIns` of `lib/core/utils/weight_change.dart`).
- Rules in `lib/features/onboarding/target_weight_check.dart`: `weightGapTenths(current,
  target)`, `goalTargetAgree`, `canProjectGoalDate` (Cut or Build, both finite, more than 0.1 kg
  apart, the target on the goal's side).
- Two stateless "reached" texts exist and stay as they are: `lib/shared/widgets/
  weight_trend_chart.dart` (within 0.2 kg, any direction) and `ProjectionCalloutKind.reached`
  (within 0.5 kg, the Weekly Report callout). Neither stores anything or fires once.
- Home slots: `lib/features/home/screens/home_screen.dart` mounts `const MeasurementDueSlot()`
  and `const ReferralCreditSlot()`; a slot owns its state check. `ReferralCreditSlot`
  (`lib/features/home/widgets/referral_credit_slot.dart`): a `Container` (`AppColors.card`,
  `AppRadius.cardM`, gold 33% border), an `InkWell` body and a 44 px dismiss X.
- Seen-once keys: `MigratedKey.read / write` (`lib/core/services/migrated_key.dart`) with a
  LITERAL key that must be listed in `UserConfigMigrator.userScopedKeys`
  (`lib/core/services/user_config_migrator.dart`; test `migrated_key_contracts_test.dart`);
  local only, wiped with the user box at sign-out. The referral notice writes its key only with
  owner and same-account checks (`ReferralCreditNoticeNotifier`,
  `lib/features/profile/providers/referral_summary_provider.dart`).
- Photos: `photoTimelineProvider` (oldest first), bytes `progressPhotoBytesProvider(path)`
  (cached on the phone since PR 454). Then vs now: `PhotoThenVsNowScreen` (PR 456), no
  arguments, starts on the first and the latest, closes itself below two photos and on a token
  change.
- Pins: `_kTokenWatchSites` and `_cases()` in `test/contracts/
  signed_out_provider_rebuild_behavioral_test.dart` (a provider whose `build()` reads a box
  needs both); the day rollover list in `DayRolloverObserver._doRolloverWithRef` and its test
  `day_rollover_provider_invalidation_behavioral_test.dart`.
- IST today: `istDateStr(now)` (`lib/core/utils/ist_date.dart`).

## 3. Design

### 3.1 Pure rule: `lib/features/profile/services/goal_reached.dart`

```dart
typedef GoalReached = ({
  String goal,          // 'lose_fat' | 'build_muscle'
  double startKg,       // the first weigh-in
  String startDayKey,
  double nowKg,         // the latest weigh-in
  String reachedDayKey, // the latest weigh-in's day
  String marker,        // '<goal>:<target in tenths>', what "seen" stores
});

/// null unless ALL hold: goal is lose_fat or build_muscle; target finite and > 0; at least two
/// weigh-ins (ins: one per day, sorted); canProjectGoalDate(goal, current: FIRST, target)
/// (the first weigh-in was on the far side, more than 0.1 kg away); the LATEST weigh-in is at
/// or past the target in the goal's direction, in tenths (weightGapTenths); the latest
/// weigh-in's day is today or at most 6 days before [todayKey] and not after it.
GoalReached? goalReachedFor({
  required String goal,
  required double target,
  required List<(String, double)> ins,
  required String todayKey,
});

/// The card shows when [reached] is not null and its marker differs from [seen].
bool goalReachedShows(GoalReached? reached, String? seen);
```

The change line reuses the app's one rule: `weightChangeText(nowKg - startKg)` and
`photoTimelineDateLabel` of the start day, joined by the copy file.

### 3.2 State: `lib/features/profile/providers/goal_reached_provider.dart`

`goalReachedProvider` (`NotifierProvider<GoalReachedNotifier, GoalReached?>`).
`build()`: watches `authUserIdTokenProvider` FIRST (`'<anon>'` -> null before any read),
`userProfileProvider` (goal and target, type-checked), `weightHistoryProvider`, the restore
tick (as `photoCheckInProvider` does), then reads the seen marker
(`MigratedKey.read<String>('goal_reached_seen')`, inside a try: a throwing read = no card) and
returns the `GoalReached` when `goalReachedShows`. Today is `istDateStr(nowWall())` (the
repo's clock seam, as the index uses). Rebuilt at the day rollover (added to the observer's
list) so a card whose weigh-in turns 7 days old goes away.

`dismiss()`: captures the Hive owner before its first await (the referral notifier's guard:
refuse when the owner is null or has changed), writes the marker of the state it is showing,
sets state to null. A failed write is reported (`ErrorTelemetry`, reason
`goal_reached_seen_write`) and the card still closes for this session.

Key literal `goal_reached_seen` added to `UserConfigMigrator.userScopedKeys`.

### 3.3 The card: `lib/features/home/widgets/goal_reached_slot.dart`

`GoalReachedSlot` (`ConsumerWidget`): `ref.watch(goalReachedProvider)`; null ->
`SizedBox.shrink()`. Otherwise the referral card's frame (key `goal-reached-card`):

- body (an `InkWell` only when `photoTimelineProvider` holds two or more photos): a trophy icon,
  the title, the `start → now` line (key `goal-reached-weights`), the change line (key
  `goal-reached-change`); with two or more photos, a row of two 64 px rounded tiles: the first
  and the latest photo (`progressPhotoBytesProvider`, `Image.memory(fit: cover, cacheWidth:
  192, gaplessPlayback: true, errorBuilder -> plain tile)`; loading / failed / null = a plain
  `AppColors.input` tile; no RETRY here).
- tap (two or more photos): `dismiss()` (not awaited), then `Navigator.of(context).push(
  MaterialPageRoute(fullscreenDialog: true, builder: (_) => const PhotoThenVsNowScreen()))`.
- the 44 px X (key `goal-reached-dismiss`): `dismiss()`.
- Semantics: the body is one button whose label is the three lines; the X has its own label.

Mounted in `home_screen.dart` directly after `const ReferralCreditSlot()`.

### 3.4 Copy: `lib/core/copy/goal_reached_copy.dart`

`title = 'Target reached'`, `weights(double start, double now)` -> `'86.4 kg → 78.0 kg'`,
`changeSince(String change, String date)` -> `'−8.4 kg since 12 Oct 2026'`,
`openHint = 'Opens then vs now'`, `dismissLabel = 'Dismiss'`. No em dash, no paid-tier word.

## 4. Risks

| Risk | Cover |
|---|---|
| The card shown to another account | Token first; `'<anon>'` -> null; the seen key is in the user box; `dismiss` writes only for the unchanged owner. Tests. |
| Announced again and again | The marker is written on dismiss and on tap; a failed write still hides it for the session. Test: after dismiss a rebuild (new weigh-in, restore tick) shows nothing. |
| An old achievement announced late | The 6-day window on the latest weigh-in's day; day-rollover rebuild. Table rows at 6 and 7 days. |
| A user who starts at the target | `canProjectGoalDate` at the FIRST weigh-in (more than 0.1 kg away, right side). |
| A third "reached" rule that disagrees with the other two | Stated in section 2: those are stateless texts with their own windows; this one is the crossing event. `docs/naming_conventions.md` names the three. |
| Home downloads two photos | Only while the card is shown, only two, from the phone's cache after the first time; a failure is a plain tile. |
| A wrongly typed profile value throws in Home's build | Type-checked reads; `goalReachedFor` is total (table rows: NaN, 0, negative target, empty and one-entry lists, unknown goal). |

## 5. Tests

1. `test/contracts/goal_reached_rule_test.dart` (pure): Cut reached exactly at the target, 0.1
   below, 0.1 above (not reached); Build mirrored; the first weigh-in at the target or on the
   wrong side (never); one weigh-in; `general_fitness` and an unknown goal; target 0 / NaN /
   negative; the latest weigh-in today, 6 days old (shows), 7 days old (not), dated tomorrow
   (not); the marker's text and that a changed target or goal changes it;
   `goalReachedShows` with seen null, equal, different.
2. `test/contracts/goal_reached_provider_behavioral_test.dart` (real Hive, as the photo
   check-in provider test): the card state follows a new weigh-in; anonymous token -> null with
   no box read; dismiss writes the marker and the state stays null after a rebuild; an owner
   change before the write refuses it; a restore tick re-reads; a sign-out wipes the key (the
   same user signing in again within the window sees it again: stated).
3. `test/home/goal_reached_slot_test.dart`: nothing when null; the three lines; no photo row
   and no tap with fewer than two photos; two tiles with two or more; tap dismisses and pushes
   the then-vs-now screen once; the X dismisses; 360 px at text scale 2.0 has no overflow; no
   purchase or tier word.
4. `signed_out_provider_rebuild_behavioral_test.dart` (map entry + `_cases()` entry),
   `day_rollover_provider_invalidation_behavioral_test.dart` (one more provider),
   `migrated_key_contracts_test.dart` (passes with the literal listed).

Mutations (each alone, exact-count replace, restored and compared): the direction inverted for
each goal; "at" excluded (strict comparison); the first-weigh-in check dropped; the window 7
instead of 6 and no window; a future day accepted; the marker without the target; token check
after the read; dismiss without the owner check; dismiss not writing; the slot tappable with
one photo; the tap not dismissing.

## 6. Docs

`lib/features/home/CLAUDE.md` (the slot), `lib/features/profile/CLAUDE.md` (the rule and
provider), `docs/naming_conventions.md` ("goal reached" vs the two stateless texts),
`docs/sot_registry.yaml` (concept `goal_reached_seen`: writer `GoalReachedNotifier.dismiss`,
reader `goalReachedProvider`, behavioural test path), the board, the artifact.

## 7. Open points for the reviewer

1. Is the "reached" rule of 3.1 sound against the real data shapes (weigh-in day keys, a
   target stored as int or double, a goal changed mid-history)? In particular: after a GOAL
   CHANGE the "first weigh-in" is the whole history's first; can that produce a false card
   (for example Build after a long Cut)? If so, name the smallest correct anchor available in
   stored data.
2. Does anything else in the app (the coach, a server function, a push) state "target reached"
   such that CLAUDE.md rule 25 (coach and app use one rule) needs a registry row or a shared
   port here?
3. Is `MigratedKey` + `userScopedKeys` the right store, and are the owner guards of 3.2 exactly
   what `ReferralCreditNoticeNotifier` does? Cite its lines.
4. Which existing tests or gates pin Home's slot list, the migrator's key list, the day
   rollover list or the copy directory, and what must be updated?
5. Is anything in section 3 untestable as section 5 says, and is the `account` tier right?

## 8. Review round 1 (verdict: NOT converged; 3 P1, 4 P2, 3 P3) and the binding changes

Round 1 confirmed section 2's paths and keys, the store (`MigratedKey` + `userScopedKeys`, no
flag-key bump), the `account` tier, and that no coach tool or server function states "weight
target reached" (no rule-25 registry row is needed: the plan adds no server text). Binding;
where sections 1 to 6 disagree, this section wins.

1. **(P1) The start is not the history's first weigh-in.** The profile stores no goal-start
   day (`goal_changed_at` is written only by the coach tool), so the anchor is derived from the
   weigh-ins alone. With "past" = at or past the target in the goal's direction (tenths):
   - the latest weigh-in must be past;
   - walk back from the latest over the contiguous past weigh-ins (the reached run), then over
     the contiguous NOT-past weigh-ins before it (the approach); the START is the earliest
     weigh-in of that approach;
   - no approach (the history begins past the target, or has only past entries): no card;
   - the start must be more than 0.1 kg from the target (it is on the far side by
     construction).
   `canProjectGoalDate` at the first weigh-in is dropped. Table rows: a plain Cut; a Cut 90 ->
   70 followed by a Build to 75 (start = the first weigh-in under 75 after the last one at or
   above it; the card shows); a bounce (past, back, past again: start = the first weigh-in of
   the last approach); a history that starts past the target (none); a first weigh-in 60, then
   Build 75 reached at 76 (`60.0 kg → 76.0 kg`, `+16.0 kg since <first day>`: a true statement
   about the weigh-ins, as the viewer's own "since" line is; the card never says "since you
   set this goal").
2. **(P1) The account guard, as it can be tested.** `build()` captures the token and
   `HiveUserSession.currentOwnerFullId` into notifier fields and returns null when the owner is
   null (`MigratedKey.read` would otherwise fall back to the shared `configBox`) or when the
   token is `'<anon>'`. `dismiss()` refuses unless the token and the owner it reads NOW both
   equal the captured ones, and makes that check immediately before `MigratedKey.write` with no
   await between (the referral notifier's shape: `_sameAccount` + `_writeSeen`; a `write` whose
   user-box put throws falls back to `configBox`, which is why the owner is checked first).
   Section 3.2's "captures the owner before its first await" is withdrawn. Test: swap the owner
   seam WITHOUT a rebuild, call `dismiss`, nothing is written under either account
   (mutation: no owner check).
3. **(P1) Dismiss is synchronous on screen and survives a rebuild during the write.**
   `dismiss()` first records `_dismissed = (token, marker)` and sets `state = null`
   synchronously, then writes (not awaited by the caller). `build()` returns null when
   `_dismissed` equals the current (token, marker), whatever the box says. Nothing touches
   `state` after the write. Test: `dismiss()` not awaited, then a new weigh-in in the same
   turn (a rebuild before the put has landed): still null; then, after the write, a fresh
   container reads the stored marker and shows nothing (mutations: no in-memory field; no
   write).
4. **(P2) "Once" stated exactly.** Once per goal and target ON THIS PHONE'S SIGNED-IN SESSION:
   the mark is wiped at sign-out and not restored, so signing in again (or on a new phone)
   within 6 days of the weigh-in that reached the target shows the card again. Section 1's
   sentence is replaced by this; it is reading 2 for the founder.
5. **(P2) The other "reached" texts.** Home's chart line (within 0.2 kg either way), the
   Weekly Report callout (within 0.5 kg) and the morning alert ("within 2 kg", OI-607) each
   use their own window and this card uses "at or past". This PR changes none of them. The
   disagreement is filed as an OI at build time (`sh scripts/mint_oi.sh`, a founder decision
   on the one rule), named in `docs/naming_conventions.md`, and listed on the board.
6. **(P2) Home pins.** Before editing `home_screen.dart`: `grep -rn "ReferralCreditSlot\|
   MeasurementDueSlot\|PwaInstallBanner" test/`. The mount goes directly after
   `const ReferralCreditSlot(),` (keeps `measurement_flag_off_identity_test.dart`'s order pin
   green). A source pin for the new mount is added to the slot test (presence only).
7. **(P2) Photos that arrive late.** The photo row is drawn from the live
   `photoTimelineProvider`: after a restore the card can appear without tiles and gain them
   when the Home weight card's refresh lands. Accepted (no reserved height: most cards never
   change). Test: the list goes from one photo to two while the card is shown: the row and
   the tap appear, no exception.
8. **(P3) One noisy reading.** A single wrong scale or Health reading at or past the target
   shows the card, and a dismiss then marks that target as seen. Stated as reading 4 for the
   founder; no two-day rule (it would delay every real card by a day).
9. **(P3) Copy.** The change line is `ProgressPhotoCopy.viewerChangeSince` (the same sentence
   and rule); the new copy file holds only the title, the weights line, the hint and the
   dismiss label. Glossary entries: `goal_reached_seen` (the Hive key), "goal reached" (this
   card) against the other texts of item 5, the copy file.
10. **(P3) Files and pins, complete.** Also touched: `lib/core/services/
    day_rollover_service.dart` (one invalidation, account tier) with its test's analogue of
    Test H; the `userScopedKeys` entry carries a comment (house style); the SoT entry has a
    `behavioral_test_path` and identifiers only. The claim "a failed write is reported" is
    dropped (`MigratedKey.write` swallows and reports its own failures).

## 9. Review round 2 (verdict: NOT converged; 2 P1, 4 P2, 3 P3) and the binding changes

Round 2 walked the anchor by hand and read the account guards against the code. Binding; this
section wins over section 8 and sections 1 to 6. Two mechanisms are SIMPLIFIED rather than
guarded (the 0.1 kg rule and the `MigratedKey` fallback are removed).

1. **(P1) The 6-day window is on the CROSSING day.** The reached run is the contiguous past
   weigh-ins ending at the latest; the crossing day is the EARLIEST weigh-in of that run.
   The card needs `0 <= today - crossingDay <= 6` (IST day keys). A user who reached the
   target ten days ago and still weighs in daily gets no card, also after a sign-out and
   sign-in. A bounce (back over the target, then past it again) starts a new run and a new
   crossing day. `GoalReached.reachedDayKey` is the crossing day. Table rows: reached 10 days
   ago, logging daily (none); crossing 6 days ago (shows), 7 (none); a bounce yesterday
   (shows); a crossing day after today (none).
2. **(P1) `_dismissed` cannot outlive its session.** `build()` keeps `_lastToken`; when the
   token it reads differs from `_lastToken` it clears `_dismissed` before anything else.
   Test in ONE container: A dismisses; the token goes to `'<anon>'` and the user box is
   wiped; the token is A again (within the window): the card shows again (mutation: the
   field not cleared).
3. **(P2) The start is the far point of the approach.** The approach is the contiguous
   NOT-past weigh-ins before the reached run (8.1); the START is its weigh-in farthest from
   the target (Cut: the heaviest; Build: the lightest; a tie: the latest of them). So a Build
   to 90 followed by a Cut to 70 reads `90.0 kg → 69.0 kg`, and a bounce reads from the top
   of the bounce. The 0.1 kg rule is REMOVED: a not-past weigh-in is at least one tenth from
   the target by construction (`78.1 → 77.9` shows `−0.2 kg`; stated, the user set that
   target). Table rows for each case of round 2's walk.
4. **(P2) No shared-box fallback.** The seen marker is read and written ONLY in the user box,
   through a small service `lib/features/profile/services/goal_reached_seen.dart`
   (`GoalReachedSeen.read()` / `write(marker)`: `HiveService.instance.userBox` inside a try,
   a throw = "none" / not written; never `configBox`, never `MigratedKey`). So no
   `userScopedKeys` entry and no change to `user_config_migrator.dart`. `build()` still
   requires a non-null owner, and `dismiss()` still checks token and owner immediately before
   the write (8.2). If a gate forbids a direct `userBox` read here, the gate's own allow-list
   or annotation is used and named in the PR, not a `MigratedKey` call.
5. **(P2) Tests that can see the guard.**
   - The owner check: the test overrides `authUserIdTokenProvider` with a FIXED value and
     changes the Hive owner through the real seam (`HiveUserSession.openForUser` / close), so
     the token check cannot refuse first (the real token provider turns `'<anon>'` when the
     owner changes). The same for the null-owner case.
   - "Token before any read": observed in the signed-out test's window where the owner is
     present and the token is `'<anon>'`, with A's box seeded so that a card WOULD show.
6. **(P2) One wording of dismiss:** 8.3's. Section 3.2's "writes ..., sets state to null" is
   withdrawn. `_token` / `_owner` are written in `build()` only and read in `dismiss()` only.
7. **(P3) Pins, complete.** `day_rollover_provider_invalidation_writer_to_reader_test.dart`
   (its per-provider `countOf` list) gains the provider beside the behavioural test's
   analogue of Test H. `home_screen.dart`: one inserted line after
   `const ReferralCreditSlot(),` with its comment, no reflow of existing lines (about 20
   tests grep the file). `_kTokenWatchSites`: the provider file's count includes the
   `ref.read` in `dismiss` as well as the watch; the slot widget never mentions the token.
   SoT concept `goal_reached_seen` with `behavioral_test_path`; `check_reader_manifest_
   complete.dart` is run on the staged tree.
8. **(P3) The two printed lines agree.** `startKg` and `nowKg` are rounded to one decimal
   first (`roundChange`'s rounding); the weights line prints them and the change line is
   `weightChangeText` of their difference. Row: 86.35 and 78.0.
9. **(P3) Stated, no code:** a target edited so that the latest weigh-in is already past it
   shows the card at once if the crossing day is within the window (the weigh-ins did cross
   it); a restore in progress can draw a start from a partial history until the restore tick
   rebuilds the provider (the marker does not depend on the start).

Readings for the founder, final list: (1) "reached" = at or past the target in the goal's
direction; Maintain has no card. (2) The card can appear for 7 days from the day the target was
first reached, once per goal and target on the signed-in phone; signing in again inside those
7 days shows it again. (3) It is a Home card, not a full-screen celebration. (4) One wrong
scale reading past the target shows the card. (5) The other "reached" lines of the app (chart,
Weekly Report, morning alert) keep their own windows; the difference is filed as an OI.

## 10. Review round 3 (verdict: NOT converged; 1 P1, 3 P2, 3 P3) and the binding changes

Round 3 walked the final rule over twelve histories with no wrong answer, and confirmed that
9.4 is buildable with no allow-list (precedent `lib/features/profile/services/
progress_photo_index.dart`, which reads `HiveService.instance.userBox` inside a try) and that
no order of sign-out, switch or restore puts the marker in another account's box or shows A's
card to B. Binding; this section wins over all earlier ones.

1. **(P1) An unreadable seen mark means NO card.** `GoalReachedSeen.read()` returns a sealed
   result: `GoalReachedSeenNone` (the key is absent), `GoalReachedSeenMarker(String)`, or
   `GoalReachedSeenUnreadable` (the box threw, or the stored value is not a String).
   `build()` returns null on `Unreadable`; only a clean `None`, or a `Marker` that differs,
   can show the card. 9.4's "a throw = none" is withdrawn. `write` returns a bool (false when
   the put threw). Test: a read seam that throws, with weigh-ins that would show the card:
   null (mutation: unreadable treated as none).
2. **(P2) The provider's own token check is observable.** Its test overrides
   `weightHistoryProvider` and `userProfileProvider` with FIXED qualifying values (the real
   ones already answer empty on `'<anon>'`) and `GoalReachedSeen` has a read-count seam
   (`debugReads`): on `'<anon>'` the state is null AND the count stays 0 (mutation: the token
   check after the read).
3. **(P2) `_dismissed` after a sign-out with nothing listening.** The notifier is rebuilt
   lazily, so with Home unmounted across A -> anon -> A no `build()` sees the anon step and
   `_dismissed` survives: the card stays hidden for that process although the box was wiped.
   Accepted and stated (the safe direction: a dismissed card stays dismissed; a restart shows
   it again inside the window). Reading 2 says "can show it again", not "shows". Both read
   orders are tested: read at the anon step (shows again), not read (stays hidden).
4. **(P2) Days are counted on UTC calendar dates.** Both day keys are parsed to
   `DateTime.utc(y, m, d)` (the repo's `parseDayKey` if it returns that, else built so) and
   the difference is `inDays`; an unparseable key = no card. The rule test runs the window
   rows with the suite's default zone (the VPS is UTC, CI is IST): no local-time arithmetic.
5. **(P3) Stated, with table rows:** a weigh-in back over the target hides a not-yet-dismissed
   card (the latest is not past); after a small bounce the change line is from the top of the
   bounce (`−0.4 kg since <day>`), and each re-cross opens a fresh 7-day window for a target
   whose card was never dismissed. Both go to the founder as part of reading 4.
6. **(P3) The slot never mentions the token provider** (source pin in the slot test; the
   `_kTokenWatchSites` count is the provider file's alone).
7. **(P3) Registry and gates, exact.** `GoalReachedSeen.key` is a `static const
   'goal_reached_seen'` used as `box.get(key)` / `box.put(key, ...)`. The SoT concept follows
   `progress_photo_index`'s shape: identifiers only, `behavioral_test_path`, `hive: box:
   userBox` with `key_formula`, no `key_prefix`. Run before the commit:
   `check_context_artifact_budget.dart` (then `--record` if a tracked doc moved),
   `check_sot_behavioral_test_paths.dart`, `check_sot_registry_citations.dart`,
   `check_naming_conventions`; `auth_invalidation_contract_test.dart` is in the targeted run.

## 11. Review round 4 (verdict: CONVERGED; no P0 / P1, 4 P2, 2 P3) and the binding changes

Round 4 read sections 1 to 10 as their sum against the code: the account guards, the in-memory
`_dismissed` and the push order hold. Binding additions:

1. **(P2) The owner test must reach the owner check.** `userBox` itself throws when the live
   auth uid disagrees with the Hive owner (`lib/core/services/guarded_box.dart`), which would
   keep a `dismiss` with NO owner check green. The test sets
   `debugAuthUidResolverForTests = () => B` (agreeing with the new owner), keeps the token
   override fixed at A, and asserts that neither A's nor B's box holds a marker (mutation: no
   owner check, must redden). `build()`'s null-owner return is a belt: no mutation is claimed
   for it. `dismiss` with a null owner: a non-null owner captured at build, then the session
   closed with the resolver agreeing.
2. **(P2) `dismiss()` returns a bool and starts with the state.** `final shown = state;
   if (shown == null) return false;` then the guards (false on refusal), then `_dismissed`,
   `state = null`, the write (not awaited), `return true`. Test: a second `dismiss()` returns
   false and writes nothing.
3. **(P2) The slot's tap, exact.** `final nav = Navigator.of(context);` first, then
   `if (notifier.dismiss()) nav.push(...)`. Test: two presses in one frame push one route.
4. **(P2) The signed-out case seed is clock-relative** (`_today` and the days before it, as the
   file's other cases), with `isSeeded: v != null` and `isEmpty: v == null`.
5. **(P3) One seen key:** "once" is for the LAST dismissed goal and target (dismissing target B
   forgets A). Added to reading 2.
6. **(P3)** `GoalReachedSeen.debugResetForTests()` resets the read count; the provider file's
   `_kTokenWatchSites` count is 2 (the watch and the `ref.read` in `dismiss`);
   `GoalReachedSeen` never mentions the token.

## 12. Built (2026-12-06) and the mutation run

Built as sections 3 to 11 say. Notes:

- The OI of 8.5 is **OI-638** (four "target reached" rules with four windows). Decided 2026-12-07 ("one rule: within 0.5 kg"); the card's `past` is `targetReached` since `docs/plans/oi638-target-reached-one-rule.md`.
- The card's change line is computed from the two PRINTED weights
  (`weightChangeText(nowKg - startKg)` on the rounded values), so the lines agree.
- `GoalReachedSeen` has three test seams (`debugReads`, `debugReadOverride`,
  `debugWriteOverride`) and `debugResetForTests`.
- The signed-out test's case uses the typed `listen:` / `read:` hooks (a nullable state trips
  the dynamic `container.listen`, as that file documents).
- The slot test drives a fake notifier (the slot's contract: `dismiss()` returns a bool); the
  real notifier is the provider test's subject.

Tests: `test/contracts/goal_reached_rule_test.dart` (22), `test/contracts/
goal_reached_provider_behavioral_test.dart` (20), `test/home/goal_reached_slot_test.dart`
(14), one case (three windows) in `signed_out_provider_rebuild_behavioral_test.dart`, Test I
and one pin in the two day-rollover tests.

Mutations (28, each alone, exact-count replace, restored and compared): 27 red. Red: each
direction inverted; "at the target" excluded; a history with no approach accepted; the window
7 instead of 6; no window; a future day accepted; the window on the latest weigh-in instead of
the reached day; the marker without the target; the start as the first of the approach; a tie
resolved to the earliest; no rounding; the token check after the read; the null-owner return
in `build` (the read count caught it, although 11.1 claimed nothing for it); `dismiss` with no
owner check; no in-memory dismissed field; the field not cleared on a token change; `dismiss`
not writing; an unreadable mark treated as none; the same marker showing; the restore tick not
watched; another stored shape treated as none; the card tappable with one photo; the tap not
dismissing; the wrong latest photo; the rollover invalidation removed; the Home mount removed.

Survivor, explained: `dismiss` with no TOKEN check. Reading `state` inside `dismiss` makes
Riverpod rebuild a provider whose token changed, so the notifier already holds the new
account's state (null on the anonymous token) before the check runs, and a changed owner is
caught by the owner check. The token check is kept as the plain statement of the rule.
