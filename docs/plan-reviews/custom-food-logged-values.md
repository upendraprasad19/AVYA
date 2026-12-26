---
branch: custom-food-logged-values
plan: docs/plans/custom-food-logged-unknown.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-logged-unknown-bpass.md
---

# Plan Review - programme step 6d-i: a logged meal entry remembers which values were unknown (OI-587)

- **Scope of this merge:** the marker (`unknown_fields` on the entry, `unknown` on each item, present only when non-empty), set by one function and removed by one function, kept by every copier (`FoodItem`, `relogItem`, `splitMealRows`, append, `editLog`, delete + undo, template relog); the Edit Macros sheet extracted to its own file with the unknown handling (stored total plus caption, or blank plus the hint "unknown"; an untouched unknown field is never rewritten; a typed value clears the entry key only; an updates map cannot forge the key; an owner refusal that says so); the legacy restore merge deriving the entry key; diagnose `d6e1a9`, bug class 2.190.
- **Not in this merge:** the slot-sync carry in both directions (6d-ii), the coach `meals_today` key and the manual sentence (6d-iii, whose `ai-proxy` deploy needs the founder's own go), the unit (step 7 reads and writes it), the device check, the removal of the switch (OI-617). No migration, no Edge Function change, no live write.
- **Founder decisions:** the programme of 2026-12-01; decision 1 ("a blank value is shown as unknown, never as zero"); the 2026-12-04 call that the unit leaves 6d because no screen prints a stored item's unit.
- **Blast radius:** platform, by the classifier on the real file list (`sync_flags.dart`, `sync_service.dart` and a registry change are in the diff). The switch `disable_logged_unknown_marker` is read in exactly one place and stops creation only; the full x2 review applied (not the ship-dark tier).
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-logged-values`), fresh Sonnet reviewers.
- **Plan rounds:** two rounds of two seats on the post-previous-round plan (42 findings, no P0); the size rule fired in round 2, so 6d was split into 6d-i / 6d-ii / 6d-iii and the 6d-ii and 6d-iii findings were carried in plan section 7. Round 1 found the unit has no reader, that `clampMealPayloadValues` rewrites null totals (so the marker must be separate), the stated-field rule, and the `_showEditMacrosSheet` extraction need. Round 2 found sequence and text defects, and the size.
- **Ground truth:** `clampMealPayloadValues` (rounds the five numeric keys and rewrites null / non-number values), `nutrition_slot_put` (migration 181: validates a fixed key set and stores `p_entries` verbatim), `NslotEngine.buildPayload` (fixed key set: the key is not sent), the sheet's old `onPressed` in `nutrition_screen.dart`, 6a's `customFoodUnknownFields`, the DM Sans advance of "unknown" (measured from the font file: 4.201 em).
- **Build-time evidence:** 28 + 10 + sheet tests; 51 mutants all red (two real survivors closed first); 27 existing nutrition, slot-sync and sheet test files plus three source-grep pins green; whole-project `flutter analyze --no-fatal-infos` with no warning or error; CI green on the first head; B-pass `docs/reviews/custom-food-logged-unknown-bpass.md` (two seats, no P0 or P1, four P2 and nine P3, all folded or recorded).
