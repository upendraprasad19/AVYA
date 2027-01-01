# Weight photo timeline, slice 3, PR 3a: then vs now

Programme board `docs/plans/weight-photo-timeline.md`, founder decision **D13**: "Then vs now:
drag slider between two photos with the weight difference. Starts with first and latest; the
user can pick any two." Slice 3 is cut into three PRs from the start (lesson of slices 1b and
2b: one converged piece at a time): **3a then vs now** (this plan), **3b the goal-reached card**
(D14), **3c photo rings on the Reports weight chart and the export rule** (D16). 3b and 3c get
their own plans and two rounds each.

Tier: `account` (it adds strings to `lib/core/copy/progress_photo_copy.dart`; everything else is
`lib/features/profile/**`, feature). Execution inline, one worktree (`weight-photo-then-vs-now`).
Not a bug fix. No migration, no Edge Function, no server change, no new stored key.

## 1. What the user gets

- In the photo viewer (opened from a gold ring on the Home weight graph), when the user has two
  or more photos, a **THEN VS NOW** button in the top row.
- It opens a full screen with two photos in ONE frame: the older on the left, the newer on the
  right, divided by a vertical gold line with a round handle. Dragging the handle (or tapping
  anywhere on the photo) moves the line, uncovering more of one photo and less of the other.
- Under the frame: each photo's date and weight, and one line with the difference, for example
  `−3.2 kg in 54 days`.
- It starts with the first and the latest photo. Tapping either date opens a list of the user's
  photos (date and weight, newest first) to choose another; the two chosen photos are always
  shown older on the left.
- Free for everyone (viewing is free: D2). Nothing is shared or exported from this screen
  (a shareable card is D18, not in this programme).

Readings for the founder (not blocking, go on the board): the button lives in the photo viewer
(not a new row in Profile > Photos); the pick list shows dates and weights, not thumbnails
(each thumbnail would be a full photo download); no pinch-zoom on this screen (a drag moves the
divider).

## 2. Ground truth (base `main` at `035bc75d2`; verify every line)

- The viewer `lib/features/profile/screens/photo_timeline_viewer.dart`: constructor
  `PhotoTimelineViewer({required initialPhotoId, required group})`; opened only by
  `Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, ...))` from
  `lib/features/home/widgets/home_weight_trend_card.dart` (no go_router route); no AppBar: a
  48 px top row with the close button (key `photo_viewer_close`), a `Spacer` and the counter
  (key `photo_viewer_counter`); it closes itself exactly once (`_closeOnce`) on any
  `authUserIdTokenProvider` change (`ref.listenManual`) and when no photo is left.
- The photo list: `photoTimelineProvider` (`lib/features/profile/providers/
  photo_timeline_provider.dart`), `PhotoTimelineEntry {id, storagePath, day, takenAt, weightKg}`,
  oldest first by (`takenAt`, id).
- Bytes: `progressPhotoBytesProvider(storagePath)` (`FutureProvider.autoDispose.family<Uint8List?,
  String>`, null on the anonymous token); RETRY in the viewer is
  `ref.read(progressPhotoBytesSourceProvider).evict(path)` then
  `ref.invalidate(progressPhotoBytesProvider(path))`. The viewer draws
  `Image.memory(data, fit: BoxFit.contain, cacheWidth: 2048, gaplessPlayback: true,
  errorBuilder: ...)`.
- A photo's weight: `photoTimelineWeightFor(photo, weighIns)` and the date label
  `photoTimelineDateLabel(day)` in `lib/features/profile/services/photo_timeline_view.dart`;
  weigh-ins from `weightHistoryProvider`.
- A change in words: `weightChangeText(double?)` and `roundChange` in
  `lib/core/utils/weight_change.dart` (`+1.2 kg`, a Unicode minus, `0.0 kg`).
- Copy: `ProgressPhotoCopy` in `lib/core/copy/progress_photo_copy.dart` (const-only file; no em
  dash; no line names a paid tier).
- No before / after widget, no `ClipRect` use (except the app frame), no horizontal drag handler
  exists in `lib/`.
- The pin `test/contracts/signed_out_provider_rebuild_behavioral_test.dart` `_kTokenWatchSites`
  counts mentions of `authUserIdTokenProvider` per file under `lib/` (the viewer: 1); a new file
  that mentions it needs an entry, and a `_cases()` entry only if a provider `build()` in it
  reads a box.
- Everything on these screens is in kg.

## 3. Design

### 3.1 Pure rules: `lib/features/profile/services/photo_then_vs_now.dart`

```dart
/// The pair to show: the two ids if both still exist and differ, else the oldest and the
/// newest photo; null with fewer than two photos. Always older first.
({PhotoTimelineEntry then, PhotoTimelineEntry now})? thenVsNowPair(
    List<PhotoTimelineEntry> photos, {String? thenId, String? nowId});

/// The divider's position (0..1 of the frame's width) for a touch at [dx].
double thenVsNowSplit(double dx, double width);   // clamp; width <= 0 -> 0.5

/// "−3.2 kg in 54 days", "−3.2 kg, same day", or (a weight missing) "54 days apart";
/// null when both are missing AND the days are equal.
String? thenVsNowDifference({double? thenKg, double? nowKg, required int days});

int thenVsNowDays(PhotoTimelineEntry then, PhotoTimelineEntry now);  // by `day`, never negative
```

- "Older first" is decided by the list's own order (index in `photos`, which is (`takenAt`,
  id)), so two photos of one day keep a stable order.
- The change is `roundChange(nowKg - thenKg)` worded by `weightChangeText`; the copy functions
  only join the parts.

### 3.2 The screen: `lib/features/profile/screens/photo_then_vs_now_screen.dart`

`PhotoThenVsNowScreen` (`ConsumerStatefulWidget`, no constructor arguments besides the key).
State: `_thenId`, `_nowId` (ids, never indexes; null = the default), `_split` (0.5 at start),
`_closing`.

- `build`: `photos = ref.watch(photoTimelineProvider)`; `pair = thenVsNowPair(photos, ...)`;
  `pair == null` -> `_closeOnce()` in a post-frame callback and an empty scaffold. So a photo
  deleted elsewhere while the screen is open falls back to the default pair, and the screen
  closes when fewer than two remain.
- Closing: the viewer's own pattern. `_closeOnce` (`_closing` + `mounted`; `pop()` when it is the
  current route, `Navigator.removeRoute` otherwise), called by the close button, by the
  `pair == null` case and by a `ref.listenManual(authUserIdTokenProvider, ...)` in `initState`
  on ANY token change. (One mention of the token in this file: registered in
  `_kTokenWatchSites` as 1; no `_cases()` entry, the file declares no provider.)
- Layout (top to bottom, `Scaffold(backgroundColor: AppColors.bg)`, `SafeArea`):
  1. 48 px top row: close button (key `then_vs_now_close`), title `ProgressPhotoCopy.thenVsNowTitle`.
  2. `Expanded`: the compare frame (3.3).
  3. Two tappable labels in one row (keys `then_vs_now_pick_then`, `then_vs_now_pick_now`):
     `THEN` / `NOW` eyebrow, the date, the weight (`86.4 kg`, or nothing when unknown), each with
     a small chevron so the tap target is visible (Wardroom pitfall: a tap-to-edit needs an
     affordance).
  4. The difference line (key `then_vs_now_difference`), omitted when null.
- Styles: `AppColors` and `AppTypography` only, as the viewer.

### 3.3 The compare frame (a private widget in the same file)

A `LayoutBuilder` -> `GestureDetector` (`onHorizontalDragStart`, `onHorizontalDragUpdate`,
`onTapDown`: each sets `_split = thenVsNowSplit(localPosition.dx, width)`) around a `Stack`:

1. the THEN photo, filling the frame;
2. the NOW photo, filling the frame, inside `ClipRect(clipper: _RightOf(_split))` (a
   `CustomClipper<Rect>` returning `Rect.fromLTRB(size.width * split, 0, size.width,
   size.height)`; `shouldReclip` on a changed split);
3. the divider: a 2 px `AppColors.accent` line at `x = width * _split` and a 36 px round handle
   (key `then_vs_now_handle`), both inside an `IgnorePointer` (the frame's detector owns the
   gesture, so the handle cannot swallow a drag);
4. `THEN` and `NOW` tags in the bottom corners.

Each photo is `ref.watch(progressPhotoBytesProvider(entry.storagePath))`:
- data: `Image.memory(bytes, fit: BoxFit.cover, cacheWidth: 2048, gaplessPlayback: true,
  semanticLabel: ..., errorBuilder: -> the failed tile)`. `cover` on both, so the two photos
  share one frame whatever their shapes; a `SizedBox.expand` around each.
- loading: a skeleton tile (the viewer's look); null or error: a failed tile with RETRY (key
  `then_vs_now_retry_then` / `_now`) that does what the viewer's RETRY does for that path.
- No `InteractiveViewer` (a horizontal drag is the divider).
- Semantics: the frame is a slider to assistive tech (`Semantics(slider: true, value: '<n>
  percent', onIncrease / onDecrease moving the split by 0.1`).

### 3.4 Picking a photo

Tapping a label opens `showModalBottomSheet` (on the screen's own navigator) with a `ListView`
of ALL photos, newest first: date, weight when known, a check on the one currently in that
slot; the photo held by the OTHER slot is shown disabled (the two must differ). Choosing sets
`_thenId` or `_nowId`; `thenVsNowPair` then orders them, so picking a photo newer than NOW for
the THEN slot simply swaps their sides. Row keys `then_vs_now_option_<id>`.
The sheet reads the list it was opened with; if the account changes while it is open the
screen's `_closeOnce` removes the screen's route from under it and the sheet (a route above)
is popped first: `_closeOnce` pops until the screen's route is gone (the viewer's
`removeRoute` handles "not current"; here the sheet is the only route this screen can have
above itself, so `_closeOnce` first pops it when `ModalRoute.of(context)?.isCurrent == false`).

### 3.5 The door

`photo_timeline_viewer.dart`, top row: between the close button and the counter, a `TextButton`
(key `photo_viewer_compare`, label `ProgressPhotoCopy.thenVsNowOpen`) drawn only when
`photos.length >= 2`. `onPressed`: return when `_closing`; else `Navigator.of(context).push(
MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const PhotoThenVsNowScreen()))`.
The viewer stays underneath; on a token change both close themselves (each owns its listener;
the viewer's `_closeOnce` already removes its route from under another).

### 3.6 Copy (`ProgressPhotoCopy`)

`thenVsNowOpen = 'THEN VS NOW'`, `thenVsNowTitle = 'Then vs now'`, `thenVsNowThen = 'THEN'`,
`thenVsNowNow = 'NOW'`, `thenVsNowPickTitle = 'Choose a photo'`,
`thenVsNowChangeInDays(String change, int days)` -> `'$change in $days days'` (`1 day` for 1),
`thenVsNowChangeSameDay(String change)` -> `'$change, same day'`,
`thenVsNowDaysApart(int days)` -> `'$days days apart'` (`1 day apart`),
`thenVsNowSliderValue(int percent)`, `thenVsNowLoadFailed` reuses `viewerLoadFailed`, RETRY
reuses `viewerRetry`.

## 4. Risks

| Risk | Cover |
|---|---|
| Another account's photo is drawn after an account switch | The bytes provider's owner rule (unchanged); the screen closes on any token change; nothing is cached by the screen itself. Test. |
| The screen outlives its photos | `thenVsNowPair` re-decided every build from the live list; null closes once. Tests: one of the pair deleted, both deleted, only one photo left. |
| The handle swallows the drag, or a drag scrolls something | One detector on the frame, the handle is `IgnorePointer`, nothing scrollable inside the frame. Widget test drags from the handle's centre. |
| Two tall or two wide photos line up badly | `BoxFit.cover` in one shared frame (stated; the photos are the user's own framing). |
| Two full photos in memory | The memory source holds 8; `cacheWidth: 2048` as the viewer. |
| The pin on token mentions | `_kTokenWatchSites` gains the new file with 1; the viewer stays at 1 (the button adds no mention). |
| A double close (token change while the sheet is open) | `_closeOnce` latch; test with the sheet open. |

## 5. Tests

1. `test/contracts/photo_then_vs_now_test.dart` (pure): the pair table (no photos, one, two,
   many; ids given in either order; one id gone; both gone; the same id twice; two photos of
   one day keep list order); the split table (inside, below 0, beyond the width, zero and
   negative width); the difference table (loss, gain, zero, 1 day, same day, a missing weight
   on either side, both missing with and without days); `thenVsNowDays` across a month and for
   the same day.
2. `test/profile/photo_then_vs_now_screen_test.dart` (the viewer test's harness: overrides of
   `photoTimelineProvider`'s inputs, `weightHistoryProvider`, the bytes source and the token):
   - opens on the oldest and the newest; dates, weights and the difference line shown;
   - a drag on the frame moves the divider: the NOW clip's left edge follows the finger and
     stops at both ends; a tap jumps it; a drag that starts on the handle works;
   - picking another THEN changes the left photo and the line; the other slot's photo is
     disabled in the list; picking a photo newer than NOW for THEN swaps the sides;
   - a photo of the pair disappears: the default pair; fewer than two left: closes once;
   - a token change closes once, also with the pick sheet open, and nothing of the old user
     stays on screen;
   - one side fails to load: its failed tile and RETRY (evict + reload observed), the other
     side still shown;
   - a weight unknown on one side: no weight, the "days apart" line.
3. `test/profile/photo_timeline_viewer_test.dart`: the THEN VS NOW button is absent with one
   photo, present with two, and opens the screen; pressing it twice quickly opens one screen
   (the second press finds the route already pushed: guarded by a `_comparing` flag reset when
   the pushed route completes).
4. `signed_out_provider_rebuild_behavioral_test.dart`: the map entry.

Mutations (each alone, exact-count replace, sources restored and compared): the pair not
ordered; a gone id kept; the same id allowed twice; fewer than two not null; the split not
clamped (each end); the clip on the wrong side; the handle not ignoring pointers; the token
listener removed; `_closeOnce` without its latch; the other slot not disabled; the difference
sign inverted; days by `takenAt` instead of `day`; the button shown with one photo; RETRY
without the evict.

## 6. Docs

`lib/features/profile/CLAUDE.md` (the viewer row gains the door and the screen),
`docs/naming_conventions.md` ("then vs now": NOT the Progress Comparison screen, which compares
stat snapshots), the board (slice 3 split into 3a / 3b / 3c with the readings of section 1),
the artifact.

## 7. Open points for the reviewer

1. Does a `Navigator.push` from the viewer (itself a pushed full-screen dialog over the Home
   tab's navigator) close cleanly on sign-out as described: which navigator holds the routes,
   and does the viewer's `_closeOnce` (`removeRoute`) still work with this screen above it?
2. Is 3.4's handling of the open pick sheet at a token change right, or is there a simpler
   correct way (for example opening the sheet with `useRootNavigator: false` and letting
   `removeRoute` of the screen leave the sheet to be popped)? Name the exact calls.
3. Is `ClipRect` + `CustomClipper<Rect>` over two `BoxFit.cover` images testable as section 5
   says (how does a widget test read the clip)? Is anything in section 3 untestable?
4. Does any existing test or gate pin the viewer's top row or its widget count, the copy file's
   shape, or forbid a new `Navigator.push` in `lib/features/profile/**`?
5. Is the `account` tier call right, and is anything missing that a careful engineer needs
   decided before building?

## 8. Review round 1 (verdict: NOT converged; 2 P1, 6 P2, 5 P3) and the binding changes

Round 1 confirmed section 2 (two wording corrections below), the navigator facts (the viewer and
anything it pushes sit on the Home branch navigator; with [Home, viewer, then-vs-now] a token
change leaves nothing behind in either listener order) and the `account` tier. Binding; where
sections 3 to 5 disagree, this section wins.

1. **(P1) No pick SHEET: the picker is part of the screen.** A bottom sheet is a second route
   above the screen; at a token change the screen's `removeRoute` would strand it with the old
   account's list. The mechanism is removed instead of guarded: tapping a label sets
   `_picking` (`then` / `now` / null) and the screen draws the photo list INSIDE its own body
   (in place of the compare frame, with a "Done" row that clears `_picking`; the system back
   button clears `_picking` first through a `PopScope`). The list is built from the live
   `photoTimelineProvider` value on every build. There is no route above this screen, so
   `_closeOnce` is exactly the viewer's (`pop()` when current, `removeRoute` otherwise) and
   section 3.4's sheet text and its open point 2 are withdrawn. Keys: `then_vs_now_picker`,
   `then_vs_now_option_<id>`, `then_vs_now_picker_done`.
2. **(P1) A failed side's message and RETRY are OUTSIDE the frame.** Inside the frame the upper
   (NOW) layer covers and takes the touches of the right part, so a centred RETRY of the THEN
   side would be hidden or unhittable at the starting split. In the frame a side that is
   loading or failed is a plain tile (`AppColors.card`, no controls). In the label row under
   the frame, a failed side's label shows `ProgressPhotoCopy.viewerLoadFailed` and a RETRY
   button (keys `then_vs_now_retry_then` / `then_vs_now_retry_now`) in place of its weight.
   Tested at splits 0.1, 0.5 and 0.9: RETRY is tappable and the other side stays drawn.
3. **(P2) The handle has no `IgnorePointer`** (a decorated box with no recognizer cannot take
   the drag from the frame's detector); that risk row and its mutation are dropped. The
   visual handle is kept at least 12 px inside the frame (`thenVsNowHandleX(split, width)`,
   pure) so it does not sit on the edge where Android's back gesture starts; the split itself
   still reaches 0 and 1. `onTapDown` moving the line at touch-down is intended.
4. **(P2) The pair and its state, defined.**
   - `thenVsNowPair` with one id gone KEEPS the surviving pick: a missing THEN becomes the
     oldest photo that is not NOW, a missing NOW the newest that is not THEN; with both gone or
     equal, the oldest and the newest. Table rows state each expected answer.
   - After every pick the state is normalised to the resolved pair
     (`_thenId = pair.then.id; _nowId = pair.now.id`), so a pick that swapped the sides cannot
     be half undone by the next one.
   - The option that is disabled in the list is the EFFECTIVE other photo (from the resolved
     pair), not a stored id.
   - Two photos of one day show the same weight (a weigh-in of the day wins over the weights
     saved with the photos) and `0.0 kg, same day`: stated, correct.
   - The difference is `roundChange(nowKg - thenKg)` on the unrounded weights, as the viewer's
     stats line computes (the app's one rule); `86.44` and `83.26` read `86.4`, `83.3` and
     `−3.2 kg`. Stated in the copy file's comment.
5. **(P2) No kept image.** A slot that changes shows the loading tile until its bytes arrive;
   the sentence about `gaplessPlayback` carrying across photos is withdrawn (`gaplessPlayback`
   stays on the `Image`). The screen holds no bytes of its own, so there is nothing to clear on
   a token change.
6. **(P2) A closing screen draws nothing.** While `_closing`, `build` returns
   `Scaffold(backgroundColor: AppColors.bg)` only (the pop animation must not draw the next
   account's list or photos). Test: after the token changes to B (whose list and bytes are
   distinguishable), no text or image of B is ever found.
7. **(P2) Tests added or made specific.**
   - The real stack: the harness opens the viewer, taps THEN VS NOW, changes the token; exactly
     one route removal and one pop, no route left above the opener. The same with the picker
     open.
   - A token change AND a list that drops below two photos in the same frame: one close (the
     latch; mutation "no latch").
   - `thenVsNowDays`: two photos 2 hours apart across an IST midnight (1 day by `day`, 0 by
     elapsed time), and two photos 30 hours apart across two IST midnights (2 days by `day`,
     1 by elapsed time): fixtures that separate `day` from `takenAt` (mutation "days by
     `takenAt`").
   - The clip is read with `tester.widget<ClipRect>(find.byKey(const Key('then_vs_now_clip')))
     .clipper!.getClip(size).left`; the frame's key is `then_vs_now_frame`.
   - The door: `_comparing` is set synchronously before `push` and cleared in the push
     future's `.then` behind a `mounted` check; the double-tap test taps twice with no pump
     between.
8. **(P2) Harness.** The viewer test's private helpers (`_open`, `_Photos`, `_Source`, `_Pops`,
   the token provider) move to `test/helpers/photo_timeline_harness.dart` (public names), the
   viewer test imports them unchanged in behaviour, and the new screen test uses them. The
   harness overrides `photoTimelineProvider` itself (section 5's "inputs" wording corrected).
9. **(P3) Local state is fine** (`_split`, `_thenId`, `_nowId`, `_picking` are screen-local, as
   the viewer's `_scrubDay`); no lint flags it. No `ValueNotifier` (two `Image.memory` rebuilds
   per drag frame reuse the decoded image).
10. **(P3) Section 2 corrected:** `ProgressPhotoCopy` has static functions and its
    photo-screen lines name PRO; the rule for THIS PR is that the new lines contain none of:
    go pro, upgrade, renew, subscribe, unlock, purchase, a price, "unlimited"
    (`purchase_literal_inventory_test.dart` pins the file's count of such literals at 1;
    `chat_limit_part_b_client_test.dart` forbids a quoted "unlimited"). The new screen file
    contains none either.
11. **(P3) Gates to respect:** the screen file stays under 800 lines
    (`check_god_screen_max_lines.dart`; the frame and the picker are private widgets in
    `lib/features/profile/widgets/photo_then_vs_now_parts.dart` if it would not);
    `AppColors` only (no raw hex), no `Container` with both `color:` and `decoration:`, no raw
    Google Fonts; the token import stays on ONE line (the map counts lines). After the
    `lib/features/profile/CLAUDE.md` edit the context-artifact budget is re-checked.
12. **(P3) The button's place:** directly left of the counter (`close, Spacer, THEN VS NOW,
    12 px, counter`).

## 9. Review round 2 (verdict: converged; 0 P0/P1, 8 P2, P3s) and the binding changes

Binding; where sections 3 to 8 disagree, this section wins.

1. **(P2) A pick starts from the RESOLVED pair.** `pick(slot, id)`: take the resolved pair,
   replace that slot's id, keep the OTHER id from the resolved pair (never a stored id that
   may be stale), resolve again, store both normalised ids. Test: after a fallback that swapped
   the sides, picking the left slot leaves the right photo unchanged.
2. **(P2) The pair is sorted AFTER resolution** (THEN is always the older by `(day, takenAt,
   id)`). `thenVsNowPair` table rows, each with its expected answer: then gone; now gone; both
   gone; equal ids; null ids (first open: oldest + newest); exactly two photos; the survivor is
   the oldest and THEN is missing (THEN = oldest that is not it, i.e. the pair is survivor +
   next oldest, sorted); the survivor is the newest and NOW is missing; two photos of one day
   with different saved weights and no weigh-in. With exactly two photos the labels are NOT
   tappable (nothing to pick) and show no picker affordance.
3. **(P2) The picker, specified.** Choosing a row applies the pick and closes the picker. The
   label row stays visible while picking (the picked slot's label highlighted in gold);
   tapping the other label switches the picker to that slot, tapping the same label closes it.
   The close X always closes the whole screen. System back:
   `PopScope(canPop: _picking == null, onPopInvokedWithResult: (didPop, _) { if (!didPop &&
   _picking != null) setState(() => _picking = null); })`. The list is a `ListView.builder`
   (up to 400 rows); tests scroll to a far row before tapping it.
4. **(P2) Undecodable bytes are a failure too.** `Image.memory`'s `errorBuilder` records the
   photo's path in a `Set<String> _undecodable` through a post-frame `setState` (guarded by
   `mounted`), and draws the plain tile. A side is "failed" when its async value failed OR its
   path is in the set. RETRY removes the path from the set, evicts the bytes and invalidates
   the provider. RETRY is hidden while that side is reloading (same `when` ordering as the
   viewer). Test with bytes `[1, 2, 3]`.
5. **(P2) The label row.** A failed side shows: the date (kept), a warning icon and RETRY whose
   semantic label is `viewerLoadFailed`; the label's picker tap target and RETRY are SIBLINGS
   (no nested gesture). A loading side shows its date and weight with no spinner (the tile in
   the frame is the loading sign). A failed label is still a picker. Layout: the frame has a
   minimum height (160) and the label + difference area below it scrolls
   (`SingleChildScrollView`) when short. Tests at 640x360 and at text scale 2.0: no overflow.
6. **(P2) The handle.** `thenVsNowHandleX(split, width)` = `width / 2` when `width < 60`, else
   `(split * width).clamp(30, width - 30)` (supersedes 8.3's 12 px). The dividing LINE and the
   clip stay at `split * width` exactly (only the knob is clamped). The frame's detector has
   `behavior: HitTestBehavior.opaque`. Pure tests for width 0, 59, 60 and the two edges.
7. **(P2) The viewer's button.** `Flexible` + one line + ellipsis; the 12 px gap only when the
   counter exists, its own 16 px right padding otherwise; `onPressed` is null while the viewer
   is `_closing`; `_comparing` is cleared in the push future's `.then` behind `mounted`. Tests
   at 360 px width and text scale 2.0.
8. **(P2) Harness extraction, whole.** ALL the viewer test's helpers move to
   `test/helpers/photo_timeline_harness.dart` with prefixed public names (`PtHarness`,
   `PtWeighIns`, `PtProfile`, `ptPhoto`, `ptUser`, `ptP1..ptP4`, `ptOpen`, `ptOpenNoSettle`,
   `ptOpenPending`, `ptPng`, `ptText`, `PtPhotos`, `PtSource`, `PtPops`, `ptToken`). Account
   B's list and bytes are set TOGETHER with the token. Route assertions: pops + removes == 2
   and `canPop` is false, not an exact order.
9. **(P3) Decisions.**
   - The difference is `roundChange(nowKg - thenKg)` on the raw weights (the app's one rule for
     a change); the "as the viewer's stats line" claim is dropped. So `86.44` / `83.26` reads
     `86.4`, `83.3`, `−3.2 kg`.
   - One weight missing: no difference figure; the line shows the days only. Days == 0 reads
     "same day". Plurals pinned: `1 day apart`, `N days apart`.
   - The new copy and the screen file contain none of: go pro, get pro, upgrade, renew,
     subscribe, subscription, trial, unlock, purchase, buy, "unlimited", `rs. N`, the rupee
     sign.
   - Token import: the new file mentions `authUserIdTokenProvider` in exactly ONE import line
     with no `show` continuation line and no trailing comment; its map entry is 1.
   - `lib/features/profile/CLAUDE.md` is not in the context budget: 8.11's re-check step is
     dropped. No SoT registry entry is needed (no stored value is written or read anew): stated
     in the PR body.
   - `Image.memory` takes `cacheWidth` = frame width × device pixel ratio (rounded, capped at
     2160).
   - Slider semantics: `container: true`, label `thenVsNowSlider`, value "N percent of THEN
     shown"; `onIncrease` shows more of THEN (+0.1), `onDecrease` less. LTR only (the app has no
     RTL locale): stated.
   - `onTapDown` jumps the line: intended (8.3).

## 10. Built (2026-12-06) and the mutation run

Built as sections 3 to 9 say, with these notes:

- `thenVsNowDifference` always returns a line: with a weight missing and the two photos on one
  day it reads `Same day` (9.9), so the screen always draws the difference line.
- The pick is a pure function, `thenVsNowPick`; the screen stores the resolved ids.
- The frame's semantics node has `explicitChildNodes` and both `increasedValue` and
  `decreasedValue` (Flutter asserts on a slider that has a value and an action without them).
- The viewer's top row: `Expanded(Align(right, button))` in place of the `Spacer`.
- The harness records pushes too (`PtPops.pushes`).

Tests: `test/contracts/photo_then_vs_now_test.dart` (21), `test/profile/
photo_then_vs_now_screen_test.dart` (29), the door group of the viewer test (4); the viewer
test's 42 older cases pass unchanged on the moved harness.

Mutations (27, each alone, exact-count replace, source restored and compared): 26 red.
Red: the pair not ordered; the same id twice allowed; a gone THEN / a gone NOW dropping the
surviving pick; one photo not null; the split not clamped; days by `takenAt`; the sign inverted;
a pick from the stored id; the handle not inset; the token listener removed; a closing screen
still drawing; the clip on the wrong side; the other slot not disabled; RETRY without the evict;
undecodable bytes not recorded; RETRY shown while reloading; two photos pickable; back popping
the screen with the list open; the same label not closing the list; the frame's minimum height
dropped; the day's weigh-in ignored; the button shown with one photo; no `_comparing` guard
(first run survived a two-tap test whose second tap never reached the button; the test now
calls the handler twice before a frame); the flag never reset; the gap always 16.

Survivor, explained: `_closeOnce` without its `_closing` latch. Two other guards give the same
result in every case a test can build: a second request finds the route no longer current and
`removeRoute` of this screen's own leaving route removes nothing more, and `build` returns the
empty scaffold while closing, so the "fewer than two photos" post-frame request is never
scheduled twice. The latch is kept: it is the viewer's rule, and it is what makes the second
request a no-op by design rather than by the navigator's behaviour.
