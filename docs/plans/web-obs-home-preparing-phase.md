# Unit D: Home "preparing your next phase" (OI-646), plan v4

Board: `docs/plans/web-observations-2026-12-07.md` (observation 1, founder decision W6).
Tier: **L** by the session's reading of root CLAUDE.md 4.12.6 (it touches
`lib/shared/services/pro_phase_advance.dart`, blast radius `account` in
`docs/blast_radius.yaml:509`): two plan rounds, a plan-review record, a code review before the
merge. Execution: inline, worktree `web-obs-home-preparing`, one pull request. Client only: no
migration, no Edge Function, no stored value, no Hive key.

## 1. Symptom

Founder, web app, 2026-12-07, right after login as a PRO user whose phase had ended: Home
showed REST DAY with "WK 1 PHASE 5"; the Workout tab said it was generating; a moment later
Home showed the workout by itself.

## 2. Writers and readers (traced in code)

**The build.** After a foreground restore the restoring screen awaits the day rollover, whose
last lines fire `unawaited(_runEnsure(site: 'rollover'))`
(`lib/core/services/day_rollover_service.dart:447`; the background heal does the same at
`:191`). `ensureProPhaseAfterRestore` (`lib/shared/services/pro_phase_advance.dart:720`) runs
its checks synchronously, takes `withPhaseAdvanceLock` (`:109`) and calls `_runAdvanceWith`
(`:228`), which awaits `schedule.autoGenerateNextPhaseIfNeeded`
(`workout_schedule_read_service.dart:678`) -> `generateAndSchedule`. Write order inside the
generation: the plan window first (`MigratedKey.write(_planStartKey ...)` /
`_planEndKey`, `workout_schedule_read_service.dart:254-255`), then the day rows. After the
generation `commitPhaseAdvance` bumps `current_phase`. The ensure path then calls
`sync.bumpRestoreCompleted()` (`pro_phase_advance.dart`, inside the lock body), which repaints
the tabs.

**Home's readers.**
- `todayWorkoutProvider` (`lib/features/home/providers/home_provider.dart:544-557`): reads
  today's row once per build; it watches only the auth token.
- `_buildTodayRow` (`lib/features/home/screens/home_screen.dart:809-837`): the expired-phase
  cards only for `schedule == null && isPhaseExpired()`; anything else with a null row is drawn
  as a rest day (`type` defaults to `'rest'`, `:839`), with `PHASE $currentPhase` read
  non-reactively from `UserRepository.getProgress()` (`:853`).
- `aiInsightProvider` follows `todayWorkoutProvider` (`home_provider.dart:678`).

**Home's header line** (review 1, P1): `home_screen.dart:373-383` prints
`DAILY · MON 7 DEC · WK n · PHASE p`. `WK n` comes from `weekIdentityProvider`
(`train_provider.dart`, follows `currentPlanProvider` only); `PHASE p` is read non-reactively
from `getProgress()`.

**Why REST DAY and "WK 1 PHASE 5" show.** From the moment the window is written,
`isPhaseExpired()` is false while today's row does not exist yet (or `todayWorkoutProvider`
still holds the null it read before the rows landed): Home falls through to the rest branch.
The new window makes any rebuild print `WK 1`, while the phase counter is committed only AFTER
the rows and the plan push (`commitPhaseAdvance`, `pro_phase_advance.dart:310`; the push is
bounded at 20 s), so the phase still reads the OLD number. "WK 1 PHASE 5" is therefore the new
week beside the old phase, not the new phase.

**Measured (2026-12-07, live read of `user_progress`, one row, no write):** the one account at
phase 5 or above with activity today holds `current_phase` 6, and its last stored plan window
is 2026-11-09 to 2026-12-06: phase 5 ended on Sunday 6 December, and on 7 December the app
built phase 6. "WK 1 PHASE 5" on 7 December is exactly the state described above. No
`pro_phase_ensure` event row was found for that morning, so which of the three callers ran
(the splash pass, the rollover ensure or the heal ensure) is not known; all three run the same
body.

**A second window that this unit does NOT close** (review 1, P1-4): the returning-user path
(`restoring_screen.dart` `_goHome`) shows Home from the device's own Hive data while the cloud
restore is still writing. On a device whose local plan is older than the cloud's, Home can
draw a null today as a rest day between the restore of the progress row and the restore of
the schedule rows. It is not the founder's case (the measured row shows a real phase change
that morning), it has a different signal (the restore, not an advance) and a different honest
message; it is filed as its own open issue in this pull request (the founder's 2026-11-12
rule) with this trace.

## 3. Bug history (CLAUDE.md 4.1.5)

- `a4e2d9` (REG-1): the one-tap `PhaseGeneratingCard` for a PRO user whose splash pass failed.
- `d9b3e7`: the post-restore ensure; its code review (finding 1) made Train wait on
  `phaseAdvanceInFlight`. Home was not given the signal.
- Same class as `d9b3e7` finding 1 (a reader that draws from a half-written plan window while
  an advance is running): a recurrence on a second reader. Full diagnose template,
  `related_bugs: [a4e2d9, d9b3e7]`.

## 4. Fix

### 4.1 The signal (`pro_phase_advance.dart`)

A per-user COUNT of advances that are generating, and a listenable that ticks when it changes
(review 1: a bare bool is wrong when two bodies overlap with the lock switched off, and a
process-wide bool would show "preparing" to the next account after a switch mid-build):

```dart
final Map<String, int> _phaseBuildsByUser = <String, int>{};
final ValueNotifier<int> _phaseBuildTick = ValueNotifier<int>(0);

/// Ticks whenever a phase build starts or ends for any user.
Listenable get phaseBuildTick => _phaseBuildTick;

/// True while at least one phase advance is generating for [uid].
bool phaseBuildRunningFor(String? uid) =>
    uid != null && (_phaseBuildsByUser[uid] ?? 0) > 0;
```

Set in `_runAdvanceWith` only: after its two guards (`isPro()`, `isPhaseExpired()`) pass and
before `autoGenerateNextPhaseIfNeeded` is awaited, the count of
`uid = expectedUid ?? HiveUserSession.currentOwnerFullId` is raised (no uid: no signal); a
`try / finally` around the rest of the function lowers it (removing the key at 0) and ticks.
Mechanics (review 2, P3-1): `uid` is captured ONCE in a local before the `try` and the
`finally` lowers with that same local, never a second read of the owner (no key can leak on a
normal end, a declined commit, a throw or an owner swap); the raise is the statement directly
before the `try`, after `oldPlanEnd` is read; the tick is `value++`, never a bool (a 1 -> 1
change must still notify).
Review 1 verified that no `await` precedes that point on the ensure path (rollover ->
`_runEnsure` -> `ensureProPhaseAfterRestore` -> lock body -> `_runAdvanceWith` lines 238-273),
so the signal is true before Home's first build; on the splash and card paths
(`_advanceBootstrapped` awaits `ensureOpenedForCurrentSession` first) the window is not yet
written in that gap, so Home still shows the one-tap card there, not a rest day.

`_runAdvanceWith` is the one body behind the splash pass, the card tap and the ensure. Other
generating paths, none wired, each with the reason: `runGraduationPhaseAdvance` (a full-screen
route above Home; refreshes on return), the dev simulation (`simulation_service.dart`, debug
only), Train's plan repair `_autoGeneratePlan` and the bootstrapper's regeneration (they
rebuild the CURRENT phase, see section 7). `debugResetAdvanceLockForTests` clears the map; a
`@visibleForTesting debugSetPhaseBuildRunning(String uid, bool)` lets a widget test hold it.

How long it can stay true: generation writes the rows, then awaits the plan push (bounded at
20 s), then the counter is committed. On a slow network "preparing" can therefore show for up
to about 20 s although today's row already exists. The signal is deliberately held to the
commit: ending it earlier would show the new day under the old phase number.

### 4.2 The provider (`lib/features/train/providers/phase_build_running_provider.dart`)

`phaseBuildRunningProvider` (`Provider<bool>`): watches `authUserIdTokenProvider` (`'<anon>'`
returns false), listens to `phaseBuildTick` (listener -> `ref.invalidateSelf()`, removed on
dispose; the same bridge shape as `restoreCompletedTickProvider`, whose notifier is likewise
bumped from service code, never during a build) and returns
`SyncFlags.proPhaseEnsureEnabled && phaseBuildRunningFor(HiveUserSession.currentOwnerFullId)`.
The existing switch `disable_pro_phase_ensure` therefore returns every surface below to
today's behaviour, for all three callers (intended: one switch, no new one).

Readers:
- `TodayWorkoutNotifier.build` and the calendar-week notifier's build (`home_provider.dart`)
  `ref.watch` it after their `'<anon>'` return: both re-read Hive when a build starts and when
  it ends, whichever caller ran it (the splash pass and the card tap do not bump the restore
  tick). `aiInsightProvider`: while true, `Your next phase is being prepared.`
- `AiInsightNotifier.build` gets its OWN `ref.watch(phaseBuildRunningProvider)` (today it
  watches only `todayWorkoutProvider`).
- `CurrentPlanNotifier.build` (`train_provider.dart`, after its `'<anon>'` return):
  `ref.listen<bool>(phaseBuildRunningProvider, (prev, next) { if (prev == true && next ==
  false) ref.invalidateSelf(); });`. The FALSE edge only (review 3, P2-1: a rebuild on the
  true edge would read a window whose rows are not written yet, take the repair branch, turn
  Train to its full-screen generating view and unmount a card that is mid-tap; with the lock
  switched off it could even start the repair's own generation). Nothing rebuilds this
  provider while a build runs that does not rebuild it today; after EVERY caller's build it
  re-reads, so `weekIdentityProvider` (the header's `WK n`) and Train's list are fresh. A
  listener inside a notifier's build is reachable from a `ProviderContainer` test and works
  while Home is not mounted. `train_provider.dart` already imports `home_provider.dart`; the
  new provider file imports only `core/` and `shared/services/pro_phase_advance.dart` (no
  cycle).

### 4.3 Home (`home_screen.dart`)

One pure file `lib/features/home/services/home_today_slot.dart`:

```dart
enum HomeTodaySlot { preparing, generate, planExpired, day }
HomeTodaySlot homeTodaySlot({required bool building, required bool hasRow,
    required bool phaseExpired, required bool isPro});

/// The header's plan part: `WK 2 · PHASE 5`, or `NEXT PHASE` while building
/// (the week and the phase are mid-change and disagree).
String homeHeaderPlanSegment({required bool building,
    required String weekSegment, required int phase});
```

- `building` -> `preparing`; else `!hasRow && phaseExpired` -> `isPro ? generate : planExpired`
  (today's rule); else `day`.
- **`HomePhaseSlotCard`** (`lib/features/home/widgets/home_phase_slot_card.dart`, a
  `StatelessWidget` with `slot` and `onChanged`; review 2 P1 and review 3 P2-3: the cards
  must be a widget a test can pump, and the day body must NOT move into a closure, it keeps
  its own `ref.watch` calls where they are). Its build is the moved block:
  `final isPro = slot != HomeTodaySlot.planExpired; if (isPro) { return PhaseGeneratingCard(
  preparing: slot == HomeTodaySlot.preparing, onGenerated: onChanged); } return
  PlanExpiredCard(onRedoComplete: onChanged);`. ONE `PhaseGeneratingCard(` call for both
  `preparing` and `generate`: the same widget type at the same place by construction, so the
  card's State survives a flip (test 4b, `tester.state` identity) and a tap's continuation
  still finds a mounted State.
- `_buildTodayRow` keeps its name, its `ref` parameter and every line from `final type =`
  down unchanged (`device_pr_rule_caller_wiring_test.dart` slices that body). Its head
  becomes: `schedule` and `nutrition` watched as today; `final building =
  ref.watch(phaseBuildRunningProvider);` `final isPro =
  ref.watch(subscriptionInfoProvider).isPro;` (now watched on every build, not only on the
  expired branch: one more rebuild on a subscription change, no visible difference);
  `final slot = homeTodaySlot(building: building, hasRow: schedule != null, phaseExpired:
  WorkoutScheduleService.instance.isPhaseExpired(), isPro: isPro);` `if (slot !=
  HomeTodaySlot.day) return HomePhaseSlotCard(slot: slot, onChanged: () { the two
  invalidations of today });`.
- `pro_phase_expiry_surface_test.dart`, REPOINTED not loosened: the regex `if \(isPro\)\s*\{
  \s*return PhaseGeneratingCard` and the `PlanExpiredCard(` check read the new card file; the
  reactive `ref.watch(subscriptionInfoProvider).isPro` check stays on `home_screen.dart`.
  Before the move: `grep -rn "PhaseGeneratingCard\|PlanExpiredCard\|subscriptionInfoProvider"
  test/` and the nested CLAUDE.md rows that cite `_buildTodayRow`.
- The header line uses `homeHeaderPlanSegment`.

### 4.4 The card

`lib/features/train/widgets/phase_generating_card.dart`: new `final bool preparing` (default
false). When true: title `Preparing your next phase, Officer.`, body `Your new orders are being
drawn up. This takes a moment.`, and in place of the button a row with the small progress ring
and `PREPARING` in the mono label style; nothing is tappable. When false: exactly today's card.

Copy check against the Wardroom voice (the existing card's "Phase complete, Officer." / "fresh
orders"): same register, no exclamation, no paid tier named.

**Train is NOT changed by this unit** (v2 and v3 each tried; review 2 found the flag dead,
review 3 found a second site, `emptyWeekUnlockCopy` at `train/screen.dart:342`, the header's
phase number in `plan_header.dart`, and a card that could unmount mid-tap). The founder's
observation is Home; Train said "generating" for them. What Train shows during a build (the
old list or its generating view, on W5+ possibly the "Complete Phase III" line for the seconds
of the build, the header's old phase number) is exactly what it shows today, and is filed with
its trace in the open issue of section 7. Three rounds on that surface is the 4.12.1 signal to
ship the smaller converged piece.

### 4.5 What a user sees

- PRO, phase ended, opens the app or logs in: Home's today card reads "Preparing your next
  phase, Officer." and the header reads `NEXT PHASE` until the build ends (a few seconds; up
  to about 20 s on a slow network), then the new phase's day, with no tap.
- The build fails BEFORE the plan window is written: the one-tap card is back (today's
  fallback).
- The commit is declined after the rows are written (an owner change mid-build): Home shows
  the new day under the old phase number, no card. Pre-existing, stated in the diagnose doc
  and in the open issue.
- Train during the build: unchanged from today (4.4).
- The build throws AFTER the window is written (review 2, P2-1): this unit does not change
  what follows, and it is not the one-tap card. `isPhaseExpired()` is false with rows missing;
  Train's plan repair (`_autoGeneratePlan`) then rebuilds the OLD phase from today when the
  Train provider is alive, and Home can show a rest day until then. Pre-existing; stated in
  the diagnose doc and filed in the open issue of section 7.
- Another account signs in while the first account's build is still running: it sees its own
  state, never "preparing".
- Free users, and PRO users with no build running: no change.
- Home does not start a build itself.

## 5. Tests

1. `test/contracts/home_today_slot_test.dart`: the full truth table of `homeTodaySlot` (16
   rows), `homeHeaderPlanSegment` (both states).
2. `test/contracts/phase_build_running_signal_test.dart` (behavioural, on the harness of
   `pro_phase_ensure_current_behavioral_test.dart`: real Hive, a PRO user with an expired
   phase, `SyncService.debugPlanPushOverride` holding the plan push on a `Completer`, which is
   AFTER the rows and BEFORE the commit; the held push is always released by the test, never
   left to the 20 s bound):
   - while held: `phaseBuildRunningFor(uid)` is true; today's row of the new window is
     readable, `isPhaseExpired()` is false and `current_phase` is still the OLD number: the
     founder's "WK 1 PHASE 5" state, reproduced;
   - released: the signal is false, `current_phase` is advanced, and the tick fired for both
     edges;
   - a not-PRO user and a not-expired phase never raise it; a generation that throws, a
     generation that returns not-generated and a declined commit (an owner swap, as the A4
     group does) each end with the signal false;
   - two overlapping bodies (the lock switched off with `disable_phase_advance_lock`), BOTH
     started in the same synchronous turn as the existing case at `:588` does (a second body
     started after any await finds the phase no longer expired and never raises): the test
     asserts the tick fired twice for the two raises, and that the signal stays true after the
     FIRST body ends and until the second ends;
   - another uid reads false while the first uid's build is held (second session seeded as the
     A4 group does, `closeAll` + `openForUser`).
   (The instant between the window write and the first row cannot be observed on this harness;
   no claim is made about it.)
3. `test/home/home_today_provider_phase_build_test.dart`: `ProviderContainer` on real Hive:
   `todayWorkoutProvider` returns null; a row is written; the provider still returns null (the
   staleness); `debugSetPhaseBuildRunning(uid, true)` then `false` makes it return the row; the
   same for the calendar-week provider; `currentPlanProvider` does NOT rebuild on the true edge (a counter
   through `container.listen`; with the window moved and no row written its value still has
   `hasPlan` true) and DOES on the false edge (a row changed meanwhile is in the next value); with the
   build marked for ANOTHER uid `phaseBuildRunningProvider` stays false and nothing rebuilds;
   with `disable_pro_phase_ensure` set it stays false; `aiInsightProvider` returns the
   preparing sentence while true; the bridge removes its listener on dispose.
4. Widgets:
   a. `test/features/train/phase_generating_card_preparing_test.dart`: `preparing: true` shows
      the two lines and nothing tappable (a tap logs no `pro_phase_generate_tapped`).
   b. `test/home/home_phase_slot_card_test.dart` (pumps `HomePhaseSlotCard`; no Hive, no
      tap): `preparing` -> the preparing card; `generate` -> the one-tap card; `planExpired` ->
      `PlanExpiredCard`; a host that flips `generate` -> `preparing` -> `generate` keeps the
      SAME State object of the card (`tester.state` identity). The tap in flight across a flip
      is not pumped (it needs the real advance and real disk I/O inside `testWidgets`); the
      State identity is the property that tap relies on (`mounted` stays true).
5. Source pins in `home_screen.dart`, declared presence only with the reason (the Home screen
   has never been pumped; its rules are covered by tests 1, 3 and 4b): `_buildTodayRow`
   passes `building: building` where `building` is `ref.watch(phaseBuildRunningProvider)`
   and returns `HomePhaseSlotCard(` for a slot other than `day`; the header passes
   `building: ref.watch(phaseBuildRunningProvider)` (or the same local) to
   `homeHeaderPlanSegment`. A call site passing a constant fails the pin.
6. `pro_phase_expiry_surface_test.dart`: repointed as in 4.3; the Train and splash groups
   unchanged.

Mutations (rule 21), each APPLIED (`grep -c`) and run against the named test; a compile error
is not counted; the diagnose doc records the red count per mutant: the signal never raised (2);
raised before the guards (2); not lowered on a throw (2); lowered only after a successful
commit (2); a bool instead of a count (2); keyed by one constant instead of the user (2, 3);
the `finally` re-reading the owner (2); `homeTodaySlot` ignoring `building` (1); `building`
only when expired (1); `todayWorkoutProvider` not watching the provider (3); the calendar
provider not watching it (3); `aiInsightProvider` not watching it (3); `currentPlanProvider`'s
listener removed (3); that listener firing on the true edge too (3); the provider ignoring the
kill switch (3); the provider's listener not removed (3); the header helper ignoring
`building` (1); the card's button tappable while preparing (4a); the slot card building two
different widgets (4b); a `home_screen.dart` call site passing `building: false` (5).

## 6. Documents

Diagnose doc (full template; id grepped for a collision first); `docs/sot_registry.yaml`
(concept `phase_build_running_signal` with `behavioral_test_path:` =
`test/contracts/phase_build_running_signal_test.dart`; the line ranges of every registered
method below the edits recomputed from anchors); `lib/features/home/CLAUDE.md` (today slot and
header rule), `lib/features/train/CLAUDE.md` (the expired-PRO pitfall row gains `preparing`),
`lib/core/services/CLAUDE.md` (the ensure's surfaces); the context-artifact budget checked
after those edits; `docs/plan-reviews/web-obs-home-preparing.md` (account tier: two rounds or
more, `bpass: accepted` after the code review); the board; OI-646 closed and archived; the new
open issue for the restore window (section 2).

## 7. Out of scope, with the reason

- `CurrentPlanNotifier._autoGeneratePlan` (`train_provider.dart:874`) has no PRO check and
  takes no lock (it only waits for an advance that is ALREADY running). It rebuilds the
  CURRENT phase when the plan is missing and never advances one. Review 1 found one rare
  overlap: if the repair starts first and an ensure starts next, the two generate at once and
  this unit's signal does not cover the repair's writes. Pre-existing, needs a missing plan on
  an expired PRO account; recorded in the diagnose doc as a stated residue and added to the
  open issue above (same family: Home or Train drawing from a plan that another writer is
  mid-way through).
- Train during a build (4.4): the hero slot, `emptyWeekUnlockCopy` (`train/screen.dart:342`)
  and the header's phase number (`plan_header.dart`) do not read the signal. Filed in the same
  open issue with the three review findings as its trace.
- The same open issue carries, each with its trace: the declined commit (4.5); the throw after the window write (4.5);
  the returning-user restore window (section 2; the restore's write order progress / window /
  rows is read and cited in the issue before it is filed); a mid-build invalidation from an
  unrelated source (a health sync) can redraw the calendar strip from the half-written week;
  `phaseRepeatNudgeProvider` is not invalidated after an advance on the ensure and splash
  paths. After the false edge the ensure path also bumps the restore tick, so the strip and
  the streak chip rebuild twice (harmless).

## 8. Review rounds

- Round 1 (one context-blind seat, v1): not converged, 4 P1: the header line is where "WK 1
  PHASE 5" is printed and the plan did not cover it (it is the new week beside the OLD phase);
  the signal was process-wide, not per user; a bool breaks with two overlapping bodies; a
  second window (Home during an unsettled restore) was neither closed nor named. All four are
  answered in v2 (4.1 to 4.3, section 2), together with its P2 / P3: the 20 s bound stated,
  the card-tap order pinned by a test, the false edge invalidating `currentPlanProvider`, the
  unobservable instant dropped from the tests, Train's hero slot given `preparing`, the other
  generating paths listed. v2 also adds the live measurement that settles which cause the
  founder hit.
- Round 2 (one context-blind seat, v2): not converged, 1 P1 and 5 P2: the Home wiring had no
  behavioural test and the false-edge invalidation sat in a screen listener (now: the provider
  watch in `CurrentPlanNotifier.build` and the pumpable `HomeTodayGate`); "the build fails: the
  one-tap card is back" was false for a throw after the window write (4.5 corrected, residue
  filed); the two-bodies case only works when both start in one synchronous turn (test 2);
  Train's `preparing` was dead code (4.4: the slot now follows the signal); compile failures
  are not mutation proofs (section 5 names the test per mutant); the restore window stays a
  filed issue with its write order verified. Its P3 notes on the signal mechanics are in 4.1.
- Round 3 (one context-blind seat, v3): no P1, not converged on 5 P2: a true-edge rebuild of
  `currentPlanProvider` reads a half-written window (now: false edge only, by a listener in
  the notifier's build); Train had a second site and could unmount a card mid-tap (Train is
  out of this unit, filed); the `dayBuilder` closure would have registered watches on the
  wrong element (no closure: only the cards move, into `HomePhaseSlotCard`); the Train screen
  CAN be pumped, so presence-only was the wrong label there (moot, Train unchanged) and the
  Home call sites needed a pin on the argument (test 5); a declined commit does not bring the
  card back (4.5 corrected). P3: the not-generated and declined cases added to test 2, the
  insight provider's own watch, no in-flight tap inside `testWidgets`.
- Round 4 (one context-blind seat, v4): **converged**, no P1, no design-changing P2; its text
  and test corrections are section 9 and bind the build.

## 9. Binding amendments from round 4

1. **A failed build now starts Train's repair at the false edge (4.5 corrected).** After a
   throw past the window write, the false-edge rebuild of `CurrentPlanNotifier` runs at once
   (when that provider is alive), finds week 1 without workout rows and takes its repair
   branch (`_autoGeneratePlan`; the lock is already released, so the wait at
   `train_provider.dart:889` does not apply): the OLD phase is regenerated from today. Before
   this unit the same repair ran only when something else rebuilt the provider. Stated in the
   diagnose doc and in the open issue; not restricted to a successful commit (that would need a
   second signal).
2. A build that raises and lowers inside one refresh turn delivers no edge (false -> false is
   coalesced). That only happens when nothing was written; harmless, stated here.
3. `invalidateSelf` from the tick listener must never run during a widget build: every caller
   raises from a service callback or after an await (verified by round 4); a comment at the
   raise says so.
4. During the build the weekly strip keeps the pre-build week (the true-edge read happens
   before the window is written on the ensure and splash paths). Stated in 4.5's sense and in
   the open issue.
5. `test/home/header_layout_test.dart:36` pins `PHASE $currentPhase` in `home_screen.dart`;
   after the header moves into `homeHeaderPlanSegment` it would pass on the `workoutTag` line
   alone. Repoint it to the helper's file and add the behavioural assertion in test 1.
6. Test 5's pins cover ALL FOUR arguments of the `homeTodaySlot` call in `_buildTodayRow`
   (`building:` the watched provider, `hasRow: schedule != null`, `phaseExpired:` the
   `isPhaseExpired()` call, `isPro: isPro` with `isPro` the reactive watch) and both
   invalidations inside `onChanged`. The repointed regex in the card file is a presence pin
   only; the PRO routing is proven by the truth table of test 1.
7. The "generation that throws" case of test 2 uses a seam INSIDE generation (an empty exercise
   box or a missing profile, whichever the harness reaches); a throwing push is swallowed and
   does not exercise the path.
8. Mutant list: "listener condition weakened to `next == false`" and "map key not removed at
   0" are EQUIVALENT mutants and are not claimed as killed (the second gets a
   `@visibleForTesting` emptiness check instead).
9. Tier wording: M by the literal 4.12.6 list, run as L by choice (the record and the code
   review are required anyway by the account-tier file).
