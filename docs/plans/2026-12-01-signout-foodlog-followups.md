# Programme: sign-out and food-logging follow-ups (approved 2026-12-01)

Approved by the founder on 2026-12-01 ("go with your recommendations"). This file is the order, the
decisions and the rules of the run. Each step has its own plan, reviewed twice before it is built.

**Execution mode (fixed at the start, CLAUDE.md 4.12.7): inline, one step at a time.** Reviewers are
fresh Sonnet agents.

## Order
Steps 1, 2, 8 and 9 first. Steps 3 to 6 touch no coach file and do not wait for the coach/app/server
one-rule board (founder, 2026-12-03); step 7 edits `ai-proxy` and is checked against the coach work when reached.

| Step | Work | Closes | Tier by main paths |
|---|---|---|---|
| 1 | Re-sent error reports keep their time and type and are not lost | OI-559 | platform |
| 2 | Web start on any address; a slow start no longer skips steps. Also investigate the iPhone report below | OI-545, OI-542 | account |
| 3 | Food search reads the signed-in user's own foods; no other account's (the community pull is split out as 3b, plan review round 2) | OI-557, OI-212 | account |
| 3b | The community pull stops copying the user's own approved food (into `foodBox`) and exercise (into `exerciseBox`, still visible to another account until this lands) into shared boxes; DECIDED (plan `docs/plans/community-pull-own-rows.md`, two review rounds): the pull is REMOVED by default behind `disable_community_pull_removal` and the copies already on devices are deleted once (OI-570 removes the switch and the old body); delivery of other users' approved items stays OI-96's decision. Runs right after step 3, before step 4 | OI-568 | platform |
| 4a | View and edit a custom food (the chip opens a prefilled sheet; one writer for create and edit; plan `docs/plans/custom-food-manage.md`, diagnose `d3b7e1`; split from step 4 under CLAUDE.md 4.12.1 so review rounds converge; switch removal OI-578) | part of OI-558 | platform |
| 4b | Delete a custom food, and the delete reaches the cloud (queue-first, design carried in `docs/plans/custom-food-delete.md`) | OI-577, part of OI-558 | platform |
| 4c | Lock a community-approved food (decision 4; the full lock 4a did not build): the writer refuses its edit and its delete, the restore mirrors the cloud `approved` into a held id, the sheet opens it read-only, the push stops sending `approved`; plus a migration that guards the approval trigger (live apply needs the founder's own go); plan `docs/plans/custom-food-lock.md` v3 (2 review rounds), diagnose `a2d7c5` | OI-588 | platform (the migration: catastrophic by content) |
| 5 | Meal picker on food search; a Move action on a logged row | part of OI-558 | feature |
| 6a | Values entered per serving; a blank value is unknown (sheet, Search row, diet chart exclusion, log-tap notice, community promotion guard); plan `docs/plans/custom-food-values.md` | part of OI-558 (item 2) | platform |
| 6b | A food or drink is measured in g or ml (one nullable column on `user_custom_foods`; the live apply needs the founder's own go) | part of OI-558 (item 3) | platform |
| 6c | "Estimate with AI" fills the blanks from name + serving, editable, counted as one AI text log | part of OI-558 (item 2) | account |
| 6d-i | A logged entry remembers which values were unknown (OI-587): the marker on the entry and its items, kept by every copier, shown by the Edit Macros sheet (extracted to its own file); plan `docs/plans/custom-food-logged-unknown.md` v3 (re-scoped 2026-12-05: the unit is NOT here, no screen prints a stored item's unit; step 7 stores no logged-item unit either, see `docs/plans/saved-food-values.md`) | OI-587, part of OI-558 | platform |
| 6d-ii | The marker rides the slot sync: `u` in `entries[]` (no migration: the RPC stores entries verbatim), the signature extension, the restore, the docker rehearsal; its own plan and two review rounds | OI-587 | platform |
| 6d-iii | The coach reads it: `meals_today` rows carry `unknown_fields`, one sentence in the coach manual (a parity pair, empty OFF text); the `ai-proxy` deploy needs the founder's own go; plan `docs/plans/coach-unknown-marker.md` v3 (2 review rounds), diagnose `c3f7d1` | OI-587 | platform |
| 6e | Share an ml food (review list, promotion and the coach read the unit; the sheet's share Switch is enabled for ml); added 2026-12-04 by 6b (OI-590). Part 1 (sharing, the review label, the guard draft) built 2026-12-05; Part 2 (the `food_database` unit column, promotion copy, the coach read) waits on the founder's go | OI-590, part of OI-558 | platform |
| 7 | AI food log and Coach use the user's saved food values (a stored null is UNKNOWN, the contract 6a introduces; never read as 0; the saved UNIT, g or ml, is read too: 6b; the 6c estimate call is NOT a saved-name lookup and must stay excluded; step 7 stores no unit on the logged item: no reader of one exists, the resolved item's `quantity` text carries the unit and the stored grams are the amount, `docs/plans/saved-food-values.md`) | OI-558 | platform |
| 8 | Remove the web sign-out kill switch and its OFF path | OI-541 | platform |
| 9 | The three sign-out gaps, the sign-out console errors, and check whether a load still running at sign-out hits closed storage | OI-526, OI-208, OI-540 | platform |

Not in this programme: OI-539 and the slow server reads of 2026-12-01 (cause unknown, no code fix yet).

## Founder decisions (2026-12-01)
1. Unknown nutrition: an "Estimate with AI" fill, editable, counted as one AI text log. A blank value is
   shown as unknown, never as zero.
2. A food or drink is measured in g or ml, and its nutrition is entered for one serving.
3. When a typed name matches a saved food, the AI food log and the Coach use the saved values and say so.
4. Editing or deleting a food leaves past logged meals unchanged. A community-approved food is locked
   (it is the same `user_custom_foods` row other users read).
5. A Move action on a logged row, including moving one food out of a combined entry.
6. OI-208, OI-212, OI-540 and OI-542 are part of the programme.
7. Merge: a step may be merged once its required checks and reviews pass, with a short report after.
   A live database change or a server function deploy still needs its own approval. A merge of app
   changes can update the live web app.

## Report for step 2
2026-12-01, a friend of the founder on iOS: opening the app again and again led to the sign-in page.
Not reproduced. It may be OI-545 (a reload on an inner address) or something else (how the app was
opened, browser storage). Step 2 investigates; it does not assume the cause.

## Device checks (bunched, run at the end; founder, 2026-12-01)
Closed items whose code is merged keep a check here, so the check has one home:
- Step 3 (OI-557, OI-212): on a second device, sign in and restore: a custom food made on the first device
  is found by the food search and marked "Yours". On one device with two accounts, account B's search never
  lists account A's custom food.
- Step 3b (OI-568, OI-570): on one device with two accounts, account A has a custom exercise approved for the
  library (set `approved_for_library` on its own row); after A's launch and sign-out, account B's exercise
  library and swap picker never list it. (Live today: 0 approved rows, so the check needs one test row.)
- Step 4a (OI-558 item 1, OI-578): tap a custom food in Your foods: the sheet opens prefilled; change the calories, save, restart the app: the Search tab shows the new value; rename it and create a food with the old name: both exist. A shared food whose number is changed shows the review notice before saving.
- Step 4b (OI-577, OI-583): delete a custom food from its edit sheet, close and reopen the app: it is gone from Your foods and from the Search tab; after the next sync the cloud row is gone too.
- Step 5a (OI-558 item 5, diagnose `c5a9e3`): Log Food, SEARCH, All: the LOGGING TO chip shows the slot; change it, log a food, and the food lands in the chosen slot of today's meals.
- Step 6a (OI-558 item 2, OI-586): add a custom food with a blank protein: the sheet and the Search row say unknown, logging it names the unknown value; after a restore on a NEW device it is still unknown; blank a known value and the cloud column reads null (the stub server cannot prove that).
- Steps 6d-i and 6d-ii (OI-587, diagnoses `d6e1a9`, `5d8e2a`): run BOTH the web app and the phone on the build that carries 6d-ii (the web app deploys on its own; an older build's push to the same slot strips the marker). Log an own food with a blank protein on one device: open its entry in Edit Macros (a blank protein field with the hint "unknown" and the caption), change only calories and save (protein is not rewritten), then open the same meal on the OTHER device after a sync: it reads unknown there too. State a protein total on one device (type a number): the other device stops reading it as unknown after its next sync. Move the entry to another slot and split one food out of it on one device; the other device shows the same markers. A device that was not on the 6d-ii build when the marker was pushed shows none until that row changes (stated).
- Step 4c (OI-588, diagnose `a2d7c5`; web and phone on the SAME build): an approved food (the founder's account holds none yet: approve one by SQL on a test account, or skip until the 10-vote path exists) opens read-only after a restore on the phone and on the web, with no Save and no DELETE FOOD; an unapproved food edits and deletes as before.
- Step 6d-iii (OI-587, diagnose `c3f7d1`; needs the `ai-proxy` deploy, the founder's own go, and the app build that sends the key): with a meal logged from an own food with a blank protein, ask the Coach how much protein you had today: it must say the number counts only the foods with a known value and may be higher, never that the meal had none.
- Steps 9 and 2 (OI-526, OI-208, OI-540, OI-545, OI-542): kept OPEN until their checks pass.

## Each step
Bug history and writer/reader by file:line, plan, two independent reviews (the second on the revised
plan), build in its own worktree, diagnose document per bug, a test that fails without the fix and is
mutated, full local analyze and gates, CI green, code review where the tier requires it, merge with
`scripts/land_pr.sh`, `main` green, device check where the change needs one, close the OI entries.
A closure ledger is written once every item has a final state.
