# AS8b: a slower pace when the lifts fall in a deficit

Branch `slower-pace-card` · tier M (a new suggestion card; `profile_provider.dart` feature code) · execution mode: inline · design AS8 (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`) · the founder's word of 2026-12-27: build it now.

## 1. What a user sees

You eat to lose fat and your weight goes down. Over the same eight weeks most of your lifts got weaker. That is the sign that the deficit costs muscle. A card says so and offers one step slower: "Slow pace instead of Balanced", with the calories before and after. One tap changes the pace of the profile and the targets with it; it can be changed back in Edit Profile. Nobody is asked to eat less while their lifts fall.

- **Day 1 to week 4:** nothing. The lifts need two halves of four weeks.
- **From week 5 on:** the card, when both signs are there: weigh-ins on at least four days of each half of the last four weeks, and lifts logged in both. Who weighs in once a week never gets it, as the trend cannot be told from the water. Free for everyone, like the way back to the formula: it is there to protect.
- **Never:** for a goal to gain or to hold, at the slowest pace already, or when the weight stands still (then the deficit is not what makes the lifts fall).

## 2. The rule (`pace_proposal.dart`, new, pure)

| Part | Bar | Why |
|---|---|---|
| Goal | loses fat (`FitnessGoals.deltaMult < 0`) and the pace is `aggressive` or `balanced` | there is a step to take |
| Weight | the trend of the forecast is usable and falls by at least 0.25% of the weight a week | a real deficit, at least the slowest pace |
| Lifts | of the lifts with a usable reading (`liftsProgress`, AS5a-2: best of the last 28 days against the 28 before, 4% bar) at least two fell, and more than half of them | one lift falls for its own reasons; a plan change moves one or two |
| The change | the target rises by at least 50 kcal (`kCalorieStepMinKcal`) | at the least the app plans, the step may change nothing |
| Rest | no calorie card accepted in the last 28 days (`calorieCardRests`, which counts this card too, both ways) | the body needs the time to show it |
| Rest by hand | the calorie target did not move by 100 kcal or more in the last 28 days (`TargetHistoryService.movedAfter`) | a pace changed in Edit Profile needs the same time; one step of the pace is 120 kcal and more, the weight alone moves less |

**Where the numbers come from.** 0.75% a week is the app's fastest pace. Elite athletes who lost 0.7% a week while lifting gained lean mass and strength; at 1.4% they did not (Garthe and others 2011). In the pooled trials (Murphy and Koehler 2021) people who lifted in a deficit gained less muscle, but their strength did not differ from the others'; about 500 kcal a day was where the muscle stopped growing, and the authors advise to stay under it: for 75 kg that is a pace of 0.6%. So all three paces are defensible, strength normally holds in them, and lifts that fall all the same say that this pace is too fast for this user. The step is one pace, about 0.25% of the weight a week: some 200 kcal a day for 75 kg.

## 3. The change

1. `ProposalCode.n7`, after `n5`; returns after 28 days; `needsWeeklyCheck` false. The table of the cloud has no list of codes: no migration.
2. `paceProposalOf(profile, {trend, now, bodyFatCalcDisabled})`: null, or the slower pace with the calories before and after; `liftsFell` is the lifts' part alone. The targets are worked out by the same assembly as the stored ones (`inputsOfStoredTargets`, `targetsFor`), on the weight they stand on, so the accept moves them by the pace and nothing else. Edit Profile works on today's weight: up to 2 kg apart, some 25 kcal.
3. `paceCandidateProvider` in `proposals_provider.dart`; `fallenLiftsProvider` (`liftsFell` over the log), which `burnCandidateProvider` asks too: while it answers, and while the log cannot be read for it (`read: false`), no card that LOWERS the target comes (N2, and N5 where the way back goes down). A card that raises it stays.
4. The accept (`proposal_cards.dart`): `_changeProfile` with the pace and the recomputed targets in one patch; nothing when the pace is another one by now. When the pace is another one by now, nothing is stored and the user is told. The surfaces that show targets are told, as after a calorie card, also when the record did not follow the write; the target's history rests the card then. While one card's target is being stored, a tap on the other does nothing (`_oneTarget`).
5. The words in `ProposalCopy`; the name for the list of the turned-off ones and for the coach.

## 4. What must stay

- With no lift falling, every card of today comes as before, in the same order.
- Edit Profile's own change of the pace works as before; the card reads the stored word.
- A user who turned the card off gets it no more.

## 5. Not done

- No card for falling lifts at the slowest pace or without a deficit: sleep, food or the plan may be the reason, and the app cannot tell which.
- When the food log says at the same time that the target is too low, both cards stand; the answer to one rests the other for 28 days. The calorie card can be out of reach for a free user, this one never is, so neither hides the other.
- An older version of the app skips the code n7 in the log: it shows no card, and an accept on a newer phone does not rest its own calorie cards. Testing accounts only.
- A break of two weeks, an injury or an illness can make lifts fall too, and the app cannot tell. The card says "may be too fast" and names injury and illness.
- No switch: the card changes nothing without a tap, and the way back is Edit Profile.
- The coach names the card (the open suggestion is in its request) and explains nothing more.

## 6. Proof

Pure: each bar from both sides; the patch equals what Edit Profile would store for that pace on the same weight. Behavioral, real Hive: eight weeks of falling lifts and falling weight raise the card; accept changes pace, calories and macros, rests the calorie cards; the lowering card is held back; an account change. Breaks on a copy.

**Against the founder's own account** (read on 2026-12-27, one read-only query): the goal is Maintain, there is one weigh-in in 120 days and no weighted lift in the cloud's log of them, so the card stays away, as it should, and that history cannot say more. The proof is the tests and the sources above.

**Done.** Twenty-five breaks on a copy; the unbroken copy green (39 tests of four files). Twenty-three are red: one lift is enough, half is enough, any two whatever the rest, thin readings count, an unusable trend, no deficit asked, exactly the bar left out, a missing pace, Aggressive straight to Slow, no least step, the least step one late, the targets of the old pace, the pace left out of the patch, less food while the lifts fall, more food held back too, no rest, anybody's lifts, not in the list, a slower pace that rests nothing, PRO only, stored whatever the pace is by now, the screens not told, a wrong line after it. Two change nothing: without the question for the goal a gain gets no card either, as a slower pace gives it less food and the least step refuses that; without `_mayAsk` the lifts' provider still waits for the restore. Both stay, as they say the rule where it is read.
