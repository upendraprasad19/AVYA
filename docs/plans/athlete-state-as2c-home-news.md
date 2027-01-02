# AS2c: the Home card "new in your Captain's Log" (design decision 13)

Fourth AS2 landing. Base: `main` after AS2b2 merges (its code, stacked on AS2b1, is in the worktree `as2b2-weight-direction`). Design §5 AS2. Status: v3.2 (rounds 1 and 2 and two confirming passes folded). Tier: account by the plan's rows in `blast_radius.yaml`, platform if a document lifts it; classified on the real diff. Execution: inline, one worktree. Behind AS2b1's flag `enable_captains_log` (default OFF); no new flag. No server change. Free for everyone.

## Goal

When the Captain's Log can say something it could not say before, Home says so on one small card, for that day. A tap opens the log; the X puts the card away.

## Not in this landing

A push, a dialog, a badge, a number or a fact on Home, any new fact. The coach's links are AS6a. No existing Home card changes. Where the later proposal card (AS3a) stands is AS3a's plan.

## D1. One stored note decides everything

`userBox['captains_log_announced']`: a Map, `CaptainsLogKind.name` -> the IST day the entry was announced (`2026-12-21`), or `read` once the user has put the card away or opened the log, or was known at the first look. Local only, never pushed or restored.

- **No look before the user's data is whole.** A look needs `SyncService.restoreSettledForCurrentUser` (the per-account marker the streak decay already waits for) and a log that is not null. Without either nothing is stored or counted, by any of the three calls of D2. So a brand-new account gets its baseline at its second start, and a start with no network, a failed restore, or one with a failed workout, plan or profile part shows no card; the next good start does.
- **The first look** (no map stored) stores every kind known then as `read` and shows nothing, even when that is none: an empty map is stored. It is the baseline. For a new user who starts the app again before the first bar (three full days of food) it is empty, so whatever comes later is news, also two at once. One who only ever resumes it has no look until a real start; what is known by then becomes baseline and is never announced on Home (it is in the log all the same). Lost news, never false news. After a reinstall, a new phone or a sign-in it holds what the user's restored logs already show, so nothing old is called new. Stated limit: the marker covers the workout, plan and profile rows; a food or weight restore that failed on its own does not hold it back. Then the entries that need those rows can be announced once, at a later start, although the user had them before the reinstall. One wrong card for a day; no wrong fact, because the entry itself is true.
- **To announce, on every later look:** kinds that are `known` and have no entry. `noPattern`, `needsMore` and `failed` never are; a kind that falls under its bar and comes back already has its entry.
- **On the card:** the kinds whose stored day is today. An ignored card stays for the day, over restarts, and is gone tomorrow.
- A stored value that is not a Map, or a box that cannot be read: no card and no write. Entries with names this build does not know are kept as they are. A known name with any value but a day counts as `read`.

Two pure functions in `lib/features/profile/services/captains_log_announced.dart`: `afterLook(Map? stored, Set<CaptainsLogKind> known, String today)` gives the entries to add (null: nothing to write), `announcedOn(Map stored, String day)` the kinds for the card. The same file has the class `CaptainsLogAnnounced` with the one read and the one write (both caught, the write puts a fresh `Map<String, String>`-valued copy).

## D2. Who does it, and when

`captainsLogNewsProvider` (`lib/features/profile/providers/captains_log_news_provider.dart`): a `Notifier<List<CaptainsLogKind>>`, empty at first. `build()` watches the auth token, so a sign-out or an account switch empties it. `check()`, `markRead()` and `opened(Set<CaptainsLogKind> known)` share ONE guard: the flag is on, the token and the Hive owner are those of the build, and the restore marker is set (its read is caught: no sync service is "not set"); otherwise nothing happens. So a log opened before the restore is done cannot leave a half-filled map behind.

Each reads the box and ENDS by setting the state from the result and today's day. So a check on a new day removes yesterday's card.

- `check()`: when the last whole look was not today, and a kind has no entry or no map is stored, it reads `captainsLogProvider` ONCE. `ref.read` of the auto-dispose log computes it and lets it go; the providers under it stay but rebuild only when read (round 1, A1). Today is `istDateStr(nowWall())`.
- `markRead()`: `read` for the kinds on the card. `opened(known)`: `read` for every known kind.

`CaptainsLogNewsSlot` calls `check()` at its first frame, on app resume, and when `restoreCompletedTickProvider` moves. The tick also moves for other reasons (streak settle, next phase); once a day has had its whole look those calls cost a box read. The background restore bumps the tick last, after the marker is set, so the first whole look of a start happens there, or at mount when the restore was awaited.

An entry that reaches its bar while the app is open is announced at the next start on a later day, or on resume then. Accepted: the log reads weeks, and a look costs about 76 ms in a debug build on a big log, which must not run on every water tap.

## D3. The card

`CaptainsLogNewsSlot` (`lib/features/home/widgets/captains_log_news_slot.dart`), a stateful consumer that owns its triggers, so `home_screen.dart` gains ONE line, directly after `const GoalReachedSlot(),`:

`if (CaptainsLogFlag.enabled) const CaptainsLogNewsSlot(),`

That is the design's "mounted slot stack". It must be near the top: Home's list is lazy, and a slot far below would not be built, so it would never look. It is the last of the notices about the user, above only the web install banner. OFF: Home's list has the children it has today and no provider of this landing exists. (The dev panel's toggle shows after Home rebuilds, like the other dark flags.)

The look is that of the other notices (`AppColors.card`, `AppRadius.cardM`, the accent border at 0.33, the same margins): an `InkWell` over the body only and a separate 44 px X beside it, as `GoalReachedSlot` does, so the two buttons never nest. No existing card is touched.

Eyebrow `NEW IN YOUR CAPTAIN'S LOG` (wraps), then one line: `Your logs now show: weight direction.` Two: `training days and weight direction`. More: `training days, weight direction and usual foods`, in the log's order. The names are the entry titles in lower case, so there is no second list. No value is printed: a weight line on Home would announce itself to a user who did not ask, and the other lines are too long.

Tap: `markRead()`, then `context.go('/profile/captains-log')`. The user is then in the Profile tab, where the log lives; its back arrow goes to Profile, as when any Home card opens another tab.

The screen becomes a stateful consumer and calls `opened(...)` after a frame that shows a known entry Home has not been told of in this opening (code review: a retry, or a meal logged meanwhile, can bring one while the log is open).

## D4. Copy

Psychology pass (retention stage): a small, true reward for logging that names what the user's own work filled in; one card, one action; no streak threat, no urgency, no number that could read as a verdict. Wardroom voice: plain, factual, the feature's own name. The words go on the founder's list for the flip (OQ-AS2).

## D5. Tests (each red before the code)

- T1 pure: every state of an entry; the first look with none, one and five known; a later look with one and two; today, yesterday, `read`, junk values, unknown names, a wrong type; the sentence for 1, 2, 3 and 5 kinds; the enum names pinned.
- T2 the notifier, plain `test`s over real Hive with the marker set through its seam: no look before the marker, and none counted; baseline then news; the card survives a new container the same day and is gone the next day (`setTestClock`), also when no look is due; a second look the same day and a full map do not read the log (counted by an override that counts builds); two writes in one tick both land; `markRead` and `opened` after an account switch, and before the marker, write nothing; a box cleared under it.
- T3 the slot pumped alone in a real container (no test in the repo mounts all of Home, and this one does not need to): the REAL `bumpRestoreCompleted()` after rows are written raises the card; resume on a new day; X, tap, semantics (two separate buttons), 320 px at text scale 2.0.
- T4 a source pin of the one Home line: its condition and its place; and that no other file mounts the slot. Flag off: the slot is not in the list, and the notifier's own guard refuses (a direct `check()` creates no log provider).
- T5 the screen empties a waiting card, once per opening; the existing screen tests get the new provider's guard for free (flag off in them) or an override; the route from Home through the real router.
- Mutants: each rule of D1, each clause of the guard, the once-a-day limit, the marker, the state set at the end of `check()`.

## D6. Docs

`sot_registry.yaml` (concept `captains_log_announced`), `naming_conventions.md`, `blast_radius.yaml` (account rows for `captains_log_news_provider.dart` and `captains_log_announced.dart`), Home and profile `CLAUDE.md`, `functionality-flow.md`, `athlete-state.md`, the ledger entry of `enable_captains_log` (words, deletion list), OI-705 (its blocker is this landing).

## Review log

Round 1, seat A (wiring) and seat B (user view): `needs-changes`, no P0, six P1.

| Finding | Answer |
|---|---|
| B an ignored card comes back at every start | D1: it stands for one day |
| A, B opening the log another way cannot clear the card | `opened()` on the one notifier |
| A two writes can lose one another | `_pending` over the box |
| A a restore check may read old data | no look before the marker; the tick is bumped after it; tested with the real tick |
| A with the flag off, Home's hooks would create providers | no hook in Home; the slot is not in the list |
| B "new" is false after a reinstall or sign-in | the baseline of the first whole look |
| A, B a null log must not count | D2 |
| A shared card extraction: a third and fourth copy, unpinned | no extraction, no existing card touched |
| A back arrow lands on Profile | said and tested |
| A marking from `build` writes at every rebuild | once, after the first frame |
| A the unit is large | the goal-reached rule, the extraction and the Home hooks are gone |
| B up to eight cards above the calendar | accepted: it is in the stack the design names, last of the notices, for one day at a time |
| B value lines too long or unwelcome on Home | no values |
| B copy pass missing | D4 |
| B AS2d's entries each raise a card | one card for the day; the sentence is true for them |
| A OFF adds a child | conditional child |

Round 2, a fresh seat: `needs-changes`, no P0, one P1.

| Finding | Answer |
|---|---|
| P1 the slot stood where a lazy list may never build it | back in the notice stack |
| P2 "two or more known" is the wrong test for an old log, both ways | the restore marker and a baseline |
| P2 yesterday's card could survive midnight | every call ends by setting the state from the map |
| P2 waiting for a frame that may not come | the tick is acted on directly |
| P2 only one of three writers was guarded; a cleared box; a wrong map type | one guard; `_pending`; a fresh copy |
| P2 no test mounts Home | the slot alone, plus a source pin |
| P2 the X inside a tappable card | body and X side by side |
| P2 no path for the notifier | named, with its tier row |
| P3 grammar, second copy of the names, the clock | D3, D2 |

Confirming pass 1 (the round 2 seat, on v3): every round 2 finding closed; two new P2.

| Finding | Answer |
|---|---|
| P2 the marker does not cover food and weight rows | stated limit in D1, with what it can cost |
| P2 `opened` before the marker would destroy the baseline | the marker is part of the one guard; T2 |
| P3 a new sign-up, an offline start, a throwing marker read | D1, D2 |
| P3 the card is not checked against what is still known | not done: only a user who deletes logs the same day sees it, and the tap opens the live log |

Confirming pass 2 (same seat, on v3.1): no P0 to P2, every answer holds. It asked for one sentence of D1 to be corrected (a user who never restarts the app); corrected as asked in v3.2.

**Build note (v3.3).** The overlay of not yet landed writes (`_pending`, round 1's answer to "two writes can lose one another") is gone. Three deliberate breaks of it stayed green, and Hive 2.2.3 says why: `BoxImpl._writeFrames` puts the frames into the key store before it awaits the disk, so a `put` is readable at once and a later call in the same stretch builds on it. The test "two changes in one stretch both land" stays.

**Deliberate breaks.** 47 in the first run: 38 red. Of the 9 that stayed green, 4 were in the overlay above, now deleted; the other 5 (the token clause, the once-a-day limit, a second `read` written over the first, a redraw with nothing changed, telling Home twice in one opening) each got a test and are red. 8 more on the simplified notifier: all red.
