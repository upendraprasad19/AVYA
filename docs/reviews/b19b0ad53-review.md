---
reviewed_at: 2027-01-02T02:00:54+05:30
staged_against: b19b0ad53ceef8007351a574fd561fc13bcc9397
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, widgets_against_flutter_and_callers, repointed_tests, tests_green_without_the_protection, shared_helper_other_caller, other_open_branches, claims_in_docs]
findings_count: 10
verdict: accepted
---

# Code review: the reuse gate and the three shared pieces, PR 778

Verdict of the seat: converges; no P0 or P1. All ten confirmed and fixed in `b3778fd89`.

1. **P2, tests.** On a push GitHub names the start only in its event file, and no test gave one. **Fixed:** cases with a start, all zeros, no start, a number, a list and broken text.
2. **P2, rule 24.** The ledger pointed at a review that was not there yet. **Fixed:** this file, table below.
3. **P3, docs.** "Stops a commit" while it only warns. **Fixed**, catalogue and header.
4. **P3, tar.** Names read as latin1, so `lib/ü/é.dart` was another path on the base side. **Fixed**, with a case.
5. **P3, warning period.** History that cannot be read failed CI while the gate only warns. **Fixed:** a warning until the flip, then a failure; both pinned.
6. **P3, base.** A push whose last commit is a merge was judged by that commit alone. **Fixed:** a push always starts where it began; only a PR check uses the first parent.
7. **P3, widget.** The theme's gold UNDO on a green or red message cannot be read. **Fixed:** parchment there, unless the caller sets a colour.
8. **P3, tests.** `tall:` of a widget inside the builder was read as the opener's. **Fixed:** the opener's own argument, with a case.
9. **P3, tests.** Five names and the edges of the handle size were not pinned. **Fixed.**
10. **P3, docs.** Line numbers in OI-796, and "its inside a SheetFrame" is not true of a short menu. **Fixed.**

Two side notes of the seat were checked and are wrong: no opener passes `constraints`, and the sheet corners of 16, 20 and 22 px are real (23 openers), so they wait for the founder's picture.

## Breaks, on GitHub (`scripts/remote_mutants.sh`)

First round on `b19b0ad53`: 43, caught 42. "confirm does not scroll" survived: the test text was short enough to fit. Longer text and a check that none of it is cut; then it reddened.

Second round on `b3778fd89`, with the findings' own breaks: 59, caught 59 ([run](https://github.com/upendraprasad19/AVYA/actions/runs/53195413090)).

| Break | Tests red | The first of them |
|---|---|---|
| type arguments not skipped | 3 | sheet: counted |
| handle height open | 1 | handle: not counted |
| gold corners open | 1 | goldButton: not counted |
| owner is its folder | 1 | the shared file of a kind is not counted, its neighbour is |
| part not followed | 1 | unreachable follows import, export, part and both arms of a condition |
| any merge counts as main | 2 | local, main coming in: the branch answers for its own rise only |
| no root accepted | 1 | a tree without lib/main.dart is refused, never passed |
| message never floats | 1 | floating stands off the edge, the other one does not |
| sheet drag ignored | 1 | enableDrag: false holds against a swipe, and a PopScope is honoured |
| danger ignored | 1 | only a dangerous yes is red |
| unreadable blocks while warning | 1 | nothing to compare with: skipped here, refused in CI |
| event not read | 1 | CI, a push as GitHub describes it: every commit of it counts |
| action in gold on red | 1 | the action can be read on every background |
| cupertino route dropped | 1 | dialog: counted |
| handle height low | 1 | handle: not counted |
| SnackBar.new skipped | 1 | message: counted |
| handle needs no decoration | 1 | handle: not counted |
| card with more arguments | 1 | cardCopy: not counted |
| owners counted | 1 | the shared file of a kind is not counted, its neighbour is |
| conditional import not followed | 1 | unreachable follows import, export, part and both arms of a condition |
| push start is the parent | 2 | CI, commits pushed straight to main: compared with where the push began |
| unused judged here | 2 | local: a moved one passes and is named, a removed one passes |
| message tone ignored | 1 | each tone has its background, plain the theme's |
| sheet always tall | 1 | tall: false stops at 9/16 of the screen |
| barrier ignored | 1 | a question that must be answered stays on a tap outside |
| skip in CI | 2 | CI, commits pushed straight to main: compared with where the push began |
| push not read | 1 | CI, a push as GitHub describes it: every commit of it counts |
| names as latin1 | 1 | a path with other letters is the same path on both sides |
| raw route dropped | 1 | dialog: counted |
| handle width low | 1 | handle: not counted |
| popup route dropped | 1 | sheet: counted |
| card corners open | 1 | cardCopy: not counted |
| months on one line only | 1 | monthList: counted |
| a rise per file | 2 | a rise is not a move, a split or a removal |
| parents ignore CI | 1 | the base for every placement |
| first parent is the second | 3 | CI, a merge commit: compared with main, whatever origin/main says |
| no github warning | 1 | while it only warns: the same words, as a GitHub warning, and exit 0 |
| message onVisible lost | 1 | a second one waits for the first |
| sheet surface wrong | 1 | each surface: its colour, and round corners where it paints |
| dialog line lost | 1 | the frame is the app's: card, 6 px corners, a thin line |
| push start unused | 3 | the base for every placement |
| zero before is a commit | 1 | CI, a push as GitHub describes it: every commit of it counts |
| action key lost | 1 | the action can be read on every background |
| animated handle dropped | 1 | handle: counted |
| message dropped | 1 | message: counted |
| dialog route dropped | 1 | dialog: counted |
| card line open | 1 | cardCopy: not counted |
| weekdays see comments | 1 | weekdayList: counted |
| a rise never | 10 | a rise is a higher total, with the files and how much |
| merge head unused | 3 | the base for every placement |
| unused judged nowhere | 1 | an unused file is refused in CI and only counted here |
| message stays | 1 | it leaves after its time, with UNDO too, and UNDO runs once |
| sheet under the status bar | 1 | a tall sheet may fill the screen, below the status bar |
| cancel says null | 1 | yes is true, no is false |
| confirm does not scroll | 1 | a long question at large text fits a small phone |
| a push with a merge tip | 2 | the base for every placement |
| broken event crashes | 1 | CI, a push as GitHub describes it: every commit of it counts |
| showBottomSheet dropped | 1 | sheet: counted |
| handle width up | 1 | handle: counted |

## Tuning entry

- **2027-01-02** - blast-radius platform - 10 findings; 0 false_alarm; tuning: for a gate that reads its base from the CI's environment, list which job sets which variable and demand a test for the way the real job uses; for a "fits on a small phone" test, check that the text is long enough to need the protection.
