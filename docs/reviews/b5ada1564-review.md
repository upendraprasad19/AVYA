---
reviewed_at: 2026-12-06T23:25:42+05:30
staged_against: b5ada1564c17ea3ee5794fef1fc235e40bcba17b
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [account_isolation, guard_without_its_mirror, state_hazards, test_observability, writer_reader_drift]
findings_count: 5
verdict: accepted
verdict_note: no P0 / P1; one P2 and two P3 fixed in the follow-up commit on the same branch (the new guard mutated once, red), one P3 is intended behaviour stated for the founder, one P3 was answered by the reviewer's own mutation. The reviewer ran the three named test files first (96 green) and three mutations of its own (all red)
---

# Code Review — b5ada1564 (weight photo timeline, slice 3a, then vs now; PR 456)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green. A fresh Sonnet
reviewer with no context of the build, five lenses.

## Finding 1 — P2 — state_hazards
- **file:line:** lib/features/profile/screens/photo_then_vs_now_screen.dart (`_closeOnce`)
- **claim:** `_closeOnce` set `_closing` inside `setState`; it runs from a `ref.listenManual`
  token listener, which could fire while another widget builds ("setState called during
  build"). The viewer's own `_closeOnce` sets the flag without `setState`.
- **status:** fixed. The flag is set plainly, as in the viewer; whatever rebuilds the screen
  next finds it and draws nothing (the "nothing of the next account is drawn" case stays green).

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/photo_then_vs_now_screen.dart (`build`, `canPick`)
- **claim:** `_picking` was not cleared when the list fell to two photos with the photo list
  open; a third photo arriving later reopened the list by itself.
- **status:** fixed (`if (!canPick) _picking = null;`), new case "down to two photos the list
  closes and does not reopen by itself"; mutated (the clear removed): red.

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/photo_then_vs_now_screen.dart (`_label`)
- **claim:** a failed side hid its weight while the difference line still used it, and a
  loading side showed it: one rule for two states that differ only in the bytes.
- **status:** fixed. The weight is local data and is shown in every state, beside RETRY; the
  "NOW fails" case asserts both.

## Finding 4 — P3 — guard_without_its_mirror
- **claim:** picking a THEN photo newer than NOW swaps the sides, so the photo chosen for THEN
  is labelled NOW.
- **status:** intended (founder decision D13 as planned: the two photos are always shown older
  first); listed on the board as a reading for the founder.

## Finding 5 — P3 — test_observability
- **claim:** no test seemed to cover a failed side's weight line.
- **status:** answered by the reviewer's own mutation A (red); the case is rewritten by
  finding 3's fix.

## Checked and clean
The close-once order for [opener, viewer, then vs now] in both listener orders; `_comparing`
cannot stick; `_undecodable` only holds paths that failed to decode and cannot cross accounts;
the pure rules' mirrors (gone THEN / gone NOW, first / last, two / three photos, both clamp
ends); the harness move (the viewer's 42 older cases unchanged); no registry line cite points
into the edited viewer file; the docs match the code.

## Not done by the reviewer
No device run. The reviewer did not confirm that a provider listener can fire inside a build
(finding 1 was fixed on the reading alone).

## Founder triage notes
None needed: no P0 / P1.

## Tuning entry
- **2026-12-06** - blast-radius account - 5 findings; 1 false_alarm; tuning: none to the lenses. A close routine copied from a sibling screen had gained a `setState` the sibling does not have: when a routine is copied, diff the copy against its source line by line and justify every added call.
