---
reviewed_at: 2026-12-28T19:58:40+05:30
staged_against: c4d2de7fa8d367286ba85bd000567c329a914903
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer-reader-drift, behavioural-equivalence, copy-accuracy, a11y-large-text, cross-account-staleness, mutation-coverage, doc-truth]
findings_count: 5
verdict: accepted
---

# B-pass: my-foods (BASE ca785b90c, HEAD c4d2de7fa)

No P0/P1. No finding that a plan changes for a user without mixed vegetables: the old hash came back when the only mixed-vegetables name was removed (see Seat notes E2).

## Finding 1 — P3 — mutation coverage (c)
- **file:line:** lib/features/nutrition/widgets/diet_plan_food_row.dart:34-41 (the name `Text`), test/contracts/usual_foods_in_diet_plan_writer_to_reader_test.dart ("a long name gives way to the star, at large text too")
- **claim:** Nothing pins that a long name stays on one line with an ellipsis. The old row had `maxLines: 1` and `overflow: ellipsis`, and this is the "old row lost nothing" harm.
- **verification:** Break in my own tree: delete `maxLines: 1` and `overflow: TextOverflow.ellipsis` from the name Text. The whole contract file ran: 24 passed, the break stayed green. The large-text test only asserts "no exception" and "one star", and a wrapped name satisfies both.
- **suggested-fix:** In that test compare the name's rendered height with one line (`tester.getSize(find.text(name)).height`) or assert `tester.widget<Text>(...).maxLines == 1` and the overflow.
- **status:** closed, see Dispositions

## Finding 2 — P3 — mutation coverage (e)
- **file:line:** lib/features/nutrition/widgets/usual_foods_line.dart:44-45 (`foodIds.where(usual.contains).length`, `foodIds.length`)
- **claim:** The count counts rows (a food that stands in two meals counts twice), the same as the stars. No test has one food twice in a plan, so a later "tidy" to `foodIds.toSet()` would make the line say "6 of the 11" over 7 stars and 12 rows.
- **verification:** Break: `foodIds.toSet()` in both places. Contract file: 24 passed, green.
- **suggested-fix:** Add a saved plan with the same usual food at two meals; expect `usualFoodsHere(2, n)` with n counting both rows.
- **status:** closed, see Dispositions

## Finding 3 — P3 — (a) a food marked that is not the user's
- **file:line:** lib/features/nutrition/services/usual_foods_for_plan.dart:84-93 and 118 (shake match), docs/plans/my-foods.md §2 ("who logs whey (a vegan: plant protein)")
- **claim:** The shake is matched by the same family rule against ONE row, so a favourite "Whey protein bar" or "Whey Dosa" (family Whey) stars the whey shake. For a vegan only the exact words "Protein" / "Plant protein" match "Plant Protein (Pea)": a vegan who logs "Pea protein" gets no star, and one who logs plain "Protein" (any generic protein) gets one. The plan says the shake is marked "for who logs whey".
- **verification:** Probe test in my tree over the real food table (`usualCatalogFoods(name, {F0823: ...})` / `{F0831: ...}`): "Whey protein bar" gives Whey Isolate, "Whey Dosa" gives Whey Isolate, "Pea protein" gives nothing, "Protein" gives Plant Protein (Pea), "Protein shake" gives nothing for both. Probe removed.
- **suggested-fix:** Say in the plan and diagnose "a favourite whose family is Whey" (it is the generator's own family rule, and arguably right), or match the shake on the words powder/scoop/isolate/shake too. At least pin "Whey protein bar" and "Pea protein" in a test so the choice is a decision.
- **status:** closed, see Dispositions

## Finding 4 — P3 — (d) copy contradicts the star
- **file:line:** lib/features/nutrition/widgets/usual_foods_line.dart:46-52, lib/core/copy/proposal_copy.dart:184, test "Whey alone gives a new plan nothing to use"
- **claim:** A user whose only favourite is whey sees the shake with a star ("Matches a food you eat often") and, in the line right above the meals, "New plans will use foods you eat often once your log shows some." Both are on one screen. The test pins this pair.
- **verification:** Read: `usual = {F0823}` gives `usual.every(isSupplementShake)` so the line is `usualFoodsNone`, while the row gets `usual: true` through `usualPlanFoodsProvider`.
- **suggested-fix:** For the shake-only case say "New plans do not make a shake of your whey; they use other foods you eat often once your log shows some." or drop the star when the line says none.
- **status:** closed, see Dispositions

## Finding 5 — P3 — (f) a document says something false
- **file:line:** docs/plans/my-foods.md:43 (§6 "Two plan reviews and a code review"), docs/plan-reviews/my-foods.md:5-6; docs/plans/athlete-state-as4b2-usual-foods.md:46 and :61; docs/sot_registry.yaml (concept usual_foods_in_diet_plan, `description`, "Two sources, each read when a plan is built and never copied")
- **claim:** (1) The plan says two plan reviews; the record has `review_rounds: 1` and `verdict: pending`, and CLAUDE.md 4.12.3 needs ≥2 and `converged` for the merge. (2) The AS4b-2 plan still says what matches nothing is not used "(design): `mixed vegetables`", and that the line is "New plans use foods you eat often." or the none-line; both are now false. (3) The registry description says the sources are read "when a plan is built", but the screen now reads them again to draw stars (new reader `usualPlanFoodsProvider`).
- **verification:** `sed -n` of the cited lines; `git diff` shows none of them touched by this change.
- **suggested-fix:** Fix the count in §6 or finish the second round; add a one-line "superseded by OI-783" to the two AS4b-2 sentences; extend the registry description by "and again when the Diet Plan screen marks its foods".
- **status:** closed, see Dispositions

## Dispositions (accepted by the author under the founder's delegation of 2026-12-16)
1 fixed: one line and the ellipsis are asserted. 2 meant: the line counts rows. 3 and 4 gone: no star at the shake any more. 5 fixed.

## Tuning entry
- **2026-12-28** - blast-radius account - 5 findings; 0 false_alarm; tuning: for a change that adds a visible mark to an old row, the lens "what a later change drops" found two breaks that stayed green (ellipsis, count of repeated food) where the author's 28 breaks did not look; for a string-matching rule applied to a second target (the shake row) probe real names ("Whey protein bar", "Pea protein"), not only the names of the tests.

## Seat notes
- E1: Every lib hunk does what the plan says and nothing else. `usualFoodsForPlan` = `_whileOn(...)?.ids ?? const {}`: same flag check, same decision check, same try/catch, same telemetry reason, same `{}` on error; `usualFoodsFor` adds only a shake lookup that runs inside the same try (and inside the N4 card's own try at proposals_provider.dart:335). `usualFoodsFor`'s `names`, `ids`, `enough` are unchanged, so the card (N4) is unchanged apart from mixed vegetables. Row: swap button, shake no-swap, serving label, calories all as before; only the name Row/Flexible is new (Finding 1).
- E2: Verified by running: in my tree I replaced 'mixed vegetables' by a dummy in the heavy logger of test/nutrition/usual_foods_plan_test.dart: the hash is `4de1b79d51a18821bcbba29ec4c664b2769fe0d6` (the old one) and the places are (8, 7, 6) (the old ones). So the other 17 users and heavy-logger-without-the-name are unchanged; the plan's way of proving it is sound. The proof is over 18 users; for all others it rests on the code: `spelled` stays empty unless the name itself is `_isMixedVegetables`. Note, "Mixed Sabzi" and "Mixed Veg Curry" (exact catalog names) now match each other (probe), so a user who logs the catalog food "Mixed Sabzi" also gets other plans; that is by the rule and not in the 18.
- E3: "1 of the 1 in this one" and "7 of the 7 in this one" read acceptably (the "foods" noun is gone). A plan of only own foods: count equals total, fine. "marked with a star" is singular for many stars: acceptable. n4Done ("A new plan with foods you eat often.") and the line do not contradict, except the shake-only case (Finding 4). The count line says "foods you eat often" for family matches ("Curd rice" stars Greek Yogurt; "Chicken" stars six dishes): the plan states this openly, not raised again.
- E4: `foodIds` with '' or an unknown id: `usual.contains` is false, `isSupplementShake('')` false, no throw, counted in the total only. A hand-typed food is never starred even when its name equals a favourite (by design, a star follows the catalog id).
- E5: Account switch / sign-out: `usualPlanFoodsProvider` watches `proposalDecisionsProvider`, which returns `const []` while token and Hive owner disagree (proposal_decisions_provider.dart:21-24), so `_whileOn` returns null without touching Hive; a new account gives a new list, so the set is recomputed. `dietPlanRequestProvider` watches the auth token. Midnight: the 28-day window is cached until the screen is left (said in the plan). No stale other-account data found. The new provider is not in the signed-out sweep list (test/contracts/signed_out_provider_rebuild_behavioral_test.dart), but its only Hive read sits behind the decisions provider. Dropping `ref.watch(proposalDecisionsProvider)`, the restore tick, or the screen's own `ref.watch` each turned a test red.
- E6: 12 test runs in my tree, every file put back (checked with diff against copies). Breaks: (1) drop `maxLines`/ellipsis from the name: GREEN (Finding 1); (2) TURN OFF label from `memory` back to `line`: green in the usual contract, RED in protein_meal_in_diet_plan_writer_to_reader_test.dart (1 failure); (3) count distinct foods (`toSet()`): GREEN (Finding 2); (4) provider `ref.read` instead of `ref.watch` of decisions: red (2); (5) drop the restore-tick watch: red (1); (6) drop `mixed &&` before `spelled.add`: red (8 tests in usual_foods_test.dart); (7) drop the `curatedEnabled` check in `_whileOn`: red (1); (8) drop the screen's own `ref.watch(usualPlanFoodsProvider)`: red (1). Baseline contract file green first (24 passed).
- E7: Findings 5 and 3; the rest of the new text is true by check: NUT-22 and the athlete-state sentence match the code; the 18 users and the places (10, 8, 6) match the test; the diagnose-doc writer line (proposal_cards.dart:189 `_openNewPlan`) and `_buildMealCard` 713 are right. I could not check the 28-break claim of the diagnose-doc (my 8 breaks overlap with it; the two green ones are in areas it does not name: ellipsis, repeated food), the shares in plan §1, or the 2020 AHA advisory.

## Not done
- No run of test/nutrition/diet_plan_supplements_screen_test.dart, diet_plan_*_screen tests, goldens or the full suite (12 of 14 runs used on the files above; whether other tests find the old row by `Row` was only grepped, not run).
- The tester's log and the shares in plan §1 not re-measured (out of scope).
- Large-text layout of the line (long count line with TURN OFF at 2x) not rendered; only read (no maxLines, `Expanded`, so it wraps).
- Real-device runtime not seen.
