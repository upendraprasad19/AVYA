# Athlete state: the rule registry

Registry of the athlete-state programme (user-facing name: Captain's Log). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`.

**The rule of this file** (design §2 principle 1, founder decision 25): each rule and each learned fact is computed by **one** function. A landing that needs a rule another landing owns calls it; a second copy is a defect. Every landing of the programme adds its rows here in the commit that adds the function. `test/contracts/athlete_state_registry_test.dart` reads this file.

## Rules

| Rule | The one function | Inputs | Readers | Pinned by |
|---|---|---|---|---|
| Calorie and macro targets | formula `BmrCalculator.calculateTargets` (`lib/core/utils/bmr_calculator.dart`); its **sole caller in `lib/`** is `targetsFor` (`lib/core/utils/target_inputs.dart`) | a `TargetInputs` (the formula's nine arguments). From a stored profile: `targetInputsFromProfile` (same file), policy `derivation` or `screenFallback`. From onboarding answers: built in place at the two onboarding sites | shared recompute `recomputeDerivedTargets` (`lib/features/profile/services/profile_target_recompute.dart`); screen fallback `resolveBaseMacroTargets` (`lib/core/utils/nutrition_targets_resolver.dart`); onboarding preview `_computeTargets` (`lib/features/onboarding/screens/plan_screen.dart`); onboarding save `completeOnboarding` (`lib/features/onboarding/providers/onboarding_provider.dart`) | `test/contracts/athlete_state_registry_test.dart` (one caller); `test/contracts/target_inputs_characterisation_test.dart` (the two profile sites, cell by cell); `test/core/target_inputs_test.dart` (the wrapper and both policies); `test/contracts/plan_screen_targets_match_completeOnboarding_test.dart` (the onboarding argument expressions); `test/contracts/target_recompute_call_site_gating_test.dart` (the callers' body-fat switch) |

## Learned facts

None yet. The first rows arrive with AS1b (`weightTrend`, `goalForecast`, the good-logging-day function) together with the shared confidence type (`not_enough_data` / `low` / `medium` / `high`).

## Calorie targets: what each site still does differently

AS1a (OI-702) gave the formula one caller. It deliberately changed **no** input rule: each site reaches `targetsFor` with the inputs it gathered before, proven cell by cell. The differences below are therefore still live. They are one defect of the "one rule" kind, owned by **OI-710**.

Shared recompute (`derivation`) against screen fallback (`screenFallback`):

| Input | `derivation` | `screenFallback` |
|---|---|---|
| Weight, height | required non-null (zero or negative is passed on) | required above zero |
| Date of birth | required; no usable age gives no result | optional; no usable age means 25 |
| Goal | required | defaults to `general_fitness` |
| Activity level | resolved from `lifestyle_activity` + `days_per_week` (days default 4); the stored `activity_level` only when no lifestyle is stored | the stored `activity_level` as it is, default `moderate` |
| Body fat | through `BmrCalculator.bodyFatForCalc`, so the `disable_bodyfat_calc` switch applies | raw; the switch is not read |
| Target weight | passed only when above zero | raw (no number differs today: the formula uses it only when above zero) |
| A wrong-typed stored value | weight, height, date of birth, gender and goal fail their cast before any null check; the others only after the age check | weight, height and gender first; the others only once those three pass |

The screen fallback runs only when the stored four-pack is missing. Live count on 2026-12-19: 0 of 50 profiles reach it.

Onboarding (answers, not a profile): the preview defaults 75 kg, 175 cm, male, age 30 and derives the lifestyle bucket from the stats screen's activity level; the save turns an absent number into 0, defaults gender to male and age to 25. The two are held equal to each other by `plan_screen_targets_match_completeOnboarding_test.dart`.

**What is and is not proven for the onboarding sites.** Neither can be called from a pure test (a widget state and a notifier). Their move to `targetsFor` is proven by composition: the text of each of the nine argument expressions is pinned unchanged, and `targetsFor(TargetInputs(x))` is shown equal to `BmrCalculator.calculateTargets(x)`. The values those expressions read are covered by the existing onboarding tests, not by the characterisation matrix.

## Adding to this registry

1. Write the pure function (values in, values out; the caller passes the clock).
2. Add its row here in the same commit, with every reader.
3. Extend `athlete_state_registry_test.dart` so a second computing function fails it.
4. If the server states the same number, rule 25 applies as well: a `_shared/` port and a row in `docs/architecture/coach-one-rule.md`.
